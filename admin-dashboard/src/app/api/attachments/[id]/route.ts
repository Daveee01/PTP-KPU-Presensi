import { NextRequest, NextResponse } from 'next/server';
import { adminDb } from '@/lib/firebase-admin';

export async function GET(
  _req: NextRequest,
  context: { params: Promise<{ id: string }> }
) {
  try {
    const { id } = await context.params;
    if (!id || !/^[a-zA-Z0-9-]{8,64}$/.test(id)) {
      return NextResponse.json({ message: 'ID lampiran tidak valid.' }, { status: 400 });
    }

    const snap = await adminDb.collection('attachments').doc(id).get();
    if (!snap.exists) {
      return NextResponse.json({ message: 'Lampiran tidak ditemukan.' }, { status: 404 });
    }

    const data = snap.data() || {};
    const mimeType = typeof data.mimeType === 'string' ? data.mimeType : 'application/octet-stream';
    const dataBase64 = typeof data.dataBase64 === 'string' ? data.dataBase64 : '';
    const fileName =
      typeof data.fileName === 'string' && data.fileName.trim()
        ? data.fileName.replace(/["\r\n]/g, '')
        : `lampiran-${id}`;

    const bytes = Buffer.from(dataBase64, 'base64');
    return new NextResponse(bytes, {
      status: 200,
      headers: {
        'Content-Type': mimeType,
        'Content-Length': String(bytes.length),
        'Content-Disposition': `inline; filename="${fileName}"`,
        'Cache-Control': 'private, max-age=86400',
        'X-Content-Type-Options': 'nosniff',
      },
    });
  } catch (err) {
    console.error('Serve attachment error:', err);
    return NextResponse.json({ message: 'Gagal memuat berkas lampiran.' }, { status: 500 });
  }
}
