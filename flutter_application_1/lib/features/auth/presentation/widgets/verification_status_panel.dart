import 'package:flutter/material.dart';
import '../../../../core/theme/colors.dart';
import '../../../users/domain/user_profile.dart';

class VerificationStatusPanel extends StatelessWidget {
  final UserProfile profile;
  final bool busy;
  final String? notice;
  final String? error;
  final VoidCallback onRefreshStatus;
  final VoidCallback onLogout;

  const VerificationStatusPanel({
    super.key,
    required this.profile,
    required this.busy,
    this.notice,
    this.error,
    required this.onRefreshStatus,
    required this.onLogout,
  });

  Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 105,
          child: Text(
            label,
            style: const TextStyle(color: muted, fontSize: 12.5),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              color: ink,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final isRejected = profile.isRejectedVerification;

    return Scaffold(
      backgroundColor: navy,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: line),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: isRejected ? dangerBg : warningBg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isRejected ? dangerBorder : warningBorder,
                        ),
                      ),
                      child: Icon(
                        isRejected
                            ? Icons.cancel_outlined
                            : Icons.hourglass_top_rounded,
                        color: isRejected ? danger : warning,
                        size: 28,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      isRejected
                          ? 'Pendaftaran Akun Ditolak'
                          : 'Menunggu Verifikasi Admin',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      isRejected
                          ? (profile.rejectionReason ??
                              'Permintaan pendaftaran akun Anda belum disetujui. Silakan hubungi Administrator Sekretariat KPU Sulut.')
                          : 'Data pendaftaran Anda telah dikirim ke Administrator Sekretariat KPU Sulut. Setelah akun diterima di Direktori Pegawai, Anda dapat langsung masuk dan mencatat presensi.',
                      style: const TextStyle(
                        fontSize: 13,
                        color: muted,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 18),

                    // Summary Card
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: canvas,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: line),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _row('Status', isRejected ? 'Ditolak' : 'Menunggu Persetujuan Admin'),
                          const Divider(height: 10),
                          _row('NIP', profile.nip),
                          _row('Nama Lengkap', profile.name),
                          _row(
                            'Jabatan',
                            (profile.positionLabel != null &&
                                    profile.positionLabel!.trim().isNotEmpty)
                                ? profile.positionLabel!.trim()
                                : profile.role.label,
                          ),
                          if (profile.role.requiresDepartment &&
                              profile.department != null)
                            _row('Bagian', profile.department!.name),
                          if (profile.role.requiresSubdepartment &&
                              profile.subdepartmentName != null)
                            _row('Subbagian', profile.subdepartmentName!),
                        ],
                      ),
                    ),

                    if (notice != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: infoBg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: infoBorder),
                        ),
                        child: Text(
                          notice!,
                          style: const TextStyle(
                            color: info,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],

                    if (error != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: dangerBg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: dangerBorder),
                        ),
                        child: Text(
                          error!,
                          style: const TextStyle(
                            color: danger,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],

                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: busy ? null : onRefreshStatus,
                        icon: busy
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.refresh_rounded, size: 18),
                        label: Text(
                          busy ? 'Memeriksa Status...' : 'Cek Status Verifikasi',
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: busy ? null : onLogout,
                        icon: const Icon(Icons.logout_rounded, size: 18),
                        label: const Text('Kembali ke Halaman Masuk'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
