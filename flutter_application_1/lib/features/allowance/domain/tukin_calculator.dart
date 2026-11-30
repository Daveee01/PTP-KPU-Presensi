import '../../../core/utils/date_time.dart';
import '../../attendance/domain/attendance.dart';
import '../../attendance/domain/work_policy.dart';
import '../../leave/domain/leave_request.dart';
import '../../users/domain/user_profile.dart';

class JabatanTukinInfo {
  final String kategori;
  final String kelasLabel;
  final int nilaiJabatan;
  final int defaultIndeks;
  final String dasarHukum;

  const JabatanTukinInfo({
    required this.kategori,
    required this.kelasLabel,
    required this.nilaiJabatan,
    required this.defaultIndeks,
    required this.dasarHukum,
  });
}

/// Official KPU Provinsi Sulawesi Utara position grades & base index
/// synchronized 1-to-1 with `admin-dashboard/src/lib/attendance-policy.ts`.
const List<JabatanTukinInfo> jabatanStandarKpu = [
  JabatanTukinInfo(
    kategori: 'Ketua KPU Provinsi',
    kelasLabel: 'Pimpinan KPU',
    nilaiJabatan: 4043,
    defaultIndeks: 5000,
    dasarHukum: 'Perpres 11/2016 (Uang Kehormatan)',
  ),
  JabatanTukinInfo(
    kategori: 'Ketua Divisi / Anggota KPU Provinsi',
    kelasLabel: 'Pimpinan KPU',
    nilaiJabatan: 3713,
    defaultIndeks: 5000,
    dasarHukum: 'Perpres 11/2016 (Uang Kehormatan)',
  ),
  JabatanTukinInfo(
    kategori: 'Sekretaris KPU Provinsi',
    kelasLabel: 'Kelas 15',
    nilaiJabatan: 3271,
    defaultIndeks: 4500,
    dasarHukum: 'Perpres 126/2017 & PermenPANRB 34/2011',
  ),
  JabatanTukinInfo(
    kategori: 'Kepala Bagian',
    kelasLabel: 'Kelas 12',
    nilaiJabatan: 2203,
    defaultIndeks: 3300,
    dasarHukum: 'Perpres 126/2017 & PermenPANRB 34/2011',
  ),
  JabatanTukinInfo(
    kategori: 'Kepala Subbagian',
    kelasLabel: 'Kelas 9',
    nilaiJabatan: 1454,
    defaultIndeks: 2600,
    dasarHukum: 'Perpres 126/2017 & PermenPANRB 34/2011',
  ),
  JabatanTukinInfo(
    kategori: 'Jabatan Fungsional',
    kelasLabel: 'Kelas 8',
    nilaiJabatan: 1276,
    defaultIndeks: 2600,
    dasarHukum: 'Perpres 126/2017 & PermenPANRB 34/2011',
  ),
  JabatanTukinInfo(
    kategori: 'Staf Pelaksana',
    kelasLabel: 'Kelas 7',
    nilaiJabatan: 1045,
    defaultIndeks: 2800,
    dasarHukum: 'Perpres 126/2017 & PermenPANRB 34/2011',
  ),
  JabatanTukinInfo(
    kategori: 'Jagat Saksana',
    kelasLabel: 'Kelas 5',
    nilaiJabatan: 623,
    defaultIndeks: 4000,
    dasarHukum: 'Perpres 126/2017 & PermenPANRB 34/2011',
  ),
  JabatanTukinInfo(
    kategori: 'Pramubakti / PPNPN',
    kelasLabel: 'Kelas 3',
    nilaiJabatan: 369,
    defaultIndeks: 6000,
    dasarHukum: 'Standar PPNPN KPU Provinsi',
  ),
];

JabatanTukinInfo resolveJabatanInfo(
  String positionOrUnit, {
  String? roleId,
}) {
  final u = positionOrUnit.toLowerCase();
  if (u.contains('ketua kpu') || roleId == 'ketua_kpu') {
    return jabatanStandarKpu[0];
  }
  if (u.contains('ketua divisi') ||
      u.contains('kepala divisi') ||
      u.contains('kadiv') ||
      roleId == 'kepala_divisi') {
    return jabatanStandarKpu[1];
  }
  if (u.contains('sekretaris') || roleId == 'sekretaris') {
    return jabatanStandarKpu[2];
  }
  if (u.contains('kepala bagian') || roleId == 'kepala_bagian') {
    return jabatanStandarKpu[3];
  }
  if (u.contains('kepala subbagian') ||
      u.contains('kasubag') ||
      roleId == 'kepala_sub_bagian') {
    return jabatanStandarKpu[4];
  }
  if (u.contains('fungsional') || roleId == 'jabatan_fungsional') {
    return jabatanStandarKpu[5];
  }
  if (u.contains('jagat saksana') || roleId == 'jagat_saksana') {
    return jabatanStandarKpu[7];
  }
  if (u.contains('pramubakti') || roleId == 'pramubakti') {
    return jabatanStandarKpu[8];
  }
  return jabatanStandarKpu[6];
}

