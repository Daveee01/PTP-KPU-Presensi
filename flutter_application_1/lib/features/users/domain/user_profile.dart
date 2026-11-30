import 'organization.dart';

class UserProfile {
  final String uid, nip, name;
  final String? departmentId;
  final String? subdepartmentId;
  final String? positionLabel;
  final String? wfhGroup; // 'A' | 'B' | null (default subbagian)
  final JobRole role;
  final bool isAdmin, active, mustChangePassword, hasPin, isOnline;
  final String approvalStatus; // 'approved' | 'pending' | 'rejected'
  final String? rejectionReason;

  const UserProfile({
    required this.uid,
    required this.nip,
    required this.name,
    required this.role,
    this.departmentId,
    this.subdepartmentId,
    this.positionLabel,
    this.wfhGroup,
    this.isAdmin = false,
    this.active = true,
    this.mustChangePassword = true,
    this.hasPin = false,
    this.isOnline = false,
    this.approvalStatus = 'approved',
    this.rejectionReason,
  });

  bool get mustCreatePin => !hasPin;
  bool get isPendingVerification => approvalStatus == 'pending';
  bool get isRejectedVerification => approvalStatus == 'rejected';

  factory UserProfile.fromJson(Map<String, dynamic> data) {
    final parsedRole = data['role'] != null
        ? JobRole.parse(data['role'].toString())
        : JobRole.staff;
    final deptRaw = data['departmentId']?.toString();
    final deptId = (parsedRole.requiresDepartment &&
            deptRaw != null &&
            deptRaw.trim().isNotEmpty)
        ? deptRaw.trim()
        : null;
    final subdeptRaw = data['subdepartmentId']?.toString();
    final legacyPin = data['pin']?.toString();
    final hasPinVal =
        data['hasPin'] == true || (legacyPin != null && legacyPin.length == 6);
    final rawApproval = data['approvalStatus']?.toString();
    final approval = (rawApproval == 'pending' ||
            rawApproval == 'rejected' ||
            rawApproval == 'approved')
        ? rawApproval!
        : 'approved';

    final rawGroup = data['wfhGroup']?.toString().trim().toUpperCase();
    final parsedGroup =
        (parsedRole.requiresSubdepartment && (rawGroup == 'A' || rawGroup == 'B'))
        ? rawGroup
        : null;

    return UserProfile(
      uid: data['uid']?.toString() ?? '',
      nip: data['nip']?.toString() ?? '',
      name: data['name']?.toString() ?? data['nip']?.toString() ?? 'Pegawai',
      role: parsedRole,
      departmentId: deptId,
      subdepartmentId: (parsedRole.requiresSubdepartment &&
              subdeptRaw != null &&
              subdeptRaw.trim().isNotEmpty)
          ? subdeptRaw.trim()
          : null,
      positionLabel: data['positionLabel']?.toString(),
      wfhGroup: parsedGroup,
      isAdmin: data['isAdmin'] == true,
      active: data['active'] == true,
      mustChangePassword: data['mustChangePassword'] == true,
      hasPin: hasPinVal,
      isOnline: data['isOnline'] == true,
      approvalStatus: approval,
      rejectionReason: data['rejectionReason']?.toString(),
    );
  }

  Department? get department {
    if (!role.requiresDepartment ||
        departmentId == null ||
        departmentId!.isEmpty) {
      return null;
    }
    for (final d in departments) {
      if (d.id == departmentId) return d;
    }
    return null;
  }

  String? get subdepartmentName {
    final raw = subdepartmentId;
    if (raw == null || raw.isEmpty) return null;
    for (final d in departments) {
      for (final s in d.subdepartments) {
        if (s.id == raw) return s.name;
      }
    }
    return raw;
  }

  /// Resolves canonical subdepartment slug (e.g. 'keuangan') even for legacy docs
  /// that stored a human-readable unit string in `subdepartmentId`.
  String? get subdepartmentSlug {
    final raw = subdepartmentId;
    if (raw == null || raw.isEmpty) return null;
    for (final d in departments) {
      for (final s in d.subdepartments) {
        if (s.id == raw) return s.id;
      }
    }
    final lower = raw.toLowerCase();
    if (lower.contains('keuangan')) return 'keuangan';
    if (lower.contains('umum') || lower.contains('logistik')) {
      return 'umum_logistik';
    }
    if (lower.contains('teknis')) return 'teknis_pemilu';
    if (lower.contains('hukum')) return 'hukum';
    if (lower.contains('perencanaan') || lower.contains('data')) {
      return 'perencanaan_data';
    }
    if (lower.contains('partisipasi') ||
        lower.contains('humas') ||
        lower.contains('sdm')) {
      return 'partisipasi_humas_sdm';
    }
    return null;
  }

  String get unitName {
    if (positionLabel != null && positionLabel!.trim().isNotEmpty) {
      return positionLabel!.trim();
    }
    if (!role.requiresDepartment) {
      return role.label;
    }
    final sub = subdepartmentName;
    if (sub != null && sub.isNotEmpty) return sub;
    return department?.name ?? role.label;
  }

  Map<String, dynamic> toJson() => {
    'uid': uid,
    'nip': nip,
    'name': name,
    'role': role.id,
    'departmentId': departmentId,
    'subdepartmentId': subdepartmentId,
    'positionLabel': positionLabel,
    'wfhGroup': wfhGroup,
    'isAdmin': isAdmin,
    'active': active,
    'mustChangePassword': mustChangePassword,
    'hasPin': hasPin,
    'isOnline': isOnline,
    'approvalStatus': approvalStatus,
    'rejectionReason': rejectionReason,
  };

  UserProfile copyWith({
    String? nip,
    bool? hasPin,
    bool? mustChangePassword,
    String? name,
    String? wfhGroup,
    bool? active,
    bool? isOnline,
    String? approvalStatus,
    String? rejectionReason,
  }) => UserProfile(
    uid: uid,
    nip: nip ?? this.nip,
    name: name ?? this.name,
    role: role,
    departmentId: departmentId,
    subdepartmentId: subdepartmentId,
    positionLabel: positionLabel,
    wfhGroup: wfhGroup ?? this.wfhGroup,
    isAdmin: isAdmin,
    active: active ?? this.active,
    mustChangePassword: mustChangePassword ?? this.mustChangePassword,
    hasPin: hasPin ?? this.hasPin,
    isOnline: isOnline ?? this.isOnline,
    approvalStatus: approvalStatus ?? this.approvalStatus,
    rejectionReason: rejectionReason ?? this.rejectionReason,
  );

  Map<String, dynamic> assignment() => {
    'uid': uid,
    'nip': nip,
    'name': name,
    'role': role.id,
    'departmentId': departmentId,
    'subdepartmentId': subdepartmentId,
    if (positionLabel != null) 'positionLabel': positionLabel,
  };
}
