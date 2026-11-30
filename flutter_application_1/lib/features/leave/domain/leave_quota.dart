import '../../../core/utils/date_time.dart';
import 'leave_request.dart';

/// Annual leave quota tracker based on Indonesian ASN policy (12 days / calendar year).
class AnnualLeaveQuota {
  static const int defaultAnnualQuota = 12;

  final int year;
  final int totalDays;
  final int usedDays;
  final int pendingDays;

  const AnnualLeaveQuota({
    required this.year,
    required this.totalDays,
    required this.usedDays,
    required this.pendingDays,
  });

  /// Remaining annual leave days after approved requests.
  int get remainingDays => (totalDays - usedDays).clamp(0, totalDays);

  /// Remaining days available to request after accounting for pending submissions.
  int get availableAfterPending =>
      (totalDays - usedDays - pendingDays).clamp(0, totalDays);

  /// Fraction of quota already approved/used (0.0 to 1.0).
  double get usageRatio =>
      totalDays <= 0 ? 0.0 : (usedDays / totalDays).clamp(0.0, 1.0);

  factory AnnualLeaveQuota.compute(
    Iterable<LeaveRequest> requests, {
    int? year,
    int totalDays = defaultAnnualQuota,
  }) {
    final targetYear = year ?? witaNow().year;
    var used = 0;
    var pending = 0;

    for (final req in requests) {
      if (req.type != 'Cuti Tahunan') continue;
      final reqYear = _parseYear(req.startDate);
      if (reqYear != targetYear) continue;
      final days = req.daysCount > 0 ? req.daysCount : 1;
      if (req.status == 'Disetujui') {
        used += days;
      } else if (req.status == 'Menunggu') {
        pending += days;
      }
    }

    return AnnualLeaveQuota(
      year: targetYear,
      totalDays: totalDays,
      usedDays: used,
      pendingDays: pending,
    );
  }

  static int? _parseYear(String rawDate) {
    final trimmed = rawDate.trim();
    if (trimmed.length < 4) return null;
    return int.tryParse(trimmed.substring(0, 4));
  }
}

/// Returns an existing non-rejected leave request whose date range overlaps
/// inclusively with [startKey..endKey] (YYYY-MM-DD), or null if none conflicts.
/// Requests with status `'Ditolak'` do not block re-submission.
LeaveRequest? findOverlappingLeaveRequest(
  Iterable<LeaveRequest> existing, {
  required String startKey,
  required String endKey,
}) {
  final cleanStart = startKey.trim();
  final cleanEnd = endKey.trim().isNotEmpty ? endKey.trim() : cleanStart;
  if (cleanStart.isEmpty) return null;

  for (final req in existing) {
    if (req.status == 'Ditolak') continue;
    final reqStart = req.startDate.trim();
    final reqEnd =
        req.endDate.trim().isNotEmpty ? req.endDate.trim() : reqStart;
    if (reqStart.isEmpty) continue;
    if (cleanStart.compareTo(reqEnd) <= 0 &&
        cleanEnd.compareTo(reqStart) >= 0) {
      return req;
    }
  }
  return null;
}
