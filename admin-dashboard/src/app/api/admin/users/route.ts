import { NextRequest, NextResponse } from 'next/server';
import { randomUUID } from 'node:crypto';
import { FieldValue } from 'firebase-admin/firestore';
import { adminAuth, adminDb } from '@/lib/firebase-admin';
import { DEPARTMENTS, ROLES, isNoUnitPosition, isNoUnitRole } from '@/lib/constants';
import type { JobRoleId } from '@/types';

const DEFAULT_INITIAL_PASSWORD = process.env.INITIAL_USER_PASSWORD || 'KPUpresensi123';
const nipEmail = (nip: string) => `${nip.trim()}@nip.hadir.invalid`;

async function verifyAdminCaller(req: NextRequest): Promise<{ uid: string }> {
  const authHeader = req.headers.get('authorization') || '';
  const match = authHeader.match(/^Bearer\s+(.+)$/i);
  if (!match) {
    throw { status: 401, message: 'Token autentikasi tidak ditemukan. Silakan masuk kembali.' };
  }

  let decoded;
  try {
    decoded = await adminAuth.verifyIdToken(match[1]);
  } catch {
    throw { status: 401, message: 'Sesi login tidak valid atau kedaluwarsa. Silakan masuk kembali.' };
  }

  const profileSnap = await adminDb.collection('users').doc(decoded.uid).get();
  const profile = profileSnap.data();
  if (!profile || profile.active !== true || profile.isAdmin !== true) {
    throw { status: 403, message: 'Hanya administrator aktif yang dapat melakukan tindakan ini.' };
  }

  return { uid: decoded.uid };
}

function validateUserFields(body: Record<string, unknown>) {
  const nip = String(body.nip || '').trim();
  const name = String(body.name || '').trim();
  const role = String(body.role || 'staff') as JobRoleId;
  const positionLabel =
    typeof body.positionLabel === 'string' && body.positionLabel.trim()
      ? body.positionLabel.trim().slice(0, 150)
      : undefined;

  if (!/^\d{18}$/.test(nip)) {
    throw { status: 400, message: 'NIP harus terdiri dari tepat 18 digit angka.' };
  }
  if (name.length < 2 || name.length > 150) {
    throw { status: 400, message: 'Nama lengkap harus 2–150 karakter.' };
  }
  const roleMeta = ROLES.find((r) => r.id === role);
  if (!roleMeta) {
    throw { status: 400, message: 'Jabatan tidak valid.' };
  }

  const noUnit = isNoUnitRole(role) || isNoUnitPosition(positionLabel, role);
  if (noUnit) {
    return {
      nip,
      name,
      role,
      departmentId: null as string | null,
      subdepartmentId: null as string | null,
      wfhGroup: null as 'A' | 'B' | null,
      positionLabel: positionLabel || roleMeta.label,
    };
  }

  const departmentId = String(body.departmentId || '').trim();
  const dept = DEPARTMENTS.find((d) => d.id === departmentId);
  if (!dept) {
    throw { status: 400, message: 'Bagian penugasan tidak valid.' };
  }

  const rawSub = body.subdepartmentId != null ? String(body.subdepartmentId).trim() : '';
  if (role === 'kepala_bagian') {
    return {
      nip,
      name,
      role,
      departmentId,
      subdepartmentId: null as string | null,
      wfhGroup: null as 'A' | 'B' | null,
      positionLabel: positionLabel || roleMeta.label,
    };
  }

  if (!dept.subdepartments.some((s) => s.id === rawSub)) {
    throw { status: 400, message: 'Subbagian harus berada di bawah bagian yang dipilih.' };
  }

  const rawGroup = typeof body.wfhGroup === 'string' ? body.wfhGroup.trim().toUpperCase() : '';
  const wfhGroup: 'A' | 'B' | null = rawGroup === 'A' || rawGroup === 'B' ? rawGroup : null;

  return {
    nip,
    name,
    role,
    departmentId,
    subdepartmentId: rawSub,
    wfhGroup,
    positionLabel: positionLabel || roleMeta.label,
  };
}

