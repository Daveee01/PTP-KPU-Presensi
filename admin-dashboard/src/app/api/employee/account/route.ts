import { NextRequest, NextResponse } from 'next/server';
import { randomBytes, randomUUID, scryptSync, timingSafeEqual } from 'node:crypto';
import { FieldValue } from 'firebase-admin/firestore';
import { adminAuth, adminDb } from '@/lib/firebase-admin';

const DEFAULT_INITIAL_PASSWORD = process.env.INITIAL_USER_PASSWORD || 'KPUpresensi123';
const nipEmail = (nip: string) => `${nip.trim()}@nip.hadir.invalid`;

const WEAK_PINS = new Set([
  '000000',
  '111111',
  '222222',
  '333333',
  '444444',
  '555555',
  '666666',
  '777777',
  '888888',
  '999999',
  '123456',
  '654321',
  '012345',
  '543210',
]);

function hashPin(pin: string, salt = randomBytes(16).toString('hex')) {
  const hash = scryptSync(pin, salt, 32).toString('hex');
  return { hash, salt };
}

function comparePinHash(pin: string, storedHash: string, storedSalt: string): boolean {
  if (!storedHash || !storedSalt) return false;
  const derived = scryptSync(pin, storedSalt, 32);
  const expected = Buffer.from(storedHash, 'hex');
  if (derived.length !== expected.length) return false;
  return timingSafeEqual(derived, expected);
}

function passwordValid(value: string): boolean {
  return typeof value === 'string' && value.length >= 6 && value.length <= 128;
}

async function verifyEmployeeCaller(req: NextRequest, { requireReady = true } = {}) {
  const authHeader = req.headers.get('authorization') || '';
  const match = authHeader.match(/^Bearer\s+(.+)$/i);
  if (!match) {
    throw { status: 401, message: 'Silakan masuk kembali.' };
  }
  let decoded;
  try {
    decoded = await adminAuth.verifyIdToken(match[1]);
  } catch {
    throw { status: 401, message: 'Sesi login tidak valid atau kedaluwarsa. Silakan masuk kembali.' };
  }

  const ref = adminDb.collection('users').doc(decoded.uid);
  const snap = await ref.get();
  const profile = snap.data();
  if (!profile || profile.active !== true) {
    throw { status: 403, message: 'Akun belum aktif atau tidak ditemukan.' };
  }
  if (requireReady && profile.mustChangePassword === true) {
    throw { status: 400, message: 'Ganti kata sandi awal terlebih dahulu.' };
  }
  return { uid: decoded.uid, profile, ref };
}

