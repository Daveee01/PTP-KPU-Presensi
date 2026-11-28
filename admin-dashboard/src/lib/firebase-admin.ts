import { cert, getApp, getApps, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';

const projectId = process.env.NEXT_PUBLIC_FIREBASE_PROJECT_ID || 'ptp-kpu-presensi';

function getAdminApp() {
  if (getApps().length > 0) {
    return getApp();
  }

  // ponytail: single env var holds the entire service-account JSON; switch to GOOGLE_APPLICATION_CREDENTIALS file path for non-Vercel envs
  const sa = process.env.FIREBASE_SERVICE_ACCOUNT_KEY;
  if (sa) {
    return initializeApp({
      credential: cert(JSON.parse(sa)),
      projectId,
    });
  }

  // Fallback: local dev with GOOGLE_APPLICATION_CREDENTIALS file
  return initializeApp({ projectId });
}

export const adminApp = getAdminApp();
export const adminAuth = getAuth(adminApp);
export const adminDb = getFirestore(adminApp);
