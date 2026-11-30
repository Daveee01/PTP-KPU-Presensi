import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/data/app_store.dart';
import '../../../core/ui/components.dart';
import '../../../core/utils/date_time.dart';
import '../../attendance/data/presensi_sync_service.dart';
import '../domain/leave_quota.dart';
import '../domain/leave_request.dart';

const List<String> leaveTypes = [
  'Izin',
  'Cuti Tahunan',
  'Cuti Sakit',
  'Perjalanan Dinas',
  'Koreksi Absen',
];

const int _maxAttachmentBytes = 700 * 1024; // 700 KB

class _PickedAttachment {
  final String fileName;
  final String mimeType;
  final Uint8List bytes;

  const _PickedAttachment({
    required this.fileName,
    required this.mimeType,
    required this.bytes,
  });

  bool get isPdf => mimeType == 'application/pdf';

  String get formattedSize {
    final kb = (bytes.length / 1024).ceil();
    return '$kb KB';
  }
}

Future<bool> showLeaveRequestDialog(
  BuildContext context,
  AppStore store, {
  String initialType = 'Izin',
  String initialReason = '',
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => LeaveRequestDialog(
      store: store,
      initialType: initialType,
      initialReason: initialReason,
    ),
  );
  return result == true;
}

class LeaveRequestDialog extends StatefulWidget {
  final AppStore store;
  final String initialType;
  final String initialReason;

  const LeaveRequestDialog({
    super.key,
    required this.store,
    this.initialType = 'Izin',
    this.initialReason = '',
  });

  @override
  State<LeaveRequestDialog> createState() => _LeaveRequestDialogState();
}

class _LeaveRequestDialogState extends State<LeaveRequestDialog> {
  final _formKey = GlobalKey<FormState>();
  final _reasonController = TextEditingController();
  final _attachmentUrlController = TextEditingController();
  final _imagePicker = ImagePicker();

