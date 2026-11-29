import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../../../../core/theme/colors.dart';

/// Calculates initial compass bearing (0..360 degrees, 0 = North, 90 = East)
/// from `(fromLat, fromLng)` toward `(toLat, toLng)`.
double calculateBearingDegrees(
  double fromLat,
  double fromLng,
  double toLat,
  double toLng,
) {
  final phi1 = fromLat * math.pi / 180.0;
  final phi2 = toLat * math.pi / 180.0;
  final dLambda = (toLng - fromLng) * math.pi / 180.0;
  final y = math.sin(dLambda) * math.cos(phi2);
  final x =
      math.cos(phi1) * math.sin(phi2) -
      math.sin(phi1) * math.cos(phi2) * math.cos(dLambda);
  final theta = math.atan2(y, x);
  return ((theta * 180.0 / math.pi) + 360.0) % 360.0;
}

/// Converts a compass bearing (0..360 deg) into an Indonesian 8-point direction label.
String compassDirectionId(double bearingDegrees) {
  const directions = [
    'Utara',
    'Timur Laut',
    'Timur',
    'Tenggara',
    'Selatan',
    'Barat Daya',
    'Barat',
    'Barat Laut',
  ];
  final normalized = ((bearingDegrees % 360) + 360) % 360;
  final index = ((normalized + 22.5) ~/ 45) % 8;
  return directions[index];
}

/// Generates a clear directional guidance string when an employee is outside the geofence.
String buildMovementHint({
  required double distanceMeters,
  required double radiusMeters,
  required double bearingDegrees,
  bool verified = true,
}) {
  if (verified && distanceMeters <= radiusMeters) {
    return 'Anda berada di dalam radius kantor KPU (${distanceMeters.round()} m / batas ${radiusMeters.round()} m).';
  }
  if (!verified && distanceMeters <= radiusMeters) {
    return 'Sinyal GPS belum cukup stabil. Geser ke area terbuka di sekitar kantor KPU lalu cek ulang.';
  }
  final extra = (distanceMeters - radiusMeters).ceil();
  final dir = compassDirectionId(bearingDegrees);
  return 'Bergeser sekitar $extra m ke arah $dir menuju titik kantor KPU.';
}

/// Visual mini map showing the KPU Sulut office marker, geofence radius circle,
/// employee's live GPS dot, dashed guide line, and directional compass hint.
class OfficeGeofenceMap extends StatefulWidget {
  final double officeLat;
  final double officeLng;
  final double radiusMeters;
  final double? userLat;
  final double? userLng;
  final double? distanceMeters;
  final double? accuracyMeters;
  final bool? verified;
  final double height;
  final bool interactive;

  const OfficeGeofenceMap({
    super.key,
    required this.officeLat,
    required this.officeLng,
    required this.radiusMeters,
    this.userLat,
    this.userLng,
    this.distanceMeters,
    this.accuracyMeters,
    this.verified,
    this.height = 190,
    this.interactive = true,
  });

  @override
  State<OfficeGeofenceMap> createState() => _OfficeGeofenceMapState();
}

class _OfficeGeofenceMapState extends State<OfficeGeofenceMap> {
  final MapController _mapController = MapController();

  bool get _isFlutterTest =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  LatLng get _officePoint => LatLng(widget.officeLat, widget.officeLng);

  LatLng? get _userPoint => (widget.userLat != null && widget.userLng != null)
      ? LatLng(widget.userLat!, widget.userLng!)
      : null;

  LatLng _computeCenter() {
    final user = _userPoint;
    if (user == null) return _officePoint;
    return LatLng(
      (_officePoint.latitude + user.latitude) / 2.0,
      (_officePoint.longitude + user.longitude) / 2.0,
    );
  }

  double _computeZoom() {
    final spanMeters = math.max(
      widget.radiusMeters * 2.2,
      (widget.distanceMeters ?? 0) * 1.6 + widget.radiusMeters,
    );
    if (spanMeters <= 160) return 17.2;
    if (spanMeters <= 320) return 16.4;
    if (spanMeters <= 650) return 15.5;
    if (spanMeters <= 1400) return 14.5;
    if (spanMeters <= 3000) return 13.4;
    return 12.2;
  }

