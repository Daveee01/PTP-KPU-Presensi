import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Manages local push notifications for:
/// 1. Scheduled weekday attendance reminders (07:30 WITA check-in & 16:30 WITA check-out)
/// 2. Real-time leave/izin approval & rejection notifications from Admin Portal
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  static const String prefKeyEnabled = 'kpu_notifications_enabled';
  static const String _reminderChannelId = 'kpu_attendance_reminders';
  static const String _reminderChannelName = 'Pengingat Presensi Harian';
  static const String _leaveChannelId = 'kpu_leave_status';
  static const String _leaveChannelName = 'Status Pengajuan Izin & Cuti';

  static const int checkInHourWita = 7;
  static const int checkInMinuteWita = 30;
  static const int checkOutHourMonThuWita = 16;
  static const int checkOutMinuteMonThuWita = 0;
  static const int checkOutHourFriWita = 16;
  static const int checkOutMinuteFriWita = 30;

  static const int _checkInBaseId = 100; // 101..105 (Mon..Fri)
  static const int _checkOutBaseId = 200; // 201..205 (Mon..Fri)
  static const int _testNotificationId = 900;

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  tz.Location? _witaLocation;

  bool get _isMobilePlatform =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  Future<void> init() async {
    if (_initialized || !_isMobilePlatform) return;
    try {
      tz_data.initializeTimeZones();
      _witaLocation = tz.getLocation('Asia/Makassar');
      tz.setLocalLocation(_witaLocation!);

      const androidInit = AndroidInitializationSettings('@mipmap/launcher_icon');
      const darwinInit = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      );
      const settings = InitializationSettings(
        android: androidInit,
        iOS: darwinInit,
      );

      await _plugin.initialize(settings: settings);
      _initialized = true;
    } catch (_) {
      // Safe fallback in test or unsupported environments
    }
  }

  Future<bool> requestPermissions() async {
    if (!_isMobilePlatform) return false;
    await init();
    if (!_initialized) return false;
    try {
      if (Platform.isAndroid) {
        final android = _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        final granted = await android?.requestNotificationsPermission();
        return granted ?? true;
      }
      if (Platform.isIOS) {
        final ios = _plugin
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >();
        final granted = await ios?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );
        return granted ?? true;
      }
    } catch (_) {}
    return false;
  }

  bool isEnabled(SharedPreferences prefs) =>
      prefs.getBool(prefKeyEnabled) ?? true;

  Future<void> setEnabled(SharedPreferences prefs, bool enabled) async {
    await prefs.setBool(prefKeyEnabled, enabled);
    if (enabled) {
      await requestPermissions();
      await scheduleDailyReminders();
    } else {
      await cancelDailyReminders();
    }
  }

  Future<void> syncDailyReminders(SharedPreferences prefs) async {
    if (!_isMobilePlatform) return;
    await init();
    if (!isEnabled(prefs)) {
      await cancelDailyReminders();
      return;
    }
    await requestPermissions();
    await scheduleDailyReminders();
  }

  /// Schedules recurring weekday (Monday–Friday) reminders in WITA (Asia/Makassar):
  /// - 07:30 WITA: Pengingat Presensi Masuk
  /// - 16:30 WITA: Pengingat Presensi Pulang (warning 1,5% Tukin penalty if missed)
  Future<void> scheduleDailyReminders() async {
    if (!_isMobilePlatform) return;
    await init();
    if (!_initialized || _witaLocation == null) return;

    await cancelDailyReminders();

    const reminderDetails = NotificationDetails(
      android: AndroidNotificationDetails(
        _reminderChannelId,
        _reminderChannelName,
        channelDescription:
            'Pengingat otomatis menjelang jam masuk (07:30 WITA) dan jam pulang (16:30 WITA).',
        importance: Importance.high,
        priority: Priority.high,
      ),
      iOS: DarwinNotificationDetails(),
    );

    AndroidScheduleMode scheduleMode = AndroidScheduleMode.inexactAllowWhileIdle;
    if (Platform.isAndroid) {
      try {
        final android = _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        final canExact = await android?.canScheduleExactNotifications() ?? false;
        if (canExact) {
          scheduleMode = AndroidScheduleMode.exactAllowWhileIdle;
        }
      } catch (_) {}
    }

    for (var weekday = DateTime.monday; weekday <= DateTime.friday; weekday++) {
      final isFriday = weekday == DateTime.friday;
      final outHour = isFriday ? checkOutHourFriWita : checkOutHourMonThuWita;
      final outMinute = isFriday
          ? checkOutMinuteFriWita
          : checkOutMinuteMonThuWita;
      final outLabel =
          '${outHour.toString().padLeft(2, '0')}:${outMinute.toString().padLeft(2, '0')}';

      final checkInTime = _nextInstanceOfWeekdayTime(
        weekday: weekday,
        hour: checkInHourWita,
        minute: checkInMinuteWita,
      );
      final checkOutTime = _nextInstanceOfWeekdayTime(
        weekday: weekday,
        hour: outHour,
        minute: outMinute,
      );

      try {
        await _plugin.zonedSchedule(
          id: _checkInBaseId + weekday,
          title: 'Pengingat Presensi Masuk (07:30 WITA)',
          body:
              'Sebentar lagi jam masuk kerja KPU Sulut (08:00 WITA). Jangan lupa lakukan presensi masuk tepat waktu.',
          scheduledDate: checkInTime,
          notificationDetails: reminderDetails,
          androidScheduleMode: scheduleMode,
          matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
          payload: 'attendance_checkin_reminder',
        );

        await _plugin.zonedSchedule(
          id: _checkOutBaseId + weekday,
          title: 'Pengingat Presensi Pulang ($outLabel WITA)',
          body:
              'Sudah waktunya pulang kerja ($outLabel WITA). Jangan lupa absen pulang! Lupa absen pulang (TAP) memotong Tukin sebesar 1,5%.',
          scheduledDate: checkOutTime,
          notificationDetails: reminderDetails,
          androidScheduleMode: scheduleMode,
          matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
          payload: 'attendance_checkout_reminder',
        );
      } catch (_) {
        // Ignore individual platform scheduling rejections
      }
    }
  }

  Future<void> cancelDailyReminders() async {
    if (!_isMobilePlatform || !_initialized) return;
    for (var weekday = DateTime.monday; weekday <= DateTime.friday; weekday++) {
      try {
        await _plugin.cancel(id: _checkInBaseId + weekday);
        await _plugin.cancel(id: _checkOutBaseId + weekday);
      } catch (_) {}
    }
  }

  /// Displays an immediate notification when an admin approves or rejects a leave request.
  Future<void> showLeaveStatusNotification({
    required String requestId,
    required String type,
    required String status,
    String? dateRange,
    String? reviewNote,
  }) async {
    if (!_isMobilePlatform) return;
    await init();
    if (!_initialized) return;

    final approved = status == 'Disetujui';
    final title = approved
        ? 'Pengajuan $type Disetujui'
        : 'Pengajuan $type Ditolak';
    final notePart = (reviewNote != null && reviewNote.trim().isNotEmpty)
        ? ' Catatan Admin: ${reviewNote.trim()}'
        : '';
    final datePart = (dateRange != null && dateRange.trim().isNotEmpty)
        ? ' ($dateRange)'
        : '';
    final body = approved
        ? 'Permohonan $type$datePart telah disetujui oleh Administrator.$notePart'
        : 'Permohonan $type$datePart ditolak oleh Administrator.$notePart';

    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        _leaveChannelId,
        _leaveChannelName,
        channelDescription:
            'Pemberitahuan otomatis saat pengajuan izin atau cuti disetujui/ditolak Admin.',
        importance: Importance.max,
        priority: Priority.high,
      ),
      iOS: DarwinNotificationDetails(),
    );

    try {
      final notifId = 1000 + (requestId.hashCode.abs() % 50000);
      await _plugin.show(
        id: notifId,
        title: title,
        body: body,
        notificationDetails: details,
        payload: 'leave_status:$requestId',
      );
    } catch (_) {}
  }

  /// Fires a sample notification so the employee can confirm alerts work on their device.
  Future<void> showTestNotification() async {
    if (!_isMobilePlatform) return;
    await requestPermissions();
    if (!_initialized) return;

    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        _reminderChannelId,
        _reminderChannelName,
        channelDescription:
            'Pengingat otomatis menjelang jam masuk (07:30 WITA) dan jam pulang (16:30 WITA).',
        importance: Importance.high,
        priority: Priority.high,
      ),
      iOS: DarwinNotificationDetails(),
    );

    try {
      await _plugin.show(
        id: _testNotificationId,
        title: 'Pengingat Presensi Aktif',
        body:
            'Anda akan menerima pengingat masuk (07:30 WITA), pulang (16:00 Sen–Kam / 16:30 Jum), dan status persetujuan izin/cuti.',
        notificationDetails: details,
      );
    } catch (_) {}
  }

  tz.TZDateTime _nextInstanceOfWeekdayTime({
    required int weekday,
    required int hour,
    required int minute,
  }) {
    final loc = _witaLocation!;
    final now = tz.TZDateTime.now(loc);
    var scheduled = tz.TZDateTime(loc, now.year, now.month, now.day, hour, minute);
    while (scheduled.weekday != weekday || !scheduled.isAfter(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }
    return scheduled;
  }
}
