'use client';

import React, { useEffect, useMemo, useState } from 'react';
import Topbar from '@/components/Topbar';
import { useWorkspace } from '@/lib/store';
import { useAdminAuth } from '@/lib/auth';
import { useFeedback } from '@/components/FeedbackProvider';
import {
  DEPARTMENTS,
  DIVISIONS,
  ROLES,
  getRoleLabel,
  resolveSubdepartmentSlug,
  resolveUnitDisplay,
} from '@/lib/constants';
import { Employee, JobRoleId } from '@/types';
import {
  UserPlus,
  Pencil,
  Search,
  X,
  Check,
  KeyRound,
  UserX,
  UserCheck,
  Info,
  CheckCircle2,
  XCircle,
  Clock,
  Eye,
  EyeOff,
  AlertCircle,
  Trash2,
} from 'lucide-react';

const ONLINE_STALE_MS = 5 * 60 * 1000;

function isEmployeeOnline(emp: Employee, nowMs: number): boolean {
  if (!emp.active || emp.approvalStatus === 'pending' || emp.approvalStatus === 'rejected') {
    return false;
  }
  if (!emp.isOnline) return false;
  if (!emp.lastSeenAt) return true;
  const seenMs = Date.parse(emp.lastSeenAt);
  if (Number.isNaN(seenMs)) return true;
  return nowMs - seenMs <= ONLINE_STALE_MS;
}

function formatLastSeen(iso?: string | null): string {
  if (!iso) return '';
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return '';
  return d.toLocaleTimeString('id-ID', {
    hour: '2-digit',
    minute: '2-digit',
    timeZone: 'Asia/Makassar',
  });
}

function extractDivisionFromPosition(positionLabel?: string | null): string {
  const lower = (positionLabel || '').toLowerCase();
  for (const div of DIVISIONS) {
    if (lower.includes(div.toLowerCase())) return div;
  }
  if (lower.includes('teknis')) return DIVISIONS[0];
  if (lower.includes('perencanaan') || lower.includes('data')) return DIVISIONS[1];
  if (lower.includes('keuangan') || lower.includes('logistik')) return DIVISIONS[2];
  if (lower.includes('hukum') || lower.includes('pengawasan')) return DIVISIONS[3];
  if (lower.includes('sosialisasi') || lower.includes('partisipasi') || lower.includes('sdm')) {
    return DIVISIONS[4];
  }
  return DIVISIONS[0];
}

