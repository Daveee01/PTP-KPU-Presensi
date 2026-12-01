import 'package:flutter/material.dart';
import 'package:flutter_application_1/core/data/app_store.dart';
import 'package:flutter_application_1/core/services/notification_service.dart';
import 'package:flutter_application_1/core/ui/components.dart';
import '../../attendance/presentation/widgets/change_pin_dialog.dart';
import 'widgets/change_account_dialogs.dart';

const _weekdays = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat'];

class EmployeeProfileTab extends StatelessWidget {
  final AppStore store;
  final VoidCallback? onLogout;

  const EmployeeProfileTab({
    super.key,
    required this.store,
    this.onLogout,
  });

  @override
  Widget build(BuildContext context) {
    final user = store.currentUser;
    final wfhDays = store.currentUserWfhDays;
    final wh = store.workHours;
    String hhmm(int h, int m) =>
        '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        // Identity Header Card
        card(
          Row(
            children: [
              avatar(user?.name ?? 'Pegawai', radius: 28),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    text(
                      user?.name ?? 'Pegawai KPU Sulut',
                      size: 16.5,
                      weight: FontWeight.w800,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    text(
                      'NIP ${user?.nip ?? '-'}',
                      size: 12.5,
                      color: muted,
                      tabular: true,
                    ),
                    const SizedBox(height: 6),
                    pill(user?.unitName ?? 'Sekretariat KPU', navy, bg: surfaceMuted),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Ganti Nama',
                onPressed: () => showDialog(
                  context: context,
                  builder: (_) => ChangeNameDialog(store: store),
                ),
                icon: const Icon(Icons.edit_outlined, color: navy, size: 20),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Unit & Structure Info
        card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              text('Penugasan Organisasi', size: 14, weight: FontWeight.w700),
              const SizedBox(height: 12),
              _infoRow(
                'Jabatan',
                (user?.positionLabel != null &&
                        user!.positionLabel!.trim().isNotEmpty)
                    ? user.positionLabel!.trim()
                    : (user?.role.label ?? 'Staf Pelaksana'),
              ),
              if (user?.role.requiresDepartment == true &&
                  user?.department != null) ...[
                const Divider(height: 20),
                _infoRow('Bagian', user!.department!.name),
              ],
              if (user?.role.requiresSubdepartment == true &&
                  user?.subdepartmentName != null) ...[
                const Divider(height: 20),
                _infoRow('Subbagian', user!.subdepartmentName!),
              ],
              const Divider(height: 20),
              _infoRow(
                'Jam Kerja WITA',
                '${hhmm(wh.startHour, wh.startMinute)}–${hhmm(wh.endHourMonThu, wh.endMinuteMonThu)} (Sen–Kam) • ${hhmm(wh.startHour, wh.startMinute)}–${hhmm(wh.endHourFri, wh.endMinuteFri)} (Jum)',
              ),
              const Divider(height: 20),
              _infoRow(
                'Istirahat / ISHOMA',
                '12:00–13:00 (Sen–Kam) • 11:30–13:30 (Jum)',
              ),
              const Divider(height: 20),
              _infoRow(
                'Batas Presensi',
                'Masuk 06:00–09:00 • Pulang maks. 18:00 WITA',
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Per-Subdepartment WFH Schedule
        card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: text(
                      'Jadwal WFH Subbagian Anda',
                      size: 14,
                      weight: FontWeight.w700,
                    ),
                  ),
                  if (user?.wfhGroup != null)
                    pill(
                      'Kelompok ${user!.wfhGroup}',
                      info,
                      bg: infoBg,
                    ),
                ],
              ),
              const SizedBox(height: 4),
              text(
                user?.role.requiresSubdepartment == false
                    ? 'Jabatan ini menggunakan jadwal kerja WFO standar instansi.'
                    : 'Diatur terpusat oleh Administrator Sekretariat KPU Sulut.',
                size: 12,
                color: muted,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _weekdays.map((day) {
                  final isWfh = wfhDays.contains(day);
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: isWfh ? infoBg : canvas,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: isWfh ? infoBorder : line),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isWfh ? Icons.home_outlined : Icons.apartment_rounded,
                          size: 14,
                          color: isWfh ? info : muted,
                        ),
                        const SizedBox(width: 5),
                        text(
                          '$day · ${isWfh ? 'WFH' : 'WFO'}',
                          size: 12,
                          color: isWfh ? info : inkSecondary,
                          weight: isWfh ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Notification Reminders Card
        _NotificationSettingsCard(store: store),
        const SizedBox(height: 14),

        // Security Actions
        card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              text('Keamanan & Akun', size: 14, weight: FontWeight.w700),
              const SizedBox(height: 10),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: surfaceMuted,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.badge_outlined, color: navy, size: 20),
                ),
                title: text('Ganti NIP', size: 14, weight: FontWeight.w600),
                subtitle: text(
                  'Perbarui 18 digit NIP yang terdaftar pada akun',
                  size: 12,
                  color: muted,
                ),
                trailing: const Icon(Icons.chevron_right_rounded, color: muted),
                onTap: () => showDialog(
                  context: context,
                  builder: (_) => ChangeNipDialog(store: store),
                ),
              ),
              const Divider(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: surfaceMuted,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.lock_reset_rounded, color: navy, size: 20),
                ),
                title: text('Ganti Kata Sandi', size: 14, weight: FontWeight.w600),
                subtitle: text(
                  'Ubah kata sandi masuk akun pegawai Anda',
                  size: 12,
                  color: muted,
                ),
                trailing: const Icon(Icons.chevron_right_rounded, color: muted),
                onTap: () => showDialog(
                  context: context,
                  builder: (_) => const ChangeUserPasswordDialog(),
                ),
              ),
              const Divider(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: kpuRedSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.pin_rounded, color: kpuRed, size: 20),
                ),
                title: text('Ganti PIN Presensi', size: 14, weight: FontWeight.w600),
                subtitle: text(
                  user?.hasPin == true
                      ? 'PIN 6 digit aktif & terenkripsi di server'
                      : 'PIN presensi belum diatur',
                  size: 12,
                  color: muted,
                ),
                trailing: const Icon(Icons.chevron_right_rounded, color: muted),
                onTap: () => showDialog(
                  context: context,
                  builder: (_) => ChangePinDialog(store: store),
                ),
              ),
              if (onLogout != null) ...[
                const Divider(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: danger,
                      side: const BorderSide(color: dangerBorder),
                    ),
                    onPressed: () async {
                      final ok = await showConfirmDialog(
                        context,
                        title: 'Keluar dari Aplikasi?',
                        message:
                            'Anda perlu masuk kembali menggunakan NIP dan kata sandi pada sesi berikutnya.',
                        confirmLabel: 'Keluar',
                        destructive: true,
                      );
                      if (ok) onLogout!();
                    },
                    icon: const Icon(Icons.logout_rounded, size: 18),
                    label: const Text('Keluar dari Akun'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _infoRow(String label, String value) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: 118,
        child: text(label, size: 12.5, color: muted),
      ),
      Expanded(
        child: text(value, size: 12.5, color: ink, weight: FontWeight.w600),
      ),
    ],
  );
}

