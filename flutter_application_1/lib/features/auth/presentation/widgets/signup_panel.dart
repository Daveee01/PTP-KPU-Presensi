import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/theme/colors.dart';
import '../../../users/domain/organization.dart';

class SignUpPanel extends StatefulWidget {
  final bool busy;
  final String? error;
  final Future<bool> Function({
    required String nip,
    required String name,
    required String password,
    required JobRole role,
    String? departmentId,
    String? subdepartmentId,
    String? positionLabel,
  })
  onSubmit;
  final VoidCallback onBackToLogin;

  const SignUpPanel({
    super.key,
    required this.busy,
    this.error,
    required this.onSubmit,
    required this.onBackToLogin,
  });

  @override
  State<SignUpPanel> createState() => _SignUpPanelState();
}

class _SignUpPanelState extends State<SignUpPanel> {
  final _form = GlobalKey<FormState>();
  final _nip = TextEditingController();
  final _name = TextEditingController();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();

  JobRole _selectedRole = JobRole.staff;
  String _selectedDivision = kpuDivisions.first;
  String _selectedDepartmentId = departments.first.id;
  String _selectedSubdepartmentId = departments.first.subdepartments.first.id;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;

  Department get _currentDepartment => departments.firstWhere(
    (d) => d.id == _selectedDepartmentId,
    orElse: () => departments.first,
  );

