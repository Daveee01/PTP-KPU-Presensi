import { NextRequest, NextResponse } from 'next/server';
import { scryptSync, timingSafeEqual } from 'node:crypto';
import { FieldValue } from 'firebase-admin/firestore';
import { adminAuth, adminDb } from '@/lib/firebase-admin';
import { resolveEmployeeWfhDays, resolveUnitDisplay } from '@/lib/constants';
import {
  CHECK_IN_CLOSE_MINUTES,
  CHECK_IN_OPEN_MINUTES,
  CHECK_OUT_CLOSE_MINUTES,
  DEFAULT_WORK_HOURS,
  formatMinutesClock,
  isBeforeCheckInOpen,
  isPastCheckInCutoff,
  isPastCheckOutCutoff,
} from '@/lib/attendance-policy';

const WITA_OFFSET_MS = 8 * 60 * 60 * 1000;
const DAY_NAMES_ID = ['Minggu', 'Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu'];
const MAX_ACCEPTABLE_GPS_ACCURACY_METERS = 150;

function toWitaParts(date: Date) {
  const shifted = new Date(date.getTime() + WITA_OFFSET_MS);
  const year = shifted.getUTCFullYear();
  const month = shifted.getUTCMonth() + 1;
  const day = shifted.getUTCDate();
  const hour = shifted.getUTCHours();
  const minute = shifted.getUTCMinutes();
  const second = shifted.getUTCSeconds();
  const weekday = shifted.getUTCDay();
  const pad = (n: number) => String(n).padStart(2, '0');
  return {
    year,
    month,
    day,
    hour,
    minute,
    second,
    weekday,
    dayName: DAY_NAMES_ID[weekday],
    dateKey: `${year}-${pad(month)}-${pad(day)}`,
    iso: `${year}-${pad(month)}-${pad(day)}T${pad(hour)}:${pad(minute)}:${pad(second)}+08:00`,
  };
}

function haversineMeters(lat1: number, lon1: number, lat2: number, lon2: number): number {
  const toRad = (deg: number) => (deg * Math.PI) / 180;
  const R = 6371000;
  const dLat = toRad(lat2 - lat1);
  const dLon = toRad(lon2 - lon1);
  const a =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLon / 2) ** 2;
  return 2 * R * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

function computeWorkedMinutes(enteredDate: Date, exitedDate: Date): number {
  const startMs = enteredDate.getTime();
  const endMs = exitedDate.getTime();
  if (endMs <= startMs) return 0;
  const p = toWitaParts(enteredDate);
  const isFriday = p.weekday === 5;
  const pauseStartUtc =
    Date.UTC(p.year, p.month - 1, p.day, isFriday ? 11 : 12, isFriday ? 30 : 0) - WITA_OFFSET_MS;
  const pauseEndUtc =
    Date.UTC(p.year, p.month - 1, p.day, 13, isFriday ? 30 : 0) - WITA_OFFSET_MS;
  const overlap = Math.max(0, Math.min(endMs, pauseEndUtc) - Math.max(startMs, pauseStartUtc));
  return Math.max(0, Math.floor((endMs - startMs - overlap) / 60000));
}

function comparePinHash(pin: string, storedHash: string, storedSalt: string): boolean {
  if (!storedHash || !storedSalt) return false;
  const derived = scryptSync(pin, storedSalt, 32);
  const expected = Buffer.from(storedHash, 'hex');
  if (derived.length !== expected.length) return false;
  return timingSafeEqual(derived, expected);
}

