import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import '../../../../core/data/app_store.dart';
import '../../../../core/theme/colors.dart';
import '../../services/device_attendance_service.dart';
import 'office_geofence_map.dart';

enum _FlowStage {
  detectingLocation,
  locationFailed,
  authentication,
  authenticatingBiometric,
}

class AttendanceFlowResult {
  final bool verified;
  final String authMethod; // 'biometric' | 'pin'
  final String? pin;
  final double? latitude;
  final double? longitude;
  final double? accuracyMeters;
  final bool isMocked;
  final double distance;
  final double radius;

  const AttendanceFlowResult({
    required this.verified,
    required this.authMethod,
    this.pin,
    this.latitude,
    this.longitude,
    this.accuracyMeters,
    this.isMocked = false,
    required this.distance,
    required this.radius,
  });
}

class AttendanceFlowDialog extends StatefulWidget {
  final AppStore store;
  final bool isCheckOut;
  final bool isWfh;

  const AttendanceFlowDialog({
    super.key,
    required this.store,
    required this.isCheckOut,
    required this.isWfh,
  });

  @override
  State<AttendanceFlowDialog> createState() => _AttendanceFlowDialogState();
}

class _AttendanceFlowDialogState extends State<AttendanceFlowDialog> {
  _FlowStage _stage = _FlowStage.detectingLocation;
  GeolocationVerificationResult? _geoResult;
  final TextEditingController _pinController = TextEditingController();

