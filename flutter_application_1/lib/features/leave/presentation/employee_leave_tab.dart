import 'package:flutter/material.dart';
import '../../../core/data/app_store.dart';
import '../../../core/ui/components.dart';
import '../../../core/utils/date_time.dart';
import '../domain/leave_quota.dart';
import '../domain/leave_request.dart';
import 'leave_request_dialog.dart';
import 'widgets/leave_attachment_viewer.dart';

class EmployeeLeaveTab extends StatelessWidget {
  final AppStore store;
  final Future<void> Function() onRefresh;

  const EmployeeLeaveTab({
    super.key,
    required this.store,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    final requests = store.requests;
    final pending = requests.where((r) => r.status == 'Menunggu').length;
    final approved = requests.where((r) => r.status == 'Disetujui').length;
    final rejected = requests.where((r) => r.status == 'Ditolak').length;
    final quota = AnnualLeaveQuota.compute(requests);
    final quotaAccent = quota.remainingDays == 0
        ? danger
        : quota.remainingDays <= 3
        ? warning
        : success;
    final quotaBg = quota.remainingDays == 0
        ? dangerBg
        : quota.remainingDays <= 3
        ? warningBg
        : successBg;

    return RefreshIndicator(
      color: kpuRed,
      onRefresh: onRefresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    text('Izin & Cuti Saya', size: 20, weight: FontWeight.w800),
                    const SizedBox(height: 2),
                    text(
                      '$pending menunggu • $approved disetujui • $rejected ditolak',
                      size: 12.5,
                      color: muted,
                      tabular: true,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: kpuRed,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
                onPressed: () => showLeaveRequestDialog(context, store),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Ajukan'),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Annual Leave Quota Card (Sisa Kuota Cuti Tahunan)
          card(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: quotaBg,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.beach_access_rounded,
                        color: quotaAccent,
                        size: 19,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          text(
                            'Kuota Cuti Tahunan ${quota.year}',
                            size: 14,
                            weight: FontWeight.w800,
                          ),
                          text(
                            'Hak ASN ${quota.totalDays} hari per tahun kalender',
                            size: 11.5,
                            color: muted,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    pill(
                      'Sisa ${quota.remainingDays} Hari',
                      quotaAccent,
                      bg: quotaBg,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: quota.usageRatio,
                    minHeight: 8,
                    backgroundColor: surfaceMuted,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      quota.remainingDays == 0 ? danger : navy,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _quotaMetric(
                        'Terpakai',
                        '${quota.usedDays} hr',
                        navy,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _quotaMetric(
                        'Diproses',
                        '${quota.pendingDays} hr',
                        warning,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _quotaMetric(
                        'Sisa Hak',
                        '${quota.remainingDays} hr',
                        quotaAccent,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            padding: const EdgeInsets.all(14),
          ),
          const SizedBox(height: 14),

          if (requests.isEmpty)
            emptyStateCard(
              icon: Icons.event_note_outlined,
              title: 'Belum Ada Pengajuan',
              subtitle:
                  'Ketuk tombol Ajukan di kanan atas untuk mengajukan cuti tahunan, izin, sakit, perjalanan dinas, atau koreksi absen.',
              action: FilledButton.icon(
                onPressed: () => showLeaveRequestDialog(context, store),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Buat Pengajuan Baru'),
              ),
            )
          else
            ...requests.map((r) => _leaveCard(context, r)),
        ],
      ),
    );
  }

  Widget _quotaMetric(String label, String value, Color color) => Container(
    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
    decoration: BoxDecoration(
      color: canvas,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: line),
    ),
    child: Column(
      children: [
        text(value, size: 14.5, weight: FontWeight.w800, color: color, tabular: true),
        const SizedBox(height: 1),
        text(
          label,
          size: 10.5,
          color: muted,
          weight: FontWeight.w600,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    ),
  );

  Widget _leaveCard(BuildContext context, LeaveRequest req) {
    final rangeLabel = req.endDate != req.startDate && req.endDate.isNotEmpty
        ? '${formatShortDateKey(req.startDate)} – ${formatShortDateKey(req.endDate)} (${req.daysCount} hari)'
        : '${formatShortDateKey(req.startDate)} (${req.daysCount} hari)';
    final hasAttachment =
        req.attachmentUrl != null && req.attachmentUrl!.trim().isNotEmpty;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: card(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: text(req.type, size: 14.5, weight: FontWeight.w700),
                ),
                leaveStatusBadge(req.status),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                const Icon(Icons.calendar_today_outlined, size: 13.5, color: muted),
                const SizedBox(width: 6),
                Expanded(
                  child: text(rangeLabel, size: 12.5, color: inkSecondary, weight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 6),
            text(req.reason, size: 13, color: inkSecondary),
            if (hasAttachment) ...[
              const SizedBox(height: 10),
              Material(
                color: infoBg,
                borderRadius: BorderRadius.circular(9),
                child: InkWell(
                  borderRadius: BorderRadius.circular(9),
                  onTap: () => showLeaveAttachmentViewer(
                    context,
                    url: req.attachmentUrl!.trim(),
                    title: 'Lampiran ${req.type}',
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: infoBorder),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.attach_file_rounded, size: 15, color: info),
                        const SizedBox(width: 6),
                        text(
                          'Lihat Bukti Lampiran',
                          size: 12,
                          color: info,
                          weight: FontWeight.w700,
                        ),
                        const SizedBox(width: 6),
                        const Icon(Icons.visibility_outlined, size: 15, color: info),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            if (req.reviewNote != null && req.reviewNote!.trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: canvas,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: line),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.chat_bubble_outline_rounded, size: 14, color: muted),
                    const SizedBox(width: 6),
                    Expanded(
                      child: text(
                        'Catatan Admin: ${req.reviewNote}',
                        size: 12,
                        color: inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
        padding: const EdgeInsets.all(14),
      ),
    );
  }
}