class _NotificationSettingsCard extends StatefulWidget {
  final AppStore store;

  const _NotificationSettingsCard({required this.store});

  @override
  State<_NotificationSettingsCard> createState() =>
      _NotificationSettingsCardState();
}

class _NotificationSettingsCardState extends State<_NotificationSettingsCard> {
  late bool _enabled;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _enabled = NotificationService.instance.isEnabled(widget.store.prefs);
  }

  Future<void> _toggle(bool value) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _enabled = value;
    });
    await NotificationService.instance.setEnabled(widget.store.prefs, value);
    if (!mounted) return;
    setState(() => _busy = false);
    showMessage(
      context,
      value
          ? 'Pengingat presensi (07:30 masuk; 16:00 Sen–Kam & 16:30 Jum pulang) aktif.'
          : 'Pengingat notifikasi dinonaktifkan.',
    );
  }

  Future<void> _sendTest() async {
    await NotificationService.instance.showTestNotification();
    if (!mounted) return;
    showMessage(
      context,
      'Notifikasi uji telah dikirim. Periksa bilah notifikasi perangkat Anda.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: _enabled ? successBg : surfaceMuted,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  _enabled
                      ? Icons.notifications_active_outlined
                      : Icons.notifications_off_outlined,
                  color: _enabled ? success : muted,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    text('Notifikasi & Pengingat', size: 14, weight: FontWeight.w700),
                    text(
                      _enabled
                          ? 'Pengingat harian & status cuti aktif'
                          : 'Pengingat sedang nonaktif',
                      size: 11.5,
                      color: muted,
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                value: _enabled,
                onChanged: _busy ? null : _toggle,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: canvas,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                text(
                  '• Pengingat Masuk: 07:30 WITA (Senin–Jumat)',
                  size: 11.5,
                  color: inkSecondary,
                  weight: FontWeight.w600,
                ),
                const SizedBox(height: 3),
                text(
                  '• Pengingat Pulang: 16:00 WITA (Sen–Kam) • 16:30 WITA (Jum) — cegah potongan Tukin 1,5%',
                  size: 11.5,
                  color: inkSecondary,
                  weight: FontWeight.w600,
                ),
                const SizedBox(height: 3),
                text(
                  '• Otomatis memberitahu saat izin/cuti disetujui atau ditolak Admin',
                  size: 11.5,
                  color: inkSecondary,
                ),
              ],
            ),
          ),
          if (_enabled) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _sendTest,
                icon: const Icon(Icons.notifications_outlined, size: 16),
                label: const Text('Uji Notifikasi'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
