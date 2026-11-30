import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:printing/printing.dart';
import '../../../../core/ui/components.dart';

typedef AttachmentLoader = Future<AttachmentFetchResult> Function(String url);

class AttachmentFetchResult {
  final Uint8List bytes;
  final String mimeType;
  final String fileName;

  const AttachmentFetchResult({
    required this.bytes,
    required this.mimeType,
    required this.fileName,
  });

  bool get isPdf =>
      mimeType.toLowerCase().contains('pdf') || _hasPdfMagic(bytes);

  bool get isImage =>
      mimeType.toLowerCase().startsWith('image/') || _hasImageMagic(bytes);

  String get formattedSize {
    final kb = (bytes.length / 1024).ceil();
    return '$kb KB';
  }

  static bool _hasPdfMagic(Uint8List b) =>
      b.length >= 4 &&
      b[0] == 0x25 &&
      b[1] == 0x50 &&
      b[2] == 0x44 &&
      b[3] == 0x46;

  static bool _hasImageMagic(Uint8List b) {
    // PNG
    if (b.length >= 4 &&
        b[0] == 0x89 &&
        b[1] == 0x50 &&
        b[2] == 0x4E &&
        b[3] == 0x47) {
      return true;
    }
    // JPEG
    if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) {
      return true;
    }
    // GIF
    if (b.length >= 4 &&
        b[0] == 0x47 &&
        b[1] == 0x49 &&
        b[2] == 0x46 &&
        b[3] == 0x38) {
      return true;
    }
    // WebP (RIFF....WEBP)
    if (b.length >= 12 &&
        b[0] == 0x52 &&
        b[1] == 0x49 &&
        b[2] == 0x46 &&
        b[3] == 0x46 &&
        b[8] == 0x57 &&
        b[9] == 0x45 &&
        b[10] == 0x42 &&
        b[11] == 0x50) {
      return true;
    }
    return false;
  }
}

Future<AttachmentFetchResult> fetchAttachmentBytes(String rawUrl) async {
  final uri = Uri.tryParse(rawUrl.trim());
  if (uri == null ||
      (uri.scheme.toLowerCase() != 'http' &&
          uri.scheme.toLowerCase() != 'https')) {
    throw Exception('Tautan lampiran tidak valid.');
  }

  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    final request = await client.getUrl(uri);
    request.followRedirects = true;
    request.maxRedirects = 5;

    final response = await request.close().timeout(const Duration(seconds: 25));
    if (response.statusCode == 404) {
      throw Exception('Berkas lampiran tidak ditemukan di server.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        'Gagal memuat lampiran dari server (HTTP ${response.statusCode}).',
      );
    }

    final bytes = await consolidateHttpClientResponseBytes(response);
    if (bytes.isEmpty) {
      throw Exception('Berkas lampiran kosong atau rusak.');
    }

    final mimeType =
        response.headers.contentType?.mimeType.toLowerCase() ??
        'application/octet-stream';
    final fileName = _extractFileName(
      response.headers.value('content-disposition'),
      uri,
      mimeType,
    );

    return AttachmentFetchResult(
      bytes: bytes,
      mimeType: mimeType,
      fileName: fileName,
    );
  } on SocketException {
    throw Exception(
      'Tidak dapat terhubung ke server. Periksa koneksi internet Anda.',
    );
  } finally {
    client.close();
  }
}

String _extractFileName(
  String? contentDisposition,
  Uri uri,
  String mimeType,
) {
  if (contentDisposition != null && contentDisposition.isNotEmpty) {
    final match = RegExp(
      r'filename\*?=(?:UTF-8\x27\x27)?(?:"([^"]+)"|([^;\s]+))',
      caseSensitive: false,
    ).firstMatch(contentDisposition);
    final extracted = (match?.group(1) ?? match?.group(2))?.trim();
    if (extracted != null && extracted.isNotEmpty) {
      return Uri.decodeComponent(extracted);
    }
  }
  final lastSegment = uri.pathSegments.isNotEmpty
      ? uri.pathSegments.last.trim()
      : '';
  if (lastSegment.isNotEmpty && lastSegment.contains('.')) {
    return lastSegment;
  }
  if (mimeType.contains('pdf')) return 'bukti_lampiran.pdf';
  if (mimeType.contains('png')) return 'bukti_lampiran.png';
  if (mimeType.contains('webp')) return 'bukti_lampiran.webp';
  return 'bukti_lampiran.jpg';
}

Future<void> showLeaveAttachmentViewer(
  BuildContext context, {
  required String url,
  String title = 'Bukti Lampiran',
  AttachmentLoader? loader,
}) => showDialog<void>(
  context: context,
  builder: (_) => LeaveAttachmentViewerDialog(
    url: url,
    title: title,
    loader: loader,
  ),
);

class LeaveAttachmentViewerDialog extends StatefulWidget {
  final String url;
  final String title;
  final AttachmentLoader? loader;

