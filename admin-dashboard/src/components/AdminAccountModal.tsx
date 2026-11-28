'use client';

import React, { useEffect, useState } from 'react';
import { useAdminAuth } from '@/lib/auth';
import { useFeedback } from '@/components/FeedbackProvider';
import {
  X,
  BadgeCheck,
  Lock,
  Eye,
  EyeOff,
  Check,
  AlertCircle,
} from 'lucide-react';

interface AdminAccountModalProps {
  open: boolean;
  onClose: () => void;
}

export default function AdminAccountModal({ open, onClose }: AdminAccountModalProps) {
  const { user, changeOwnNip, changeOwnPassword } = useAdminAuth();
  const { showToast } = useFeedback();

  const [tab, setTab] = useState<'nip' | 'password'>('nip');
  const [busy, setBusy] = useState(false);
  const [errorMsg, setErrorMsg] = useState('');

  // NIP form state
  const [newNip, setNewNip] = useState('');
  const [nipCurrentPass, setNipCurrentPass] = useState('');
  const [showNipPass, setShowNipPass] = useState(false);

  // Password form state
  const [currentPass, setCurrentPass] = useState('');
  const [newPass, setNewPass] = useState('');
  const [confirmPass, setConfirmPass] = useState('');
  const [showPass, setShowPass] = useState(false);
  const [passTouched, setPassTouched] = useState(false);
  const [confirmTouched, setConfirmTouched] = useState(false);

  useEffect(() => {
    if (!open) return;
    setErrorMsg('');
    setNewNip('');
    setNipCurrentPass('');
    setCurrentPass('');
    setNewPass('');
    setConfirmPass('');
    setPassTouched(false);
    setConfirmTouched(false);

    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape' && !busy) onClose();
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [open, busy, onClose]);

  if (!open) return null;

  const newPassError =
    newPass.length > 0 && newPass.length < 6 ? 'Kata sandi baru minimal 6 karakter.' : '';
  const confirmPassError =
    confirmPass.length > 0 && confirmPass !== newPass
      ? 'Konfirmasi kata sandi tidak cocok.'
      : '';

  const handleNipSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setErrorMsg('');
    if (!/^\d{18}$/.test(newNip.trim())) {
      setErrorMsg('NIP baru harus terdiri dari tepat 18 digit angka.');
      return;
    }
    if (!nipCurrentPass) {
      setErrorMsg('Masukkan kata sandi saat ini untuk verifikasi.');
      return;
    }
    setBusy(true);
    try {
      const res = await changeOwnNip(newNip.trim(), nipCurrentPass);
      if (!res.success) {
        setErrorMsg(res.message || 'Gagal memperbarui NIP.');
        return;
      }
      showToast('success', 'NIP Diperbarui', res.message);
      onClose();
    } finally {
      setBusy(false);
    }
  };

  const handlePasswordSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setErrorMsg('');
    setPassTouched(true);
    setConfirmTouched(true);
    if (!currentPass) {
      setErrorMsg('Masukkan kata sandi saat ini.');
      return;
    }
    if (newPass.length < 6) {
      setErrorMsg('Kata sandi baru minimal 6 karakter.');
      return;
    }
    if (newPass !== confirmPass) {
      setErrorMsg('Konfirmasi kata sandi baru tidak cocok.');
      return;
    }
    setBusy(true);
    try {
      const res = await changeOwnPassword(currentPass, newPass);
      if (!res.success) {
        setErrorMsg(res.message || 'Gagal memperbarui kata sandi.');
        return;
      }
      showToast('success', 'Kata Sandi Diperbarui', res.message);
      onClose();
    } finally {
      setBusy(false);
    }
  };

  return (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/50 p-4"
      onClick={() => !busy && onClose()}
    >
      <div
        role="dialog"
        aria-modal="true"
        aria-labelledby="admin-account-modal-title"
        className="bg-white rounded-2xl max-w-md w-full border border-slate-200 shadow-2xl overflow-hidden"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="px-6 py-4 border-b border-slate-200 flex items-center justify-between">
          <div>
            <h2 id="admin-account-modal-title" className="text-base font-bold text-slate-900">
              Pengaturan Akun Admin
            </h2>
            <p className="text-xs text-slate-500 font-mono tabular-nums mt-0.5">
              {user?.name} • {user?.nip}
            </p>
          </div>
          <button
            type="button"
            disabled={busy}
            onClick={onClose}
            aria-label="Tutup dialog"
            className="p-1.5 text-slate-400 hover:text-slate-700 rounded-lg"
          >
            <X className="w-5 h-5" />
          </button>
        </div>

        {/* Mode Switch */}
        <div className="px-6 pt-4">
          <div className="grid grid-cols-2 gap-1.5 p-1 bg-slate-100 rounded-lg">
            <button
              type="button"
              onClick={() => {
                setTab('nip');
                setErrorMsg('');
              }}
              className={`inline-flex items-center justify-center gap-1.5 py-2 rounded-md text-xs font-semibold transition-colors ${
                tab === 'nip'
                  ? 'bg-[#07142F] text-white'
                  : 'text-slate-600 hover:text-slate-900'
              }`}
            >
              <BadgeCheck className="w-3.5 h-3.5" aria-hidden="true" />
              <span>Ganti NIP</span>
            </button>
            <button
              type="button"
              onClick={() => {
                setTab('password');
                setErrorMsg('');
              }}
              className={`inline-flex items-center justify-center gap-1.5 py-2 rounded-md text-xs font-semibold transition-colors ${
                tab === 'password'
                  ? 'bg-[#07142F] text-white'
                  : 'text-slate-600 hover:text-slate-900'
              }`}
            >
              <Lock className="w-3.5 h-3.5" aria-hidden="true" />
              <span>Ganti Kata Sandi</span>
            </button>
          </div>
        </div>

        {tab === 'nip' ? (
          <form onSubmit={handleNipSubmit} className="p-6 space-y-4">
            {errorMsg && (
              <div
                role="alert"
                className="p-3 bg-rose-50 border border-rose-200 rounded-lg text-xs font-medium text-rose-700 flex items-start gap-2"
              >
                <AlertCircle className="w-4 h-4 shrink-0 mt-0.5" aria-hidden="true" />
                <span>{errorMsg}</span>
              </div>
            )}

            <div>
              <div className="flex items-center justify-between mb-1">
                <label htmlFor="admin-new-nip" className="text-xs font-semibold text-slate-700">
                  NIP Baru (18 digit)
                </label>
                <span className="text-[11px] font-mono tabular-nums text-slate-500">
                  {newNip.length}/18
                </span>
              </div>
              <input
                id="admin-new-nip"
                name="newNip"
                type="text"
                inputMode="numeric"
                autoCorrect="off"
                autoCapitalize="none"
                spellCheck={false}
                maxLength={18}
                required
                placeholder="198001012005011002"
                value={newNip}
                onChange={(e) => setNewNip(e.target.value.replace(/\D/g, ''))}
                className="w-full px-3 py-2 bg-slate-50 border border-slate-200 rounded-lg text-sm font-mono tabular-nums"
              />
            </div>

            <div>
              <label
                htmlFor="admin-nip-current-pass"
                className="block text-xs font-semibold text-slate-700 mb-1"
              >
                Kata Sandi Saat Ini (Verifikasi)
              </label>
              <div className="relative">
                <input
                  id="admin-nip-current-pass"
                  name="currentPassword"
                  type={showNipPass ? 'text' : 'password'}
                  autoComplete="current-password"
                  required
                  placeholder="Masukkan kata sandi saat ini"
                  value={nipCurrentPass}
                  onChange={(e) => setNipCurrentPass(e.target.value)}
                  className="w-full px-3 py-2 pr-10 bg-slate-50 border border-slate-200 rounded-lg text-sm"
                />
                <button
                  type="button"
                  aria-pressed={showNipPass}
                  aria-label={showNipPass ? 'Sembunyikan kata sandi' : 'Tampilkan kata sandi'}
                  onClick={() => setShowNipPass((v) => !v)}
                  className="absolute right-2 top-1/2 -translate-y-1/2 p-1.5 text-slate-500 hover:text-slate-800 rounded"
                >
                  {showNipPass ? (
                    <EyeOff className="w-4 h-4" aria-hidden="true" />
                  ) : (
                    <Eye className="w-4 h-4" aria-hidden="true" />
                  )}
                </button>
              </div>
            </div>

            <div className="pt-3 border-t border-slate-100 flex items-center justify-end gap-2">
              <button
                type="button"
                disabled={busy}
                onClick={onClose}
                className="px-4 py-2 text-sm font-semibold text-slate-700 hover:bg-slate-100 rounded-lg"
              >
                Batal
              </button>
              <button
                type="submit"
                disabled={busy}
                className="inline-flex items-center gap-1.5 px-4 py-2 bg-[#D52832] hover:bg-[#B91C1C] text-white rounded-lg text-sm font-semibold disabled:opacity-50"
              >
                <Check className="w-4 h-4" />
                <span>{busy ? 'Menyimpan...' : 'Simpan NIP'}</span>
              </button>
            </div>
          </form>
        ) : (
          <form onSubmit={handlePasswordSubmit} className="p-6 space-y-4">
            {errorMsg && (
              <div
                role="alert"
                className="p-3 bg-rose-50 border border-rose-200 rounded-lg text-xs font-medium text-rose-700 flex items-start gap-2"
              >
                <AlertCircle className="w-4 h-4 shrink-0 mt-0.5" aria-hidden="true" />
                <span>{errorMsg}</span>
              </div>
            )}

            <div>
              <label
                htmlFor="admin-current-pass"
                className="block text-xs font-semibold text-slate-700 mb-1"
              >
                Kata Sandi Saat Ini
              </label>
              <input
                id="admin-current-pass"
                name="currentPassword"
                type={showPass ? 'text' : 'password'}
                autoComplete="current-password"
                required
                placeholder="Masukkan kata sandi saat ini"
                value={currentPass}
                onChange={(e) => setCurrentPass(e.target.value)}
                className="w-full px-3 py-2 bg-slate-50 border border-slate-200 rounded-lg text-sm"
              />
            </div>

            <div>
              <label
                htmlFor="admin-new-pass"
                className="block text-xs font-semibold text-slate-700 mb-1"
              >
                Kata Sandi Baru
              </label>
              <p id="admin-pass-hint" className="text-[11px] text-slate-500 mb-1.5">
                Minimal 6 karakter.
              </p>
              <div className="relative">
                <input
                  id="admin-new-pass"
                  name="newPassword"
                  type={showPass ? 'text' : 'password'}
                  autoComplete="new-password"
                  minLength={6}
                  maxLength={128}
                  required
                  aria-describedby={
                    passTouched && newPassError
                      ? 'admin-pass-hint admin-pass-err'
                      : 'admin-pass-hint'
                  }
                  aria-invalid={passTouched && Boolean(newPassError) ? 'true' : 'false'}
                  placeholder="Masukkan kata sandi baru"
                  value={newPass}
                  onChange={(e) => setNewPass(e.target.value)}
                  onBlur={() => setPassTouched(true)}
                  className="w-full px-3 py-2 pr-10 bg-slate-50 border border-slate-200 rounded-lg text-sm"
                />
                <button
                  type="button"
                  aria-pressed={showPass}
                  aria-label={showPass ? 'Sembunyikan kata sandi' : 'Tampilkan kata sandi'}
                  onClick={() => setShowPass((v) => !v)}
                  className="absolute right-2 top-1/2 -translate-y-1/2 p-1.5 text-slate-500 hover:text-slate-800 rounded"
                >
                  {showPass ? (
                    <EyeOff className="w-4 h-4" aria-hidden="true" />
                  ) : (
                    <Eye className="w-4 h-4" aria-hidden="true" />
                  )}
                </button>
              </div>
              {passTouched && newPassError && (
                <p id="admin-pass-err" className="mt-1 text-xs text-rose-700 flex items-center gap-1">
                  <AlertCircle className="w-3.5 h-3.5 shrink-0" aria-hidden="true" />
                  <span>{newPassError}</span>
                </p>
              )}
            </div>

            <div>
              <label
                htmlFor="admin-confirm-pass"
                className="block text-xs font-semibold text-slate-700 mb-1"
              >
                Konfirmasi Kata Sandi Baru
              </label>
              <input
                id="admin-confirm-pass"
                name="confirmPassword"
                type={showPass ? 'text' : 'password'}
                autoComplete="new-password"
                required
                aria-invalid={confirmTouched && Boolean(confirmPassError) ? 'true' : 'false'}
                placeholder="Ulangi kata sandi baru"
                value={confirmPass}
                onChange={(e) => setConfirmPass(e.target.value)}
                onBlur={() => setConfirmTouched(true)}
                className="w-full px-3 py-2 bg-slate-50 border border-slate-200 rounded-lg text-sm"
              />
              {confirmTouched && confirmPassError && (
                <p className="mt-1 text-xs text-rose-700 flex items-center gap-1">
                  <AlertCircle className="w-3.5 h-3.5 shrink-0" aria-hidden="true" />
                  <span>{confirmPassError}</span>
                </p>
              )}
            </div>

            <div className="pt-3 border-t border-slate-100 flex items-center justify-end gap-2">
              <button
                type="button"
                disabled={busy}
                onClick={onClose}
                className="px-4 py-2 text-sm font-semibold text-slate-700 hover:bg-slate-100 rounded-lg"
              >
                Batal
              </button>
              <button
                type="submit"
                disabled={busy}
                className="inline-flex items-center gap-1.5 px-4 py-2 bg-[#D52832] hover:bg-[#B91C1C] text-white rounded-lg text-sm font-semibold disabled:opacity-50"
              >
                <Check className="w-4 h-4" />
                <span>{busy ? 'Menyimpan...' : 'Simpan Sandi'}</span>
              </button>
            </div>
          </form>
        )}
      </div>
    </div>
  );
}