/// Perpres 126/2017 & Juknis Tukin Setjen KPU tier deduction percentages:
/// - TL1 / PSW1 (1–30 min): 0.5%
/// - TL2 / PSW2 (31–60 min): 1.0%
/// - TL3 / PSW3 (61–90 min): 1.25%
/// - TL4 / PSW4 (>90 min or Missed Check-Out): 1.5%
/// - Alpha / TK: 3.0% per workday
double tierDeductionPercent(int minutes) {
  if (minutes <= 0) return 0.0;
  if (minutes <= 30) return 0.5;
  if (minutes <= 60) return 1.0;
  if (minutes <= 90) return 1.25;
  return 1.5;
}

/// Returns YYYY-MM-DD working days (Mon–Fri excluding holidays, plus explicit Tahapan
/// workdays) in [year]/[month] (1-12), capped at [cutoffDateKey].
List<String> getElapsedWorkdaysInMonth({
  required int year,
  required int month,
  required List<Map<String, String>> holidays,
  required String cutoffDateKey,
  List<Map<String, String>> tahapanWorkdays = const [],
}) {
  final holidaySet = holidays
      .map((h) => h['date']?.trim() ?? '')
      .where((d) => d.isNotEmpty)
      .toSet();
  final tahapanSet = tahapanWorkdays
      .map((t) => t['date']?.trim() ?? '')
      .where((d) => d.isNotEmpty)
      .toSet();

  final daysInMonth = DateTime(year, month + 1, 0).day;
  final result = <String>[];

  for (var d = 1; d <= daysInMonth; d++) {
    final key =
        '$year-${month.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
    if (key.compareTo(cutoffDateKey) > 0) break;
    if (tahapanSet.contains(key)) {
      result.add(key);
      continue;
    }
    final weekday = DateTime(year, month, d).weekday; // 1=Mon..7=Sun
    if (weekday == DateTime.saturday || weekday == DateTime.sunday) continue;
    if (holidaySet.contains(key)) continue;
    result.add(key);
  }
  return result;
}

class EmployeeTukinSummary {
  final JabatanTukinInfo jabatan;
  final int indeks;
  final int baseTukin;
  final int maxAttendancePortion;
  final int performancePortion;
  final int workdaysCount;
  final int presentDays;
  final int approvedLeaveDays;
  final int alphaDays;
  final int lateDays;
  final int earlyLeaveDays;
  final int missedCheckOutDays;
  final double deductionPercent;
  final int deductionAmount;
  final int attendancePortion;
  final int totalReceived;

  const EmployeeTukinSummary({
    required this.jabatan,
    required this.indeks,
    required this.baseTukin,
    required this.maxAttendancePortion,
    required this.performancePortion,
    required this.workdaysCount,
    required this.presentDays,
    required this.approvedLeaveDays,
    required this.alphaDays,
    required this.lateDays,
    required this.earlyLeaveDays,
    required this.missedCheckOutDays,
    required this.deductionPercent,
    required this.deductionAmount,
    required this.attendancePortion,
    required this.totalReceived,
  });
}