export async function POST(req: NextRequest) {
  try {
    const body = (await req.json()) as Record<string, unknown>;
    const action = String(body.action || '');

    if (action === 'completeInitialPasswordChange') {
      const { uid, ref } = await verifyEmployeeCaller(req, { requireReady: false });
      const password = String(body.password || '');
      if (!passwordValid(password) || password === DEFAULT_INITIAL_PASSWORD) {
        return NextResponse.json(
          {
            success: false,
            message:
              'Gunakan kata sandi baru minimal 6 karakter dan berbeda dari kata sandi awal.',
          },
          { status: 400 }
        );
      }

      await adminAuth.updateUser(uid, { password });
      const user = await adminAuth.getUser(uid);
      const sessionVersion = randomUUID();
      await adminAuth.setCustomUserClaims(uid, { ...user.customClaims, sessionVersion });
      await adminAuth.revokeRefreshTokens(uid);
      await ref.update({
        mustChangePassword: false,
        sessionVersion,
        password: FieldValue.delete(),
        passwordChangedAt: FieldValue.serverTimestamp(),
        passwordChangeOperation: FieldValue.delete(),
        passwordChangeLockAt: FieldValue.delete(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      return NextResponse.json({ success: true, requiresLogin: true });
    }

    if (action === 'setPin') {
      const { uid, profile, ref } = await verifyEmployeeCaller(req, { requireReady: true });
      const newPin = String(body.newPin || '').trim();
      const currentPin = typeof body.currentPin === 'string' ? body.currentPin.trim() : null;

      if (!/^\d{6}$/.test(newPin)) {
        return NextResponse.json(
          { success: false, message: 'PIN harus terdiri dari tepat 6 digit angka.' },
          { status: 400 }
        );
      }
      if (WEAK_PINS.has(newPin)) {
        return NextResponse.json(
          { success: false, message: 'PIN terlalu mudah ditebak. Gunakan kombinasi 6 digit lain.' },
          { status: 400 }
        );
      }

      const secretRef = adminDb.collection('userSecrets').doc(uid);
      const secretSnap = await secretRef.get();
      const existingSecret = secretSnap.exists ? secretSnap.data() : null;

      if (profile.hasPin === true && existingSecret?.pinHash && existingSecret?.pinSalt) {
        if (!currentPin || !/^\d{6}$/.test(currentPin)) {
          return NextResponse.json(
            { success: false, message: 'Masukkan 6 digit PIN saat ini untuk verifikasi.' },
            { status: 400 }
          );
        }
        if (!comparePinHash(currentPin, existingSecret.pinHash, existingSecret.pinSalt)) {
          return NextResponse.json(
            { success: false, message: 'PIN saat ini tidak cocok.' },
            { status: 403 }
          );
        }
        if (currentPin === newPin) {
          return NextResponse.json(
            { success: false, message: 'PIN baru harus berbeda dari PIN saat ini.' },
            { status: 400 }
          );
        }
      }

      const { hash, salt } = hashPin(newPin);
      await secretRef.set(
        {
          pinHash: hash,
          pinSalt: salt,
          failedPinAttempts: 0,
          pinLockedUntil: null,
          updatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
      await ref.update({
        hasPin: true,
        pin: FieldValue.delete(),
        pinUpdatedAt: FieldValue.serverTimestamp(),
      });
      return NextResponse.json({ success: true, hasPin: true });
    }

    if (action === 'changeName') {
      const { uid, profile, ref } = await verifyEmployeeCaller(req, { requireReady: true });
      const newName = typeof body.newName === 'string' ? body.newName.trim() : '';
      if (newName.length < 2 || newName.length > 150) {
        return NextResponse.json(
          { success: false, message: 'Nama lengkap harus terdiri dari 2–150 karakter.' },
          { status: 400 }
        );
      }
      if (newName === String(profile.name || '').trim()) {
        return NextResponse.json(
          { success: false, message: 'Nama baru harus berbeda dari nama saat ini.' },
          { status: 400 }
        );
      }

      await adminAuth.updateUser(uid, { displayName: newName });
      await ref.update({
        name: newName,
        updatedAt: FieldValue.serverTimestamp(),
        updatedBy: uid,
      });
      return NextResponse.json({ success: true, uid, name: newName });
    }

    if (action === 'changeNip') {
      const { uid, profile, ref } = await verifyEmployeeCaller(req, { requireReady: true });
      const newNip = String(body.newNip || '').trim();
      if (!/^\d{18}$/.test(newNip)) {
        return NextResponse.json(
          { success: false, message: 'NIP baru harus terdiri dari tepat 18 digit angka.' },
          { status: 400 }
        );
      }
      if (newNip === profile.nip) {
        return NextResponse.json(
          { success: false, message: 'NIP baru harus berbeda dari NIP saat ini.' },
          { status: 400 }
        );
      }

      try {
        const existingAuth = await adminAuth.getUserByEmail(nipEmail(newNip));
        if (existingAuth && existingAuth.uid !== uid) {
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

      await adminAuth.updateUser(uid, { email: nipEmail(newNip) });
      await ref.update({
        nip: newNip,
        updatedAt: FieldValue.serverTimestamp(),
        updatedBy: uid,
      });
      return NextResponse.json({ success: true, uid, nip: newNip });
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
    console.error('Employee Account API error:', err);
    return NextResponse.json(
      { success: false, message: (err as Error)?.message || 'Terjadi kesalahan server.' },
      { status: 500 }
    );
  }
}
