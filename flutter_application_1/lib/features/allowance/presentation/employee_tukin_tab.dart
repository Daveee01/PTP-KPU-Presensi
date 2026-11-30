import 'package:flutter/material.dart';
import '../../../core/data/app_store.dart';
import '../../../core/ui/components.dart';
import '../../../core/utils/date_time.dart';
import '../domain/tukin_calculator.dart';

const List<String> _monthNamesId = [
  'Januari',
  'Februari',
  'Maret',
  'April',
  'Mei',
  'Juni',
  'Juli',
  'Agustus',
  'September',
  'Oktober',
  'November',
  'Desember',
];

class _MonthPeriod {
  final int year;
  final int month;
  final String key;
  final String label;

  const _MonthPeriod({
    required this.year,
    required this.month,
    required this.key,
    required this.label,
  });
}

class EmployeeTukinTab extends StatefulWidget {
  final AppStore store;
  final Future<void> Function() onRefresh;

  const EmployeeTukinTab({
    super.key,
    required this.store,
    required this.onRefresh,
  });

  @override
  State<EmployeeTukinTab> createState() => _EmployeeTukinTabState();
}

class _EmployeeTukinTabState extends State<EmployeeTukinTab> {
  late final List<_MonthPeriod> _periods;
  late String _selectedKey;

  @override
  void initState() {
    super.initState();
    final now = witaNow();
    _periods = _buildMonthPeriods(now);
    _selectedKey = _periods.first.key;
  }

