import { randomUUID } from 'node:crypto';
import { FieldValue } from 'firebase-admin/firestore';
import { HttpsError } from 'firebase-functions/v2/https';
import {
  departments,
  roles,
  roleLabels,
  isPositionWithoutUnit,
  nipEmail,
} from './organization.js';

export function validateAssignment(input) {
  if (!input || typeof input !== 'object') {
    throw new HttpsError('invalid-argument', 'Data pengguna wajib diisi.');
  }
  const { name, nip, role, departmentId, subdepartmentId, positionLabel, wfhGroup } = input;
  if (typeof name !== 'string' || name.trim().length < 2 || name.length > 150) {
    throw new HttpsError('invalid-argument', 'Nama harus 2–150 karakter.');
  }
  if (typeof nip !== 'string' || !/^\d{18}$/.test(nip)) {
    throw new HttpsError('invalid-argument', 'NIP harus 18 digit.');
  }
  if (!roles.includes(role)) {
    throw new HttpsError('invalid-argument', 'Jabatan tidak valid.');
  }

  let cleanPosition = null;
  if (positionLabel !== undefined && positionLabel !== null && String(positionLabel).trim() !== '') {
    const trimmed = String(positionLabel).trim();
    if (trimmed.length > 150) {
      throw new HttpsError('invalid-argument', 'Label jabatan maksimal 150 karakter.');
    }
    cleanPosition = trimmed;
  }

  const withoutUnit = isPositionWithoutUnit(cleanPosition, role);
  if (withoutUnit) {
    return {
      name: name.trim(),
      nip,
      role,
      departmentId: null,
      subdepartmentId: null,
      wfhGroup: null,
      positionLabel: cleanPosition || roleLabels[role] || 'Pegawai',
    };
  }

  const department = departments.find((d) => d.id === departmentId);
  if (!department) {
    throw new HttpsError('invalid-argument', 'Jabatan atau bagian tidak valid.');
  }
  if (role === 'kepala_bagian' && subdepartmentId !== null && subdepartmentId !== undefined && subdepartmentId !== '') {
    throw new HttpsError('invalid-argument', 'Kepala Bagian ditugaskan pada bagian, tanpa subbagian.');
  }
  if (role !== 'kepala_bagian' && !department.subdepartments.some((s) => s.id === subdepartmentId)) {
    throw new HttpsError('invalid-argument', 'Subbagian harus berada di bawah bagian yang dipilih.');
  }

  const cleanGroup =
    role !== 'kepala_bagian' && typeof wfhGroup === 'string' && ['A', 'B'].includes(wfhGroup.trim().toUpperCase())
      ? wfhGroup.trim().toUpperCase()
      : null;

  const result = {
    name: name.trim(),
    nip,
    role,
    departmentId,
    subdepartmentId: role === 'kepala_bagian' ? null : subdepartmentId,
    wfhGroup: cleanGroup,
  };
  if (cleanPosition !== null) {
    result.positionLabel = cleanPosition;
  }
  return result;
}

export function passwordValid(value) {
  return typeof value === 'string' && value.length >= 6 && value.length <= 128;
}

export function userPasswordValid(value) {
  return passwordValid(value);
}

export async function verifyOwnProfile(db, request, { ready = true } = {}) {
  if (!request?.auth?.uid) {
    throw new HttpsError('unauthenticated', 'Silakan masuk.');
  }
  const snapshot = await db.collection('users').doc(request.auth.uid).get();
  const profile = snapshot.data();
  if (!profile || profile.active !== true) {
    throw new HttpsError('permission-denied', 'Sesi atau profil tidak valid. Silakan masuk kembali.');
  }
  const hasSessionVersion = typeof profile.sessionVersion === 'string' && profile.sessionVersion.length > 0;
  if (!hasSessionVersion || request.auth.token?.sessionVersion !== profile.sessionVersion) {
    throw new HttpsError('permission-denied', 'Sesi atau profil tidak valid. Silakan masuk kembali.');
  }
  if (ready && profile.mustChangePassword !== false) {
    throw new HttpsError('failed-precondition', 'Ganti password awal terlebih dahulu.');
  }
  return { profile, ref: snapshot.ref };
}

