import 'dart:math';
import '../../../core/utils/date_time.dart';

class WorkHoursConfig {
  final int startHour;
  final int startMinute;
  final int endHourMonThu;
  final int endMinuteMonThu;
  final int endHourFri;
  final int endMinuteFri;
  final int toleranceMinutes;

  const WorkHoursConfig({
    this.startHour = 8,
    this.startMinute = 0,
    this.endHourMonThu = 16,
    this.endMinuteMonThu = 0,
    this.endHourFri = 16,
    this.endMinuteFri = 30,
    this.toleranceMinutes = 0,
  });

  factory WorkHoursConfig.fromJson(Map<String, dynamic>? j) {
    if (j == null) return const WorkHoursConfig();
    return WorkHoursConfig(
      startHour: (j['startHour'] as num?)?.toInt() ?? 8,
      startMinute: (j['startMinute'] as num?)?.toInt() ?? 0,
      endHourMonThu: (j['endHourMonThu'] as num?)?.toInt() ?? 16,
      endMinuteMonThu: (j['endMinuteMonThu'] as num?)?.toInt() ?? 0,
      endHourFri: (j['endHourFri'] as num?)?.toInt() ?? 16,
      endMinuteFri: (j['endMinuteFri'] as num?)?.toInt() ?? 30,
      toleranceMinutes: (j['toleranceMinutes'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
    'startHour': startHour,
    'startMinute': startMinute,
    'endHourMonThu': endHourMonThu,
    'endMinuteMonThu': endMinuteMonThu,
    'endHourFri': endHourFri,
    'endMinuteFri': endMinuteFri,
    'toleranceMinutes': toleranceMinutes,
  };
}

class WorkPolicy {
  /// Check-in opens at 06:00 WITA and closes at 09:00 WITA; check-out closes at 18:00 WITA.
  static const int checkInOpenHour = 6;
  static const int checkInOpenMinute = 0;
  static const int checkInCloseHour = 9;
  static const int checkInCloseMinute = 0;
  static const int checkOutCloseHour = 18;
  static const int checkOutCloseMinute = 0;

  /// Default schedule check (backwards-compatible helper).
  static bool isWfh(DateTime day, bool eligible) =>
      (day.weekday == DateTime.tuesday || day.weekday == DateTime.friday) &&
      eligible;

  /// Policy-driven check matching Admin Portal `settings/general.wfhSchedule`
  /// with optional 2-group split (`<slug>__A` / `<slug>__B`).
  static bool isWfhForSchedule(
    DateTime day,
    String? subdepartmentSlug,
    Map<String, List<String>> wfhSchedule, {
    String? wfhGroup,
  }) {
    if (day.weekday > 5 || subdepartmentSlug == null) return false;
    final cleanGroup = (wfhGroup == 'A' || wfhGroup == 'B') ? wfhGroup : null;
    final groupKey = cleanGroup != null ? '${subdepartmentSlug}__$cleanGroup' : null;
    final allowedDays =
        (groupKey != null && wfhSchedule.containsKey(groupKey))
        ? wfhSchedule[groupKey]
        : wfhSchedule[subdepartmentSlug];
    if (allowedDays == null || allowedDays.isEmpty) return false;
    return allowedDays.contains(witaDayName(day));
  }

  static DateTime end(
    DateTime day, {
    WorkHoursConfig config = const WorkHoursConfig(),
  }) => DateTime(
    day.year,
    day.month,
    day.day,
    day.weekday == DateTime.friday ? config.endHourFri : config.endHourMonThu,
    day.weekday == DateTime.friday
        ? config.endMinuteFri
        : config.endMinuteMonThu,
  );

  static DateTime checkInOpenTime(DateTime day) =>
      DateTime(day.year, day.month, day.day, checkInOpenHour, checkInOpenMinute);

  static DateTime checkInDeadline(DateTime day) =>
      DateTime(day.year, day.month, day.day, checkInCloseHour, checkInCloseMinute);

  /// Latest allowed check-out timestamp (18:00 WITA).
  static DateTime checkOutDeadline(DateTime day) =>
      DateTime(day.year, day.month, day.day, checkOutCloseHour, checkOutCloseMinute);

  /// True before check-in opens (before 06:00 WITA).
  static bool isBeforeCheckInOpen(DateTime now) {
    final nowMin = now.hour * 60 + now.minute;
    return nowMin < checkInOpenHour * 60 + checkInOpenMinute;
  }

  /// True once current WITA time has passed the check-in deadline (after 09:00 WITA).
  static bool isPastCheckInCutoff(DateTime now) {
    final nowMin = now.hour * 60 + now.minute;
    return nowMin > checkInCloseHour * 60 + checkInCloseMinute;
  }

  /// True once current WITA time has passed the check-out deadline (after 18:00 WITA).
  static bool isPastCheckOutCutoff(DateTime now) {
    final nowMin = now.hour * 60 + now.minute;
    return nowMin > checkOutCloseHour * 60 + checkOutCloseMinute;
  }

  static int lateMinutes(
    DateTime entered, {
    WorkHoursConfig config = const WorkHoursConfig(),
  }) {
    final cutoff =
        config.startHour * 60 + config.startMinute + config.toleranceMinutes;
    final actual = entered.hour * 60 + entered.minute;
    return max(0, actual - cutoff);
  }

  static int earlyLeaveMinutes(
    DateTime exited, {
    WorkHoursConfig config = const WorkHoursConfig(),
  }) {
    final target = end(exited, config: config);
    final diff = target.difference(exited).inMinutes;
    return max(0, diff);
  }

  /// Target effective working minutes per day (excluding 60m Mon–Thu / 120m Fri ISHOMA).
  static Duration targetDailyDuration(
    DateTime day, {
    WorkHoursConfig config = const WorkHoursConfig(),
  }) {
    final start = DateTime(
      day.year,
      day.month,
      day.day,
      config.startHour,
      config.startMinute,
    );
    return worked(start, end(day, config: config));
  }

  /// Effective worked duration excluding ISHOMA break (12:00–13:00 Mon–Thu, 11:30–13:30 Fri).
  static Duration worked(DateTime start, DateTime end) {
    if (end.isBefore(start)) return Duration.zero;
    final isFriday = start.weekday == DateTime.friday;
    final pauseStart = DateTime(
      start.year,
      start.month,
      start.day,
      isFriday ? 11 : 12,
      isFriday ? 30 : 0,
    );
    final pauseEnd = DateTime(
      start.year,
      start.month,
      start.day,
      13,
      isFriday ? 30 : 0,
    );
    final overlap = max(
      0,
      min(end.millisecondsSinceEpoch, pauseEnd.millisecondsSinceEpoch) -
          max(start.millisecondsSinceEpoch, pauseStart.millisecondsSinceEpoch),
    );
    return Duration(
      milliseconds: end.difference(start).inMilliseconds - overlap.toInt(),
    );
  }
}