  List<_MonthPeriod> _buildMonthPeriods(DateTime now) {
    final list = <_MonthPeriod>[];
    for (var i = 0; i < 12; i++) {
      var m = now.month - i;
      var y = now.year;
      while (m <= 0) {
        m += 12;
        y -= 1;
      }
      final key = '$y-${m.toString().padLeft(2, '0')}';
      list.add(
        _MonthPeriod(
          year: y,
          month: m,
          key: key,
          label: '${_monthNamesId[m - 1]} $y',
        ),
      );
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final activePeriod = _periods.firstWhere(
      (p) => p.key == _selectedKey,
      orElse: () => _periods.first,
    );
    final todayKey = dayKey(witaNow());
    final summary = calculateEmployeeMonthlyTukin(
      user: widget.store.currentUser,
      records: widget.store.records,
      requests: widget.store.requests,
      holidays: widget.store.holidays,
      tahapanWorkdays: widget.store.tahapanWorkdays,
      workHours: widget.store.workHours,
      year: activePeriod.year,
      month: activePeriod.month,
      todayWitaKey: todayKey,
    );

    final hasDeduction = summary.deductionAmount > 0;

    return RefreshIndicator(
      color: kpuRed,
      onRefresh: widget.onRefresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          // Header + Period Selector
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    text('Tunjangan Kinerja', size: 20, weight: FontWeight.w800),
                    const SizedBox(height: 2),
                    text(
                      'Estimasi pencairan & potongan disiplin',
                      size: 12,
                      color: muted,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: line),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _selectedKey,
                    isDense: true,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: navy,
                    ),
                    items: _periods
                        .map(
                          (p) => DropdownMenuItem(
                            value: p.key,
                            child: Text(p.label),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _selectedKey = v);
                    },
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Hero Card (Estimated Tukin Received)
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [navyDark, navy],
              ),
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: navy.withValues(alpha: 0.18),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: text(
                        'Estimasi Tukin Diterima',
                        size: 12.5,
                        color: const Color(0xFFCBD5E1),
                        weight: FontWeight.w600,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.2),
                        ),
                      ),
                      child: text(
                        summary.jabatan.kelasLabel,
                        size: 11,
                        color: Colors.white,
                        weight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: text(
                    formatRupiah(summary.totalReceived),
                    size: 28,
                    color: Colors.white,
                    weight: FontWeight.w800,
                    tabular: true,
                  ),
                ),
                const SizedBox(height: 4),
                text(
                  'Periode ${activePeriod.label} • ${summary.jabatan.kategori}',
                  size: 12,
                  color: const Color(0xFFCBD5E1),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _heroSubMetric(
                        'Kehadiran (40%)',
                        formatRupiah(summary.attendancePortion),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _heroSubMetric(
                        'Kinerja SKP (60%)',
                        formatRupiah(summary.performancePortion),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Discipline & Attendance Deduction Summary Card
          card(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: text(
                        'Rekap Disiplin & Potongan',
                        size: 14.5,
                        weight: FontWeight.w800,
                      ),
                    ),
                    pill(
                      hasDeduction
                          ? '-${formatPercentId(summary.deductionPercent)}'
                          : '0% Potongan',
                      hasDeduction ? danger : success,
                      bg: hasDeduction ? dangerBg : successBg,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                text(
                  'Hari kerja terhitung: ${summary.workdaysCount} hari (tidak termasuk hari libur nasional)',
                  size: 11.5,
                  color: muted,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _statTile(
                        'Hadir',
                        '${summary.presentDays} hr',
                        success,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _statTile(
                        'Izin/Cuti',
                        '${summary.approvedLeaveDays} hr',
                        info,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _statTile(
                        'Alpha (TK)',
                        '${summary.alphaDays} hr',
                        summary.alphaDays > 0 ? danger : muted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _statTile(
                        'Terlambat',
                        '${summary.lateDays} hr',
                        summary.lateDays > 0 ? warning : muted,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _statTile(
                        'Pulang Cepat',
                        '${summary.earlyLeaveDays} hr',
                        summary.earlyLeaveDays > 0 ? warning : muted,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _statTile(
                        'Tdk Absen Plg',
                        '${summary.missedCheckOutDays} hr',
                        summary.missedCheckOutDays > 0 ? danger : muted,
                      ),
                    ),
                  ],
                ),
                const Divider(height: 22),
                Row(
                  children: [
                    Expanded(
                      child: text(
                        'Total Potongan Disiplin',
                        size: 12.5,
                        color: inkSecondary,
                        weight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: text(
                          hasDeduction
                              ? '-${formatRupiah(summary.deductionAmount)} (${formatPercentId(summary.deductionPercent)})'
                              : 'Rp 0 (0%)',
                          size: 13,
                          color: hasDeduction ? danger : success,
                          weight: FontWeight.w800,
                          tabular: true,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            padding: const EdgeInsets.all(14),
          ),
          const SizedBox(height: 14),

          // Position & Calculation Details Card
          card(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                text('Rincian Basis Jabatan', size: 14.5, weight: FontWeight.w800),
                const SizedBox(height: 12),
                _detailRow('Kategori Jabatan', summary.jabatan.kategori),
                const Divider(height: 18),
                _detailRow('Kelas Jabatan', summary.jabatan.kelasLabel),
                const Divider(height: 18),
                _detailRow(
                  'Nilai Jabatan',
                  formatNumberId(summary.jabatan.nilaiJabatan),
                  tabular: true,
                ),
                const Divider(height: 18),
                _detailRow(
                  'Indeks Standar',
                  formatRupiah(summary.indeks),
                  tabular: true,
                ),
                const Divider(height: 18),
                _detailRow(
                  'Tukin Dasar (100%)',
                  formatRupiah(summary.baseTukin),
                  tabular: true,
                  emphasize: true,
                ),
                const Divider(height: 18),
                _detailRow('Dasar Hukum', summary.jabatan.dasarHukum),
              ],
            ),
            padding: const EdgeInsets.all(14),
          ),
          const SizedBox(height: 14),

          // Deduction Rules Legend Card
          card(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                text(
                  'Acuan Potongan Disiplin (Perpres 126/2017)',
                  size: 13.5,
                  weight: FontWeight.w800,
                ),
                const SizedBox(height: 8),
                _legendLine('TL1 / PSW1 (1–30 menit)', '0,5%'),
                _legendLine('TL2 / PSW2 (31–60 menit)', '1,0%'),
                _legendLine('TL3 / PSW3 (61–90 menit)', '1,25%'),
                _legendLine('TL4 / PSW4 (>90 menit / Tidak Absen Pulang)', '1,5%'),
                _legendLine('Alpha / Tanpa Keterangan (TK)', '3,0% / hari'),
                const SizedBox(height: 10),
                text(
                  'Catatan: Keterlambatan ≤ 60 menit dapat dikompensasi bila mengganti jam pulang setara menit terlambat. Estimasi menggunakan capaian SKP 100%; pencairan final mengacu pada verifikasi Admin/Bendahara KPU Sulut.',
                  size: 11.5,
                  color: muted,
                ),
              ],
            ),
            padding: const EdgeInsets.all(14),
          ),
        ],
      ),
    );
  }

  Widget _heroSubMetric(String label, String value) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(11),
      border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        text(
          label,
          size: 10.5,
          color: const Color(0xFFCBD5E1),
          weight: FontWeight.w600,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: text(
            value,
            size: 13.5,
            color: Colors.white,
            weight: FontWeight.w800,
            tabular: true,
          ),
        ),
      ],
    ),
  );

  Widget _statTile(String label, String value, Color accent) => Container(
    padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
    decoration: BoxDecoration(
      color: canvas,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: line),
    ),
    child: Column(
      children: [
        text(
          value,
          size: 14,
          weight: FontWeight.w800,
          color: accent,
          tabular: true,
        ),
        const SizedBox(height: 2),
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

  Widget _detailRow(
    String label,
    String value, {
    bool tabular = false,
    bool emphasize = false,
  }) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: 128,
        child: text(label, size: 12, color: muted, weight: FontWeight.w500),
      ),
      Expanded(
        child: text(
          value,
          size: 12.5,
          color: emphasize ? navy : ink,
          weight: emphasize ? FontWeight.w800 : FontWeight.w600,
          tabular: tabular,
        ),
      ),
    ],
  );

  Widget _legendLine(String label, String pct) => Padding(
    padding: const EdgeInsets.only(bottom: 5),
    child: Row(
      children: [
        Expanded(child: text(label, size: 12, color: inkSecondary)),
        const SizedBox(width: 8),
        text(pct, size: 12, color: navy, weight: FontWeight.w700, tabular: true),
      ],
    ),
  );
}
