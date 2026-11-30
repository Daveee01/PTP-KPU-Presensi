import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/data/app_store.dart';
import '../../../core/theme/colors.dart';
import '../application/auth_controller.dart';
import 'widgets/login_panel.dart';
import 'widgets/signup_panel.dart';
import 'widgets/verification_status_panel.dart';
import 'widgets/change_password_panel.dart';
import 'widgets/create_pin_panel.dart';

class FirebaseLogin extends StatefulWidget {
  final SharedPreferences prefs;
  final Widget Function(AppStore store, VoidCallback logout) workspace;

  const FirebaseLogin({
    super.key,
    required this.prefs,
    required this.workspace,
  });

  @override
  State<FirebaseLogin> createState() => _FirebaseLoginState();
}

class _FirebaseLoginState extends State<FirebaseLogin>
    with WidgetsBindingObserver {
  late final AuthController controller;
  bool _showSignUp = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    controller = AuthController(prefs: widget.prefs);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      controller.setPresence(true);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      controller.setPresence(false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      if (controller.restoringSession &&
          controller.store == null &&
          controller.profile == null) {
        return const _SessionRestoringScreen();
      }
      final profile = controller.profile;
      if (controller.hasPendingVerification &&
          !controller.viewingLoginWhilePending) {
        return VerificationStatusPanel(
          profile: profile!,
          busy: controller.busy,
          notice: controller.notice,
          error: controller.error,
          onRefreshStatus: controller.checkVerificationStatus,
          onLogout: () {
            controller.returnToLoginKeepingPending();
            setState(() => _showSignUp = false);
          },
        );
      }
      if (profile != null &&
          !controller.hasPendingVerification &&
          profile.mustChangePassword) {
        return ChangePasswordPanel(
          busy: controller.busy,
          error: controller.error,
          onSubmit: controller.changeInitialPassword,
          onLogout: controller.logout,
        );
      }
      if (profile != null &&
          !controller.hasPendingVerification &&
          profile.mustCreatePin) {
        return CreatePinPanel(
          busy: controller.busy,
          error: controller.error,
          onSubmit: controller.createInitialPin,
          onLogout: controller.logout,
        );
      }
      if (controller.store != null) {
        return widget.workspace(controller.store!, controller.logout);
      }
      if (_showSignUp) {
        return SignUpPanel(
          busy: controller.busy,
          error: controller.error,
          onSubmit: ({
            required nip,
            required name,
            required password,
            required role,
            departmentId,
            subdepartmentId,
            positionLabel,
          }) async {
            final ok = await controller.signUp(
              nip: nip,
              name: name,
              password: password,
              role: role,
              departmentId: departmentId,
              subdepartmentId: subdepartmentId,
              positionLabel: positionLabel,
            );
            if (ok && mounted) {
              setState(() => _showSignUp = false);
            }
            return ok;
          },
          onBackToLogin: () {
            controller.clearMessages();
            setState(() => _showSignUp = false);
          },
        );
      }
      return LoginPanel(
        busy: controller.busy,
        error: controller.error,
        notice: controller.notice,
        onSubmit: controller.login,
        onOpenSignUp: () {
          controller.clearMessages();
          setState(() => _showSignUp = true);
        },
        onOpenVerificationStatus: controller.hasPendingVerification
            ? () => controller.reopenVerificationStatus()
            : null,
      );
    },
  );
}

class _SessionRestoringScreen extends StatelessWidget {
  const _SessionRestoringScreen();

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: navyDark,
    body: SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 72,
                height: 72,
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.25),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: ClipOval(
                  child: Image.asset(
                    'assets/images/logo_kpu_sulut_circle.png',
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const Icon(
                      Icons.how_to_vote_rounded,
                      color: kpuRed,
                      size: 36,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'Presensi KPU Sulut',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Memulihkan sesi akun Anda...',
                style: TextStyle(
                  color: Color(0xFFCBD5E1),
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 22),
              const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2.6,
                  color: kpuRed,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
