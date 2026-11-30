import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_application_1/core/data/app_store.dart';
import 'package:flutter_application_1/core/theme/app_theme.dart';
import 'package:flutter_application_1/features/allowance/domain/tukin_calculator.dart';
import 'package:flutter_application_1/features/allowance/presentation/employee_tukin_tab.dart';
import 'package:flutter_application_1/features/attendance/domain/attendance.dart';
import 'package:flutter_application_1/features/attendance/presentation/widgets/attendance_flow_dialog.dart';
import 'package:flutter_application_1/features/attendance/presentation/widgets/office_geofence_map.dart';
import 'package:flutter_application_1/features/leave/domain/leave_quota.dart';
import 'package:flutter_application_1/features/leave/domain/leave_request.dart';
import 'package:flutter_application_1/features/leave/presentation/employee_leave_tab.dart';
import 'package:flutter_application_1/features/leave/presentation/leave_request_dialog.dart';
import 'package:flutter_application_1/features/leave/presentation/widgets/leave_attachment_viewer.dart';
import 'package:flutter_application_1/features/profile/presentation/employee_profile_tab.dart';
import 'package:flutter_application_1/features/profile/presentation/widgets/change_account_dialogs.dart';
import 'package:flutter_application_1/features/users/domain/organization.dart';
import 'package:flutter_application_1/features/users/domain/user_profile.dart';