  bool _biometricSupported = false;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    _checkBiometricSupport();
    if (widget.isWfh) {
      // WFH disables office radius verification and proceeds directly to Biometric/PIN.
      _geoResult = GeolocationVerificationResult(
        verified: true,
        distance: 0,
        radius: widget.store.radius > 0 ? widget.store.radius : 100.0,
      );
      _stage = _FlowStage.authentication;
    } else {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _startLocationDetection(),
      );
    }
  }

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  Future<void> _checkBiometricSupport() async {
    if (kIsWeb) return;
    final isMobile = defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    if (!isMobile) return;
    try {
      final auth = LocalAuthentication();
      final supported =
          await auth.canCheckBiometrics && await auth.isDeviceSupported();
      if (mounted) setState(() => _biometricSupported = supported);
    } catch (_) {}
  }

  Future<void> _startLocationDetection() async {
    setState(() {
      _stage = _FlowStage.detectingLocation;
      _geoResult = null;
      _errorMsg = null;
    });

    final result = await DeviceAttendanceService().verifyLocation(
      widget.store,
      wfh: widget.isWfh,
    );
    if (!mounted) return;

    setState(() {
      _geoResult = result;
      _stage = result.verified
          ? _FlowStage.authentication
          : _FlowStage.locationFailed;
    });
  }

  Future<void> _authenticateBiometric() async {
    setState(() {
      _stage = _FlowStage.authenticatingBiometric;
      _errorMsg = null;
    });
    try {
      final auth = LocalAuthentication();
      final didAuth = await auth.authenticate(
        localizedReason:
            'Verifikasi biometrik untuk mencatat ${widget.isCheckOut ? 'presensi keluar' : 'presensi masuk'} KPU Sulut',
        options: const AuthenticationOptions(
          biometricOnly: true,
          stickyAuth: true,
        ),
      );
      if (!mounted) return;
      if (didAuth) {
        _finish(authMethod: 'biometric');
      } else {
        setState(() {
          _stage = _FlowStage.authentication;
          _errorMsg =
              'Autentikasi biometrik dibatalkan. Silakan coba lagi atau gunakan PIN.';
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _stage = _FlowStage.authentication;
        _errorMsg = 'Biometrik tidak tersedia. Gunakan PIN 6 digit Anda.';
      });
    }
  }

  void _submitPin() {
    final entered = _pinController.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(entered)) {
      setState(() => _errorMsg = 'Masukkan 6 digit angka PIN presensi Anda.');
      return;
    }
    _finish(authMethod: 'pin', pin: entered);
  }

  void _finish({required String authMethod, String? pin}) {
    Navigator.of(context).pop(
      AttendanceFlowResult(
        verified: true,
        authMethod: authMethod,
        pin: pin,
        latitude: _geoResult?.latitude,
        longitude: _geoResult?.longitude,
        accuracyMeters: _geoResult?.accuracyMeters,
        isMocked: _geoResult?.isMocked ?? false,
        distance: _geoResult?.distance ?? 0,
        radius: _geoResult?.radius ?? widget.store.radius,
      ),
    );
  }

  int get _stepNumber => switch (_stage) {
    _FlowStage.detectingLocation || _FlowStage.locationFailed => 1,
    _FlowStage.authentication || _FlowStage.authenticatingBiometric => 2,
  };

  @override
  Widget build(BuildContext context) {
    final title = widget.isCheckOut ? 'Presensi Keluar' : 'Presensi Masuk';

    return Dialog(
      backgroundColor: surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Langkah $_stepNumber dari 2 • ${widget.isWfh ? 'Mode WFH' : 'Mode WFO'}',
                          style: const TextStyle(fontSize: 12, color: muted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Tutup',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, color: muted),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // 2-Segment Step Bar
              Row(
                children: [1, 2].map((idx) {
                  final active = _stepNumber >= idx;
                  return Expanded(
                    child: Container(
                      height: 4,
                      margin: EdgeInsets.only(right: idx < 2 ? 6 : 0),
                      decoration: BoxDecoration(
                        color: active ? navy : line,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 22),

              // STEP 1: LOCATION GEOFENCING
              if (_stage == _FlowStage.detectingLocation) ...[
                const Center(
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: CircularProgressIndicator(strokeWidth: 3, color: navy),
                  ),
                ),
                const SizedBox(height: 18),
                const Text(
                  'Memverifikasi Lokasi GPS...',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  widget.isWfh
                      ? 'Mode WFH aktif sesuai jadwal subbagian Anda.'
                      : 'Memeriksa koordinat akurasi tinggi dan radius kantor KPU Sulut.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12.5, color: muted),
                ),
              ] else if (_stage == _FlowStage.locationFailed) ...[
                Center(
                  child: Container(
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(
                      color: dangerBg,
                      shape: BoxShape.circle,
                      border: Border.all(color: dangerBorder),
                    ),
                    child: const Icon(
                      Icons.location_off_rounded,
                      color: danger,
                      size: 28,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Verifikasi Lokasi Gagal',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: danger,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: dangerBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: dangerBorder),
                  ),
                  child: Text(
                    _geoResult?.errorMessage ??
                        'Posisi berada di luar radius geofencing kantor.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12.5, color: danger),
                  ),
                ),
                if (widget.store.latitude != null &&
                    widget.store.longitude != null) ...[
                  const SizedBox(height: 12),
                  OfficeGeofenceMap(
                    officeLat: widget.store.latitude!,
                    officeLng: widget.store.longitude!,
                    radiusMeters:
                        widget.store.radius > 0 ? widget.store.radius : 100.0,
                    userLat: _geoResult?.latitude,
                    userLng: _geoResult?.longitude,
                    distanceMeters: _geoResult?.distance,
                    accuracyMeters: _geoResult?.accuracyMeters,
                    verified: false,
                    height: 175,
                  ),
                ],
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Batal'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _startLocationDetection,
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('Coba Lagi'),
                      ),
                    ),
                  ],
                ),
              ] else ...[
                // STEP 2: AUTHENTICATION (Biometric + Server-Verified PIN)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: successBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: successBorder),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.check_circle_rounded,
                        color: success,
                        size: 16,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          widget.isWfh
                              ? 'Mode WFH aktif • Validasi radius kantor dinonaktifkan'
                              : 'Dalam radius kantor (${_geoResult?.distance.round() ?? 0} m / maks ${_geoResult?.radius.round() ?? 100} m)',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: success,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                const Text(
                  'Verifikasi Identitas',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Gunakan biometrik perangkat atau masukkan 6 digit PIN presensi Anda.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: muted),
                ),
                const SizedBox(height: 16),

                if (_biometricSupported) ...[
                  InkWell(
                    onTap: _stage == _FlowStage.authenticatingBiometric
                        ? null
                        : _authenticateBiometric,
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 16,
                        horizontal: 16,
                      ),
                      decoration: BoxDecoration(
                        color: canvas,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: line),
                      ),
                      child: Column(
                        children: [
                          Icon(
                            Icons.fingerprint_rounded,
                            size: 42,
                            color: _stage == _FlowStage.authenticatingBiometric
                                ? success
                                : navy,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _stage == _FlowStage.authenticatingBiometric
                                ? 'Memverifikasi biometrik...'
                                : 'Gunakan Sidik Jari / Face ID',
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Row(
                    children: [
                      Expanded(child: Divider()),
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 10),
                        child: Text(
                          'atau masukkan PIN',
                          style: TextStyle(fontSize: 11.5, color: muted),
                        ),
                      ),
                      Expanded(child: Divider()),
                    ],
                  ),
                  const SizedBox(height: 14),
                ],

                TextField(
                  controller: _pinController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  obscureText: true,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 22,
                    letterSpacing: 8,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                  decoration: const InputDecoration(
                    hintText: '••••••',
                    labelText: 'PIN Presensi (6 Digit)',
                  ),
                  onSubmitted: (_) => _submitPin(),
                ),

                if (_errorMsg != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _errorMsg!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12,
                      color: danger,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],

                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Batal'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: _submitPin,
                        child: const Text('Kirim Presensi'),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