  @override
  void didUpdateWidget(covariant OfficeGeofenceMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userLat != widget.userLat ||
        oldWidget.userLng != widget.userLng ||
        oldWidget.officeLat != widget.officeLat ||
        oldWidget.officeLng != widget.officeLng ||
        oldWidget.radiusMeters != widget.radiusMeters) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        try {
          _mapController.move(_computeCenter(), _computeZoom());
        } catch (_) {}
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = _userPoint;
    final isInside = widget.verified == true;
    final isOutside = widget.verified == false && user != null;
    final circleColor = isInside
        ? success
        : isOutside
        ? kpuRed
        : navy;
    final bearing = user != null
        ? calculateBearingDegrees(
            user.latitude,
            user.longitude,
            widget.officeLat,
            widget.officeLng,
          )
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: widget.height,
          decoration: BoxDecoration(
            color: const Color(0xFFE8EEF5),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: line),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              FlutterMap(
                mapController: _mapController,
                options: MapOptions(
                  initialCenter: _computeCenter(),
                  initialZoom: _computeZoom(),
                  minZoom: 11,
                  maxZoom: 19,
                  interactionOptions: InteractionOptions(
                    flags: widget.interactive
                        ? InteractiveFlag.all & ~InteractiveFlag.rotate
                        : InteractiveFlag.none,
                  ),
                ),
                children: [
                  if (!_isFlutterTest)
                    TileLayer(
                      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.example.flutter_application_1',
                    ),
                  CircleLayer(
                    circles: [
                      CircleMarker(
                        point: _officePoint,
                        radius: widget.radiusMeters,
                        useRadiusInMeter: true,
                        color: circleColor.withValues(alpha: 0.16),
                        borderColor: circleColor.withValues(alpha: 0.85),
                        borderStrokeWidth: 2,
                      ),
                      if (user != null &&
                          widget.accuracyMeters != null &&
                          widget.accuracyMeters! > 0)
                        CircleMarker(
                          point: user,
                          radius: widget.accuracyMeters!.clamp(6.0, 120.0),
                          useRadiusInMeter: true,
                          color: info.withValues(alpha: 0.14),
                          borderColor: info.withValues(alpha: 0.45),
                          borderStrokeWidth: 1,
                        ),
                    ],
                  ),
                  if (user != null && isOutside)
                    PolylineLayer(
                      polylines: [
                        Polyline(
                          points: [user, _officePoint],
                          color: kpuRed,
                          strokeWidth: 2.5,
                          pattern: StrokePattern.dashed(segments: const [6, 5]),
                        ),
                      ],
                    ),
                  MarkerLayer(
                    markers: [
                      // Office Marker
                      Marker(
                        point: _officePoint,
                        width: 40,
                        height: 40,
                        child: Tooltip(
                          message: 'Kantor KPU Sulut',
                          child: Container(
                            decoration: BoxDecoration(
                              color: kpuRed,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2.5),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x40000000),
                                  blurRadius: 6,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.apartment_rounded,
                              color: Colors.white,
                              size: 18,
                            ),
                          ),
                        ),
                      ),
                      // Employee Live GPS Marker
                      if (user != null)
                        Marker(
                          point: user,
                          width: 26,
                          height: 26,
                          child: Tooltip(
                            message: 'Posisi Anda',
                            child: Container(
                              decoration: BoxDecoration(
                                color: info,
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 3),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Color(0x40000000),
                                    blurRadius: 6,
                                    offset: Offset(0, 2),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),

              // Compact Re-center Button
              Positioned(
                top: 8,
                right: 8,
                child: Material(
                  color: Colors.white.withValues(alpha: 0.92),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                    side: const BorderSide(color: line),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () {
                      try {
                        _mapController.move(_computeCenter(), _computeZoom());
                      } catch (_) {}
                    },
                    child: const Padding(
                      padding: EdgeInsets.all(6),
                      child: Icon(
                        Icons.center_focus_strong_rounded,
                        size: 17,
                        color: navy,
                      ),
                    ),
                  ),
                ),
              ),

              // Map Legend Pill
              Positioned(
                left: 8,
                bottom: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: line),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _legendDot(kpuRed, 'KPU'),
                      const SizedBox(width: 8),
                      _legendDot(info, 'Anda'),
                      const SizedBox(width: 8),
                      Text(
                        'Radius ${widget.radiusMeters.round()}m',
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: navy,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

        // Directional Guidance Banner when user GPS is known
        if (user != null && widget.distanceMeters != null && bearing != null) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: isInside ? successBg : warningBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: isInside ? successBorder : warningBorder),
            ),
            child: Row(
              children: [
                if (isInside)
                  const Icon(Icons.verified_rounded, size: 17, color: success)
                else
                  Transform.rotate(
                    angle: bearing * math.pi / 180.0,
                    child: const Icon(
                      Icons.navigation_rounded,
                      size: 17,
                      color: warning,
                    ),
                  ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    buildMovementHint(
                      distanceMeters: widget.distanceMeters!,
                      radiusMeters: widget.radiusMeters,
                      bearingDegrees: bearing,
                      verified: isInside,
                    ),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: isInside ? success : warning,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _legendDot(Color color, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 4),
      Text(
        label,
        style: const TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: inkSecondary,
        ),
      ),
    ],
  );
}
