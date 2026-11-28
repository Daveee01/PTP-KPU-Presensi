import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import '../../../core/firebase/backend_api_client.dart';
import '../../../core/firebase/employee_workspace_repository.dart';
import '../../users/domain/organization.dart';
import '../../users/domain/user_profile.dart';
import '../../../core/data/app_store.dart';
import '../../../core/data/workspace_repository.dart';

/// Employee authentication, self-registration with admin verification,
/// presence tracking (online/offline), and mandatory onboarding controller.
class AuthController extends ChangeNotifier {
  final SharedPreferences prefs;
  final FirebaseAuth auth;
  final FirebaseFirestore firestore;

  AuthController({
    required this.prefs,
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
  }) : auth = auth ?? FirebaseAuth.instance,
       firestore = firestore ?? FirebaseFirestore.instance {
    _subscription = this.auth.authStateChanges().listen((user) {
      if (user == null && (store != null || profile != null)) {
        _stopHeartbeat();
        _clearStore();
        profile = null;
        viewingLoginWhilePending = false;
        if (!busy) error = 'Sesi berakhir. Silakan masuk kembali.';
        _notify();
      }
    });
    _restorePendingSessionIfAny();
  }

  late final StreamSubscription<User?> _subscription;
  Timer? _presenceTimer;
  AppStore? store;
  UserProfile? profile;
  bool viewingLoginWhilePending = false;
  String? notice;
  bool busy = false;
  String? error;
  bool _disposed = false;

  bool get hasPendingVerification =>
      profile != null &&
      (profile!.isPendingVerification || profile!.isRejectedVerification);

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void clearMessages() {
    error = null;
    notice = null;
    _notify();
  }

  Future<void> _restorePendingSessionIfAny() async {
    try {
      final user = auth.currentUser;
      if (user == null || profile != null) return;
      final doc = await firestore
          .collection('users')
          .doc(user.uid)
          .get(const GetOptions(source: Source.server));
      final data = doc.data();
      if (data == null) return;
      data['uid'] = user.uid;
      final restored = UserProfile.fromJson(data);
      if (restored.isPendingVerification || restored.isRejectedVerification) {
        profile = restored;
        viewingLoginWhilePending = true;
        _notify();
      }
    } catch (_) {
      // Non-blocking startup check
    }
  }

  void returnToLoginKeepingPending() {
    viewingLoginWhilePending = true;
    error = null;
    notice = null;
    _notify();
  }

  Future<void> reopenVerificationStatus() async {
    viewingLoginWhilePending = false;
    error = null;
    notice = null;
    _notify();
    await checkVerificationStatus();
  }

  void _clearStore() {
    final previous = store;
    store = null;
    Future<void>.delayed(Duration.zero, () => previous?.dispose());
  }

  void _startHeartbeat() {
    _presenceTimer?.cancel();
    _presenceTimer = Timer.periodic(
      const Duration(minutes: 2),
      (_) => setPresence(true),
    );
  }

  void _stopHeartbeat() {
    _presenceTimer?.cancel();
    _presenceTimer = null;
  }