export default function PegawaiPage() {
  const {
    data,
    addEmployee,
    updateEmployee,
    setEmployeeActive,
    deleteInactiveEmployee,
    approvePendingEmployee,
    rejectPendingEmployee,
    resetEmployeePassword,
  } = useWorkspace();
  const { user: currentAdmin } = useAdminAuth();
  const { showToast, confirmAction } = useFeedback();

  const [searchTerm, setSearchTerm] = useState('');
  const [statusFilter, setStatusFilter] = useState<'active' | 'pending' | 'inactive' | 'all'>('active');
  const [isModalOpen, setIsModalOpen] = useState(false);
  const [editingEmployee, setEditingEmployee] = useState<Employee | null>(null);
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [processingUid, setProcessingUid] = useState<string | null>(null);
  const [nowMs, setNowMs] = useState<number>(() => Date.now());

  // Form states
  const [nip, setNip] = useState('');
  const [name, setName] = useState('');
  const [role, setRole] = useState<JobRoleId>('staff');
  const [selectedDivision, setSelectedDivision] = useState<string>(DIVISIONS[0]);
  const [departmentId, setDepartmentId] = useState<string>(DEPARTMENTS[0].id);
  const [subdepartmentId, setSubdepartmentId] = useState<string>(
    DEPARTMENTS[0].subdepartments[0].id
  );
  const [newPassword, setNewPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const [showNewPassword, setShowNewPassword] = useState(false);
  const [passwordTouched, setPasswordTouched] = useState(false);
  const [confirmTouched, setConfirmTouched] = useState(false);
  const [formError, setFormError] = useState('');

  const selectedRoleMeta = ROLES.find((r) => r.id === role) || ROLES[6];
  const requiresDepartment = selectedRoleMeta.requiresDepartment;
  const requiresSubdepartment = selectedRoleMeta.requiresSubdepartment;
  const isKepalaDivisi = role === 'kepala_divisi';
  const currentDept = DEPARTMENTS.find((d) => d.id === departmentId) || DEPARTMENTS[0];

  const passwordError = useMemo(() => {
    if (!newPassword) return '';
    if (newPassword.length < 6) return 'Kata sandi baru minimal 6 karakter.';
    if (newPassword.length > 128) return 'Kata sandi baru maksimal 128 karakter.';
    return '';
  }, [newPassword]);

  const confirmError = useMemo(() => {
    if (!newPassword) return '';
    if (confirmPassword !== newPassword) return 'Konfirmasi kata sandi tidak cocok.';
    return '';
  }, [newPassword, confirmPassword]);

  useEffect(() => {
    const timer = window.setInterval(() => setNowMs(Date.now()), 30_000);
    return () => window.clearInterval(timer);
  }, []);

  useEffect(() => {
    if (!isModalOpen) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape' && !isSubmitting) setIsModalOpen(false);
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [isModalOpen, isSubmitting]);

  const pendingEmployees = useMemo(
    () => data.employees.filter((emp) => !emp.isAdmin && emp.approvalStatus === 'pending'),
    [data.employees]
  );

  const openAddModal = () => {
    setEditingEmployee(null);
    setNip('');
    setName('');
    setRole('staff');
    setSelectedDivision(DIVISIONS[0]);
    setDepartmentId(DEPARTMENTS[0].id);
    setSubdepartmentId(DEPARTMENTS[0].subdepartments[0].id);
    setNewPassword('');
    setConfirmPassword('');
    setShowNewPassword(false);
    setPasswordTouched(false);
    setConfirmTouched(false);
    setFormError('');
    setIsModalOpen(true);
  };

  const openEditModal = (emp: Employee) => {
    const roleMeta = ROLES.find((r) => r.id === emp.role) || ROLES[6];
    const dept = DEPARTMENTS.find((d) => d.id === emp.departmentId) || DEPARTMENTS[0];
    const resolvedSlug =
      resolveSubdepartmentSlug(emp.subdepartmentId) || dept.subdepartments[0].id;
    setEditingEmployee(emp);
    setNip(emp.nip);
    setName(emp.name);
    setRole(emp.role);
    setSelectedDivision(extractDivisionFromPosition(emp.positionLabel));
    setDepartmentId(dept.id);
    setSubdepartmentId(roleMeta.requiresSubdepartment ? resolvedSlug : '');
    setNewPassword('');
    setConfirmPassword('');
    setShowNewPassword(false);
    setPasswordTouched(false);
    setConfirmTouched(false);
    setFormError('');
    setIsModalOpen(true);
  };

  const handleDepartmentChange = (nextDeptId: string) => {
    setDepartmentId(nextDeptId);
    const dept = DEPARTMENTS.find((d) => d.id === nextDeptId);
    if (dept && requiresSubdepartment) {
      setSubdepartmentId(dept.subdepartments[0]?.id || '');
    }
  };

  const handleRoleChange = (nextRole: JobRoleId) => {
    setRole(nextRole);
    const meta = ROLES.find((r) => r.id === nextRole);
    if (!meta?.requiresDepartment) {
      setSubdepartmentId('');
    } else if (!meta.requiresSubdepartment) {
      setSubdepartmentId('');
    } else {
      const dept = DEPARTMENTS.find((d) => d.id === departmentId) || DEPARTMENTS[0];
      setDepartmentId(dept.id);
      setSubdepartmentId(dept.subdepartments[0]?.id || '');
    }
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setFormError('');

    if (!/^\d{18}$/.test(nip.trim())) {
      setFormError('NIP harus terdiri dari tepat 18 digit angka.');
      return;
    }
    if (name.trim().length < 2) {
      setFormError('Nama pegawai minimal 2 karakter.');
      return;
    }
    if (requiresSubdepartment && !subdepartmentId) {
      setFormError('Pilih subbagian penugasan pegawai.');
      return;
    }
    if (editingEmployee && newPassword.length > 0) {
      setPasswordTouched(true);
      setConfirmTouched(true);
      if (passwordError) {
        setFormError(passwordError);
        return;
      }
      if (confirmError) {
        setFormError(confirmError);
        return;
      }
    }

    setIsSubmitting(true);
    try {
      const resolvedPositionLabel = isKepalaDivisi
        ? `Kepala ${selectedDivision}`
        : getRoleLabel(role);

      const payload = {
        nip: nip.trim(),
        name: name.trim(),
        role,
        departmentId: requiresDepartment ? departmentId : null,
        subdepartmentId: requiresSubdepartment ? subdepartmentId : null,
        positionLabel: resolvedPositionLabel,
      };
      const res = editingEmployee
        ? await updateEmployee({
            ...payload,
            uid: editingEmployee.id,
            ...(newPassword.length > 0 ? { newPassword } : {}),
          })
        : await addEmployee(payload);

      if (!res.success) {
        setFormError(res.message || 'Gagal menyimpan data pegawai.');
        return;
      }

      setIsModalOpen(false);
      showToast(
        'success',
        editingEmployee ? 'Data Pegawai Diperbarui' : 'Akun Pegawai Dibuat',
        res.message || `Data untuk ${name.trim()} berhasil disimpan.`
      );
    } finally {
      setIsSubmitting(false);
    }
  };

  const handleApprovePending = async (emp: Employee) => {
    const ok = await confirmAction({
      title: 'Terima Pendaftaran Pegawai?',
      message: `Akun "${emp.name}" (${emp.nip}) dengan jabatan ${emp.positionLabel || getRoleLabel(emp.role)} akan diaktifkan sehingga pegawai dapat masuk dan mencatat presensi.`,
      confirmLabel: 'Terima Pegawai',
      variant: 'primary',
    });
    if (!ok) return;

    setProcessingUid(emp.id);
    try {
      const res = await approvePendingEmployee(emp.id);
      if (res.success) {
        showToast('success', 'Pegawai Diterima', res.message || `${emp.name} berhasil diverifikasi.`);
      } else {
        showToast('error', 'Gagal Menerima Pegawai', res.message);
      }
    } finally {
      setProcessingUid(null);
    }
  };

  const handleRejectPending = async (emp: Employee) => {
    const ok = await confirmAction({
      title: 'Tolak Pendaftaran Pegawai?',
      message: `Pendaftaran akun "${emp.name}" (${emp.nip}) akan ditolak dan tidak dapat mengakses aplikasi presensi.`,
      confirmLabel: 'Tolak Pendaftaran',
      variant: 'danger',
    });
    if (!ok) return;

    setProcessingUid(emp.id);
    try {
      const res = await rejectPendingEmployee(
        emp.id,
        'Pendaftaran ditolak oleh Administrator Sekretariat KPU Sulut.'
      );
      if (res.success) {
        showToast('info', 'Pendaftaran Ditolak', `Pendaftaran ${emp.name} telah ditolak.`);
      } else {
        showToast('error', 'Gagal Menolak Pendaftaran', res.message);
      }
    } finally {
      setProcessingUid(null);
    }
  };

  const handleToggleActive = async (emp: Employee) => {
    const nextActive = !emp.active;
    const ok = await confirmAction({
      title: nextActive ? 'Aktifkan Kembali Akun?' : 'Nonaktifkan Akun Pegawai?',
      message: nextActive
        ? `Pegawai "${emp.name}" (${emp.nip}) akan dapat kembali masuk ke aplikasi mobile presensi.`
        : `Pegawai "${emp.name}" (${emp.nip}) akan segera dikeluarkan dari sesi aktif dan tidak dapat login.`,
      confirmLabel: nextActive ? 'Ya, Aktifkan' : 'Ya, Nonaktifkan',
      variant: nextActive ? 'primary' : 'danger',
    });
    if (!ok) return;

    const res = await setEmployeeActive(emp.id, nextActive);
    if (res.success) {
      showToast(
        'success',
        nextActive ? 'Akun Diaktifkan' : 'Akun Dinonaktifkan',
        `Status akun ${emp.name} berhasil diperbarui.`
      );
    } else {
      showToast('error', 'Gagal Mengubah Status', res.message);
    }
  };

  const handleDeleteInactive = async (emp: Employee) => {
    const ok = await confirmAction({
      title: 'Hapus Permanen Akun Nonaktif?',
      message: `Akun "${emp.name}" (${emp.nip}) akan dihapus secara permanen dari sistem dan tidak dapat dipulihkan. Lanjutkan?`,
      confirmLabel: 'Hapus Permanen',
      variant: 'danger',
    });
    if (!ok) return;

    setProcessingUid(emp.id);
    try {
      const res = await deleteInactiveEmployee(emp.id);
      if (res.success) {
        showToast('success', 'Akun Dihapus Permanen', res.message);
      } else {
        showToast('error', 'Gagal Menghapus Akun', res.message);
      }
    } finally {
      setProcessingUid(null);
    }
  };

  const handleResetPassword = async (emp: Employee) => {
    const ok = await confirmAction({
      title: 'Reset Kata Sandi Pegawai?',
      message: `Kata sandi ${emp.name} (${emp.nip}) akan dikembalikan ke kata sandi awal instansi dan sesi aktifnya akan dicabut. Pegawai wajib membuat kata sandi baru saat login berikutnya.`,
      confirmLabel: 'Reset Kata Sandi',
      variant: 'primary',
    });
    if (!ok) return;

    const res = await resetEmployeePassword(emp.id);
    if (res.success) {
      showToast('success', 'Kata Sandi Direset', res.message);
    } else {
      showToast('error', 'Gagal Mereset Kata Sandi', res.message);
    }
  };

  const filteredEmployees = data.employees.filter((emp) => {
    if (emp.isAdmin) return false;
    if (statusFilter === 'pending' && emp.approvalStatus !== 'pending') return false;
    if (statusFilter === 'active' && (!emp.active || emp.approvalStatus === 'pending')) return false;
    if (statusFilter === 'inactive' && (emp.active || emp.approvalStatus === 'pending')) {
      return false;
    }

    const q = searchTerm.trim().toLowerCase();
    if (!q) return true;
    const unitText = resolveUnitDisplay({
      departmentId: emp.departmentId,
      subdepartmentId: emp.subdepartmentId,
      positionLabel: emp.positionLabel,
      role: emp.role,
    }).toLowerCase();
    return (
      emp.name.toLowerCase().includes(q) ||
      emp.nip.includes(q) ||
      unitText.includes(q) ||
      getRoleLabel(emp.role).toLowerCase().includes(q)
    );
  });

  const renderStatusBadge = (emp: Employee) => {
    if (emp.approvalStatus === 'pending') {
      return (
        <span className="inline-flex items-center gap-1.5 px-2.5 py-0.5 rounded-full text-xs font-semibold bg-amber-50 text-amber-800 border border-amber-200">
          <Clock className="w-3 h-3" aria-hidden="true" />
          Menunggu Verifikasi
        </span>
      );
    }
    if (emp.approvalStatus === 'rejected') {
      return (
        <span className="inline-flex items-center gap-1.5 px-2.5 py-0.5 rounded-full text-xs font-semibold bg-rose-50 text-rose-700 border border-rose-200">
          <XCircle className="w-3 h-3" aria-hidden="true" />
          Ditolak
        </span>
      );
    }
    if (!emp.active) {
      return (
        <span className="inline-flex items-center gap-1.5 px-2.5 py-0.5 rounded-full text-xs font-semibold bg-rose-50 text-rose-700 border border-rose-200">
          Nonaktif
        </span>
      );
    }
    const online = isEmployeeOnline(emp, nowMs);
    const seen = formatLastSeen(emp.lastSeenAt);
    return (
      <div className="inline-flex flex-col items-start gap-0.5">
        <span
          className={`inline-flex items-center gap-1.5 px-2.5 py-0.5 rounded-full text-xs font-semibold border ${
            online
              ? 'bg-emerald-50 text-emerald-700 border-emerald-200'
              : 'bg-slate-100 text-slate-600 border-slate-200'
          }`}
        >
          <span
            aria-hidden="true"
            className={`w-2 h-2 rounded-full ${online ? 'bg-emerald-500' : 'bg-slate-400'}`}
          />
          {online ? 'Online' : 'Offline'}
        </span>
        {!online && seen && (
          <span className="text-[10px] text-slate-400 tabular-nums pl-1">
            Terakhir aktif {seen} WITA
          </span>
        )}
      </div>
    );
  };

  return (
    <>
      <Topbar title="Direktori Pegawai" />
      <main className="mx-auto p-4 sm:p-6 xl:p-8 space-y-5 w-full max-w-[1440px]">
        {/* Actions & Filters */}
        <search
          aria-label="Cari dan filter direktori pegawai"
          className="flex flex-col md:flex-row items-stretch md:items-center justify-between gap-3"
        >
          <div className="flex flex-col sm:flex-row items-stretch sm:items-center gap-2.5 flex-1">
            <div className="relative flex-1 max-w-md">
              <Search className="w-4 h-4 text-slate-400 absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none" />
              <input
                type="search"
                name="q"
                autoCorrect="off"
                autoCapitalize="none"
                spellCheck={false}
                placeholder="Cari nama, NIP, atau jabatan..."
                value={searchTerm}
                onChange={(e) => setSearchTerm(e.target.value)}
                className="w-full pl-9 pr-4 py-2 bg-white border border-slate-200 rounded-lg text-sm text-slate-900 placeholder:text-slate-400 focus:border-[#07142F]"
              />
            </div>

            <div className="inline-flex rounded-lg border border-slate-200 bg-white p-1 self-start flex-wrap">
              {(
                [
                  { id: 'active', label: 'Aktif' },
                  { id: 'pending', label: 'Menunggu Verifikasi', count: pendingEmployees.length },
                  { id: 'inactive', label: 'Nonaktif' },
                  { id: 'all', label: 'Semua' },
                ] as ReadonlyArray<{
                  id: 'active' | 'pending' | 'inactive' | 'all';
                  label: string;
                  count?: number;
                }>
              ).map((opt) => (
                <button
                  key={opt.id}
                  type="button"
                  onClick={() => setStatusFilter(opt.id)}
                  className={`inline-flex items-center gap-1.5 px-3 py-1 rounded-md text-xs font-semibold transition-colors ${
                    statusFilter === opt.id
                      ? 'bg-[#07142F] text-white'
                      : 'text-slate-600 hover:text-slate-900'
                  }`}
                >
                  <span>{opt.label}</span>
                  {opt.count !== undefined && opt.count > 0 && (
                    <span
                      className={`px-1.5 py-0.2 rounded-full text-[10px] font-bold tabular-nums ${
                        statusFilter === opt.id
                          ? 'bg-[#D52832] text-white'
                          : 'bg-amber-100 text-amber-800'
                      }`}
                    >
                      {opt.count}
                    </span>
                  )}
                </button>
              ))}
            </div>
          </div>

          <button
            type="button"
            onClick={openAddModal}
            className="inline-flex items-center justify-center gap-2 px-4 py-2 bg-[#D52832] hover:bg-[#B91C1C] text-white rounded-lg text-sm font-semibold transition-colors shrink-0"
          >
            <UserPlus className="w-4 h-4" />
            <span>Tambah Pegawai</span>
          </button>
        </search>

        {/* Desktop Table */}
        <div className="hidden md:block bg-white rounded-xl border border-slate-200 overflow-hidden">
          <table className="w-full text-left text-sm">
            <thead className="bg-slate-50 border-b border-slate-200 text-xs font-semibold text-slate-500">
              <tr>
                <th className="px-5 py-3">Pegawai &amp; NIP</th>
                <th className="px-4 py-3">Unit &amp; Jabatan</th>
                <th className="px-4 py-3">Status Akun</th>
                <th className="px-4 py-3">Keamanan PIN</th>
                <th className="px-5 py-3 text-right">Tindakan</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-100">
              {filteredEmployees.map((emp) => {
                const dept = emp.departmentId
                  ? DEPARTMENTS.find((d) => d.id === emp.departmentId)
                  : null;
                const roleLabel = getRoleLabel(emp.role);
                const unitLabel = resolveUnitDisplay({
                  departmentId: emp.departmentId,
                  subdepartmentId: emp.subdepartmentId,
                  positionLabel: emp.positionLabel,
                  role: emp.role,
                });
                const isSelf = currentAdmin?.uid === emp.id;
                const isPending = emp.approvalStatus === 'pending';
                const canDeletePermanently = !emp.active && !isPending && !isSelf && !emp.isAdmin;

                return (
                  <tr key={emp.id} className="hover:bg-slate-50/70 transition-colors">
                    <td className="px-5 py-3.5">
                      <div className="flex items-center gap-2">
                        <span className="font-semibold text-slate-900">{emp.name}</span>
                        {emp.isAdmin && (
                          <span className="px-2 py-0.5 rounded text-[10px] font-bold bg-[#07142F] text-white">
                            Admin
                          </span>
                        )}
                      </div>
                      <div className="text-xs font-mono tabular-nums text-slate-500 mt-0.5">
                        {emp.nip}
                      </div>
                    </td>
                    <td className="px-4 py-3.5">
                      <div className="text-xs font-semibold text-slate-800">{unitLabel}</div>
                      <div className="text-[11px] text-slate-500 mt-0.5">
                        {dept ? `${roleLabel} • ${dept.name}` : 'KPU Provinsi Sulawesi Utara'}
                      </div>
                    </td>
                    <td className="px-4 py-3.5">{renderStatusBadge(emp)}</td>
                    <td className="px-4 py-3.5">
                      <span
                        className={`inline-flex px-2.5 py-0.5 rounded-full text-xs font-semibold border ${
                          emp.hasPin
                            ? 'bg-emerald-50 text-emerald-700 border-emerald-200'
                            : 'bg-slate-100 text-slate-600 border-slate-200'
                        }`}
                      >
                        {emp.hasPin ? 'PIN Terdaftar' : 'Belum Diatur'}
                      </span>
                    </td>
                    <td className="px-5 py-3.5 text-right">
                      <div className="inline-flex items-center justify-end gap-1">
                        {isPending ? (
                          <>
                            <button
                              type="button"
                              disabled={processingUid === emp.id}
                              onClick={() => handleApprovePending(emp)}
                              className="inline-flex items-center gap-1 px-2.5 py-1.5 rounded-lg text-xs font-semibold text-white bg-emerald-600 hover:bg-emerald-700 transition-colors disabled:opacity-50"
                            >
                              <CheckCircle2 className="w-3.5 h-3.5" />
                              <span>Terima</span>
                            </button>
                            <button
                              type="button"
                              disabled={processingUid === emp.id}
                              onClick={() => handleRejectPending(emp)}
                              className="inline-flex items-center gap-1 px-2.5 py-1.5 rounded-lg text-xs font-semibold text-rose-700 bg-rose-50 hover:bg-rose-100 border border-rose-200 transition-colors disabled:opacity-50"
                            >
                              <XCircle className="w-3.5 h-3.5" />
                              <span>Tolak</span>
                            </button>
                          </>
                        ) : (
                          <>
                            <button
                              type="button"
                              onClick={() => openEditModal(emp)}
                              aria-label={`Ubah data ${emp.name}`}
                              title="Ubah data & kata sandi"
                              className="p-2 text-slate-500 hover:text-[#07142F] hover:bg-slate-100 rounded-lg transition-colors"
                            >
                              <Pencil className="w-4 h-4" />
                            </button>
                            {!isSelf && (
                              <>
                                <button
                                  type="button"
                                  onClick={() => handleResetPassword(emp)}
                                  aria-label={`Reset kata sandi ${emp.name}`}
                                  title="Reset kata sandi ke awal"
                                  className="p-2 text-slate-500 hover:text-amber-700 hover:bg-amber-50 rounded-lg transition-colors"
                                >
                                  <KeyRound className="w-4 h-4" />
                                </button>
                                <button
                                  type="button"
                                  onClick={() => handleToggleActive(emp)}
                                  aria-label={
                                    emp.active ? `Nonaktifkan ${emp.name}` : `Aktifkan ${emp.name}`
                                  }
                                  title={emp.active ? 'Nonaktifkan akun' : 'Aktifkan akun'}
                                  className={`p-2 rounded-lg transition-colors ${
                                    emp.active
                                      ? 'text-slate-500 hover:text-rose-700 hover:bg-rose-50'
                                      : 'text-emerald-700 hover:bg-emerald-50'
                                  }`}
                                >
                                  {emp.active ? (
                                    <UserX className="w-4 h-4" />
                                  ) : (
                                    <UserCheck className="w-4 h-4" />
                                  )}
                                </button>
                                {canDeletePermanently && (
                                  <button
                                    type="button"
                                    disabled={processingUid === emp.id}
                                    onClick={() => handleDeleteInactive(emp)}
                                    aria-label={`Hapus permanen ${emp.name}`}
                                    title="Hapus permanen akun nonaktif"
                                    className="p-2 text-rose-600 hover:text-rose-800 hover:bg-rose-50 rounded-lg transition-colors disabled:opacity-50"
                                  >
                                    <Trash2 className="w-4 h-4" />
                                  </button>
                                )}
                              </>
                            )}
                          </>
                        )}
                      </div>
                    </td>
                  </tr>
                );
              })}
              {filteredEmployees.length === 0 && (
                <tr>
                  <td colSpan={5} className="py-12 text-center text-sm text-slate-500">
                    Tidak ada pegawai yang cocok dengan filter atau pencarian Anda.
                  </td>
                </tr>
              )}
            </tbody>
          </table>
        </div>

        {/* Mobile Cards */}
        <div className="md:hidden space-y-3">
          {filteredEmployees.map((emp) => {
            const unitLabel = resolveUnitDisplay({
              departmentId: emp.departmentId,
              subdepartmentId: emp.subdepartmentId,
              positionLabel: emp.positionLabel,
              role: emp.role,
            });
            const isSelf = currentAdmin?.uid === emp.id;
            const isPending = emp.approvalStatus === 'pending';
            const canDeletePermanently = !emp.active && !isPending && !isSelf && !emp.isAdmin;

            return (
              <div key={emp.id} className="bg-white rounded-xl border border-slate-200 p-4 space-y-3">
                <div className="flex items-start justify-between gap-2">
                  <div className="min-w-0">
                    <p className="font-semibold text-slate-900 text-sm truncate">{emp.name}</p>
                    <p className="text-xs font-mono tabular-nums text-slate-500 mt-0.5">{emp.nip}</p>
                  </div>
                  <div className="flex items-center gap-1 shrink-0">
                    {!isPending && (
                      <>
                        <button
                          type="button"
                          onClick={() => openEditModal(emp)}
                          aria-label={`Ubah ${emp.name}`}
                          className="p-2 text-slate-500 hover:text-[#07142F] rounded-lg"
                        >
                          <Pencil className="w-4 h-4" />
                        </button>
                        {!isSelf && (
                          <button
                            type="button"
                            onClick={() => handleToggleActive(emp)}
                            aria-label={
                              emp.active ? `Nonaktifkan ${emp.name}` : `Aktifkan ${emp.name}`
                            }
                            className="p-2 text-slate-500 hover:text-rose-700 rounded-lg"
                          >
                            {emp.active ? (
                              <UserX className="w-4 h-4" />
                            ) : (
                              <UserCheck className="w-4 h-4" />
                            )}
                          </button>
                        )}
                        {canDeletePermanently && (
                          <button
                            type="button"
                            disabled={processingUid === emp.id}
                            onClick={() => handleDeleteInactive(emp)}
                            aria-label={`Hapus permanen ${emp.name}`}
                            className="p-2 text-rose-600 hover:text-rose-800 rounded-lg disabled:opacity-50"
                          >
                            <Trash2 className="w-4 h-4" />
                          </button>
                        )}
                      </>
                    )}
                  </div>
                </div>
                <div className="flex flex-wrap gap-1.5 items-center text-xs">
                  <span className="px-2.5 py-0.5 rounded-md bg-slate-100 text-slate-700 font-medium">
                    {unitLabel}
                  </span>
                  {renderStatusBadge(emp)}
                  <span className="px-2 py-0.5 rounded-full bg-slate-100 text-slate-600 font-medium">
                    {emp.hasPin ? 'PIN Terdaftar' : 'PIN Belum Diatur'}
                  </span>
                </div>
                {isPending && (
                  <div className="flex items-center gap-2 pt-2 border-t border-slate-100">
                    <button
                      type="button"
                      disabled={processingUid === emp.id}
                      onClick={() => handleRejectPending(emp)}
                      className="flex-1 inline-flex items-center justify-center gap-1.5 px-3 py-2 rounded-lg text-xs font-semibold text-rose-700 bg-rose-50 border border-rose-200"
                    >
                      <XCircle className="w-3.5 h-3.5" />
                      <span>Tolak</span>
                    </button>
                    <button
                      type="button"
                      disabled={processingUid === emp.id}
                      onClick={() => handleApprovePending(emp)}
                      className="flex-1 inline-flex items-center justify-center gap-1.5 px-3 py-2 rounded-lg text-xs font-semibold text-white bg-emerald-600"
                    >
                      <CheckCircle2 className="w-3.5 h-3.5" />
                      <span>Terima</span>
                    </button>
                  </div>
                )}
              </div>
            );
          })}
          {filteredEmployees.length === 0 && (
            <p className="text-center text-slate-500 py-8 text-sm">Tidak ada pegawai ditemukan.</p>
          )}
        </div>

        {/* Add / Edit Modal */}
        {isModalOpen && (
          <div
            className="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/50 p-4"
            onClick={() => !isSubmitting && setIsModalOpen(false)}
          >
            <div
              role="dialog"
              aria-modal="true"
              aria-labelledby="employee-modal-title"
              className="bg-white rounded-2xl max-w-lg w-full border border-slate-200 shadow-2xl overflow-hidden max-h-[90vh] flex flex-col"
              onClick={(e) => e.stopPropagation()}
            >
              <div className="px-6 py-4 border-b border-slate-200 flex items-center justify-between">
                <h2 id="employee-modal-title" className="text-base font-bold text-slate-900">
                  {editingEmployee ? 'Ubah Data Pegawai' : 'Tambah Pegawai Baru'}
                </h2>
                <button
                  type="button"
                  disabled={isSubmitting}
                  onClick={() => setIsModalOpen(false)}
                  aria-label="Tutup dialog"
                  className="p-1.5 text-slate-400 hover:text-slate-700 rounded-lg"
                >
                  <X className="w-5 h-5" />
                </button>
              </div>

              <form
                onSubmit={handleSubmit}
                aria-labelledby="employee-modal-title"
                className="p-6 space-y-4 overflow-y-auto"
              >
                {formError && (
                  <div
                    role="alert"
                    className="p-3 bg-rose-50 border border-rose-200 rounded-lg text-xs font-medium text-rose-700 flex items-start gap-2"
                  >
                    <AlertCircle className="w-4 h-4 shrink-0 mt-0.5" aria-hidden="true" />
                    <span>{formError}</span>
                  </div>
                )}

                {!editingEmployee && (
                  <div className="p-3 bg-blue-50 border border-blue-200 rounded-lg flex items-start gap-2 text-xs text-blue-900">
                    <Info className="w-4 h-4 text-blue-600 shrink-0 mt-0.5" />
                    <span>
                      Akun dibuat oleh server dengan kata sandi awal instansi. Pegawai wajib mengganti
                      kata sandi dan membuat PIN 6 digit pribadi saat pertama login.
                    </span>
                  </div>
                )}

                <div>
                  <div className="flex items-center justify-between mb-1">
                    <label htmlFor="emp-nip" className="text-xs font-semibold text-slate-700">
                      NIP (18 digit)
                    </label>
                    <span className="text-[11px] font-mono tabular-nums text-slate-500">
                      {nip.length}/18
                    </span>
                  </div>
                  <input
                    id="emp-nip"
                    name="nip"
                    type="text"
                    inputMode="numeric"
                    autoCorrect="off"
                    autoCapitalize="none"
                    spellCheck={false}
                    required
                    disabled={Boolean(editingEmployee)}
                    maxLength={18}
                    placeholder="198503152010011002"
                    value={nip}
                    onChange={(e) => setNip(e.target.value.replace(/\D/g, ''))}
                    className="w-full px-3 py-2 bg-slate-50 border border-slate-200 rounded-lg text-sm font-mono tabular-nums disabled:opacity-60"
                  />
                </div>

                <div>
                  <label htmlFor="emp-name" className="block text-xs font-semibold text-slate-700 mb-1">
                    Nama Lengkap
                  </label>
                  <input
                    id="emp-name"
                    name="name"
                    type="text"
                    autoComplete="name"
                    required
                    placeholder="Nama lengkap beserta gelar"
                    value={name}
                    onChange={(e) => setName(e.target.value)}
                    className="w-full px-3 py-2 bg-slate-50 border border-slate-200 rounded-lg text-sm"
                  />
                </div>

                <div>
                  <label htmlFor="emp-role" className="block text-xs font-semibold text-slate-700 mb-1">
                    Jabatan
                  </label>
                  <select
                    id="emp-role"
                    name="role"
                    value={role}
                    onChange={(e) => handleRoleChange(e.target.value as JobRoleId)}
                    className="w-full px-3 py-2 bg-slate-50 border border-slate-200 rounded-lg text-sm"
                  >
                    {ROLES.map((r) => (
                      <option key={r.id} value={r.id}>
                        {r.label}
                      </option>
                    ))}
                  </select>
                </div>

                {isKepalaDivisi && (
                  <div>
                    <label
                      htmlFor="emp-division"
                      className="block text-xs font-semibold text-slate-700 mb-1"
                    >
                      Divisi
                    </label>
                    <select
                      id="emp-division"
                      name="division"
                      value={selectedDivision}
                      onChange={(e) => setSelectedDivision(e.target.value)}
                      className="w-full px-3 py-2 bg-slate-50 border border-slate-200 rounded-lg text-sm"
                    >
                      {DIVISIONS.map((div) => (
                        <option key={div} value={div}>
                          {div}
                        </option>
                      ))}
                    </select>
                  </div>
                )}

                {requiresDepartment && (
                  <div>
                    <label htmlFor="emp-dept" className="block text-xs font-semibold text-slate-700 mb-1">
                      Bagian
                    </label>
                    <select
                      id="emp-dept"
                      name="departmentId"
                      value={departmentId}
                      onChange={(e) => handleDepartmentChange(e.target.value)}
                      className="w-full px-3 py-2 bg-slate-50 border border-slate-200 rounded-lg text-sm"
                    >
                      {DEPARTMENTS.map((d) => (
                        <option key={d.id} value={d.id}>
                          {d.name}
                        </option>
                      ))}
                    </select>
                  </div>
                )}

                {requiresSubdepartment && (
                  <div>
                    <label
                      htmlFor="emp-subdept"
                      className="block text-xs font-semibold text-slate-700 mb-1"
                    >
                      Subbagian (Acuan Jadwal WFH)
                    </label>
                    <select
                      id="emp-subdept"
                      name="subdepartmentId"
                      value={subdepartmentId}
                      onChange={(e) => setSubdepartmentId(e.target.value)}
                      className="w-full px-3 py-2 bg-slate-50 border border-slate-200 rounded-lg text-sm"
                    >
                      {currentDept.subdepartments.map((s) => (
                        <option key={s.id} value={s.id}>
                          {s.name}
                        </option>
                      ))}
                    </select>
                  </div>
                )}

                {editingEmployee && (
                  <fieldset className="pt-3 border-t border-slate-200 space-y-3">
                    <legend className="text-xs font-bold text-slate-800 px-0">
                      Ganti Kata Sandi Pegawai (Opsional)
                    </legend>
                    <p id="emp-password-hint" className="text-[11px] text-slate-500">
                      Minimal 6 karakter. Kosongkan jika tidak ingin mengganti kata sandi pegawai.
                    </p>

                    <div>
                      <label
                        htmlFor="emp-new-password"
                        className="block text-xs font-semibold text-slate-700 mb-1"
                      >
                        Kata Sandi Baru
                      </label>
                      <div className="relative">
                        <input
                          id="emp-new-password"
                          name="newPassword"
                          type={showNewPassword ? 'text' : 'password'}
                          autoComplete="new-password"
                          minLength={6}
                          maxLength={128}
                          aria-describedby={
                            passwordTouched && passwordError
                              ? 'emp-password-hint emp-password-error'
                              : 'emp-password-hint'
                          }
                          aria-invalid={passwordTouched && Boolean(passwordError) ? 'true' : 'false'}
                          placeholder="Masukkan kata sandi baru (opsional)"
                          value={newPassword}
                          onChange={(e) => {
                            setNewPassword(e.target.value);
                            if (formError) setFormError('');
                          }}
                          onBlur={() => {
                            if (newPassword.length > 0) setPasswordTouched(true);
                          }}
                          className={`w-full px-3 py-2 pr-10 bg-slate-50 border rounded-lg text-sm ${
                            passwordTouched && passwordError
                              ? 'border-rose-400 bg-rose-50/40'
                              : 'border-slate-200'
                          }`}
                        />
                        <button
                          type="button"
                          aria-pressed={showNewPassword}
                          aria-label={
                            showNewPassword ? 'Sembunyikan kata sandi' : 'Tampilkan kata sandi'
                          }
                          onClick={() => setShowNewPassword((prev) => !prev)}
                          className="absolute right-2 top-1/2 -translate-y-1/2 p-1.5 text-slate-500 hover:text-slate-800 rounded"
                        >
                          {showNewPassword ? (
                            <EyeOff className="w-4 h-4" aria-hidden="true" />
                          ) : (
                            <Eye className="w-4 h-4" aria-hidden="true" />
                          )}
                        </button>
                      </div>
                      {passwordTouched && passwordError && (
                        <p
                          id="emp-password-error"
                          className="mt-1 text-xs text-rose-700 flex items-center gap-1"
                        >
                          <AlertCircle className="w-3.5 h-3.5 shrink-0" aria-hidden="true" />
                          <span>{passwordError}</span>
                        </p>
                      )}
                    </div>

                    {newPassword.length > 0 && (
                      <div>
                        <label
                          htmlFor="emp-confirm-password"
                          className="block text-xs font-semibold text-slate-700 mb-1"
                        >
                          Konfirmasi Kata Sandi Baru
                        </label>
                        <input
                          id="emp-confirm-password"
                          name="confirmPassword"
                          type={showNewPassword ? 'text' : 'password'}
                          autoComplete="new-password"
                          aria-describedby={
                            confirmTouched && confirmError ? 'emp-confirm-error' : undefined
                          }
                          aria-invalid={confirmTouched && Boolean(confirmError) ? 'true' : 'false'}
                          placeholder="Ulangi kata sandi baru"
                          value={confirmPassword}
                          onChange={(e) => {
                            setConfirmPassword(e.target.value);
                            if (formError) setFormError('');
                          }}
                          onBlur={() => setConfirmTouched(true)}
                          className={`w-full px-3 py-2 bg-slate-50 border rounded-lg text-sm ${
                            confirmTouched && confirmError
                              ? 'border-rose-400 bg-rose-50/40'
                              : 'border-slate-200'
                          }`}
                        />
                        {confirmTouched && confirmError && (
                          <p
                            id="emp-confirm-error"
                            className="mt-1 text-xs text-rose-700 flex items-center gap-1"
                          >
                            <AlertCircle className="w-3.5 h-3.5 shrink-0" aria-hidden="true" />
                            <span>{confirmError}</span>
                          </p>
                        )}
                      </div>
                    )}
                  </fieldset>
                )}

                <div className="pt-4 border-t border-slate-100 flex items-center justify-end gap-2.5">
                  <button
                    type="button"
                    disabled={isSubmitting}
                    onClick={() => setIsModalOpen(false)}
                    className="px-4 py-2 text-sm font-semibold text-slate-700 hover:bg-slate-100 rounded-lg transition-colors"
                  >
                    Batal
                  </button>
                  <button
                    type="submit"
                    disabled={isSubmitting}
                    className="inline-flex items-center gap-2 px-5 py-2 bg-[#D52832] hover:bg-[#B91C1C] text-white rounded-lg text-sm font-semibold transition-colors disabled:opacity-50"
                  >
                    <Check className="w-4 h-4" />
                    <span>
                      {isSubmitting
                        ? 'Menyimpan...'
                        : editingEmployee
                        ? 'Simpan Perubahan'
                        : 'Buat Akun Pegawai'}
                    </span>
                  </button>
                </div>
              </form>
            </div>
          </div>
        )}
      </main>
    </>
  );
}