  late String _selectedType;
  late DateTime _startDate;
  late DateTime _endDate;
  _PickedAttachment? _pickedFile;
  bool _showManualUrlField = false;
  bool _busy = false;
  String? _busyLabel;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedType = leaveTypes.contains(widget.initialType)
        ? widget.initialType
        : 'Izin';
    _reasonController.text = widget.initialReason;
    final today = witaNow();
    _startDate = DateTime(today.year, today.month, today.day);
    _endDate = _startDate;
  }

  @override
  void dispose() {
    _reasonController.dispose();
    _attachmentUrlController.dispose();
    super.dispose();
  }

  int get _daysCount => _endDate.difference(_startDate).inDays + 1;

  AnnualLeaveQuota get _quotaForSelectedYear =>
      AnnualLeaveQuota.compute(widget.store.requests, year: _startDate.year);

  LeaveRequest? get _overlappingRequest => findOverlappingLeaveRequest(
    widget.store.requests,
    startKey: dayKey(_startDate),
    endKey: dayKey(_endDate),
  );

  String _formatConflictRange(LeaveRequest req) {
    final end = req.endDate.trim();
    if (end.isNotEmpty && end != req.startDate) {
      return '${formatShortDateKey(req.startDate)} – ${formatShortDateKey(end)}';
    }
    return formatShortDateKey(req.startDate);
  }

  Future<void> _pickDate({required bool isStart}) async {
    final initial = isStart ? _startDate : _endDate;
    final first = isStart ? DateTime(2024) : _startDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(first) ? first : initial,
      firstDate: first,
      lastDate: DateTime(2030, 12, 31),
      helpText: isStart ? 'Pilih Tanggal Mulai' : 'Pilih Tanggal Selesai',
    );
    if (picked == null) return;
    setState(() {
      if (isStart) {
        _startDate = picked;
        if (_endDate.isBefore(_startDate)) _endDate = _startDate;
      } else {
        _endDate = picked;
      }
    });
  }

  Future<void> _pickPhoto(ImageSource source) async {
    if (_busy) return;
    setState(() => _error = null);
    try {
      final photo = await _imagePicker.pickImage(
        source: source,
        maxWidth: 1400,
        maxHeight: 1400,
        imageQuality: 72,
      );
      if (photo == null) return;
      final bytes = await photo.readAsBytes();
      if (bytes.isEmpty) {
        setState(() => _error = 'Foto gagal dibaca. Silakan coba lagi.');
        return;
      }
      if (bytes.length > _maxAttachmentBytes) {
        setState(
          () => _error =
              'Ukuran foto melebihi batas 700 KB (${(bytes.length / 1024).ceil()} KB). Coba foto dengan pencahayaan lebih baik atau jarak sedikit lebih jauh.',
        );
        return;
      }
      final name = photo.name.isNotEmpty
          ? photo.name
          : 'surat_${dayKey(_startDate)}.jpg';
      final lower = name.toLowerCase();
      final mime = lower.endsWith('.png')
          ? 'image/png'
          : lower.endsWith('.webp')
          ? 'image/webp'
          : 'image/jpeg';

      setState(() {
        _pickedFile = _PickedAttachment(
          fileName: name,
          mimeType: mime,
          bytes: bytes,
        );
        _attachmentUrlController.clear();
        _showManualUrlField = false;
      });
    } catch (e) {
      if (mounted) {
        setState(
          () => _error =
              'Gagal membuka ${source == ImageSource.camera ? 'kamera' : 'galeri'}: ${e.toString().replaceFirst('Exception: ', '')}',
        );
      }
    }
  }

  Future<void> _pickPdf() async {
    if (_busy) return;
    setState(() => _error = null);
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: 'Pilih Dokumen Surat (PDF)',
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
      );
      if (file == null) return;

      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        setState(() => _error = 'Berkas PDF tidak dapat dibaca.');
        return;
      }
      if (bytes.length > _maxAttachmentBytes) {
        setState(
          () => _error =
              'Ukuran PDF melebihi batas maksimal 700 KB (${(bytes.length / 1024).ceil()} KB). Kompres PDF terlebih dahulu.',
        );
        return;
      }
      if (bytes.length < 4 ||
          bytes[0] != 0x25 ||
          bytes[1] != 0x50 ||
          bytes[2] != 0x44 ||
          bytes[3] != 0x46) {
        setState(() => _error = 'Berkas yang dipilih bukan dokumen PDF yang valid.');
        return;
      }

      setState(() {
        _pickedFile = _PickedAttachment(
          fileName: file.name.isNotEmpty ? file.name : 'dokumen_izin.pdf',
          mimeType: 'application/pdf',
          bytes: bytes,
        );
        _attachmentUrlController.clear();
        _showManualUrlField = false;
      });
    } catch (e) {
      if (mounted) {
        setState(
          () => _error =
              'Gagal memilih dokumen PDF: ${e.toString().replaceFirst('Exception: ', '')}',
        );
      }
    }
  }

  Future<void> _submit() async {
    if (_busy || !_formKey.currentState!.validate()) return;

    final overlap = _overlappingRequest;
    if (overlap != null) {
      setState(
        () => _error =
            'Anda sudah mengajukan ${overlap.type} (${overlap.status}) pada tanggal ${_formatConflictRange(overlap)}. Tidak dapat mengajukan di tanggal yang sama.',
      );
      return;
    }

    if (_selectedType == 'Cuti Tahunan') {
      final quota = _quotaForSelectedYear;
      if (_daysCount > quota.availableAfterPending) {
        setState(
          () => _error =
              'Durasi cuti ($_daysCount hari) melebihi sisa kuota Cuti Tahunan ${quota.year} yang tersedia (${quota.availableAfterPending} hari).',
        );
        return;
      }
    }

    final manualUrl = _attachmentUrlController.text.trim();
    if (_pickedFile == null && manualUrl.isEmpty) {
      setState(
        () => _error =
            'Bukti lampiran wajib dilampirkan (ambil foto surat, pilih dari galeri, unggah PDF, atau masukkan tautan dokumen).',
      );
      return;
    }
    if (_pickedFile == null &&
        !RegExp(r'^https?://.+', caseSensitive: false).hasMatch(manualUrl)) {
      setState(() => _error = 'Tautan lampiran harus diawali dengan http:// atau https://');
      return;
    }

    setState(() {
      _busy = true;
      _busyLabel = _pickedFile != null ? 'Mengunggah lampiran...' : 'Mengirim pengajuan...';
      _error = null;
    });

    try {
      final user = widget.store.currentUser;
      final name = user?.name ?? 'Pegawai';
      final nip = user?.nip ?? '000000000000000000';
      final unit = user?.unitName ?? 'Sekretariat KPU Sulut';

      String? finalAttachmentUrl = manualUrl.isNotEmpty ? manualUrl : null;
      if (_pickedFile != null) {
        if (widget.store.isRemote) {
          finalAttachmentUrl = await PresensiSyncService.unggahLampiranIzin(
            bytes: _pickedFile!.bytes,
            fileName: _pickedFile!.fileName,
            mimeType: _pickedFile!.mimeType,
          );
        } else {
          finalAttachmentUrl = 'https://local.attachment/${_pickedFile!.fileName}';
        }
      }

      if (mounted) {
        setState(() => _busyLabel = 'Menyimpan pengajuan...');
      }

      if (widget.store.isRemote) {
        final created = await PresensiSyncService.kirimPengajuanIzin(
          nip: nip,
          name: name,
          unit: unit,
          type: _selectedType,
          startDate: _startDate,
          endDate: _endDate,
          reason: _reasonController.text.trim(),
          attachmentUrl: finalAttachmentUrl,
        );
        widget.store.requests.insert(0, created);
        await widget.store.refresh();
      } else {
        widget.store.requests.insert(
          0,
          LeaveRequest(
            name,
            _selectedType,
            _reasonController.text.trim(),
            dayKey(_startDate),
            'Menunggu',
            'local_${DateTime.now().millisecondsSinceEpoch}',
            user?.uid,
            nip,
            unit,
            dayKey(_endDate),
            _daysCount,
            finalAttachmentUrl,
          ),
        );
        await widget.store.save();
      }

      if (!mounted) return;
      showMessage(context, 'Pengajuan $_selectedType berhasil dikirim ke Administrator.');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
          _busy = false;
          _busyLabel = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final quota = _quotaForSelectedYear;
    final exceedsQuota =
        _selectedType == 'Cuti Tahunan' && _daysCount > quota.availableAfterPending;
    final overlap = _overlappingRequest;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: kpuRedSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.event_note_rounded, color: kpuRed, size: 20),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Ajukan Izin / Cuti',
                            style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: ink),
                          ),
                          Text(
                            'Pengajuan diteruskan langsung ke Portal Admin',
                            style: TextStyle(fontSize: 12, color: muted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: _busy ? null : () => Navigator.of(context).pop(false),
                      icon: const Icon(Icons.close_rounded, color: muted),
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                DropdownButtonFormField<String>(
                  initialValue: _selectedType,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Jenis Pengajuan',
                    prefixIcon: Icon(Icons.category_outlined, size: 19),
                  ),
                  items: leaveTypes
                      .map(
                        (t) => DropdownMenuItem(
                          value: t,
                          child: Text(t, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: _busy
                      ? null
                      : (v) {
                          if (v != null) {
                            setState(() {
                              _selectedType = v;
                              _error = null;
                            });
                          }
                        },
                ),

                if (_selectedType == 'Cuti Tahunan') ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: exceedsQuota ? dangerBg : infoBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: exceedsQuota ? dangerBorder : infoBorder,
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          exceedsQuota
                              ? Icons.warning_amber_rounded
                              : Icons.info_outline_rounded,
                          size: 17,
                          color: exceedsQuota ? danger : info,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            quota.pendingDays > 0
                                ? 'Sisa Cuti Tahunan ${quota.year}: ${quota.remainingDays}/${quota.totalDays} hari (${quota.pendingDays} hari menunggu, tersedia ${quota.availableAfterPending} hari).'
                                : 'Sisa Cuti Tahunan ${quota.year}: ${quota.remainingDays} dari ${quota.totalDays} hari.',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: exceedsQuota ? danger : info,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),

                // Start & End Date Row
                Row(
                  children: [
                    Expanded(
                      child: _dateTile(
                        label: 'Tanggal Mulai',
                        value: formatShortDateKey(dayKey(_startDate)),
                        onTap: _busy ? null : () => _pickDate(isStart: true),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _dateTile(
                        label: 'Tanggal Selesai',
                        value: formatShortDateKey(dayKey(_endDate)),
                        onTap: _busy ? null : () => _pickDate(isStart: false),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: surfaceMuted,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.timelapse_rounded, size: 15, color: navy),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Total durasi: $_daysCount hari kalender',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: navy,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (overlap != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: dangerBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: dangerBorder),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.event_busy_rounded,
                          size: 16,
                          color: danger,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Tanggal bentrok dengan pengajuan ${overlap.type} (${overlap.status}) pada ${_formatConflictRange(overlap)}. Pilih tanggal lain.',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: danger,
                              fontWeight: FontWeight.w600,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),

                TextFormField(
                  controller: _reasonController,
                  enabled: !_busy,
                  maxLines: 3,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: 'Alasan / Keterangan Pengajuan',
                    hintText: 'Jelaskan keperluan izin, cuti, atau koreksi absen...',
                    alignLabelWithHint: true,
                  ),
                  validator: (v) {
                    if (v == null || v.trim().length < 3) {
                      return 'Alasan minimal 3 karakter';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 10),

                // Direct Attachment Picker (Ambil Foto Surat / Galeri / Unggah PDF) — WAJIB
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Bukti Lampiran Surat *',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: ink,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: kpuRedSoft,
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(color: dangerBorder),
                      ),
                      child: const Text(
                        'Wajib',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: kpuRed,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  'Wajib melampirkan foto surat dokter / surat dinas atau berkas PDF (maks. 700 KB).',
                  style: TextStyle(fontSize: 11.5, color: muted),
                ),
                const SizedBox(height: 10),

                if (_pickedFile != null)
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: successBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: successBorder),
                    ),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: _pickedFile!.isPdf
                              ? Container(
                                  width: 44,
                                  height: 44,
                                  color: kpuRedSoft,
                                  child: const Icon(
                                    Icons.picture_as_pdf_rounded,
                                    color: kpuRed,
                                    size: 24,
                                  ),
                                )
                              : Image.memory(
                                  _pickedFile!.bytes,
                                  width: 44,
                                  height: 44,
                                  fit: BoxFit.cover,
                                ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _pickedFile!.fileName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: ink,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${_pickedFile!.isPdf ? 'Dokumen PDF' : 'Foto Surat'} • ${_pickedFile!.formattedSize}',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: success,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Hapus lampiran',
                          onPressed: _busy
                              ? null
                              : () => setState(() => _pickedFile = null),
                          icon: const Icon(Icons.close_rounded, color: danger, size: 19),
                        ),
                      ],
                    ),
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: _pickerActionButton(
                          icon: Icons.camera_alt_outlined,
                          label: 'Foto Surat',
                          onTap: _busy ? null : () => _pickPhoto(ImageSource.camera),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _pickerActionButton(
                          icon: Icons.photo_library_outlined,
                          label: 'Galeri',
                          onTap: _busy ? null : () => _pickPhoto(ImageSource.gallery),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _pickerActionButton(
                          icon: Icons.picture_as_pdf_outlined,
                          label: 'Unggah PDF',
                          onTap: _busy ? null : _pickPdf,
                        ),
                      ),
                    ],
                  ),

                if (_pickedFile == null) ...[
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: _busy
                          ? null
                          : () => setState(
                              () => _showManualUrlField = !_showManualUrlField,
                            ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 6,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _showManualUrlField
                                  ? Icons.expand_less_rounded
                                  : Icons.link_rounded,
                              size: 16,
                              color: muted,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                _showManualUrlField
                                    ? 'Sembunyikan input tautan'
                                    : 'Atau tempel tautan dokumen (URL)',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: muted,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (_showManualUrlField) ...[
                    const SizedBox(height: 4),
                    TextFormField(
                      controller: _attachmentUrlController,
                      enabled: !_busy,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(
                        labelText: 'Tautan Bukti Lampiran (Wajib jika tidak unggah file)',
                        hintText: 'https://drive.google.com/...',
                        prefixIcon: Icon(Icons.attach_file_rounded, size: 19),
                      ),
                    ),
                  ],
                ],

                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: dangerBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: dangerBorder),
                    ),
                    child: Text(
                      _error!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 18),

                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 12,
                          ),
                        ),
                        onPressed: _busy ? null : () => Navigator.of(context).pop(false),
                        child: const Text(
                          'Batal',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 12,
                          ),
                        ),
                        onPressed: (_busy || exceedsQuota || overlap != null) ? null : _submit,
                        child: _busy
                            ? Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const SizedBox(
                                    width: 15,
                                    height: 15,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      _busyLabel ?? 'Mengirim...',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12.5),
                                    ),
                                  ),
                                ],
                              )
                            : const FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text('Kirim Pengajuan'),
                              ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _pickerActionButton({
    required IconData icon,
    required String label,
    VoidCallback? onTap,
  }) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
      decoration: BoxDecoration(
        color: canvas,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: line),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20, color: navy),
          const SizedBox(height: 5),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: ink,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _dateTile({
    required String label,
    required String value,
    VoidCallback? onTap,
  }) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 11, color: muted)),
          const SizedBox(height: 4),
          Row(
            children: [
              const Icon(Icons.calendar_today_outlined, size: 14, color: navy),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