export function createUserService({ auth, db, initialPassword, fieldValue = FieldValue }) {
  async function ownProfile(request, options) {
    return verifyOwnProfile(db, request, options);
  }

  async function requireAdmin(request) {
    const value = await ownProfile(request);
    if (value.profile.isAdmin !== true) {
      throw new HttpsError('permission-denied', 'Hanya administrator yang dapat mengelola akun.');
    }
    return value;
  }

  return {
    async createManagedUser(request) {
      await requireAdmin(request);
      const data = validateAssignment(request.data);
      const customPassword =
        typeof request.data?.password === 'string' && request.data.password.length > 0
          ? request.data.password
          : null;
      const password = customPassword ?? initialPassword();
      if (customPassword !== null) {
        if (!userPasswordValid(customPassword)) {
          throw new HttpsError('invalid-argument', 'Kata sandi minimal 6 karakter dan maksimal 128 karakter.');
        }
      } else if (!passwordValid(password)) {
        throw new HttpsError('failed-precondition', 'Password awal belum dikonfigurasi pengelola.');
      }

      const uid = `nip_${data.nip}`;
      let created = false;
      let profileCreated = false;
      try {
        // Disabled until both profile and claims are ready. Deterministic UID prevents duplicate NIPs.
        await auth.createUser({
          uid,
          email: nipEmail(data.nip),
          password,
          displayName: data.name,
          disabled: true,
        });
        created = true;
        const sessionVersion = randomUUID();
        await auth.setCustomUserClaims(uid, { sessionVersion });
        await db.collection('users').doc(uid).create({
          ...data,
          uid,
          isAdmin: false,
          active: true,
          approvalStatus: 'approved',
          mustChangePassword: customPassword === null,
          hasPin: false,
          isOnline: false,
          sessionVersion,
          createdAt: fieldValue.serverTimestamp(),
          createdBy: request.auth.uid,
        });
        profileCreated = true;
        await auth.updateUser(uid, { disabled: false });
        return { uid };
      } catch (e) {
        if (created) {
          await auth.deleteUser(uid).catch(() => {});
          if (profileCreated) {
            await db.collection('users').doc(uid).delete().catch(() => {});
          }
        }
        if (['auth/uid-already-exists', 'auth/email-already-exists'].includes(e.code)) {
          throw new HttpsError('already-exists', 'NIP sudah terdaftar.');
        }
        throw new HttpsError('internal', 'Akun belum berhasil dibuat. Silakan coba kembali.');
      }
    },

    async registerEmployee(request) {
      const data = validateAssignment(request.data);
      const password = request.data?.password;
      if (!userPasswordValid(password)) {
        throw new HttpsError('invalid-argument', 'Kata sandi minimal 6 karakter dan maksimal 128 karakter.');
      }

      const uid = `nip_${data.nip}`;
      let created = false;
      let profileCreated = false;
      try {
        await auth.createUser({
          uid,
          email: nipEmail(data.nip),
          password,
          displayName: data.name,
          disabled: false,
        });
        created = true;
        const sessionVersion = randomUUID();
        await auth.setCustomUserClaims(uid, { sessionVersion });
        await db.collection('users').doc(uid).create({
          ...data,
          uid,
          isAdmin: false,
          active: false,
          approvalStatus: 'pending',
          mustChangePassword: false,
          hasPin: false,
          isOnline: false,
          sessionVersion,
          createdAt: fieldValue.serverTimestamp(),
        });
        profileCreated = true;
        return { uid, approvalStatus: 'pending' };
      } catch (e) {
        if (created) {
          await auth.deleteUser(uid).catch(() => {});
          if (profileCreated) {
            await db.collection('users').doc(uid).delete().catch(() => {});
          }
        }
        if (['auth/uid-already-exists', 'auth/email-already-exists'].includes(e.code)) {
          throw new HttpsError('already-exists', 'NIP sudah terdaftar. Silakan masuk atau hubungi Administrator.');
        }
        throw new HttpsError('internal', 'Pendaftaran belum berhasil diproses. Silakan coba kembali.');
      }
    },

    async approvePendingUser(request) {
      await requireAdmin(request);
      const uid = request.data?.uid;
      if (typeof uid !== 'string' || uid.trim().length === 0) {
        throw new HttpsError('invalid-argument', 'UID pengguna wajib diisi.');
      }
      const ref = db.collection('users').doc(uid);
      const snapshot = await ref.get();
      if (!snapshot.exists) {
        throw new HttpsError('not-found', 'Pengguna tidak ditemukan.');
      }
      const existing = snapshot.data() || {};
      const sessionVersion =
        typeof existing.sessionVersion === 'string' && existing.sessionVersion.length > 0
          ? existing.sessionVersion
          : randomUUID();
      await auth.updateUser(uid, { disabled: false });
      const userRecord = await auth.getUser(uid);
      await auth.setCustomUserClaims(uid, { ...userRecord.customClaims, sessionVersion });
      await ref.update({
        active: true,
        approvalStatus: 'approved',
        sessionVersion,
        rejectionReason: fieldValue.delete(),
        approvedAt: fieldValue.serverTimestamp(),
        approvedBy: request.auth.uid,
        updatedAt: fieldValue.serverTimestamp(),
        updatedBy: request.auth.uid,
      });
      return { uid, active: true, approvalStatus: 'approved' };
    },

    async rejectPendingUser(request) {
      await requireAdmin(request);
      const uid = request.data?.uid;
      if (typeof uid !== 'string' || uid.trim().length === 0) {
        throw new HttpsError('invalid-argument', 'UID pengguna wajib diisi.');
      }
      if (uid === request.auth.uid) {
        throw new HttpsError('failed-precondition', 'Tidak dapat menolak akun administrator sendiri.');
      }
      const ref = db.collection('users').doc(uid);
      const snapshot = await ref.get();
      if (!snapshot.exists) {
        throw new HttpsError('not-found', 'Pengguna tidak ditemukan.');
      }
      const rawReason = typeof request.data?.reason === 'string' ? request.data.reason.trim() : '';
      const cleanReason = rawReason.length > 0 ? rawReason.slice(0, 300) : null;
      await ref.update({
        active: false,
        approvalStatus: 'rejected',
        rejectionReason: cleanReason,
        reviewedAt: fieldValue.serverTimestamp(),
        reviewedBy: request.auth.uid,
        updatedAt: fieldValue.serverTimestamp(),
        updatedBy: request.auth.uid,
      });
      return { uid, active: false, approvalStatus: 'rejected' };
    },

    async updateManagedUser(request) {
      await requireAdmin(request);
      const data = validateAssignment(request.data);
      const uid = request.data.uid;
      if (typeof uid !== 'string' || uid.trim().length === 0) {
        throw new HttpsError('invalid-argument', 'UID pengguna wajib diisi.');
      }

      const rawNewPassword =
        typeof request.data?.newPassword === 'string' ? request.data.newPassword : '';
      const hasNewPassword = rawNewPassword.length > 0;
      if (hasNewPassword && !userPasswordValid(rawNewPassword)) {
        throw new HttpsError('invalid-argument', 'Kata sandi baru minimal 6 karakter dan maksimal 128 karakter.');
      }

      const ref = db.collection('users').doc(uid);
      await db.runTransaction(async (transaction) => {
        const current = await transaction.get(ref);
        if (!current.exists) {
          throw new HttpsError('not-found', 'Pengguna tidak ditemukan.');
        }
        const existing = current.data();
        if (existing?.nip && existing.nip !== data.nip) {
          throw new HttpsError('invalid-argument', 'NIP akun tidak dapat diubah melalui menu ini.');
        }
        if (uid.startsWith('nip_') && uid !== `nip_${data.nip}`) {
          throw new HttpsError('invalid-argument', 'NIP akun tidak dapat diubah melalui menu ini.');
        }
        transaction.update(ref, {
          ...data,
          password: fieldValue.delete(),
          pin: fieldValue.delete(),
          updatedAt: fieldValue.serverTimestamp(),
          updatedBy: request.auth.uid,
        });
      });

      const authPatch = { displayName: data.name };
      if (hasNewPassword) {
        authPatch.password = rawNewPassword;
      }
      await auth.updateUser(uid, authPatch);

      if (hasNewPassword) {
        const updateDocPatch = {
          mustChangePassword: false,
          passwordChangedAt: fieldValue.serverTimestamp(),
          password: fieldValue.delete(),
          updatedAt: fieldValue.serverTimestamp(),
          updatedBy: request.auth.uid,
        };
        if (uid !== request.auth.uid) {
          const sessionVersion = randomUUID();
          const userRecord = await auth.getUser(uid);
          await auth.setCustomUserClaims(uid, { ...userRecord.customClaims, sessionVersion });
          await auth.revokeRefreshTokens(uid);
          updateDocPatch.sessionVersion = sessionVersion;
          updateDocPatch.isOnline = false;
        }
        await ref.update(updateDocPatch);
      }

      return { uid, passwordUpdated: hasNewPassword };
    },

    async setUserActive(request) {
      await requireAdmin(request);
      const uid = request.data?.uid;
      const active = request.data?.active;
      if (typeof uid !== 'string' || uid.trim().length === 0 || typeof active !== 'boolean') {
        throw new HttpsError('invalid-argument', 'UID dan status aktif wajib diisi.');
      }
      if (uid === request.auth.uid && active === false) {
        throw new HttpsError('failed-precondition', 'Administrator tidak dapat menonaktifkan akunnya sendiri.');
      }
      const ref = db.collection('users').doc(uid);
      const snapshot = await ref.get();
      if (!snapshot.exists) {
        throw new HttpsError('not-found', 'Pengguna tidak ditemukan.');
      }
      const nextSessionVersion = randomUUID();
      await auth.updateUser(uid, { disabled: !active });
      if (!active) {
        const userRecord = await auth.getUser(uid);
        await auth.setCustomUserClaims(uid, { ...userRecord.customClaims, sessionVersion: nextSessionVersion });
        await auth.revokeRefreshTokens(uid);
      }
      await ref.update({
        active,
        ...(active
          ? { approvalStatus: 'approved' }
          : { sessionVersion: nextSessionVersion, isOnline: false }),
        updatedAt: fieldValue.serverTimestamp(),
        updatedBy: request.auth.uid,
      });
      return { uid, active };
    },

    async deleteInactiveUser(request) {
      await requireAdmin(request);
      const uid = request.data?.uid;
      if (typeof uid !== 'string' || uid.trim().length === 0) {
        throw new HttpsError('invalid-argument', 'UID pengguna wajib diisi.');
      }
      if (uid === request.auth.uid) {
        throw new HttpsError('failed-precondition', 'Administrator tidak dapat menghapus akunnya sendiri.');
      }
      const ref = db.collection('users').doc(uid);
      const snapshot = await ref.get();
      if (!snapshot.exists) {
        throw new HttpsError('not-found', 'Pengguna tidak ditemukan.');
      }
      const existing = snapshot.data() || {};
      if (existing.isAdmin === true) {
        throw new HttpsError('failed-precondition', 'Akun administrator tidak dapat dihapus permanen.');
      }
      if (existing.active === true) {
        throw new HttpsError(
          'failed-precondition',
          'Nonaktifkan akun terlebih dahulu sebelum menghapus secara permanen.'
        );
      }

      try {
        await auth.deleteUser(uid);
      } catch (e) {
        if (e?.code !== 'auth/user-not-found') {
          throw new HttpsError('internal', 'Gagal menghapus kredensial akun dari server autentikasi.');
        }
      }
      await db.collection('userSecrets').doc(uid).delete().catch(() => {});

      // Cascade-delete leave/izin requests and attachments owned by the deleted user
      const requestsCol = db.collection('requests');
      let deletedRequestsCount = 0;
      if (typeof requestsCol.where === 'function') {
        const refsToDelete = new Map();
        const byUidSnap = await requestsCol.where('uid', '==', uid).get();
        for (const docSnap of byUidSnap.docs) {
          refsToDelete.set(docSnap.ref.path, docSnap.ref);
        }
        if (typeof existing.nip === 'string' && existing.nip.trim().length > 0) {
          const byNipSnap = await requestsCol.where('nip', '==', existing.nip.trim()).get();
          for (const docSnap of byNipSnap.docs) {
            const docUid = docSnap.data()?.uid;
            if (!docUid || docUid === uid) {
              refsToDelete.set(docSnap.ref.path, docSnap.ref);
            }
          }
        }
        deletedRequestsCount = refsToDelete.size;
        const attachmentsCol = db.collection('attachments');
        if (typeof attachmentsCol.where === 'function') {
          const attSnap = await attachmentsCol.where('uid', '==', uid).get().catch(() => null);
          if (attSnap) {
            for (const docSnap of attSnap.docs) {
              refsToDelete.set(docSnap.ref.path, docSnap.ref);
            }
          }
        }
        for (const docRef of refsToDelete.values()) {
          await docRef.delete();
        }
      }

      await ref.delete();
      return { uid, deleted: true, deletedRequestsCount };
    },

    async resetUserPassword(request) {
      await requireAdmin(request);
      const uid = request.data?.uid;
      if (typeof uid !== 'string' || uid.trim().length === 0) {
        throw new HttpsError('invalid-argument', 'UID pengguna wajib diisi.');
      }
      if (uid === request.auth.uid) {
        throw new HttpsError('failed-precondition', 'Gunakan menu ganti kata sandi untuk akun Anda sendiri.');
      }
      const password = initialPassword();
      if (!passwordValid(password)) {
        throw new HttpsError('failed-precondition', 'Password awal belum dikonfigurasi pengelola.');
      }
      const ref = db.collection('users').doc(uid);
      const snapshot = await ref.get();
      if (!snapshot.exists) {
        throw new HttpsError('not-found', 'Pengguna tidak ditemukan.');
      }
      const sessionVersion = randomUUID();
      await auth.updateUser(uid, { password });
      const userRecord = await auth.getUser(uid);
      await auth.setCustomUserClaims(uid, { ...userRecord.customClaims, sessionVersion });
      await auth.revokeRefreshTokens(uid);
      await ref.update({
        mustChangePassword: true,
        sessionVersion,
        isOnline: false,
        password: fieldValue.delete(),
        updatedAt: fieldValue.serverTimestamp(),
        updatedBy: request.auth.uid,
      });
      return { uid, reset: true };
    },

    async resetUserPin(request) {
      await requireAdmin(request);
      const uid = request.data?.uid;
      if (typeof uid !== 'string' || uid.trim().length === 0) {
        throw new HttpsError('invalid-argument', 'UID pengguna wajib diisi.');
      }
      if (uid === request.auth.uid) {
        throw new HttpsError('failed-precondition', 'Tidak dapat mereset PIN akun Anda sendiri dari menu ini.');
      }
      const ref = db.collection('users').doc(uid);
      const snapshot = await ref.get();
      if (!snapshot.exists) {
        throw new HttpsError('not-found', 'Pengguna tidak ditemukan.');
      }
      await db.collection('userSecrets').doc(uid).delete().catch(() => {});
      await ref.update({
        hasPin: false,
        pin: fieldValue.delete(),
        updatedAt: fieldValue.serverTimestamp(),
        updatedBy: request.auth.uid,
      });
      return { uid, resetPin: true };
    },

    async changeOwnName(request) {
      const { profile, ref } = await ownProfile(request, { ready: true });
      const newName = typeof request.data?.newName === 'string' ? request.data.newName.trim() : '';
      if (newName.length < 2 || newName.length > 150) {
        throw new HttpsError('invalid-argument', 'Nama lengkap harus terdiri dari 2–150 karakter.');
      }
      if (newName === String(profile.name || '').trim()) {
        throw new HttpsError('invalid-argument', 'Nama baru harus berbeda dari nama saat ini.');
      }
      const uid = request.auth.uid;
      await auth.updateUser(uid, { displayName: newName });
      await ref.update({
        name: newName,
        updatedAt: fieldValue.serverTimestamp(),
        updatedBy: uid,
      });
      return { uid, name: newName };
    },

    async changeOwnNip(request) {
      const { profile, ref } = await ownProfile(request, { ready: true });
      const newNip = typeof request.data?.newNip === 'string' ? request.data.newNip.trim() : '';
      if (!/^\d{18}$/.test(newNip)) {
        throw new HttpsError('invalid-argument', 'NIP baru harus terdiri dari tepat 18 digit angka.');
      }
      if (newNip === profile.nip) {
        throw new HttpsError('invalid-argument', 'NIP baru harus berbeda dari NIP saat ini.');
      }

      const uid = request.auth.uid;
      if (typeof auth.getUserByEmail === 'function') {
        try {
          const existingAuth = await auth.getUserByEmail(nipEmail(newNip));
          if (existingAuth && existingAuth.uid !== uid) {
            throw new HttpsError('already-exists', 'NIP baru sudah digunakan oleh akun lain.');
          }
        } catch (e) {
          if (e instanceof HttpsError) throw e;
          if (e?.code !== 'auth/user-not-found') {
            throw new HttpsError('internal', 'Gagal memverifikasi ketersediaan NIP.');
          }
        }
      }

      const deterministicSnap = await db.collection('users').doc(`nip_${newNip}`).get();
      if (deterministicSnap.exists && deterministicSnap.ref.path !== ref.path) {
        throw new HttpsError('already-exists', 'NIP baru sudah digunakan oleh akun lain.');
      }

      await auth.updateUser(uid, { email: nipEmail(newNip) });
      await ref.update({
        nip: newNip,
        updatedAt: fieldValue.serverTimestamp(),
        updatedBy: uid,
      });
      return { uid, nip: newNip };
    },

    async changeOwnPassword(request) {
      const { ref } = await ownProfile(request, { ready: true });
      const newPassword = request.data?.newPassword;
      if (!userPasswordValid(newPassword)) {
        throw new HttpsError('invalid-argument', 'Kata sandi baru minimal 6 karakter dan maksimal 128 karakter.');
      }
      const uid = request.auth.uid;
      await auth.updateUser(uid, { password: newPassword });
      await ref.update({
        password: fieldValue.delete(),
        passwordChangedAt: fieldValue.serverTimestamp(),
        updatedAt: fieldValue.serverTimestamp(),
        updatedBy: uid,
      });
      return { uid, changed: true };
    },

    async completeInitialPasswordChange(request) {
      const { ref, profile: initialProfile } = await ownProfile(request, { ready: false });
      const password = request.data?.password;
      if (!passwordValid(password) || password === initialPassword()) {
        throw new HttpsError(
          'invalid-argument',
          'Gunakan password baru minimal 6 karakter dan berbeda dari password awal.'
        );
      }
      const operation = randomUUID();
      await db.runTransaction(async (transaction) => {
        const snapshot = await transaction.get(ref);
        const profile = snapshot.data();
        if (!profile?.mustChangePassword) {
          throw new HttpsError('failed-precondition', 'Password awal sudah diganti.');
        }
        if (profile.passwordChangeLockAt && Date.now() - profile.passwordChangeLockAt.toMillis() < 300000) {
          throw new HttpsError('aborted', 'Perubahan password sedang diproses. Coba lagi nanti.');
        }
        transaction.update(ref, {
          passwordChangeOperation: operation,
          passwordChangeLockAt: fieldValue.serverTimestamp(),
        });
      });
      try {
        const uid = request.auth.uid;
        await auth.updateUser(uid, { password });
        const user = await auth.getUser(uid);
        const sessionVersion = randomUUID();
        await auth.setCustomUserClaims(uid, { ...user.customClaims, sessionVersion });
        await auth.revokeRefreshTokens(uid);
        await ref.update({
          mustChangePassword: false,
          sessionVersion,
          password: fieldValue.delete(),
          passwordChangedAt: fieldValue.serverTimestamp(),
          passwordChangeOperation: fieldValue.delete(),
          passwordChangeLockAt: fieldValue.delete(),
        });
        return { requiresLogin: true };
      } catch (_) {
        const latest = await ref.get().catch(() => null);
        if (latest?.data()?.mustChangePassword === true) {
          const user = await auth.getUser(request.auth.uid).catch(() => null);
          if (user) {
            await auth
              .setCustomUserClaims(user.uid, { ...user.customClaims, sessionVersion: initialProfile.sessionVersion })
              .catch(() => {});
          }
        }
        await ref
          .update({
            passwordChangeLockAt: fieldValue.delete(),
            passwordChangeOperation: fieldValue.delete(),
          })
          .catch(() => {});
        throw new HttpsError(
          'internal',
          'Perubahan belum selesai. Masuk kembali menggunakan password terbaru, lalu coba kembali bila masih diminta.'
        );
      }
    },
  };
}