  @override
  void dispose() {
    _nip.dispose();
    _name.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  void _onRoleChanged(JobRole? role) {
    if (role == null) return;
    setState(() {
      _selectedRole = role;
      if (role.requiresDepartment) {
        final dept = _currentDepartment;
        _selectedDepartmentId = dept.id;
        if (role.requiresSubdepartment) {
          _selectedSubdepartmentId = dept.subdepartments.first.id;
        }
      }
    });
  }

  void _onDepartmentChanged(String? deptId) {
    if (deptId == null) return;
    final dept = departments.firstWhere(
      (d) => d.id == deptId,
      orElse: () => departments.first,
    );
    setState(() {
      _selectedDepartmentId = dept.id;
      _selectedSubdepartmentId = dept.subdepartments.first.id;
    });
  }

  Future<void> _submit() async {
    if (widget.busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final positionLabel = _selectedRole == JobRole.kepalaDivisi
        ? 'Kepala $_selectedDivision'
        : _selectedRole.label;

    await widget.onSubmit(
      nip: _nip.text.trim(),
      name: _name.text.trim(),
      password: _password.text,
      role: _selectedRole,
      departmentId: _selectedRole.requiresDepartment
          ? _selectedDepartmentId
          : null,
      subdepartmentId: _selectedRole.requiresSubdepartment
          ? _selectedSubdepartmentId
          : null,
      positionLabel: positionLabel,
    );
  }

  InputDecoration _darkInput({
    required String hint,
    required IconData prefixIcon,
    Widget? suffixIcon,
  }) => InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(fontSize: 13.5, color: Color(0xFF94A3B8)),
    prefixIcon: Icon(prefixIcon, size: 19, color: const Color(0xFFCBD5E1)),
    suffixIcon: suffixIcon,
    filled: true,
    fillColor: const Color(0xFF172544),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFF334155)),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFF334155)),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: kpuRed, width: 1.6),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFFFCA5A5)),
    ),
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFFFCA5A5), width: 1.6),
    ),
    errorStyle: const TextStyle(color: Color(0xFFFCA5A5), fontSize: 11.5),
  );

  Widget _fieldLabel(String label, {String? trailing}) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Expanded(
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      if (trailing != null) ...[
        const SizedBox(width: 8),
        Text(
          trailing,
          style: const TextStyle(
            color: Color(0xFFCBD5E1),
            fontSize: 11.5,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: navyDark,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: Image.asset(
              'assets/images/kantor_kpu_sulut.jpg',
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    navyDark.withValues(alpha: 0.68),
                    navy.withValues(alpha: 0.78),
                    navyDark.withValues(alpha: 0.88),
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 20,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0E1B36).withValues(alpha: 0.94),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFF283A5E)),
                    ),
                    child: Form(
                      key: _form,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              IconButton(
                                tooltip: 'Kembali ke login',
                                onPressed: widget.busy
                                    ? null
                                    : widget.onBackToLogin,
                                style: IconButton.styleFrom(
                                  backgroundColor: const Color(0xFF172544),
                                  foregroundColor: Colors.white,
                                ),
                                icon: const Icon(
                                  Icons.arrow_back_rounded,
                                  size: 19,
                                ),
                              ),
                              const SizedBox(width: 12),
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Daftar Akun Pegawai',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 18,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    SizedBox(height: 2),
                                    Text(
                                      'Akun akan diverifikasi terlebih dahulu oleh Admin.',
                                      style: TextStyle(
                                        color: Color(0xFFCBD5E1),
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 20),

                          // NIP
                          ValueListenableBuilder<TextEditingValue>(
                            valueListenable: _nip,
                            builder: (_, val, _) => _fieldLabel(
                              'Nomor Induk Pegawai (NIP)',
                              trailing: '${val.text.length}/18',
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextFormField(
                            controller: _nip,
                            enabled: !widget.busy,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(18),
                            ],
                            textInputAction: TextInputAction.next,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                            decoration: _darkInput(
                              hint: '18 digit NIP',
                              prefixIcon: Icons.badge_outlined,
                            ),
                            validator: (v) => v == null || !validNip(v.trim())
                                ? 'NIP harus terdiri dari 18 digit angka'
                                : null,
                          ),
                          const SizedBox(height: 14),

                          // Nama Lengkap
                          _fieldLabel('Nama Lengkap'),
                          const SizedBox(height: 6),
                          TextFormField(
                            controller: _name,
                            enabled: !widget.busy,
                            textCapitalization: TextCapitalization.words,
                            textInputAction: TextInputAction.next,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                            ),
                            decoration: _darkInput(
                              hint: 'Nama lengkap beserta gelar',
                              prefixIcon: Icons.person_outline_rounded,
                            ),
                            validator: (v) =>
                                v == null || v.trim().length < 2
                                ? 'Nama lengkap minimal 2 karakter'
                                : null,
                          ),
                          const SizedBox(height: 14),

                          // Jabatan
                          _fieldLabel('Jabatan'),
                          const SizedBox(height: 6),
                          DropdownButtonFormField<JobRole>(
                            initialValue: _selectedRole,
                            isExpanded: true,
                            dropdownColor: const Color(0xFF172544),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13.5,
                            ),
                            decoration: _darkInput(
                              hint: 'Pilih Jabatan',
                              prefixIcon: Icons.work_outline_rounded,
                            ),
                            items: JobRole.values
                                .map(
                                  (r) => DropdownMenuItem(
                                    value: r,
                                    child: Text(
                                      r.label,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: widget.busy ? null : _onRoleChanged,
                          ),

                          // Divisi (only for Kepala Divisi)
                          if (_selectedRole == JobRole.kepalaDivisi) ...[
                            const SizedBox(height: 14),
                            _fieldLabel('Divisi'),
                            const SizedBox(height: 6),
                            DropdownButtonFormField<String>(
                              initialValue: _selectedDivision,
                              isExpanded: true,
                              dropdownColor: const Color(0xFF172544),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13.5,
                              ),
                              decoration: _darkInput(
                                hint: 'Pilih Divisi',
                                prefixIcon: Icons.domain_rounded,
                              ),
                              items: kpuDivisions
                                  .map(
                                    (div) => DropdownMenuItem(
                                      value: div,
                                      child: Text(
                                        div,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: widget.busy
                                  ? null
                                  : (val) {
                                      if (val != null) {
                                        setState(() => _selectedDivision = val);
                                      }
                                    },
                            ),
                          ],

                          // Bagian (only for Kepala Bagian, Kepala Subbagian, Staf)
                          if (_selectedRole.requiresDepartment) ...[
                            const SizedBox(height: 14),
                            _fieldLabel('Bagian'),
                            const SizedBox(height: 6),
                            DropdownButtonFormField<String>(
                              initialValue: _selectedDepartmentId,
                              isExpanded: true,
                              dropdownColor: const Color(0xFF172544),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13.5,
                              ),
                              decoration: _darkInput(
                                hint: 'Pilih Bagian',
                                prefixIcon: Icons.apartment_rounded,
                              ),
                              items: departments
                                  .map(
                                    (d) => DropdownMenuItem(
                                      value: d.id,
                                      child: Text(
                                        d.name,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: widget.busy
                                  ? null
                                  : _onDepartmentChanged,
                            ),
                          ],

                          // Subbagian (only for Kepala Subbagian & Staf)
                          if (_selectedRole.requiresSubdepartment) ...[
                            const SizedBox(height: 14),
                            _fieldLabel('Subbagian'),
                            const SizedBox(height: 6),
                            DropdownButtonFormField<String>(
                              key: ValueKey(_selectedDepartmentId),
                              initialValue: _selectedSubdepartmentId,
                              isExpanded: true,
                              dropdownColor: const Color(0xFF172544),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13.5,
                              ),
                              decoration: _darkInput(
                                hint: 'Pilih Subbagian',
                                prefixIcon: Icons.account_tree_outlined,
                              ),
                              items: _currentDepartment.subdepartments
                                  .map(
                                    (s) => DropdownMenuItem(
                                      value: s.id,
                                      child: Text(
                                        s.name,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: widget.busy
                                  ? null
                                  : (val) {
                                      if (val != null) {
                                        setState(
                                          () => _selectedSubdepartmentId = val,
                                        );
                                      }
                                    },
                            ),
                          ],

                          const SizedBox(height: 14),
                          _fieldLabel('Kata Sandi'),
                          const SizedBox(height: 6),
                          TextFormField(
                            controller: _password,
                            enabled: !widget.busy,
                            obscureText: _obscurePassword,
                            textInputAction: TextInputAction.next,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                            ),
                            decoration: _darkInput(
                              hint: 'Minimal 6 karakter',
                              prefixIcon: Icons.lock_outline_rounded,
                              suffixIcon: IconButton(
                                tooltip: _obscurePassword
                                    ? 'Tampilkan kata sandi'
                                    : 'Sembunyikan kata sandi',
                                onPressed: () => setState(
                                  () => _obscurePassword = !_obscurePassword,
                                ),
                                icon: Icon(
                                  _obscurePassword
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined,
                                  size: 19,
                                  color: const Color(0xFFCBD5E1),
                                ),
                              ),
                            ),
                            validator: (v) => v == null || v.length < 6
                                ? 'Kata sandi minimal 6 karakter'
                                : null,
                          ),

                          const SizedBox(height: 14),
                          _fieldLabel('Konfirmasi Kata Sandi'),
                          const SizedBox(height: 6),
                          TextFormField(
                            controller: _confirmPassword,
                            enabled: !widget.busy,
                            obscureText: _obscureConfirm,
                            onFieldSubmitted: (_) => _submit(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                            ),
                            decoration: _darkInput(
                              hint: 'Ulangi kata sandi',
                              prefixIcon: Icons.lock_outline_rounded,
                              suffixIcon: IconButton(
                                tooltip: _obscureConfirm
                                    ? 'Tampilkan konfirmasi'
                                    : 'Sembunyikan konfirmasi',
                                onPressed: () => setState(
                                  () => _obscureConfirm = !_obscureConfirm,
                                ),
                                icon: Icon(
                                  _obscureConfirm
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined,
                                  size: 19,
                                  color: const Color(0xFFCBD5E1),
                                ),
                              ),
                            ),
                            validator: (v) => v != _password.text
                                ? 'Konfirmasi kata sandi tidak cocok'
                                : null,
                          ),

                          if (widget.error != null) ...[
                            const SizedBox(height: 14),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: danger.withValues(alpha: 0.22),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: const Color(
                                    0xFFFCA5A5,
                                  ).withValues(alpha: 0.5),
                                ),
                              ),
                              child: Text(
                                widget.error!,
                                style: const TextStyle(
                                  color: Color(0xFFFEE2E2),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],

                          const SizedBox(height: 20),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton(
                              onPressed: widget.busy ? null : _submit,
                              child: widget.busy
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Text('Daftar & Ajukan Verifikasi'),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Center(
                            child: TextButton(
                              onPressed: widget.busy
                                  ? null
                                  : widget.onBackToLogin,
                              style: TextButton.styleFrom(
                                foregroundColor: const Color(0xFF93C5FD),
                              ),
                              child: const Text(
                                'Sudah punya akun? Masuk di sini',
                                style: TextStyle(fontSize: 12.5),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