  /// Updates the signed-in employee's Online / Offline status in Firestore.
  Future<void> setPresence(bool isOnline) async {
    final uid = auth.currentUser?.uid;
    final p = profile;
    if (uid == null || p == null || !p.active || p.mustChangePassword) return;
    try {
      await firestore.collection('users').doc(uid).update({
        'isOnline': isOnline,
        'lastSeenAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      // Non-blocking
    }
  }

  bool _isFunctionsUnavailable(FirebaseFunctionsException e) {
    final code = e.code.toLowerCase();
    return code == 'not-found' ||
        code == 'unimplemented' ||
        code == 'unavailable' ||
        code == 'internal';
  }

  Future<void> _connectActiveProfile(User user, UserProfile loadedProfile) async {
    profile = loadedProfile;
    viewingLoginWhilePending = false;
    if (profile!.mustChangePassword) return;

    await setPresence(true);
    _startHeartbeat();

    final repository = EmployeeWorkspaceRepository(
      firestore: firestore,
      uid: user.uid,
      nip: profile!.nip,
    );
    final loaded = await AppStore.connect(prefs, repository);
    loaded.currentUser = profile;

    if (_disposed) {
      loaded.dispose();
      return;
    }
    store = loaded;
  }

  Future<void> login(String nip, String password) async {
    if (busy) return;
    busy = true;
    error = null;
    notice = null;
    _notify();
    try {
      final cleanNip = nip.trim();
      if (!validNip(cleanNip)) {
        throw const StorageException(
          'NIP harus terdiri dari tepat 18 digit angka.',
        );
      }

      UserCredential credential;
      try {
        credential = await auth.signInWithEmailAndPassword(
          email: nipEmail(cleanNip),
          password: password,
        );
      } on FirebaseAuthException catch (e) {
        if (e.code == 'invalid-credential' ||
            e.code == 'user-not-found' ||
            e.code == 'invalid-email') {
          credential = await auth.signInWithEmailAndPassword(
            email: '$cleanNip@kpu.go.id',
            password: password,
          );
        } else {
          rethrow;
        }
      }

      final user = credential.user;
      if (user == null) {
        throw const StorageException('Login gagal. Silakan coba kembali.');
      }
      await user.getIdTokenResult(true);

      final document = await firestore
          .collection('users')
          .doc(user.uid)
          .get(const GetOptions(source: Source.server));
      final data = document.data();
      if (data == null) {
        throw const StorageException(
          'Profil akun tidak ditemukan. Hubungi Administrator Sekretariat KPU Sulut.',
        );
      }
      data['uid'] = user.uid;
      final loadedProfile = UserProfile.fromJson(data);

      if (loadedProfile.isPendingVerification ||
          loadedProfile.isRejectedVerification) {
        profile = loadedProfile;
        viewingLoginWhilePending = false;
        return;
      }

      if (!loadedProfile.active) {
        throw const StorageException(
          'Akun belum aktif atau dinonaktifkan. Hubungi Administrator Sekretariat KPU Sulut.',
        );
      }

      await _connectActiveProfile(user, loadedProfile);
    } on FirebaseAuthException catch (e) {
      profile = null;
      viewingLoginWhilePending = false;
      error = switch (e.code) {
        'invalid-credential' ||
        'wrong-password' ||
        'user-not-found' => 'NIP atau kata sandi salah.',
        'invalid-email' => 'Format NIP tidak valid.',
        'user-disabled' =>
          'Akun dinonaktifkan. Hubungi Administrator Sekretariat.',
        'too-many-requests' =>
          'Terlalu banyak percobaan gagal. Coba beberapa menit lagi.',
        'network-request-failed' =>
          'Tidak ada koneksi internet. Periksa jaringan Anda.',
        _ => 'Gagal masuk (${e.code}).',
      };
      try {
        await auth.signOut();
      } catch (_) {}
    } catch (e) {
      profile = null;
      viewingLoginWhilePending = false;
      error = e.toString().replaceFirst('Exception: ', '');
      try {
        await auth.signOut();
      } catch (_) {}
    } finally {
      busy = false;
      _notify();
    }
  }

  /// Self-registration flow: registers a new employee account with status 'pending'
  /// awaiting administrator verification in Direktori Pegawai.
  Future<bool> signUp({
    required String nip,
    required String name,
    required String password,
    required JobRole role,
    String? departmentId,
    String? subdepartmentId,
    String? positionLabel,
  }) async {
    if (busy) return false;
    busy = true;
    error = null;
    notice = null;
    _notify();
    try {
      final cleanNip = nip.trim();
      final cleanName = name.trim();
      final cleanPosition =
          (positionLabel != null && positionLabel.trim().isNotEmpty)
          ? positionLabel.trim()
          : role.label;

      if (!validNip(cleanNip)) {
        throw const StorageException(
          'NIP harus terdiri dari tepat 18 digit angka.',
        );
      }
      if (cleanName.length < 2 || cleanName.length > 150) {
        throw const StorageException('Nama lengkap minimal 2 karakter.');
      }
      if (password.length < 6 || password.length > 128) {
        throw const StorageException('Kata sandi minimal 6 karakter.');
      }

      final normalizedDept = role.requiresDepartment ? departmentId : null;
      final normalizedSub =
          role.requiresSubdepartment ? subdepartmentId : null;
      if (role.requiresDepartment &&
          (normalizedDept == null || normalizedDept.isEmpty)) {
        throw const StorageException('Silakan pilih Bagian penugasan.');
      }
      if (role.requiresSubdepartment &&
          (normalizedSub == null || normalizedSub.isEmpty)) {
        throw const StorageException('Silakan pilih Subbagian penugasan.');
      }

      bool registeredViaFunction = false;
      try {
        await FirebaseFunctions.instanceFor(region: 'asia-southeast2')
            .httpsCallable('registerEmployee')
            .call(<String, dynamic>{
              'nip': cleanNip,
              'name': cleanName,
              'password': password,
              'role': role.id,
              'departmentId': normalizedDept,
              'subdepartmentId': normalizedSub,
              'positionLabel': cleanPosition,
            });
        registeredViaFunction = true;
      } on FirebaseFunctionsException catch (e) {
        if (!_isFunctionsUnavailable(e)) {
          throw StorageException(
            e.message ?? 'Pendaftaran belum berhasil (${e.code}).',
          );
        }
      }

      User user;
      if (registeredViaFunction) {
        final cred = await auth.signInWithEmailAndPassword(
          email: nipEmail(cleanNip),
          password: password,
        );
        user = cred.user!;
      } else {
        final cred = await auth.createUserWithEmailAndPassword(
          email: nipEmail(cleanNip),
          password: password,
        );
        user = cred.user!;
        await user.updateDisplayName(cleanName);
        try {
          await firestore.collection('users').doc(user.uid).set({
            'uid': user.uid,
            'nip': cleanNip,
            'name': cleanName,
            'role': role.id,
            'departmentId': normalizedDept,
            'subdepartmentId': normalizedSub,
            'positionLabel': cleanPosition,
            'isAdmin': false,
            'active': false,
            'approvalStatus': 'pending',
            'mustChangePassword': false,
            'hasPin': false,
            'isOnline': false,
            'createdAt': FieldValue.serverTimestamp(),
          });
        } catch (_) {
          await user.delete().catchError((_) {});
          rethrow;
        }
      }

      profile = UserProfile(
        uid: user.uid,
        nip: cleanNip,
        name: cleanName,
        role: role,
        departmentId: normalizedDept,
        subdepartmentId: normalizedSub,
        positionLabel: cleanPosition,
        isAdmin: false,
        active: false,
        mustChangePassword: false,
        hasPin: false,
        isOnline: false,
        approvalStatus: 'pending',
      );
      viewingLoginWhilePending = false;
      notice =
          'Pendaftaran berhasil dikirim! Menunggu verifikasi dari Administrator Sekretariat KPU Sulut.';
      return true;
    } on FirebaseAuthException catch (e) {
      error = switch (e.code) {
        'email-already-in-use' =>
          'NIP sudah terdaftar. Silakan masuk atau hubungi Administrator.',
        'weak-password' => 'Kata sandi terlalu lemah. Gunakan minimal 6 karakter.',
        'network-request-failed' =>
          'Tidak ada koneksi internet. Periksa jaringan Anda.',
        _ => 'Gagal mendaftar (${e.code}).',
      };
      return false;
    } catch (e) {
      error = e.toString().replaceFirst('Exception: ', '');
      return false;
    } finally {
      busy = false;
      _notify();
    }
  }

  /// Re-checks Firestore to see if Administrator has accepted or rejected the pending signup.
  Future<void> checkVerificationStatus() async {
    final user = auth.currentUser;
    if (busy || user == null) return;
    busy = true;
    error = null;
    notice = null;
    _notify();
    try {
      await user.getIdTokenResult(true);
      final doc = await firestore
          .collection('users')
          .doc(user.uid)
          .get(const GetOptions(source: Source.server));
      final data = doc.data();
      if (data == null) {
        throw const StorageException('Data pendaftaran tidak ditemukan.');
      }
      data['uid'] = user.uid;
      final refreshed = UserProfile.fromJson(data);

      if (refreshed.isPendingVerification) {
        profile = refreshed;
        notice =
            'Status masih menunggu verifikasi Admin. Silakan coba beberapa saat lagi.';
        return;
      }
      if (refreshed.isRejectedVerification) {
        profile = refreshed;
        return;
      }
      if (!refreshed.active) {
        profile = refreshed;
        error = 'Akun belum diaktifkan oleh Administrator.';
        return;
      }

      await _connectActiveProfile(user, refreshed);
    } catch (e) {
      error = e.toString().replaceFirst('Exception: ', '');
    } finally {
      busy = false;
      _notify();
    }
  }

  /// Securely hashes and stores the employee's initial 6-digit PIN via Cloud Function
  /// with automatic fallback to the Next.js server API when Cloud Functions are unavailable.
  Future<void> createInitialPin(String pin) async {
    if (busy || profile == null) return;
    busy = true;
    error = null;
    _notify();
    try {
      final cleanPin = pin.trim();
      if (!RegExp(r'^\d{6}$').hasMatch(cleanPin)) {
        throw const StorageException(
          'PIN harus terdiri dari tepat 6 digit angka.',
        );
      }
      try {
        await FirebaseFunctions.instanceFor(region: 'asia-southeast2')
            .httpsCallable('setAttendancePin')
            .call({'newPin': cleanPin});
      } on FirebaseFunctionsException catch (e) {
        if (!_isFunctionsUnavailable(e)) {
          throw StorageException(e.message ?? 'Gagal menyimpan PIN presensi.');
        }
        await BackendApiClient.postJson('/api/employee/account', {
          'action': 'setPin',
          'newPin': cleanPin,
        });
      }

      profile = profile!.copyWith(hasPin: true);
      if (store != null) {
        store!.currentUser = profile;
        await store!.refresh();
      }
    } catch (e) {
      error = e.toString().replaceFirst('Exception: ', '');
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<void> changeInitialPassword(String password) async {
    if (busy) return;
    busy = true;
    error = null;
    _notify();
    try {
      try {
        await FirebaseFunctions.instanceFor(region: 'asia-southeast2')
            .httpsCallable('completeInitialPasswordChange')
            .call({'password': password});
      } on FirebaseFunctionsException catch (e) {
        if (!_isFunctionsUnavailable(e)) {
          throw StorageException(
            e.message ?? 'Perubahan kata sandi belum berhasil.',
          );
        }
        await BackendApiClient.postJson('/api/employee/account', {
          'action': 'completeInitialPasswordChange',
          'password': password,
        });
      }
      _stopHeartbeat();
      await auth.signOut();
      profile = null;
      viewingLoginWhilePending = false;
      notice =
          'Kata sandi berhasil diperbarui. Silakan masuk kembali menggunakan NIP dan kata sandi baru Anda.';
    } catch (e) {
      error = e.toString().replaceFirst('Exception: ', '');
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<void> logout() async {
    if (busy) return;
    busy = true;
    try {
      _stopHeartbeat();
      await setPresence(false);
      await auth.signOut();
      _clearStore();
      profile = null;
      viewingLoginWhilePending = false;
      error = null;
      notice = null;
    } catch (_) {
      error = 'Tidak dapat mengakhiri sesi. Coba lagi.';
    } finally {
      busy = false;
      _notify();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _stopHeartbeat();
    _subscription.cancel();
    store?.dispose();
    super.dispose();
  }
}