void main() {
  test('AnnualLeaveQuota computes approved, pending, and remaining days per year', () {
    final requests = [
      LeaveRequest('Budi', 'Cuti Tahunan', 'Liburan', '2026-03-10', 'Disetujui', '1', 'u1', '123', 'Keuangan', '2026-03-12', 3),
      LeaveRequest('Budi', 'Cuti Tahunan', 'Keluarga', '2026-06-01', 'Menunggu', '2', 'u1', '123', 'Keuangan', '2026-06-02', 2),
      LeaveRequest('Budi', 'Cuti Tahunan', 'Ditolak', '2026-07-01', 'Ditolak', '3', 'u1', '123', 'Keuangan', '2026-07-05', 5),
      LeaveRequest('Budi', 'Cuti Sakit', 'Demam', '2026-04-01', 'Disetujui', '4', 'u1', '123', 'Keuangan', '2026-04-02', 2),
      LeaveRequest('Budi', 'Cuti Tahunan', 'Tahun lalu', '2025-12-01', 'Disetujui', '5', 'u1', '123', 'Keuangan', '2025-12-04', 4),
    ];

    final quota = AnnualLeaveQuota.compute(requests, year: 2026);
    expect(quota.totalDays, 12);
    expect(quota.usedDays, 3);
    expect(quota.pendingDays, 2);
    expect(quota.remainingDays, 9);
    expect(quota.availableAfterPending, 7);
    expect(quota.usageRatio, closeTo(0.25, 0.001));
  });

  test('GPS bearing and Indonesian movement hint calculations are accurate', () {
    // From south of KPU Sulut toward KPU Sulut -> North (Utara)
    final northBearing = calculateBearingDegrees(1.4700, 124.8421, 1.4748, 124.8421);
    expect(compassDirectionId(northBearing), 'Utara');

    // From west toward east -> Timur
    final eastBearing = calculateBearingDegrees(1.4748, 124.8380, 1.4748, 124.8421);
    expect(compassDirectionId(eastBearing), 'Timur');

    // From southwest toward northeast -> Timur Laut
    final neBearing = calculateBearingDegrees(1.4700, 124.8370, 1.4748, 124.8421);
    expect(compassDirectionId(neBearing), 'Timur Laut');

    final outsideHint = buildMovementHint(
      distanceMeters: 145,
      radiusMeters: 100,
      bearingDegrees: neBearing,
      verified: false,
    );
    expect(outsideHint, contains('45 m'));
    expect(outsideHint, contains('Timur Laut'));

    final insideHint = buildMovementHint(
      distanceMeters: 38,
      radiusMeters: 100,
      bearingDegrees: neBearing,
      verified: true,
    );
    expect(insideHint, contains('di dalam radius'));
  });

  testWidgets('EmployeeLeaveTab renders annual quota card and attachment badge without overflow at 390px', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = AppStore(prefs);
    final currentYear = DateTime.now().toUtc().add(const Duration(hours: 8)).year;
    store.requests.add(
      LeaveRequest(
        'Pegawai Uji',
        'Cuti Tahunan',
        'Keperluan keluarga',
        '$currentYear-05-10',
        'Disetujui',
        'req1',
        'u1',
        '199505152022031001',
        'Keuangan',
        '$currentYear-05-12',
        3,
        'https://ptp-kpu-presensi-admin-dashboard.vercel.app/api/attachments/test-id',
      ),
    );

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: EmployeeLeaveTab(store: store, onRefresh: () async {}),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Kuota Cuti Tahunan $currentYear'), findsOneWidget);
    expect(find.text('Sisa 9 Hari'), findsOneWidget);
    expect(find.text('Lihat Bukti Lampiran'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('LeaveRequestDialog shows Foto Surat / Galeri / Unggah PDF buttons and quota warning', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = AppStore(prefs);

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: LeaveRequestDialog(store: store, initialType: 'Cuti Tahunan'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Foto Surat'), findsOneWidget);
    expect(find.text('Galeri'), findsOneWidget);
    expect(find.text('Unggah PDF'), findsOneWidget);
    expect(find.textContaining('Sisa Cuti Tahunan'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('OfficeGeofenceMap renders visual geofence and direction hint cleanly at 390px', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: const Scaffold(
          body: Padding(
            padding: EdgeInsets.all(16),
            child: OfficeGeofenceMap(
              officeLat: 1.4748,
              officeLng: 124.8421,
              radiusMeters: 100,
              userLat: 1.4735,
              userLng: 124.8421,
              distanceMeters: 145,
              accuracyMeters: 18,
              verified: false,
              height: 180,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('45 m ke arah Utara'), findsOneWidget);
    expect(find.text('Radius 100m'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('EmployeeProfileTab renders notification reminder controls cleanly at 390px', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = AppStore(prefs);

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: EmployeeProfileTab(store: store),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Notifikasi & Pengingat'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('Notifikasi & Pengingat'), findsOneWidget);
    expect(find.text('Uji Notifikasi'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ChangeNameDialog validates and updates employee name in store cleanly at 390px', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = AppStore(prefs)
      ..currentUser = const UserProfile(
        uid: 'u1',
        nip: '199505152022031001',
        name: 'Pegawai Lama',
        role: JobRole.staff,
        departmentId: 'keuangan_umum_logistik',
        subdepartmentId: 'keuangan',
        mustChangePassword: false,
        hasPin: true,
      );

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: ChangeNameDialog(store: store),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ganti Nama Profil'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'Pegawai Baru, S.Kom');
    await tester.tap(find.text('Simpan Nama'));
    await tester.pumpAndSettle();

    expect(store.currentUser?.name, 'Pegawai Baru, S.Kom');
    expect(tester.takeException(), isNull);
  });

  testWidgets('AppStore Tahapan workdays, WFH groups, and radius-free WFH dialog work cleanly', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = AppStore(prefs)
      ..holidays = [
        {'date': '2026-12-25', 'name': 'Hari Raya Natal'},
      ]
      ..wfhSchedule = {
        'keuangan': ['Selasa', 'Jumat'],
        'keuangan__A': ['Selasa', 'Kamis'],
        'keuangan__B': ['Rabu', 'Jumat'],
      }
      ..currentUser = const UserProfile(
        uid: 'u1',
        nip: '199505152022031001',
        name: 'Staf Kelompok A',
        role: JobRole.staff,
        departmentId: 'keuangan_umum_logistik',
        subdepartmentId: 'keuangan',
        wfhGroup: 'A',
        mustChangePassword: false,
        hasPin: true,
      );

    final holiday = DateTime(2026, 12, 25); // Friday holiday
    final sunday = DateTime(2026, 11, 29);
    final tuesday = DateTime(2026, 11, 24);
    final wednesday = DateTime(2026, 11, 25);

    // Normal mode: holiday & Sunday closed; Group A is WFH on Tuesday, WFO on Wednesday
    expect(store.isAttendanceOpenForDay(holiday), isFalse);
    expect(store.isAttendanceOpenForDay(sunday), isFalse);
    expect(store.isWfhForDay(tuesday), isTrue);
    expect(store.isWfhForDay(wednesday), isFalse);

    // Explicit Tahapan workday on holiday with WFH mode opens attendance without radius
    store.tahapanWorkdays = [
      {'date': '2026-12-25', 'name': 'Tahapan Rekapitulasi', 'mode': 'WFH'},
    ];
    expect(store.isAttendanceOpenForDay(holiday), isTrue);
    expect(store.isWfhForDay(holiday), isTrue);
    expect(store.tahapanBannerFor(holiday), contains('Tahapan Rekapitulasi'));

    // Global Tahapan mode opens Sunday with configured default mode
    store.tahapanActive = true;
    store.tahapanDefaultMode = 'WFO';
    expect(store.isAttendanceOpenForDay(sunday), isTrue);
    expect(store.isWfhForDay(sunday), isFalse);

    // WFH attendance dialog skips radius check and displays radius-disabled banner
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: AttendanceFlowDialog(
            store: store,
            isCheckOut: false,
            isWfh: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Validasi radius kantor dinonaktifkan'), findsOneWidget);
    expect(find.text('Verifikasi Identitas'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('UserProfile.toJson round-trips cleanly for persistent login session cache', () {
    const original = UserProfile(
      uid: 'nip_199505152022031001',
      nip: '199505152022031001',
      name: 'Pegawai Uji Persisten',
      role: JobRole.staff,
      departmentId: 'keuangan_umum_logistik',
      subdepartmentId: 'umum_logistik',
      positionLabel: 'Staf Pelaksana',
      wfhGroup: 'A',
      isAdmin: false,
      active: true,
      mustChangePassword: false,
      hasPin: true,
      isOnline: true,
      approvalStatus: 'approved',
    );

    final restored = UserProfile.fromJson(original.toJson());
    expect(restored.uid, original.uid);
    expect(restored.nip, original.nip);
    expect(restored.name, original.name);
    expect(restored.role, original.role);
    expect(restored.departmentId, original.departmentId);
    expect(restored.subdepartmentId, original.subdepartmentId);
    expect(restored.wfhGroup, 'A');
    expect(restored.active, isTrue);
    expect(restored.mustChangePassword, isFalse);
    expect(restored.hasPin, isTrue);
    expect(restored.approvalStatus, 'approved');
  });

  testWidgets('LeaveAttachmentViewerDialog previews uploaded image and handles load errors cleanly at 390px', (tester) async {
    // 1x1 transparent PNG
    final samplePng = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
    );

    final pdfSample = AttachmentFetchResult(
      bytes: Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 0x2D]),
      mimeType: 'application/octet-stream',
      fileName: 'surat_cuti.pdf',
    );
    expect(pdfSample.isPdf, isTrue);
    expect(pdfSample.isImage, isFalse);

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: LeaveAttachmentViewerDialog(
            url: 'https://ptp-kpu-presensi-admin-dashboard.vercel.app/api/attachments/test-1234',
            title: 'Lampiran Cuti Tahunan',
            loader: (_) async => AttachmentFetchResult(
              bytes: samplePng,
              mimeType: 'image/png',
              fileName: 'surat_dokter.png',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Lampiran Cuti Tahunan'), findsOneWidget);
    expect(find.textContaining('surat_dokter.png'), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Error state with retry button
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: LeaveAttachmentViewerDialog(
            key: const ValueKey('error-viewer'),
            url: 'https://ptp-kpu-presensi-admin-dashboard.vercel.app/api/attachments/missing',
            title: 'Lampiran Cuti Sakit',
            loader: (_) async => throw Exception('Berkas lampiran tidak ditemukan di server.'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Lampiran Gagal Dimuat'), findsOneWidget);
    expect(find.text('Coba Lagi'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('findOverlappingLeaveRequest blocks duplicate/overlapping active dates but allows rejected re-submission', () {
    final existing = [
      LeaveRequest('Budi', 'Cuti Tahunan', 'Acara', '2026-12-02', 'Menunggu', '1', 'u1', '123', 'Keuangan', '2026-12-04', 3),
      LeaveRequest('Budi', 'Izin', 'Ditolak', '2026-12-10', 'Ditolak', '2', 'u1', '123', 'Keuangan', '2026-12-10', 1),
    ];

    // Exact same day & partial range overlap -> blocked
    expect(
      findOverlappingLeaveRequest(existing, startKey: '2026-12-02', endKey: '2026-12-02')?.id,
      '1',
    );
    expect(
      findOverlappingLeaveRequest(existing, startKey: '2026-12-04', endKey: '2026-12-06')?.id,
      '1',
    );
    // Different day -> allowed
    expect(
      findOverlappingLeaveRequest(existing, startKey: '2026-12-05', endKey: '2026-12-06'),
      isNull,
    );
    // Rejected date -> allowed to re-submit
    expect(
      findOverlappingLeaveRequest(existing, startKey: '2026-12-10', endKey: '2026-12-10'),
      isNull,
    );
  });

  test('calculateEmployeeMonthlyTukin matches admin policy for TL, compensation, PSW, TAP, leave, holidays, and alpha', () {
    const user = UserProfile(
      uid: 'u1',
      nip: '199505152022031001',
      name: 'Staf Uji',
      role: JobRole.staff,
      departmentId: 'keuangan_umum_logistik',
      subdepartmentId: 'keuangan',
      positionLabel: 'Staf Pelaksana',
      mustChangePassword: false,
      hasPin: true,
    );

    // Week of Nov 2–6, 2026 (Mon–Fri = 5 workdays), cutoff = 2026-11-06
    final records = [
      // Mon Nov 2: on time 07:55 - 16:05 -> 0%
      Attendance('Staf Uji', 'Keuangan', 'WFO', DateTime(2026, 11, 2, 7, 55), DateTime(2026, 11, 2, 16, 5)),
      // Tue Nov 3: late 15 min (08:15), leaves 16:00 (not compensated) -> TL1 = 0.5%
      Attendance('Staf Uji', 'Keuangan', 'WFH', DateTime(2026, 11, 3, 8, 15), DateTime(2026, 11, 3, 16, 0)),
      // Wed Nov 4: missed check-out (past day) -> TAP = 1.5%
      Attendance('Staf Uji', 'Keuangan', 'WFO', DateTime(2026, 11, 4, 8, 0), null),
      // Fri Nov 6 (today): on time check-in, still working -> 0%
      Attendance('Staf Uji', 'Keuangan', 'WFH', DateTime(2026, 11, 6, 7, 50), null),
    ];
    // Thu Nov 5: Approved leave -> NOT alpha (0%)
    final requests = [
      LeaveRequest('Staf Uji', 'Cuti Sakit', 'Demam', '2026-11-05', 'Disetujui', 'r1', 'u1', user.nip, 'Keuangan', '2026-11-05', 1),
    ];

    final res = calculateEmployeeMonthlyTukin(
      user: user,
      records: records,
      requests: requests,
      holidays: const [],
      year: 2026,
      month: 11,
      todayWitaKey: '2026-11-06',
    );

    // Staf Pelaksana = 1045 * 2800 = 2,926,000
    expect(res.baseTukin, 2926000);
    expect(res.workdaysCount, 5);
    expect(res.presentDays, 4);
    expect(res.approvedLeaveDays, 1);
    expect(res.alphaDays, 0);
    expect(res.lateDays, 1);
    expect(res.missedCheckOutDays, 1);
    expect(res.deductionPercent, 2.0); // 0.5% + 1.5%
    expect(res.deductionAmount, (2926000 * 0.02).round());
    expect(res.totalReceived, 2926000 - res.deductionAmount);
    expect(formatRupiah(2926000), 'Rp 2.926.000');
  });

  testWidgets('EmployeeTukinTab renders personal Tukin breakdown cleanly at 390px', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = AppStore(prefs)
      ..currentUser = const UserProfile(
        uid: 'u1',
        nip: '199505152022031001',
        name: 'Staf Uji',
        role: JobRole.kepalaSubBagian,
        departmentId: 'keuangan_umum_logistik',
        subdepartmentId: 'keuangan',
        positionLabel: 'Kepala Subbagian',
        mustChangePassword: false,
        hasPin: true,
      );

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: EmployeeTukinTab(store: store, onRefresh: () async {}),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tunjangan Kinerja'), findsOneWidget);
    expect(find.text('Estimasi Tukin Diterima'), findsOneWidget);
    expect(find.text('Kelas 9'), findsWidgets);
    expect(find.text('Rekap Disiplin & Potongan'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
