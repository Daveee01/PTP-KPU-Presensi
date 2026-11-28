import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/data/app_store.dart';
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
