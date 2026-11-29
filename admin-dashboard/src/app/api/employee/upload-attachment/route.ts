import { NextRequest, NextResponse } from 'next/server';
import { randomUUID } from 'node:crypto';
import { FieldValue } from 'firebase-admin/firestore';
import { adminAuth, adminDb } from '@/lib/firebase-admin';

const MAX_BYTES = 700 * 1024; // 700 KB raw (~933 KB base64, safely within Firestore 1 MiB doc limit)

const ALLOWED_MIMES: Record<string, string> = {
  'image/jpeg': 'image/jpeg',
  'image/jpg': 'image/jpeg',
  'image/png': 'image/png',
  'image/webp': 'image/webp',
  'application/pdf': 'application/pdf',
};

function matchesMagicBytes(buf: Buffer, mimeType: string): boolean {
  if (buf.length < 4) return false;
  if (mimeType === 'application/pdf') {
    return buf[0] === 0x25 && buf[1] === 0x50 && buf[2] === 0x44 && buf[3] === 0x46; // %PDF
  }
  if (mimeType === 'image/jpeg') {
    return buf[0] === 0xff && buf[1] === 0xd8 && buf[2] === 0xff;
  }
  if (mimeType === 'image/png') {
    return buf[0] === 0x89 && buf[1] === 0x50 && buf[2] === 0x4e && buf[3] === 0x47;
  }
  if (mimeType === 'image/webp') {
    return (
      buf.length >= 12 &&
      buf.subarray(0, 4).toString('ascii') === 'RIFF' &&
      buf.subarray(8, 12).toString('ascii') === 'WEBP'
    );
  }
  return false;
}

function resolveOrigin(req: NextRequest): string {
  const forwardedHost = req.headers.get('x-forwarded-host');
  const forwardedProto = req.headers.get('x-forwarded-proto') || 'https';
  if (forwardedHost) {
    return `${forwardedProto}://${forwardedHost.split(',')[0].trim()}`;
  }
  return req.nextUrl.origin;
}

export async function POST(req: NextRequest) {
  try {
    const authHeader = req.headers.get('authorization') || '';
    const match = authHeader.match(/^Bearer\s+(.+)$/i);
    if (!match) {
      return NextResponse.json(
        { success: false, message: 'Token autentikasi tidak ditemukan. Silakan masuk kembali.' },
        { status: 401 }
      );
    }

    let decoded;
    try {
      decoded = await adminAuth.verifyIdToken(match[1]);
    } catch {
      return NextResponse.json(
        { success: false, message: 'Sesi login tidak valid atau kedaluwarsa. Silakan masuk kembali.' },
        { status: 401 }
      );
    }

    const userSnap = await adminDb.collection('users').doc(decoded.uid).get();
    const profile = userSnap.data();
    if (!profile || profile.active !== true) {
      return NextResponse.json(
        { success: false, message: 'Hanya akun pegawai aktif yang dapat mengunggah lampiran.' },
        { status: 403 }
      );
    }

    const body = (await req.json()) as Record<string, unknown>;
    const rawMime = String(body.mimeType || '').trim().toLowerCase();
    const mimeType = ALLOWED_MIMES[rawMime];
    if (!mimeType) {
      return NextResponse.json(
        {
          success: false,
          message: 'Format berkas tidak didukung. Gunakan foto JPG/PNG/WEBP atau dokumen PDF.',
        },
        { status: 400 }
      );
    }

    const rawBase64 = typeof body.dataBase64 === 'string' ? body.dataBase64.trim() : '';
    if (!rawBase64) {
      return NextResponse.json(
        { success: false, message: 'Data berkas lampiran kosong.' },
        { status: 400 }
      );
    }

    const cleanedBase64 = rawBase64.replace(/^data:[^;]+;base64,/i, '');
    const buffer = Buffer.from(cleanedBase64, 'base64');
    if (buffer.length === 0) {
      return NextResponse.json(
        { success: false, message: 'Berkas lampiran tidak dapat dibaca.' },
        { status: 400 }
      );
    }
    if (buffer.length > MAX_BYTES) {
      return NextResponse.json(
        {
          success: false,
          message: `Ukuran berkas melebihi batas maksimal ${Math.round(MAX_BYTES / 1024)} KB.`,
        },
        { status: 413 }
      );
    }
    if (!matchesMagicBytes(buffer, mimeType)) {
      return NextResponse.json(
        {
          success: false,
          message: 'Isi berkas tidak sesuai dengan format JPG, PNG, WEBP, atau PDF yang valid.',
        },
        { status: 400 }
      );
    }

    const rawName = typeof body.fileName === 'string' ? body.fileName.trim() : 'lampiran';
    const safeName =
      rawName
        .replace(/^.*[\\/]/, '')
        .replace(/[^a-zA-Z0-9._ -]/g, '_')
        .slice(0, 120) || 'lampiran';

    const id = randomUUID();
    await adminDb.collection('attachments').doc(id).set({
      uid: decoded.uid,
      nip: typeof profile.nip === 'string' ? profile.nip : '',
      fileName: safeName,
      mimeType,
      sizeBytes: buffer.length,
      dataBase64: buffer.toString('base64'),
      createdAt: FieldValue.serverTimestamp(),
    });

    const url = `${resolveOrigin(req)}/api/attachments/${id}`;
    return NextResponse.json({
      success: true,
      id,
      url,
      fileName: safeName,
      mimeType,
      sizeBytes: buffer.length,
    });
  } catch (err) {
    console.error('Upload attachment error:', err);
    return NextResponse.json(
      { success: false, message: 'Gagal mengunggah lampiran ke server.' },
      { status: 500 }
    );
  }
}