export async function POST(req: NextRequest) {
  try {
    const authHeader = req.headers.get('authorization') || '';
    const match = authHeader.match(/^Bearer\s+(.+)$/i);
    if (!match) {
      return NextResponse.json({ success: false, message: 'Silakan masuk kembali.' }, { status: 401 });
    }

    let decoded;
    try {
      decoded = await adminAuth.verifyIdToken(match[1]);
    } catch {
      return NextResponse.json(
        { success: false, message: 'Sesi login tidak valid. Silakan masuk kembali.' },
        { status: 401 }
      );
    }

    const uid = decoded.uid;
    const userSnap = await adminDb.collection('users').doc(uid).get();
    const profile = userSnap.data();
    if (!profile || profile.active !== true || profile.mustChangePassword === true) {
      return NextResponse.json(
        { success: false, message: 'Akun belum aktif atau belum menyelesaikan pengaturan sandi.' },
        { status: 403 }
      );
    }

    const body = (await req.json()) as Record<string, unknown>;
    const action = String(body.action || '');
    const authMethod = String(body.authMethod || '');

    if (action !== 'check_in' && action !== 'check_out') {
      return NextResponse.json(
        { success: false, message: 'Jenis presensi harus check_in atau check_out.' },
        { status: 400 }
      );
    }
    if (authMethod !== 'biometric' && authMethod !== 'pin') {
      return NextResponse.json(
        { success: false, message: 'Metode autentikasi tidak valid.' },
        { status: 400 }
      );
    }

    const nowDate = new Date();
    const wita = toWitaParts(nowDate);
    const isWeekend = wita.weekday === 0 || wita.weekday === 6;

    const settingsSnap = await adminDb.doc('settings/general').get();
    const settings = settingsSnap.exists ? settingsSnap.data() || {} : {};
    const holidays = Array.isArray(settings.holidays) ? settings.holidays : [];
    const holidayToday = holidays.find((h: { date?: string }) => h && h.date === wita.dateKey);

    const tahapanWorkdays = Array.isArray(settings.tahapanWorkdays) ? settings.tahapanWorkdays : [];
    const tahapanToday = tahapanWorkdays.find(
      (t: { date?: string; mode?: string }) => t && t.date === wita.dateKey
    );
    const tahapanActive = settings.tahapanActive === true;
    const tahapanDefaultMode: 'WFO' | 'WFH' =
      settings.tahapanDefaultMode === 'WFH' ? 'WFH' : 'WFO';
    const tahapanOverrideWfh = settings.tahapanOverrideWfh === true;

    if (!tahapanToday && !tahapanActive) {
      if (isWeekend) {
        return NextResponse.json(
          { success: false, message: 'Presensi tidak tersedia pada hari libur akhir pekan.' },
          { status: 400 }
        );
      }
      if (holidayToday) {
        return NextResponse.json(
          {
            success: false,
            message: `Presensi dinonaktifkan pada hari libur: ${holidayToday.name || wita.dateKey}.`,
          },
          { status: 400 }
        );
      }
    }

    if (authMethod === 'pin') {
      const pin = String(body.pin || '').trim();
      if (!/^\d{6}$/.test(pin)) {
        return NextResponse.json(
          { success: false, message: 'Masukkan 6 digit PIN presensi.' },
          { status: 400 }
        );
      }
      const secretSnap = await adminDb.collection('userSecrets').doc(uid).get();
      const secret = secretSnap.exists ? secretSnap.data() : null;
      const legacyPin = typeof profile.pin === 'string' ? profile.pin : null;
      const pinMatches = secret?.pinHash && secret?.pinSalt
        ? comparePinHash(pin, secret.pinHash, secret.pinSalt)
        : legacyPin === pin;
      if (!pinMatches) {
        return NextResponse.json(
          { success: false, message: 'PIN presensi yang Anda masukkan salah.' },
          { status: 403 }
        );
      }
    }

    const wfhSchedule = (settings.wfhSchedule as Record<string, string[]>) || {};
    let mode: 'WFO' | 'WFH';
    if (tahapanToday) {
      mode = tahapanToday.mode === 'WFH' ? 'WFH' : 'WFO';
    } else if (isWeekend || holidayToday) {
      mode = tahapanDefaultMode;
    } else if (tahapanActive && tahapanOverrideWfh) {
      mode = 'WFO';
    } else {
      const allowedWfhDays = resolveEmployeeWfhDays(
        profile.subdepartmentId,
        profile.wfhGroup,
        wfhSchedule
      );
      mode = allowedWfhDays.includes(wita.dayName) ? 'WFH' : 'WFO';
    }

    const lat = typeof body.latitude === 'number' ? body.latitude : null;
    const lng = typeof body.longitude === 'number' ? body.longitude : null;
    const accuracy = typeof body.accuracyMeters === 'number' ? body.accuracyMeters : null;
    if (body.isMocked === true) {
      return NextResponse.json(
        { success: false, message: 'Lokasi tiruan (Fake GPS) terdeteksi. Presensi ditolak.' },
        { status: 403 }
      );
    }

    let distanceMeters = 0;
    if (mode === 'WFO') {
      if (typeof settings.latitude !== 'number' || typeof settings.longitude !== 'number') {
        return NextResponse.json(
          { success: false, message: 'Titik koordinat kantor belum diatur oleh administrator.' },
          { status: 400 }
        );
      }
      if (lat === null || lng === null) {
        return NextResponse.json(
          { success: false, message: 'Koordinat GPS wajib tersedia untuk presensi WFO.' },
          { status: 400 }
        );
      }
      if (accuracy !== null && accuracy > MAX_ACCEPTABLE_GPS_ACCURACY_METERS) {
        return NextResponse.json(
          {
            success: false,
            message: `Akurasi GPS terlalu rendah (${Math.round(accuracy)} m). Pindah ke area terbuka lalu coba lagi.`,
          },
          { status: 400 }
        );
      }
      const radius = typeof settings.radius === 'number' && settings.radius > 0 ? settings.radius : 100;
      distanceMeters = Math.round(haversineMeters(lat, lng, settings.latitude, settings.longitude));
      if (distanceMeters > radius) {
        return NextResponse.json(
          {
            success: false,
            message: `Anda berada di luar radius kantor (${distanceMeters} m dari kantor, batas ${Math.round(radius)} m).`,
          },
          { status: 400 }
        );
      }
    }

    const wh = { ...DEFAULT_WORK_HOURS, ...(settings.workHours || {}) };
    const docId = `${uid}_${wita.dateKey}`;
    const docRef = adminDb.collection('presensi').doc(docId);
    const unitDisplay = resolveUnitDisplay({
      departmentId: profile.departmentId,
      subdepartmentId: profile.subdepartmentId,
      positionLabel: profile.positionLabel,
      role: profile.role,
    });

    const snap = await docRef.get();
    if (action === 'check_in') {
      if (snap.exists) {
        return NextResponse.json(
          { success: false, message: 'Anda sudah mencatat presensi masuk hari ini.' },
          { status: 409 }
        );
      }
      if (isBeforeCheckInOpen(wita)) {
        const openClock = formatMinutesClock(CHECK_IN_OPEN_MINUTES);
        const closeClock = formatMinutesClock(CHECK_IN_CLOSE_MINUTES);
        return NextResponse.json(
          {
            success: false,
            message: `Presensi masuk belum dibuka. Presensi masuk dibuka mulai pk. ${openClock} WITA hingga pk. ${closeClock} WITA.`,
          },
          { status: 400 }
        );
      }
      if (isPastCheckInCutoff(wita)) {
        const closeClock = formatMinutesClock(CHECK_IN_CLOSE_MINUTES);
        return NextResponse.json(
          {
            success: false,
            message: `Batas waktu presensi masuk hari ini telah berakhir (pk. ${closeClock} WITA). Presensi masuk sudah ditutup.`,
          },
          { status: 400 }
        );
      }
      const startCutoffMin = wh.startHour * 60 + wh.startMinute + (wh.toleranceMinutes || 0);
      const lateMinutes = Math.max(0, wita.hour * 60 + wita.minute - startCutoffMin);
      const status = lateMinutes > 0 ? 'Terlambat' : 'Tepat Waktu';

      await docRef.set({
        id: docId,
        uid,
        userId: uid,
        nip: profile.nip || '',
        nama: profile.name || 'Pegawai',
        unit: unitDisplay,
        departmentId: profile.departmentId || null,
        subdepartmentId: profile.subdepartmentId || null,
        dateKey: wita.dateKey,
        mode,
        masukIso: wita.iso,
        masukAt: FieldValue.serverTimestamp(),
        keluarIso: null,
        keluarAt: null,
        lateMinutes,
        earlyLeaveMinutes: 0,
        workedMinutes: 0,
        status,
        latitude: lat,
        longitude: lng,
        distanceMeters,
        accuracyMeters: accuracy,
        authMethod,
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });

      return NextResponse.json({
        success: true,
        id: docId,
        mode,
        dateKey: wita.dateKey,
        masukIso: wita.iso,
        keluarIso: null,
        lateMinutes,
        earlyLeaveMinutes: 0,
        distanceMeters,
        status,
      });
    }

    // check_out
    if (!snap.exists) {
      return NextResponse.json(
        { success: false, message: 'Anda belum mencatat presensi masuk hari ini.' },
        { status: 400 }
      );
    }
    const existing = snap.data() || {};
    if (existing.keluarIso) {
      return NextResponse.json(
        { success: false, message: 'Anda sudah mencatat presensi pulang hari ini.' },
        { status: 409 }
      );
    }
    if (isPastCheckOutCutoff(wita)) {
      const maxOutClock = formatMinutesClock(CHECK_OUT_CLOSE_MINUTES);
      return NextResponse.json(
        {
          success: false,
          message: `Batas waktu presensi pulang hari ini telah berakhir (pk. ${maxOutClock} WITA). Silakan ajukan Koreksi Absen melalui menu Izin & Cuti.`,
        },
        { status: 400 }
      );
    }

    const enteredDate = existing.masukIso ? new Date(String(existing.masukIso)) : nowDate;
    const inParts = toWitaParts(enteredDate);
    const isFri = inParts.weekday === 5;
    const endTargetMin = isFri
      ? wh.endHourFri * 60 + wh.endMinuteFri
      : wh.endHourMonThu * 60 + wh.endMinuteMonThu;
    const earlyLeaveMinutes = Math.max(0, endTargetMin - (wita.hour * 60 + wita.minute));
    const lateMinutes = typeof existing.lateMinutes === 'number' ? existing.lateMinutes : 0;
    const workedMinutes = computeWorkedMinutes(enteredDate, nowDate);
    const status =
      lateMinutes > 0 && earlyLeaveMinutes > 0
        ? 'Terlambat & Pulang Cepat'
        : lateMinutes > 0
        ? 'Terlambat'
        : earlyLeaveMinutes > 0
        ? 'Pulang Cepat'
        : 'Tepat Waktu';

    await docRef.update({
      keluarIso: wita.iso,
      keluarAt: FieldValue.serverTimestamp(),
      earlyLeaveMinutes,
      workedMinutes,
      status,
      updatedAt: FieldValue.serverTimestamp(),
    });

    return NextResponse.json({
      success: true,
      id: docId,
      mode: existing.mode || mode,
      dateKey: wita.dateKey,
      masukIso: existing.masukIso || wita.iso,
      keluarIso: wita.iso,
      lateMinutes,
      earlyLeaveMinutes,
      distanceMeters,
      status,
    });
  } catch (err: unknown) {
    console.error('Employee Attendance API error:', err);
    return NextResponse.json(
      { success: false, message: (err as Error)?.message || 'Presensi gagal diproses oleh server.' },
      { status: 500 }
    );
  }
}