EmployeeTukinSummary calculateEmployeeMonthlyTukin({
  required UserProfile? user,
  required List<Attendance> records,
  required List<LeaveRequest> requests,
  required List<Map<String, String>> holidays,
  List<Map<String, String>> tahapanWorkdays = const [],
  WorkHoursConfig workHours = const WorkHoursConfig(),
  required int year,
  required int month,
  required String todayWitaKey,
  double skpPercent = 100.0,
}) {
  final label = (user?.positionLabel != null &&
          user!.positionLabel!.trim().isNotEmpty)
      ? user.positionLabel!.trim()
      : (user?.subdepartmentName ?? user?.role.label ?? 'Staf Pelaksana');
  final jabatan = resolveJabatanInfo(label, roleId: user?.role.id);
  final indeks = jabatan.defaultIndeks;
  final baseTukin = jabatan.nilaiJabatan * indeks;
  final maxAttendancePortion = (baseTukin * 0.4).round();
  final clampedSkp = skpPercent.clamp(0.0, 100.0);
  final performancePortion = (baseTukin * 0.6 * (clampedSkp / 100.0)).round();

  final workdays = getElapsedWorkdaysInMonth(
    year: year,
    month: month,
    holidays: holidays,
    cutoffDateKey: todayWitaKey,
    tahapanWorkdays: tahapanWorkdays,
  );
  final workdaySet = workdays.toSet();
  final monthPrefix = '$year-${month.toString().padLeft(2, '0')}-';

  final recordsByDay = <String, Attendance>{};
  for (final rec in records) {
    final dk = dayKey(rec.entered);
    if (!dk.startsWith(monthPrefix)) continue;
    recordsByDay[dk] = rec;
  }

  final approvedLeaveDates = <String>{};
  for (final req in requests) {
    if (req.status != 'Disetujui') continue;
    final start = req.startDate.trim();
    final end = req.endDate.trim().isNotEmpty ? req.endDate.trim() : start;
    if (start.isEmpty || end.isEmpty) continue;
    for (final wd in workdays) {
      if (wd.compareTo(start) >= 0 && wd.compareTo(end) <= 0) {
        approvedLeaveDates.add(wd);
      }
    }
  }

  var presentDays = 0;
  var approvedLeaveDays = 0;
  var alphaDays = 0;
  var lateDays = 0;
  var earlyLeaveDays = 0;
  var missedCheckOutDays = 0;
  var totalDeductionPct = 0.0;

  for (final wd in workdays) {
    final rec = recordsByDay[wd];
    if (rec != null) {
      presentDays++;
      final isPast = wd.compareTo(todayWitaKey) < 0;
      final isMissed = rec.exited == null && isPast;
      if (isMissed) {
        missedCheckOutDays++;
        totalDeductionPct += 1.5;
      } else {
        final lateMin = rec.lateMinutes ??
            WorkPolicy.lateMinutes(rec.entered, config: workHours);
        final earlyMin = rec.exited == null
            ? 0
            : (rec.earlyLeaveMinutes ??
                (dayKey(rec.exited!) == wd
                    ? WorkPolicy.earlyLeaveMinutes(
                        rec.exited!,
                        config: workHours,
                      )
                    : 0));

        if (lateMin > 0) {
          lateDays++;
          var compensated = false;
          if (lateMin <= 60 && rec.exited != null && dayKey(rec.exited!) == wd) {
            final isFri = rec.entered.weekday == DateTime.friday;
            final targetEnd = isFri
                ? workHours.endHourFri * 60 + workHours.endMinuteFri
                : workHours.endHourMonThu * 60 + workHours.endMinuteMonThu;
            final actualOut = rec.exited!.hour * 60 + rec.exited!.minute;
            if (actualOut >= targetEnd + lateMin) {
              compensated = true;
            }
          }
          if (!compensated) {
            totalDeductionPct += tierDeductionPercent(lateMin);
          }
        }
        if (earlyMin > 0) {
          earlyLeaveDays++;
          totalDeductionPct += tierDeductionPercent(earlyMin);
        }
      }
    } else if (approvedLeaveDates.contains(wd)) {
      approvedLeaveDays++;
    } else if (wd.compareTo(todayWitaKey) < 0 && workdaySet.contains(wd)) {
      alphaDays++;
      totalDeductionPct += 3.0;
    }
  }

  final cappedPct = totalDeductionPct > 40.0 ? 40.0 : totalDeductionPct;
  final rawDeductionAmount = (baseTukin * (cappedPct / 100.0)).round();
  final deductionAmount = rawDeductionAmount > maxAttendancePortion
      ? maxAttendancePortion
      : rawDeductionAmount;
  final attendancePortion = (maxAttendancePortion - deductionAmount)
      .clamp(0, maxAttendancePortion);
  final totalReceived = attendancePortion + performancePortion;

  return EmployeeTukinSummary(
    jabatan: jabatan,
    indeks: indeks,
    baseTukin: baseTukin,
    maxAttendancePortion: maxAttendancePortion,
    performancePortion: performancePortion,
    workdaysCount: workdays.length,
    presentDays: presentDays,
    approvedLeaveDays: approvedLeaveDays,
    alphaDays: alphaDays,
    lateDays: lateDays,
    earlyLeaveDays: earlyLeaveDays,
    missedCheckOutDays: missedCheckOutDays,
    deductionPercent: double.parse(cappedPct.toStringAsFixed(2)),
    deductionAmount: deductionAmount,
    attendancePortion: attendancePortion,
    totalReceived: totalReceived,
  );
}

String formatNumberId(int value) {
  final isNeg = value < 0;
  final digits = value.abs().toString();
  final buf = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    final posFromRight = digits.length - i;
    buf.write(digits[i]);
    if (posFromRight > 1 && posFromRight % 3 == 1) {
      buf.write('.');
    }
  }
  return isNeg ? '-${buf.toString()}' : buf.toString();
}

String formatRupiah(int amount) => 'Rp ${formatNumberId(amount)}';

String formatPercentId(double pct) {
  if (pct == 0) return '0%';
  final fixed = pct == pct.roundToDouble()
      ? pct.toInt().toString()
      : pct.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '');
  return '${fixed.replaceAll('.', ',')}%';
}
