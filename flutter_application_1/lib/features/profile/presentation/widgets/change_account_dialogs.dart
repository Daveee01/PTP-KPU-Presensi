import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_functions/cloud_functions.dart';
import '../../../../core/data/app_store.dart';
import '../../../../core/firebase/backend_api_client.dart';
import '../../../../core/ui/components.dart';
import '../../../users/domain/organization.dart';

class ChangeNameDialog extends StatefulWidget {
  final AppStore store;
  const ChangeNameDialog({super.key, required this.store});

  @override
  State<ChangeNameDialog> createState() => _ChangeNameDialogState();
}

class _ChangeNameDialogState extends State<ChangeNameDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;

  bool _busy = false;
  String? _errorMessage;

  String get _currentName => widget.store.currentUser?.name.trim() ?? '';

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: _currentName);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _errorMessage = null;
    });

    try {
      final newName = _nameController.text.trim();

      if (widget.store.isRemote) {
        final firebaseUser = FirebaseAuth.instance.currentUser;
        if (firebaseUser == null) {
          throw Exception('Sesi login tidak aktif. Silakan masuk kembali.');
        }

        var updatedRemotely = false;
        try {
          await FirebaseFunctions.instanceFor(region: 'asia-southeast2')
              .httpsCallable('changeOwnName')
              .call(<String, dynamic>{'newName': newName});
          updatedRemotely = true;
        } on FirebaseFunctionsException catch (e) {
          final code = e.code.toLowerCase();
          if (code != 'not-found' &&
              code != 'unimplemented' &&
              code != 'unavailable' &&
              code != 'internal') {
            rethrow;
          }
        }

        if (!updatedRemotely) {
          try {
            await BackendApiClient.postJson('/api/employee/account', {
              'action': 'changeName',
              'newName': newName,
            });
            updatedRemotely = true;
          } catch (_) {
            // Fallback to direct Firestore self-update if server route is not yet deployed
            await FirebaseFirestore.instance
                .collection('users')
                .doc(firebaseUser.uid)
                .update({
                  'name': newName,
                  'updatedAt': FieldValue.serverTimestamp(),
                  'updatedBy': firebaseUser.uid,
                });
            updatedRemotely = true;
          }
        }

        if (updatedRemotely) {
          await firebaseUser.updateDisplayName(newName).catchError((_) {});
          await firebaseUser.reload().catchError((_) {});
        }
      }

      if (widget.store.currentUser != null) {
        widget.store.setCurrentUser(
          widget.store.currentUser!.copyWith(name: newName),
        );
      }

      if (mounted) {
        Navigator.pop(context, true);
        showMessage(context, 'Nama profil berhasil diperbarui.');
      }
    } on FirebaseFunctionsException catch (e) {
      if (mounted) {
        setState(
          () => _errorMessage = e.message ?? 'Gagal memperbarui nama profil.',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _errorMessage = e.toString().replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: surfaceMuted,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.person_outline_rounded,
                        color: navy,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          text(
                            'Ganti Nama Profil',
                            size: 16.5,
                            weight: FontWeight.w700,
                          ),
                          text(
                            'Perbarui nama lengkap yang tampil di aplikasi & portal',
                            size: 11.5,
                            color: muted,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                TextFormField(
                  controller: _nameController,
                  enabled: !_busy,
                  textCapitalization: TextCapitalization.words,
                  maxLength: 150,
                  decoration: const InputDecoration(
                    labelText: 'Nama Lengkap Baru',
                    hintText: 'Contoh: Budi Santoso, S.Sos',
                    prefixIcon: Icon(Icons.edit_outlined, size: 19),
                  ),
                  validator: (v) {
                    final clean = v?.trim() ?? '';
                    if (clean.length < 2) {
                      return 'Nama lengkap minimal 2 karakter';
                    }
                    if (clean.length > 150) {
                      return 'Nama lengkap maksimal 150 karakter';
                    }
                    if (clean == _currentName) {
                      return 'Nama baru harus berbeda dari nama saat ini';
                    }
                    return null;
                  },
                ),

                if (_errorMessage != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _errorMessage!,
                    style: const TextStyle(
                      color: danger,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],

                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy ? null : () => Navigator.pop(context),
                        child: const Text('Batal'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: _busy ? null : _submit,
                        child: _busy
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text('Simpan Nama'),
                              ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ChangeNipDialog extends StatefulWidget {
  final AppStore store;
  const ChangeNipDialog({super.key, required this.store});

  @override
  State<ChangeNipDialog> createState() => _ChangeNipDialogState();
}

class _ChangeNipDialogState extends State<ChangeNipDialog> {
  final _formKey = GlobalKey<FormState>();
  final _newNipController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _busy = false;
  bool _obscure = true;
  String? _errorMessage;

  @override
  void dispose() {
    _newNipController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _errorMessage = null;
    });

    try {
      final newNip = _newNipController.text.trim();
      final currentPassword = _passwordController.text;
      final firebaseUser = FirebaseAuth.instance.currentUser;
      if (firebaseUser == null || firebaseUser.email == null) {
        throw Exception('Sesi login tidak aktif. Silakan masuk kembali.');
      }

      // Re-authenticate before modifying account identity
      final cred = EmailAuthProvider.credential(
        email: firebaseUser.email!,
        password: currentPassword,
      );
      await firebaseUser.reauthenticateWithCredential(cred);

      try {
        await FirebaseFunctions.instanceFor(region: 'asia-southeast2')
            .httpsCallable('changeOwnNip')
            .call(<String, dynamic>{'newNip': newNip});
      } on FirebaseFunctionsException catch (e) {
        final code = e.code.toLowerCase();
        if (code == 'not-found' ||
            code == 'unimplemented' ||
            code == 'unavailable' ||
            code == 'internal') {
          await BackendApiClient.postJson('/api/employee/account', {
            'action': 'changeNip',
            'newNip': newNip,
          });
        } else {
          rethrow;
        }
      }

      await firebaseUser.reload();
      if (widget.store.currentUser != null) {
        widget.store.setCurrentUser(
          widget.store.currentUser!.copyWith(nip: newNip),
        );
      }

      if (mounted) {
        Navigator.pop(context, true);
        showMessage(
          context,
          'NIP berhasil diperbarui. Gunakan NIP baru saat masuk berikutnya.',
        );
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = switch (e.code) {
            'wrong-password' ||
            'invalid-credential' => 'Kata sandi saat ini tidak cocok.',
            'too-many-requests' => 'Terlalu banyak percobaan. Coba lagi nanti.',
            'network-request-failed' => 'Tidak ada koneksi internet.',
            _ => 'Verifikasi gagal (${e.code}).',
          };
        });
      }
    } on FirebaseFunctionsException catch (e) {
      if (mounted) {
        final code = e.code.toLowerCase();
        setState(() {
          _errorMessage = (code == 'not-found' ||
                  code == 'unimplemented' ||
                  code == 'unavailable')
              ? 'Layanan server Ganti NIP (Cloud Functions) belum aktif di Firebase.'
              : (e.message ?? 'Gagal memperbarui NIP.');
        });
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _errorMessage = e.toString().replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentNip = widget.store.currentUser?.nip ?? '-';

    return Dialog(
      backgroundColor: surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: surfaceMuted,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.badge_outlined,
                        color: navy,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          text('Ganti NIP Akun', size: 16.5, weight: FontWeight.w700),
                          text(
                            'NIP saat ini: $currentNip',
                            size: 11.5,
                            color: muted,
                            tabular: true,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _newNipController,
                  builder: (_, val, _) => TextFormField(
                    controller: _newNipController,
                    enabled: !_busy,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(18),
                    ],
                    decoration: InputDecoration(
                      labelText: 'NIP Baru (18 Digit)',
                      hintText: '198503152010011002',
                      suffixText: '${val.text.length}/18',
                    ),
                    validator: (v) {
                      final clean = v?.trim() ?? '';
                      if (!validNip(clean)) {
                        return 'NIP baru harus terdiri dari 18 digit angka';
                      }
                      if (clean == currentNip) {
                        return 'NIP baru harus berbeda dari NIP saat ini';
                      }
                      return null;
                    },
                  ),
                ),
                const SizedBox(height: 12),

                TextFormField(
                  controller: _passwordController,
                  enabled: !_busy,
                  obscureText: _obscure,
                  decoration: InputDecoration(
                    labelText: 'Kata Sandi Saat Ini (Verifikasi)',
                    suffixIcon: IconButton(
                      tooltip: _obscure ? 'Tampilkan' : 'Sembunyikan',
                      onPressed: () => setState(() => _obscure = !_obscure),
                      icon: Icon(
                        _obscure
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        size: 19,
                      ),
                    ),
                  ),
                  validator: (v) => v == null || v.isEmpty
                      ? 'Masukkan kata sandi saat ini untuk verifikasi'
                      : null,
                ),

                if (_errorMessage != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _errorMessage!,
                    style: const TextStyle(
                      color: danger,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],

                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy ? null : () => Navigator.pop(context),
                        child: const Text('Batal'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: _busy ? null : _submit,
                        child: _busy
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text('Simpan NIP'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ChangeUserPasswordDialog extends StatefulWidget {
  const ChangeUserPasswordDialog({super.key});

  @override
  State<ChangeUserPasswordDialog> createState() =>
      _ChangeUserPasswordDialogState();
}

class _ChangeUserPasswordDialogState extends State<ChangeUserPasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  final _currentPasswordController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _busy = false;
  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  String? _errorMessage;

  @override
  void dispose() {
    _currentPasswordController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _errorMessage = null;
    });

    try {
      final firebaseUser = FirebaseAuth.instance.currentUser;
      if (firebaseUser == null || firebaseUser.email == null) {
        throw Exception('Sesi login tidak aktif. Silakan masuk kembali.');
      }

      final cred = EmailAuthProvider.credential(
        email: firebaseUser.email!,
        password: _currentPasswordController.text,
      );
      await firebaseUser.reauthenticateWithCredential(cred);
      await firebaseUser.updatePassword(_newPasswordController.text);

      if (mounted) {
        Navigator.pop(context, true);
        showMessage(context, 'Kata sandi akun berhasil diperbarui.');
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = switch (e.code) {
            'wrong-password' ||
            'invalid-credential' => 'Kata sandi saat ini salah.',
            'weak-password' =>
              'Kata sandi baru terlalu lemah. Gunakan minimal 6 karakter.',
            'requires-recent-login' =>
              'Sesi perlu login ulang sebelum mengganti kata sandi.',
            'too-many-requests' => 'Terlalu banyak percobaan. Coba lagi nanti.',
            'network-request-failed' => 'Tidak ada koneksi internet.',
            _ => 'Gagal memperbarui kata sandi (${e.code}).',
          };
        });
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _errorMessage = e.toString().replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: surfaceMuted,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.lock_reset_rounded,
                        color: navy,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          text(
                            'Ganti Kata Sandi',
                            size: 16.5,
                            weight: FontWeight.w700,
                          ),
                          text(
                            'Perbarui kata sandi login akun pegawai Anda',
                            size: 11.5,
                            color: muted,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                TextFormField(
                  controller: _currentPasswordController,
                  enabled: !_busy,
                  obscureText: _obscureCurrent,
                  decoration: InputDecoration(
                    labelText: 'Kata Sandi Saat Ini',
                    suffixIcon: IconButton(
                      tooltip: _obscureCurrent ? 'Tampilkan' : 'Sembunyikan',
                      onPressed: () =>
                          setState(() => _obscureCurrent = !_obscureCurrent),
                      icon: Icon(
                        _obscureCurrent
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        size: 19,
                      ),
                    ),
                  ),
                  validator: (v) => v == null || v.isEmpty
                      ? 'Masukkan kata sandi saat ini'
                      : null,
                ),
                const SizedBox(height: 12),

                TextFormField(
                  controller: _newPasswordController,
                  enabled: !_busy,
                  obscureText: _obscureNew,
                  decoration: InputDecoration(
                    labelText: 'Kata Sandi Baru (Min. 6 Karakter)',
                    suffixIcon: IconButton(
                      tooltip: _obscureNew ? 'Tampilkan' : 'Sembunyikan',
                      onPressed: () =>
                          setState(() => _obscureNew = !_obscureNew),
                      icon: Icon(
                        _obscureNew
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        size: 19,
                      ),
                    ),
                  ),
                  validator: (v) {
                    if (v == null || v.length < 6) {
                      return 'Kata sandi baru minimal 6 karakter';
                    }
                    if (v == _currentPasswordController.text) {
                      return 'Kata sandi baru harus berbeda dari yang lama';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),

                TextFormField(
                  controller: _confirmPasswordController,
                  enabled: !_busy,
                  obscureText: _obscureConfirm,
                  decoration: InputDecoration(
                    labelText: 'Konfirmasi Kata Sandi Baru',
                    suffixIcon: IconButton(
                      tooltip: _obscureConfirm ? 'Tampilkan' : 'Sembunyikan',
                      onPressed: () =>
                          setState(() => _obscureConfirm = !_obscureConfirm),
                      icon: Icon(
                        _obscureConfirm
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        size: 19,
                      ),
                    ),
                  ),
                  validator: (v) => v != _newPasswordController.text
                      ? 'Konfirmasi kata sandi baru tidak cocok'
                      : null,
                ),

                if (_errorMessage != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _errorMessage!,
                    style: const TextStyle(
                      color: danger,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],

                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy ? null : () => Navigator.pop(context),
                        child: const Text('Batal'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: _busy ? null : _submit,
                        child: _busy
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text('Simpan Sandi'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
