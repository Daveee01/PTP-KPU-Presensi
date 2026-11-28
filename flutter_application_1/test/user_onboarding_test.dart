import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/core/theme/app_theme.dart';
import 'package:flutter_application_1/features/auth/presentation/widgets/change_password_panel.dart';
import 'package:flutter_application_1/features/auth/presentation/widgets/create_pin_panel.dart';
import 'package:flutter_application_1/features/auth/presentation/widgets/signup_panel.dart';
import 'package:flutter_application_1/features/auth/presentation/widgets/verification_status_panel.dart';
import 'package:flutter_application_1/features/users/domain/organization.dart';
import 'package:flutter_application_1/features/users/domain/user_profile.dart';

void main() {
  testWidgets(
    'password onboarding blocks weak and mismatched input on mobile',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      String? submitted;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: ChangePasswordPanel(
            busy: false,
            onLogout: () {},
            onSubmit: (value) async {
              submitted = value;
            },
          ),
        ),
      );

      await tester.ensureVisible(find.text('Simpan Kata Sandi Baru'));
      await tester.tap(find.text('Simpan Kata Sandi Baru'));
      await tester.pumpAndSettle();
      expect(submitted, isNull);
      expect(
        find.text('Kata sandi belum memenuhi syarat keamanan'),
        findsOneWidget,
      );

      await tester.enterText(
        find.byType(TextFormField).first,
        'Personal-Password-123',
      );
      await tester.enterText(find.byType(TextFormField).last, 'wrong');
      await tester.ensureVisible(find.text('Simpan Kata Sandi Baru'));
      await tester.tap(find.text('Simpan Kata Sandi Baru'));
      await tester.pumpAndSettle();
      expect(find.text('Konfirmasi kata sandi tidak cocok'), findsOneWidget);
      expect(submitted, isNull);

      await tester.enterText(
        find.byType(TextFormField).last,
        'Personal-Password-123',
      );
      await tester.ensureVisible(find.text('Simpan Kata Sandi Baru'));
      await tester.tap(find.text('Simpan Kata Sandi Baru'));
      await tester.pumpAndSettle();
      expect(submitted, 'Personal-Password-123');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('PIN onboarding rejects weak or mismatched PINs and saves valid PIN', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    String? submittedPin;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: CreatePinPanel(
          busy: false,
          onLogout: () {},
          onSubmit: (pin) async {
            submittedPin = pin;
          },
        ),
      ),
    );

    await tester.enterText(find.byType(TextFormField).first, '123456');
    await tester.enterText(find.byType(TextFormField).last, '123456');
    await tester.ensureVisible(find.text('Simpan PIN'));
    await tester.tap(find.text('Simpan PIN'));
    await tester.pumpAndSettle();
    expect(
      find.text('Hindari pola mudah ditebak seperti 123456'),
      findsOneWidget,
    );
    expect(submittedPin, isNull);

    await tester.enterText(find.byType(TextFormField).first, '482913');
    await tester.enterText(find.byType(TextFormField).last, '482910');
    await tester.ensureVisible(find.text('Simpan PIN'));
    await tester.tap(find.text('Simpan PIN'));
    await tester.pumpAndSettle();
    expect(find.text('Konfirmasi PIN tidak cocok'), findsOneWidget);
    expect(submittedPin, isNull);

    await tester.enterText(find.byType(TextFormField).last, '482913');
    await tester.ensureVisible(find.text('Simpan PIN'));
    await tester.tap(find.text('Simpan PIN'));
    await tester.pumpAndSettle();
    expect(submittedPin, '482913');
    expect(tester.takeException(), isNull);
  });

  test('UserProfile resolves canonical subdepartment slugs and unit labels', () {
    final canonical = UserProfile.fromJson({
      'uid': 'nip_199001012020011001',
      'nip': '199001012020011001',
      'name': 'Pegawai Uji',
      'role': 'staff',
      'departmentId': 'keuangan_umum_logistik',
      'subdepartmentId': 'keuangan',
      'active': true,
      'mustChangePassword': false,
      'hasPin': true,
    });
    expect(canonical.subdepartmentSlug, 'keuangan');
    expect(canonical.unitName, 'Keuangan');
    expect(canonical.mustCreatePin, isFalse);

    final legacy = UserProfile.fromJson({
      'uid': 'legacy-1',
      'nip': '199001012020011002',
      'name': 'Pegawai Legacy',
      'role': 'kepala_sub_bagian',
      'departmentId': 'perencanaan_sdm',
      'subdepartmentId': 'Partisipasi, Humas & SDM',
      'active': true,
      'mustChangePassword': false,
      'hasPin': false,
    });
    expect(legacy.role, JobRole.kepalaSubBagian);
    expect(legacy.subdepartmentSlug, 'partisipasi_humas_sdm');
    expect(legacy.mustCreatePin, isTrue);

    final pramubakti = UserProfile.fromJson({
      'uid': 'nip_199501012022011005',
      'nip': '199501012022011005',
      'name': 'Rudi',
      'role': 'pramubakti',
      'active': false,
      'approvalStatus': 'pending',
    });
    expect(pramubakti.department, isNull);
    expect(pramubakti.subdepartmentId, isNull);
    expect(pramubakti.isPendingVerification, isTrue);
    expect(pramubakti.unitName, 'Pramubakti');
  });

  testWidgets('SignUpPanel shows Divisi for Kepala Divisi, hides Bagian/Subbagian for Pramubakti, and submits cleanly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    JobRole? submittedRole;
    String? submittedDept = 'initial';
    String? submittedSub = 'initial';
    String? submittedPos;

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: SignUpPanel(
          busy: false,
          onBackToLogin: () {},
          onSubmit: ({
            required nip,
            required name,
            required password,
            required role,
            departmentId,
            subdepartmentId,
            positionLabel,
          }) async {
            submittedRole = role;
            submittedDept = departmentId;
            submittedSub = subdepartmentId;
            submittedPos = positionLabel;
            return true;
          },
        ),
      ),
    );

    // Default role is Staf Pelaksana -> Bagian & Subbagian visible
    expect(find.text('Bagian'), findsOneWidget);
    expect(find.text('Subbagian'), findsOneWidget);

    // Switch Jabatan to Kepala Divisi -> Divisi dropdown appears, no Bagian/Subbagian
    await tester.tap(find.text('Staf Pelaksana'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kepala Divisi').last);
    await tester.pumpAndSettle();
    expect(find.text('Divisi'), findsOneWidget);
    expect(find.text('Bagian'), findsNothing);
    expect(find.text('Subbagian'), findsNothing);
    expect(find.textContaining('tidak memerlukan pilihan'), findsNothing);

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), '199501012022011005');
    await tester.enterText(fields.at(1), 'Rudi Kadiv');
    await tester.enterText(fields.at(2), 'Sandi123');
    await tester.enterText(fields.at(3), 'Sandi123');

    await tester.ensureVisible(find.text('Daftar & Ajukan Verifikasi'));
    await tester.tap(find.text('Daftar & Ajukan Verifikasi'));
    await tester.pumpAndSettle();

    expect(submittedRole, JobRole.kepalaDivisi);
    expect(submittedDept, isNull);
    expect(submittedSub, isNull);
    expect(submittedPos, 'Kepala ${kpuDivisions.first}');
    expect(tester.takeException(), isNull);
  });

  testWidgets('VerificationStatusPanel displays pending status and user summary', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const pending = UserProfile(
      uid: 'nip_199501012022011005',
      nip: '199501012022011005',
      name: 'Rudi Pramubakti',
      role: JobRole.pramubakti,
      active: false,
      approvalStatus: 'pending',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: VerificationStatusPanel(
          profile: pending,
          busy: false,
          onRefreshStatus: () {},
          onLogout: () {},
        ),
      ),
    );

    expect(find.text('Menunggu Verifikasi Admin'), findsOneWidget);
    expect(find.text('199501012022011005'), findsOneWidget);
    expect(find.text('Pramubakti'), findsOneWidget);
    expect(find.text('Cek Status Verifikasi'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
