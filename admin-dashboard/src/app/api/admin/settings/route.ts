import { NextRequest, NextResponse } from 'next/server';
import { FieldValue } from 'firebase-admin/firestore';
import { adminAuth, adminDb } from '@/lib/firebase-admin';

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
    throw { status: 403, message: 'Hanya administrator aktif yang dapat mengubah pengaturan.' };
  }

  return { uid: decoded.uid };
}

export async function POST(req: NextRequest) {
  try {
    const caller = await verifyAdminCaller(req);
    const body = (await req.json()) as Record<string, unknown>;

    const latitude = typeof body.latitude === 'number' ? body.latitude : null;
    const longitude = typeof body.longitude === 'number' ? body.longitude : null;
    const radius = typeof body.radius === 'number' ? body.radius : 100;

    if (
      (latitude !== null || longitude !== null) &&
      (latitude === null ||
        longitude === null ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180)
    ) {
      return NextResponse.json(
        { success: false, message: 'Koordinat latitude/longitude tidak valid.' },
        { status: 400 }
      );
    }
    if (radius < 25 || radius > 1000) {
      return NextResponse.json(
        { success: false, message: 'Radius geofencing harus antara 25 hingga 1000 meter.' },
        { status: 400 }
      );
    }

    const wfhSchedule =
      body.wfhSchedule && typeof body.wfhSchedule === 'object' ? body.wfhSchedule : {};
    const workHours =
      body.workHours && typeof body.workHours === 'object' ? body.workHours : undefined;
    const holidays = Array.isArray(body.holidays) ? body.holidays.slice(0, 100) : [];
    const tahapanActive = body.tahapanActive === true;
    const tahapanDefaultMode = body.tahapanDefaultMode === 'WFH' ? 'WFH' : 'WFO';
    const tahapanOverrideWfh = body.tahapanOverrideWfh === true;
    const tahapanWorkdays = Array.isArray(body.tahapanWorkdays)
      ? body.tahapanWorkdays
          .filter(
            (t): t is { date: string; name: string; mode?: string } =>
              Boolean(t) &&
              typeof t === 'object' &&
              typeof (t as { date?: unknown }).date === 'string' &&
              /^\d{4}-\d{2}-\d{2}$/.test((t as { date: string }).date)
          )
          .slice(0, 150)
          .map((t) => ({
            date: t.date,
            name: String(t.name || 'Hari Kerja Tahapan').trim().slice(0, 120),
            mode: t.mode === 'WFH' ? 'WFH' : 'WFO',
          }))
      : [];

    const payload = {
      latitude,
      longitude,
      radius,
      wfhSchedule,
      ...(workHours ? { workHours } : {}),
      holidays,
      tahapanActive,
      tahapanDefaultMode,
      tahapanOverrideWfh,
      tahapanWorkdays,
      updatedBy: caller.uid,
      updatedAt: FieldValue.serverTimestamp(),
    };

    // Use update() when document exists so nested maps like `wfhSchedule` are replaced
    // cleanly (removing deleted `<subdept>__A` / `<subdept>__B` keys instead of deep-merging them back).
    const docRef = adminDb.collection('settings').doc('general');
    const existingSnap = await docRef.get();
    if (existingSnap.exists) {
      await docRef.update(payload);
    } else {
      await docRef.set(payload);
    }

    return NextResponse.json({
      success: true,
      message: 'Pengaturan kantor, WFH, jam kerja, hari libur & masa tahapan berhasil disimpan.',
    });
  } catch (err: unknown) {
    const custom = err as { status?: number; message?: string };
    if (typeof custom?.status === 'number' && custom.message) {
      return NextResponse.json(
        { success: false, message: custom.message },
        { status: custom.status }
      );
    }
    console.error('Admin Settings API error:', err);
    return NextResponse.json(
      { success: false, message: (err as Error)?.message || 'Gagal menyimpan pengaturan.' },
      { status: 500 }
    );
  }
}