  const LeaveAttachmentViewerDialog({
    super.key,
    required this.url,
    this.title = 'Bukti Lampiran',
    this.loader,
  });

  @override
  State<LeaveAttachmentViewerDialog> createState() =>
      _LeaveAttachmentViewerDialogState();
}

class _LeaveAttachmentViewerDialogState
    extends State<LeaveAttachmentViewerDialog> {
  bool _loading = true;
  String? _error;
  AttachmentFetchResult? _result;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant LeaveAttachmentViewerDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url || oldWidget.loader != widget.loader) {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _result = null;
    });
    try {
      final fetch = widget.loader ?? fetchAttachmentBytes;
      final res = await fetch(widget.url);
      if (!mounted) return;
      setState(() {
        _result = res;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _copyLink() async {
    await Clipboard.setData(ClipboardData(text: widget.url));
    if (!mounted) return;
    showMessage(context, 'Tautan lampiran disalin ke clipboard.');
  }

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.sizeOf(context).height;
    final dialogHeight = (screenHeight * 0.78).clamp(360.0, 680.0);

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: SizedBox(
          height: dialogHeight,
          child: Column(
            children: [
              // Header
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                decoration: const BoxDecoration(
                  color: surface,
                  border: Border(bottom: BorderSide(color: line)),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: infoBg,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Icon(
                        _result?.isPdf == true
                            ? Icons.picture_as_pdf_rounded
                            : Icons.image_outlined,
                        color: _result?.isPdf == true ? kpuRed : info,
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          text(
                            widget.title,
                            size: 14.5,
                            weight: FontWeight.w800,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (_result != null)
                            text(
                              '${_result!.fileName} • ${_result!.formattedSize}',
                              size: 11.5,
                              color: muted,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Salin tautan',
                      onPressed: _copyLink,
                      icon: const Icon(
                        Icons.copy_rounded,
                        size: 19,
                        color: inkSecondary,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Tutup',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 21,
                        color: inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),

              // Body
              Expanded(child: _buildBody()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: kpuRed),
            const SizedBox(height: 14),
            text(
              'Memuat berkas lampiran...',
              size: 13,
              color: muted,
              weight: FontWeight.w600,
            ),
          ],
        ),
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: dangerBg,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.broken_image_outlined,
                  color: danger,
                  size: 24,
                ),
              ),
              const SizedBox(height: 12),
              text(
                'Lampiran Gagal Dimuat',
                size: 15,
                weight: FontWeight.w800,
              ),
              const SizedBox(height: 6),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: inkSecondary,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: navy),
                    onPressed: _load,
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                    label: const Text('Coba Lagi'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _copyLink,
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('Salin Tautan'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final res = _result!;
    if (res.isImage) {
      return Column(
        children: [
          Expanded(
            child: Container(
              width: double.infinity,
              color: const Color(0xFF0F172A),
              child: InteractiveViewer(
                minScale: 0.8,
                maxScale: 4.5,
                child: Center(
                  child: Image.memory(
                    res.bytes,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Format gambar tidak dapat ditampilkan.',
                        style: TextStyle(color: Colors.white70, fontSize: 13),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: const BoxDecoration(
              color: surface,
              border: Border(top: BorderSide(color: line)),
            ),
            child: Row(
              children: [
                const Icon(Icons.pinch_rounded, size: 15, color: muted),
                const SizedBox(width: 6),
                Expanded(
                  child: text(
                    'Cubit layar untuk memperbesar atau menggeser foto surat',
                    size: 11.5,
                    color: muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    if (res.isPdf) {
      return PdfPreview(
        build: (_) async => res.bytes,
        allowPrinting: true,
        allowSharing: true,
        canChangeOrientation: false,
        canChangePageFormat: false,
        canDebug: false,
        pdfFileName: res.fileName,
        loadingWidget: const Center(
          child: CircularProgressIndicator(color: kpuRed),
        ),
      );
    }

    // Fallback for external manual links (e.g. Google Drive HTML page)
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: infoBg,
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(Icons.link_rounded, color: info, size: 24),
            ),
            const SizedBox(height: 12),
            text(
              'Tautan Eksternal Lampiran',
              size: 15,
              weight: FontWeight.w800,
            ),
            const SizedBox(height: 6),
            const Text(
              'Lampiran ini berupa tautan eksternal (bukan berkas foto atau PDF langsung). Salin tautan di bawah untuk membukanya di browser.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                color: inkSecondary,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: canvas,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: line),
              ),
              child: SelectableText(
                widget.url,
                style: const TextStyle(fontSize: 12, color: info),
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: navy),
              onPressed: _copyLink,
              icon: const Icon(Icons.copy_rounded, size: 17),
              label: const Text('Salin Tautan'),
            ),
          ],
        ),
      ),
    );
  }
}