export async function POST(req: NextRequest) {
  try {
    const caller = await verifyAdminCaller(req);
    const body = (await req.json()) as Record<string, unknown>;
    const action = String(body.action || '');

    if (action === 'create') {
      const data = validateUserFields(body);
      const customPassword =
        typeof body.password === 'string' && body.password.length > 0 ? body.password : null;
      const password = customPassword || DEFAULT_INITIAL_PASSWORD;
      if (password.length < 6 || password.length > 128) {
        return NextResponse.json(
          { success: false, message: 'Kata sandi minimal 6 karakter.' },
          { status: 400 }
        );
      }

      const uid = `nip_${data.nip}`;
      let created = false;
      try {
        await adminAuth.createUser({
          uid,
          email: nipEmail(data.nip),
          password,
          displayName: data.name,
          disabled: true,
        });
        created = true;
        const sessionVersion = randomUUID();
        await adminAuth.setCustomUserClaims(uid, { sessionVersion });
        await adminDb.collection('users').doc(uid).create({
          ...data,
          uid,
          isAdmin: false,
          active: true,
          approvalStatus: 'approved',
          mustChangePassword: customPassword === null,
          hasPin: false,
          isOnline: false,
          sessionVersion,
          createdAt: FieldValue.serverTimestamp(),
          createdBy: caller.uid,
        });
        await adminAuth.updateUser(uid, { disabled: false });
        return NextResponse.json({
          success: true,
          uid,
          message: customPassword
            ? 'Akun pegawai berhasil dibuat.'
            : `Akun pegawai berhasil dibuat dengan kata sandi awal (${DEFAULT_INITIAL_PASSWORD}). Pegawai wajib menggantinya saat pertama masuk.`,
        });
      } catch (err: unknown) {
        if (created) {
          await adminAuth.deleteUser(uid).catch(() => {});
          await adminDb.collection('users').doc(uid).delete().catch(() => {});
        }
        const code = (err as { code?: string })?.code;
        if (code === 'auth/uid-already-exists' || code === 'auth/email-already-exists') {
          return NextResponse.json(
            { success: false, message: 'NIP sudah terdaftar.' },
            { status: 409 }
          );
        }
        throw err;
      }
    }

    if (action === 'update') {
      const uid = String(body.uid || '').trim();
      if (!uid) {
        return NextResponse.json(
          { success: false, message: 'UID pengguna wajib diisi.' },
          { status: 400 }
        );
      }
      const data = validateUserFields(body);
      const ref = adminDb.collection('users').doc(uid);
      const snap = await ref.get();
      if (!snap.exists) {
        return NextResponse.json(
          { success: false, message: 'Pengguna tidak ditemukan.' },
          { status: 404 }
        );
      }

      await adminAuth.updateUser(uid, { displayName: data.name });

      await ref.update({
        ...data,
        password: FieldValue.delete(),
        pin: FieldValue.delete(),
        updatedAt: FieldValue.serverTimestamp(),
        updatedBy: caller.uid,
      });
      return NextResponse.json({
        success: true,
        uid,
        message: 'Data pegawai berhasil diperbarui.',
      });
    }

    if (action === 'resetPassword') {
      const uid = String(body.uid || '').trim();
      if (!uid) {
        return NextResponse.json(
          { success: false, message: 'UID pengguna wajib diisi.' },
          { status: 400 }
        );
      }
      if (uid === caller.uid) {
        return NextResponse.json(
          { success: false, message: 'Gunakan menu pengaturan akun admin untuk mengganti sandi Anda sendiri.' },
          { status: 400 }
        );
      }
      const ref = adminDb.collection('users').doc(uid);
      const snap = await ref.get();
      if (!snap.exists) {
        return NextResponse.json(
          { success: false, message: 'Pengguna tidak ditemukan.' },
          { status: 404 }
        );
      }

      const sessionVersion = randomUUID();
      await adminAuth.updateUser(uid, { password: DEFAULT_INITIAL_PASSWORD });
      const userRecord = await adminAuth.getUser(uid);
      await adminAuth.setCustomUserClaims(uid, {
        ...userRecord.customClaims,
        sessionVersion,
      });
      await adminAuth.revokeRefreshTokens(uid);
      await ref.update({
        mustChangePassword: true,
        sessionVersion,
        isOnline: false,
        password: FieldValue.delete(),
        updatedAt: FieldValue.serverTimestamp(),
        updatedBy: caller.uid,
      });

      return NextResponse.json({
        success: true,
        uid,
        message: `Kata sandi direset ke kata sandi awal (${DEFAULT_INITIAL_PASSWORD}). Pegawai wajib menggantinya saat login berikutnya.`,
      });
    }

    if (action === 'resetPin') {
      const uid = String(body.uid || '').trim();
      if (!uid) {
        return NextResponse.json(
          { success: false, message: 'UID pengguna wajib diisi.' },
          { status: 400 }
        );
      }
      if (uid === caller.uid) {
        return NextResponse.json(
          { success: false, message: 'Tidak dapat mereset PIN akun Anda sendiri dari menu ini.' },
          { status: 400 }
        );
      }
      const ref = adminDb.collection('users').doc(uid);
      const snap = await ref.get();
      if (!snap.exists) {
        return NextResponse.json(
          { success: false, message: 'Pengguna tidak ditemukan.' },
          { status: 404 }
        );
      }

      await adminDb.collection('userSecrets').doc(uid).delete().catch(() => {});
      await ref.update({
        hasPin: false,
        pin: FieldValue.delete(),
        updatedAt: FieldValue.serverTimestamp(),
        updatedBy: caller.uid,
      });

      return NextResponse.json({
        success: true,
        uid,
        message: 'PIN presensi berhasil direset. Pegawai wajib membuat PIN 6 digit baru saat login berikutnya.',
      });
    }

    if (action === 'setActive') {
      const uid = String(body.uid || '').trim();
      const active = Boolean(body.active);
      if (!uid) {
        return NextResponse.json(
          { success: false, message: 'UID pengguna wajib diisi.' },
          { status: 400 }
        );
      }
      if (uid === caller.uid && !active) {
        return NextResponse.json(
          { success: false, message: 'Administrator tidak dapat menonaktifkan akunnya sendiri.' },
          { status: 400 }
        );
      }
      const ref = adminDb.collection('users').doc(uid);
      const snap = await ref.get();
      if (!snap.exists) {
        return NextResponse.json(
          { success: false, message: 'Pengguna tidak ditemukan.' },
          { status: 404 }
        );
      }

      await adminAuth.updateUser(uid, { disabled: !active }).catch(() => {});
      const patch: Record<string, unknown> = {
        active,
        updatedAt: FieldValue.serverTimestamp(),
        updatedBy: caller.uid,
      };
      if (!active) {
        const sessionVersion = randomUUID();
        const userRecord = await adminAuth.getUser(uid).catch(() => null);
        if (userRecord) {
          await adminAuth.setCustomUserClaims(uid, {
            ...userRecord.customClaims,
            sessionVersion,
          });
          await adminAuth.revokeRefreshTokens(uid);
        }
        patch.sessionVersion = sessionVersion;
        patch.isOnline = false;
      } else {
        patch.approvalStatus = 'approved';
      }
      await ref.update(patch);
      return NextResponse.json({ success: true, uid, active });
    }

    if (action === 'approve') {
      const uid = String(body.uid || '').trim();
      if (!uid) {
        return NextResponse.json(
          { success: false, message: 'UID pengguna wajib diisi.' },
          { status: 400 }
        );
      }
      const ref = adminDb.collection('users').doc(uid);
      const snap = await ref.get();
      if (!snap.exists) {
        return NextResponse.json(
          { success: false, message: 'Pengguna tidak ditemukan.' },
          { status: 404 }
        );
      }
      const existing = snap.data() || {};
      const sessionVersion =
        typeof existing.sessionVersion === 'string' && existing.sessionVersion.length > 0
          ? existing.sessionVersion
          : randomUUID();
      await adminAuth.updateUser(uid, { disabled: false }).catch(() => {});
      const userRecord = await adminAuth.getUser(uid).catch(() => null);
      if (userRecord) {
        await adminAuth.setCustomUserClaims(uid, {
          ...userRecord.customClaims,
          sessionVersion,
        });
      }
      await ref.update({
        active: true,
        approvalStatus: 'approved',
        sessionVersion,
        rejectionReason: FieldValue.delete(),
        approvedAt: FieldValue.serverTimestamp(),
        approvedBy: caller.uid,
        updatedAt: FieldValue.serverTimestamp(),
        updatedBy: caller.uid,
      });
      return NextResponse.json({
        success: true,
        uid,
        message: 'Pendaftaran pegawai diterima. Akun sekarang aktif dan dapat masuk aplikasi.',
      });
    }

    if (action === 'reject') {
      const uid = String(body.uid || '').trim();
      const reason = typeof body.reason === 'string' ? body.reason.trim().slice(0, 300) : null;
      if (!uid) {
        return NextResponse.json(
          { success: false, message: 'UID pengguna wajib diisi.' },
          { status: 400 }
        );
      }
      const ref = adminDb.collection('users').doc(uid);
      const snap = await ref.get();
      if (!snap.exists) {
        return NextResponse.json(
          { success: false, message: 'Pengguna tidak ditemukan.' },
          { status: 404 }
        );
      }
      await ref.update({
        active: false,
        approvalStatus: 'rejected',
        rejectionReason: reason || null,
        reviewedAt: FieldValue.serverTimestamp(),
        reviewedBy: caller.uid,
        updatedAt: FieldValue.serverTimestamp(),
        updatedBy: caller.uid,
      });
      return NextResponse.json({ success: true, uid, message: 'Pendaftaran pegawai ditolak.' });
    }

    if (action === 'deleteInactive') {
      const uid = String(body.uid || '').trim();
      if (!uid) {
        return NextResponse.json(
          { success: false, message: 'UID pengguna wajib diisi.' },
          { status: 400 }
        );
      }
      if (uid === caller.uid) {
        return NextResponse.json(
          { success: false, message: 'Administrator tidak dapat menghapus akunnya sendiri.' },
          { status: 400 }
        );
      }
      const ref = adminDb.collection('users').doc(uid);
      const snap = await ref.get();
      if (!snap.exists) {
        return NextResponse.json(
          { success: false, message: 'Pengguna tidak ditemukan.' },
          { status: 404 }
        );
      }
      const existing = snap.data() || {};
      if (existing.isAdmin === true) {
        return NextResponse.json(
          { success: false, message: 'Akun administrator tidak dapat dihapus permanen.' },
          { status: 400 }
        );
      }
      if (existing.active === true) {
        return NextResponse.json(
          { success: false, message: 'Nonaktifkan akun terlebih dahulu sebelum menghapus permanen.' },
          { status: 400 }
        );
      }
      try {
        await adminAuth.deleteUser(uid);
      } catch (e: unknown) {
        if ((e as { code?: string })?.code !== 'auth/user-not-found') {
          throw e;
        }
      }
      await adminDb.collection('userSecrets').doc(uid).delete().catch(() => {});

      // Cascade-delete leave/izin requests and uploaded attachments belonging to this deleted user
      const reqRefsToDelete = new Map<string, FirebaseFirestore.DocumentReference>();
      const byUidSnap = await adminDb.collection('requests').where('uid', '==', uid).get();
      for (const docSnap of byUidSnap.docs) {
        reqRefsToDelete.set(docSnap.ref.path, docSnap.ref);
      }
      if (typeof existing.nip === 'string' && existing.nip.trim().length > 0) {
        const byNipSnap = await adminDb
          .collection('requests')
          .where('nip', '==', existing.nip.trim())
          .get();
        for (const docSnap of byNipSnap.docs) {
          const docUid = docSnap.data()?.uid;
          if (!docUid || docUid === uid) {
            reqRefsToDelete.set(docSnap.ref.path, docSnap.ref);
          }
        }
      }
      const attachmentsSnap = await adminDb
        .collection('attachments')
        .where('uid', '==', uid)
        .get()
        .catch(() => null);
      if (attachmentsSnap) {
        for (const docSnap of attachmentsSnap.docs) {
          reqRefsToDelete.set(docSnap.ref.path, docSnap.ref);
        }
      }

      const refsList = Array.from(reqRefsToDelete.values());
      for (let i = 0; i < refsList.length; i += 400) {
        const batch = adminDb.batch();
        for (const docRef of refsList.slice(i, i + 400)) {
          batch.delete(docRef);
        }
        await batch.commit();
      }

      await ref.delete();
      return NextResponse.json({
        success: true,
        uid,
        deletedRequestsCount: byUidSnap.size,
        message:
          'Akun nonaktif beserta seluruh data izin/cutinya berhasil dihapus secara permanen dari Auth dan Firestore.',
      });
    }

    if (action === 'changeOwnNip') {
      const newNip = String(body.newNip || '').trim();
      if (!/^\d{18}$/.test(newNip)) {
        return NextResponse.json(
          { success: false, message: 'NIP baru harus terdiri dari tepat 18 digit angka.' },
          { status: 400 }
        );
      }
      try {
        const existingAuth = await adminAuth.getUserByEmail(nipEmail(newNip));
        if (existingAuth && existingAuth.uid !== caller.uid) {
          return NextResponse.json(
            { success: false, message: 'NIP baru sudah digunakan oleh akun lain.' },
            { status: 409 }
          );
        }
      } catch (e: unknown) {
        if ((e as { code?: string })?.code !== 'auth/user-not-found') {
          throw e;
        }
      }

      await adminAuth.updateUser(caller.uid, { email: nipEmail(newNip) });
      await adminDb.collection('users').doc(caller.uid).update({
        nip: newNip,
        updatedAt: FieldValue.serverTimestamp(),
        updatedBy: caller.uid,
      });
      return NextResponse.json({
        success: true,
        nip: newNip,
        message: 'NIP administrator berhasil diperbarui. Gunakan NIP baru saat masuk berikutnya.',
      });
    }

    return NextResponse.json({ success: false, message: 'Aksi tidak dikenali.' }, { status: 400 });
  } catch (err: unknown) {
    const custom = err as { status?: number; message?: string };
    if (typeof custom?.status === 'number' && custom.message) {
      return NextResponse.json(
        { success: false, message: custom.message },
        { status: custom.status }
      );
    }
    console.error('Admin API error:', err);
    return NextResponse.json(
      {
        success: false,
        message: (err as Error)?.message || 'Terjadi kesalahan pada server administrasi.',
      },
      { status: 500 }
    );
  }
}
