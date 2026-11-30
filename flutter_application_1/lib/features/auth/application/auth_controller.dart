import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import '../../../core/firebase/backend_api_client.dart';
import '../../../core/firebase/employee_workspace_repository.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/utils/date_time.dart';
import '../../leave/domain/leave_request.dart';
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

  static const String _cachedProfileKey = 'kpu_session_profile_v1';
  static const String _cachedUidKey = 'kpu_session_uid_v1';

  AuthController({
    required this.prefs,
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
  }) : auth = auth ?? FirebaseAuth.instance,
       firestore = firestore ?? FirebaseFirestore.instance {
    _subscription = this.auth.authStateChanges().listen((user) {
      if (user == null) {
        if (store != null || profile != null) {
          _stopHeartbeat();
          _clearStore();
          unawaited(_clearCachedSession());
          profile = null;
          viewingLoginWhilePending = false;
          if (!busy) error = 'Sesi berakhir. Silakan masuk kembali.';
          _notify();
        }
      } else if (store == null &&
          profile == null &&
          !busy &&
          !_restoringInProgress) {
        unawaited(_restoreSessionIfAny(explicitUser: user));
      }
    });
    unawaited(_restoreSessionIfAny());
  }

  late final StreamSubscription<User?> _subscription;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _leaveSubscription;
  Timer? _presenceTimer;
  AppStore? store;
  UserProfile? profile;
  bool viewingLoginWhilePending = false;
  bool restoringSession = true;
  bool _restoringInProgress = false;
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

  Future<void> _saveCachedSession(UserProfile p) async {
    try {
      await prefs.setString(_cachedUidKey, p.uid);
      await prefs.setString(_cachedProfileKey, jsonEncode(p.toJson()));
    } catch (_) {}
  }

  Future<void> _clearCachedSession() async {
    try {
      final cachedUid = prefs.getString(_cachedUidKey);
      if (cachedUid != null && cachedUid.isNotEmpty) {
        await prefs.remove('kpu_workspace_cache_$cachedUid');
      }
      await prefs.remove(_cachedUidKey);
      await prefs.remove(_cachedProfileKey);
    } catch (_) {}
  }

  UserProfile? _loadCachedProfile(String uid) {
    final cachedUid = prefs.getString(_cachedUidKey);
    final raw = prefs.getString(_cachedProfileKey);
    if (cachedUid != uid || raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        decoded['uid'] = uid;
        return UserProfile.fromJson(decoded);
      }
    } catch (_) {}
    return null;
  }

  bool _isRevokedAuthError(FirebaseAuthException e) {
    final code = e.code.toLowerCase();
    return code == 'user-disabled' ||
        code == 'user-not-found' ||
        code == 'user-token-expired' ||
        code == 'invalid-user-token' ||
        code == 'requires-recent-login' ||
        code == 'user-mismatch';
  }

  /// Automatically restores an existing persisted Firebase Auth session on cold start
  /// so employees stay signed in after closing and reopening the APK.
  Future<void> _restoreSessionIfAny({User? explicitUser}) async {
    if (_restoringInProgress || busy || _disposed) return;
    if (store != null && profile != null) {
      if (restoringSession) {
        restoringSession = false;
        _notify();
      }
      return;
    }

    _restoringInProgress = true;
    restoringSession = true;
    _notify();

    try {
      User? user = explicitUser ?? auth.currentUser;
      if (user == null) {
        try {
          user = await auth
              .authStateChanges()
              .first
              .timeout(const Duration(seconds: 2));
        } catch (_) {
          user = auth.currentUser;
        }
      }
      if (_disposed || busy) return;
      if (user == null) {
        await _clearCachedSession();
        return;
      }

      // Verify session token with server when online; tolerate transient offline launch.
      try {
        await user.getIdTokenResult(true).timeout(const Duration(seconds: 10));
      } on FirebaseAuthException catch (e) {
        if (_isRevokedAuthError(e)) {
          await auth.signOut().catchError((_) {});
          await _clearCachedSession();
          error = 'Sesi berakhir atau akun dinonaktifkan. Silakan masuk kembali.';
          return;
        }
      } catch (_) {
        // Offline / slow network: continue using cached Firestore/SharedPreferences session.
      }
      if (_disposed || busy) return;

      UserProfile? restored;
      var serverConfirmedMissing = false;
      try {
        final doc = await firestore
            .collection('users')
            .doc(user.uid)
            .get(const GetOptions(source: Source.server))
            .timeout(const Duration(seconds: 10));
        final data = doc.data();
        if (data == null) {
          serverConfirmedMissing = true;
        } else {
          data['uid'] = user.uid;
          restored = UserProfile.fromJson(data);
        }
      } catch (_) {
        // Server unreachable -> try Firestore local cache, then SharedPreferences cache.
        try {
          final cachedDoc = await firestore
              .collection('users')
              .doc(user.uid)
              .get(const GetOptions(source: Source.cache));
          final data = cachedDoc.data();
          if (data != null) {
            data['uid'] = user.uid;
            restored = UserProfile.fromJson(data);
          }
        } catch (_) {}
        restored ??= _loadCachedProfile(user.uid);
      }
      if (_disposed || busy) return;

      if (serverConfirmedMissing || restored == null) {
        if (serverConfirmedMissing) {
          await auth.signOut().catchError((_) {});
          await _clearCachedSession();
          error =
              'Profil akun tidak ditemukan. Hubungi Administrator Sekretariat KPU Sulut.';
        }
        return;
      }

      if (restored.isPendingVerification || restored.isRejectedVerification) {
        profile = restored;
        viewingLoginWhilePending = true;
        await _saveCachedSession(restored);
        return;
      }

      if (!restored.active) {
        await auth.signOut().catchError((_) {});
        await _clearCachedSession();
        profile = null;
        error =
            'Akun belum aktif atau dinonaktifkan. Hubungi Administrator Sekretariat KPU Sulut.';
        return;
      }

      await _connectActiveProfile(
        user,
        restored,
        allowOfflineFallback: true,
      );
    } catch (_) {
      // Non-blocking startup fallback: keep app responsive.
    } finally {
      _restoringInProgress = false;
      restoringSession = false;
      _notify();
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
    _leaveSubscription?.cancel();
    _leaveSubscription = null;
  }

  /// Watches the employee's `requests` documents in real time so any admin approval or rejection
  /// triggers an immediate push notification and updates the in-app leave list.
  void _startLeaveStatusListener(String uid) {
    _leaveSubscription?.cancel();
    final cacheKey = 'kpu_leave_status_cache_$uid';
    final rawCache = prefs.getString(cacheKey);
    final knownStatuses = <String, String>{};
    var hasBaselineCache = false;
    if (rawCache != null && rawCache.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawCache);
        if (decoded is Map) {
          hasBaselineCache = true;
          for (final entry in decoded.entries) {
            knownStatuses[entry.key.toString()] = entry.value.toString();
          }
        }
      } catch (_) {}
    }

    _leaveSubscription = firestore
        .collection('requests')
        .where('uid', isEqualTo: uid)
        .snapshots()
        .listen(
          (snap) async {
            if (_disposed) return;
            final updatedRequests = <LeaveRequest>[];
            var cacheChanged = false;
            final notifyEnabled = NotificationService.instance.isEnabled(prefs);

            for (final doc in snap.docs) {
              final data = doc.data();
              final req = LeaveRequest.fromJson(data, docId: doc.id);
              updatedRequests.add(req);

              final prevStatus = knownStatuses[doc.id];
              final isDecided =
                  req.status == 'Disetujui' || req.status == 'Ditolak';

              if (hasBaselineCache &&
                  notifyEnabled &&
                  isDecided &&
                  prevStatus != req.status) {
                final range = req.endDate != req.startDate &&
                        req.endDate.isNotEmpty
                    ? '${formatShortDateKey(req.startDate)} – ${formatShortDateKey(req.endDate)}'
                    : formatShortDateKey(req.startDate);
                unawaited(
                  NotificationService.instance.showLeaveStatusNotification(
                    requestId: doc.id,
                    type: req.type,
                    status: req.status,
                    dateRange: range,
                    reviewNote: req.reviewNote,
                  ),
                );
              }

              if (prevStatus != req.status) {
                knownStatuses[doc.id] = req.status;
                cacheChanged = true;
              }
            }

            if (!hasBaselineCache) {
              hasBaselineCache = true;
              cacheChanged = true;
            }
            if (cacheChanged) {
              unawaited(prefs.setString(cacheKey, jsonEncode(knownStatuses)));
            }

            if (store != null && !_disposed) {
              updatedRequests.sort((a, b) => b.startDate.compareTo(a.startDate));
              store!.replaceRequests(updatedRequests);
            }
          },
          onError: (_) {
            // Non-blocking listener error
          },
        );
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

  Future<void> _connectActiveProfile(
    User user,
    UserProfile loadedProfile, {
    bool allowOfflineFallback = false,
  }) async {
    profile = loadedProfile;
    viewingLoginWhilePending = false;
    await _saveCachedSession(loadedProfile);
    if (profile!.mustChangePassword) return;

    unawaited(setPresence(true));
    _startHeartbeat();

    final repository = EmployeeWorkspaceRepository(
      firestore: firestore,
      uid: user.uid,
      nip: profile!.nip,
    );
    final loaded = await AppStore.connect(
      prefs,
      repository,
      initialUser: profile,
      allowOfflineFallback: allowOfflineFallback,
    );

    if (_disposed) {
      loaded.dispose();
      return;
    }
    store = loaded;
    _startLeaveStatusListener(user.uid);
    unawaited(NotificationService.instance.syncDailyReminders(prefs));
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
      await _saveCachedSession(profile!);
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
      await _clearCachedSession();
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
      await _clearCachedSession();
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
