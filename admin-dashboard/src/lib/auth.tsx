'use client';

import React, { createContext, useContext, useState, useEffect, useCallback } from 'react';
import {
  EmailAuthProvider,
  reauthenticateWithCredential,
  signInWithEmailAndPassword,
  signOut as firebaseSignOut,
  onAuthStateChanged,
  updatePassword,
} from 'firebase/auth';
import { doc, getDoc, serverTimestamp, updateDoc } from 'firebase/firestore';
import { auth, db, isFirebaseConfigured } from './firebase';

export interface AdminUser {
  uid: string;
  email: string;
  nip: string;
  name: string;
  role: string;
  isAdmin: boolean;
}

export interface AuthActionResult {
  success: boolean;
  message?: string;
}

interface AuthContextType {
  user: AdminUser | null;
  loading: boolean;
  configured: boolean;
  login: (nip: string, password: string) => Promise<{ success: boolean; error?: string }>;
  logout: () => Promise<void>;
  changeOwnNip: (newNip: string, currentPassword: string) => Promise<AuthActionResult>;
  changeOwnPassword: (currentPassword: string, newPassword: string) => Promise<AuthActionResult>;
}

const AuthContext = createContext<AuthContextType | null>(null);

async function writePresence(uid: string, isOnline: boolean) {
  try {
    await updateDoc(doc(db, 'users', uid), {
      isOnline,
      lastSeenAt: serverTimestamp(),
    });
  } catch {
    // Non-blocking
  }
}

export function AuthProvider({ children }: { children: React.ReactNode }) {
  const [user, setUser] = useState<AdminUser | null>(null);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    if (!isFirebaseConfigured) {
      setLoading(false);
      return;
    }

    const unsubscribe = onAuthStateChanged(auth, async (firebaseUser) => {
      if (firebaseUser) {
        try {
          const userDoc = await getDoc(doc(db, 'users', firebaseUser.uid));
          if (userDoc.exists()) {
            const data = userDoc.data();
            const isActive = data.active !== false;
            const isAdmin = data.isAdmin === true || data.role === 'admin';
            if (isActive && isAdmin) {
              setUser({
                uid: firebaseUser.uid,
                email: firebaseUser.email || '',
                nip: data.nip || '',
                name: data.name || 'Administrator',
                role: data.role || 'admin',
                isAdmin: true,
              });
              void writePresence(firebaseUser.uid, true);
            } else {
              await firebaseSignOut(auth);
              setUser(null);
            }
          } else {
            setUser(null);
          }
        } catch {
          setUser(null);
        }
      } else {
        setUser(null);
      }
      setLoading(false);
    });

    return () => unsubscribe();
  }, []);

  useEffect(() => {
    if (!isFirebaseConfigured || !user?.uid) return;
    const uid = user.uid;
    const heartbeat = window.setInterval(() => {
      if (document.visibilityState === 'visible') {
        void writePresence(uid, true);
      }
    }, 120_000);

    const handleVisibility = () => {
      void writePresence(uid, document.visibilityState === 'visible');
    };
    const handleBeforeUnload = () => {
      void writePresence(uid, false);
    };

    document.addEventListener('visibilitychange', handleVisibility);
    window.addEventListener('beforeunload', handleBeforeUnload);

    return () => {
      window.clearInterval(heartbeat);
      document.removeEventListener('visibilitychange', handleVisibility);
      window.removeEventListener('beforeunload', handleBeforeUnload);
    };
  }, [user?.uid]);

  const login = async (nip: string, password: string) => {
    if (!isFirebaseConfigured) {
      return {
        success: false,
        error:
          'Konfigurasi Firebase (.env.local) belum diatur. Hubungi pengelola sistem untuk melengkapi kredensial proyek.',
      };
    }

    try {
      const cleanNip = nip.trim();
      if (!/^\d{18}$/.test(cleanNip)) {
        return { success: false, error: 'NIP wajib terdiri dari tepat 18 digit angka.' };
      }

      const primaryEmail = `${cleanNip}@nip.hadir.invalid`;
      const legacyEmail = `${cleanNip}@kpu.go.id`;

      let credential;
      try {
        credential = await signInWithEmailAndPassword(auth, primaryEmail, password);
      } catch (err: unknown) {
        const code = (err as { code?: string })?.code;
        if (
          code === 'auth/user-not-found' ||
          code === 'auth/invalid-credential' ||
          code === 'auth/invalid-email'
        ) {
          credential = await signInWithEmailAndPassword(auth, legacyEmail, password);
        } else {
          throw err;
        }
      }

      await credential.user.getIdTokenResult(true);
      const userDoc = await getDoc(doc(db, 'users', credential.user.uid));
      if (!userDoc.exists()) {
        await firebaseSignOut(auth);
        return { success: false, error: 'Profil pengguna tidak ditemukan di database.' };
      }

      const userData = userDoc.data();
      if (userData.active === false) {
        await firebaseSignOut(auth);
        return {
          success: false,
          error: 'Akun Anda sedang dinonaktifkan. Hubungi Administrator Utama Sekretariat.',
        };
      }
      if (userData.isAdmin !== true && userData.role !== 'admin') {
        await firebaseSignOut(auth);
        return {
          success: false,
          error:
            'Akses ditolak. Akun Pegawai hanya dapat masuk melalui aplikasi mobile Presensi KPU Sulut.',
        };
      }

      void writePresence(credential.user.uid, true);

      setUser({
        uid: credential.user.uid,
        email: credential.user.email || '',
        nip: userData.nip || cleanNip,
        name: userData.name || 'Administrator',
        role: userData.role || 'admin',
        isAdmin: true,
      });

      return { success: true };
    } catch (e: unknown) {
      const err = e as { code?: string; message?: string };
      let msg = 'Gagal masuk ke portal administrator.';
      switch (err.code) {
        case 'auth/user-not-found':
        case 'auth/invalid-credential':
        case 'auth/wrong-password':
          msg = 'NIP atau kata sandi tidak cocok.';
          break;
        case 'auth/user-disabled':
          msg = 'Akun dinonaktifkan oleh pengelola sistem.';
          break;
        case 'auth/too-many-requests':
          msg = 'Terlalu banyak percobaan gagal. Silakan tunggu beberapa menit sebelum mencoba lagi.';
          break;
        case 'auth/network-request-failed':
          msg = 'Tidak dapat terhubung ke server autentikasi. Periksa koneksi internet Anda.';
          break;
        default:
          msg = err.message || msg;
          break;
      }
      return { success: false, error: msg };
    }
  };

  const changeOwnNip = useCallback(
    async (newNip: string, currentPassword: string): Promise<AuthActionResult> => {
      const cleanNip = newNip.trim();
      if (!/^\d{18}$/.test(cleanNip)) {
        return { success: false, message: 'NIP baru harus terdiri dari tepat 18 digit angka.' };
      }
      const fbUser = auth.currentUser;
      if (!fbUser || !fbUser.email) {
        return { success: false, message: 'Sesi login tidak aktif. Silakan masuk kembali.' };
      }
      if (user?.nip === cleanNip) {
        return { success: false, message: 'NIP baru harus berbeda dari NIP saat ini.' };
      }
      try {
        const cred = EmailAuthProvider.credential(fbUser.email, currentPassword);
        await reauthenticateWithCredential(fbUser, cred);
        const token = await fbUser.getIdToken();
        const res = await fetch('/api/admin/users', {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            Authorization: `Bearer ${token}`,
          },
          body: JSON.stringify({ action: 'changeOwnNip', newNip: cleanNip }),
        });
        const json = (await res.json()) as { success?: boolean; message?: string };
        if (!res.ok || !json.success) {
          return { success: false, message: json.message || 'Gagal memperbarui NIP administrator.' };
        }
        await fbUser.reload();
        setUser((prev) =>
          prev
            ? {
                ...prev,
                nip: cleanNip,
                email: `${cleanNip}@nip.hadir.invalid`,
              }
            : prev
        );
        return {
          success: true,
          message:
            json.message ||
            'NIP administrator berhasil diperbarui. Gunakan NIP baru saat masuk berikutnya.',
        };
      } catch (e: unknown) {
        const err = e as { code?: string; message?: string };
        const code = String(err?.code || '').toLowerCase();
        if (code.includes('wrong-password') || code.includes('invalid-credential')) {
          return { success: false, message: 'Kata sandi saat ini tidak cocok.' };
        }
        if (
          code.includes('not-found') ||
          code.includes('unimplemented') ||
          code.includes('unavailable') ||
          code === 'functions/internal'
        ) {
          return {
            success: false,
            message:
              'Layanan server Ganti NIP (Cloud Functions) belum di-deploy di Firebase.',
          };
        }
        return {
          success: false,
          message:
            err?.message?.replace(/^Firebase:\s*/i, '') || 'Gagal memperbarui NIP administrator.',
        };
      }
    },
    [user?.nip]
  );

  const changeOwnPassword = useCallback(
    async (currentPassword: string, newPassword: string): Promise<AuthActionResult> => {
      if (newPassword.length < 6 || newPassword.length > 128) {
        return { success: false, message: 'Kata sandi baru minimal 6 karakter.' };
      }
      const fbUser = auth.currentUser;
      if (!fbUser || !fbUser.email) {
        return { success: false, message: 'Sesi login tidak aktif. Silakan masuk kembali.' };
      }
      try {
        const cred = EmailAuthProvider.credential(fbUser.email, currentPassword);
        await reauthenticateWithCredential(fbUser, cred);
        await updatePassword(fbUser, newPassword);
        return {
          success: true,
          message: 'Kata sandi administrator berhasil diperbarui.',
        };
      } catch (e: unknown) {
        const err = e as { code?: string; message?: string };
        const code = String(err?.code || '').toLowerCase();
        if (code.includes('wrong-password') || code.includes('invalid-credential')) {
          return { success: false, message: 'Kata sandi saat ini tidak cocok.' };
        }
        if (code.includes('weak-password')) {
          return { success: false, message: 'Kata sandi terlalu lemah. Gunakan minimal 6 karakter.' };
        }
        return {
          success: false,
          message:
            err?.message?.replace(/^Firebase:\s*/i, '') || 'Gagal memperbarui kata sandi.',
        };
      }
    },
    []
  );

  const logout = useCallback(async () => {
    if (user?.uid) {
      await writePresence(user.uid, false);
    }
    await firebaseSignOut(auth);
    setUser(null);
  }, [user?.uid]);

  return (
    <AuthContext.Provider
      value={{
        user,
        loading,
        configured: isFirebaseConfigured,
        login,
        logout,
        changeOwnNip,
        changeOwnPassword,
      }}
    >
      {children}
    </AuthContext.Provider>
  );
}

export function useAdminAuth() {
  const context = useContext(AuthContext);
  if (!context) {
    throw new Error('useAdminAuth must be used within an AuthProvider');
  }
  return context;
}
