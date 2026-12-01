import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createUserService, validateAssignment } from '../src/user_service.js';
import { createPinService, hashPin, comparePinHash } from '../src/pin_service.js';
import {
  createAttendanceService,
  isWfhAllowed,
  toWitaParts,
  haversineMeters,
  computeWorkedMinutes,
  evaluateAttendanceStatus,
  isBeforeCheckInOpen,
  isPastCheckInCutoff,
  isPastCheckOutCutoff,
} from '../src/attendance_service.js';

function createFakeDb(initialDocs = {}) {
  const store = new Map(Object.entries(initialDocs).map(([k, v]) => [k, structuredClone(v)]));
  const makeRef = (path) => ({
    path,
    async get() {
      const val = store.get(path);
      return { exists: val !== undefined, data: () => (val ? structuredClone(val) : undefined), ref: makeRef(path) };
    },
    async create(data) {
      if (store.has(path)) throw Object.assign(new Error('exists'), { code: 'already-exists' });
      store.set(path, structuredClone(data));
    },
    async set(data, opts) {
      if (opts?.merge && store.has(path)) {
        store.set(path, { ...store.get(path), ...structuredClone(data) });
      } else {
        store.set(path, structuredClone(data));
      }
    },
    async update(data) {
      if (!store.has(path)) throw Object.assign(new Error('not found'), { code: 'not-found' });
      const cur = { ...store.get(path) };
      for (const [k, v] of Object.entries(data)) {
        if (v && v.__delete) delete cur[k];
        else cur[k] = structuredClone(v);
      }
      store.set(path, cur);
    },
    async delete() {
      store.delete(path);
    },
  });
  return {
    _store: store,
    doc: (p) => makeRef(p),
    collection: (col) => ({
      doc: (id) => makeRef(`${col}/${id}`),
      where: (field, op, value) => ({
        async get() {
          const docs = [];
          for (const [k, v] of store.entries()) {
            if (!k.startsWith(`${col}/`)) continue;
            if (op === '==' && v?.[field] === value) {
              docs.push({
                id: k.slice(col.length + 1),
                ref: makeRef(k),
                data: () => structuredClone(v),
              });
            }
          }
          return { docs, size: docs.length };
        },
      }),
    }),
    async runTransaction(fn) {
      const tx = {
        get: (ref) => ref.get(),
        set: (ref, data) => ref.set(data),
        update: (ref, data) => ref.update(data),
      };
      return fn(tx);
    },
  };
}

const fakeFieldValue = {
  serverTimestamp: () => ({ __serverTimestamp: true }),
  delete: () => ({ __delete: true }),
};

test('validateAssignment enforces hierarchy and supports positionLabel', () => {
  const valid = validateAssignment({
    nip: '199001012020011001',
    name: 'Budi Santoso',
    role: 'staff',
    departmentId: 'keuangan_umum_logistik',
    subdepartmentId: 'keuangan',
    positionLabel: 'Analis Keuangan',
  });
  assert.equal(valid.positionLabel, 'Analis Keuangan');
  assert.throws(() =>
    validateAssignment({
      nip: '199001012020011001',
      name: 'Budi',
      role: 'kepala_bagian',
      departmentId: 'keuangan_umum_logistik',
      subdepartmentId: 'keuangan',
    })
  );
});

test('pin_service hashes PIN securely, rejects weak PINs, and locks after 5 wrong attempts', async () => {
  const { hash, salt } = hashPin('482913');
  assert.equal(comparePinHash('482913', hash, salt), true);
  assert.equal(comparePinHash('482914', hash, salt), false);

  const db = createFakeDb({
    'users/nip_199001012020011001': {
      uid: 'nip_199001012020011001',
      nip: '199001012020011001',
      name: 'Pegawai Uji',
      active: true,
      mustChangePassword: false,
      sessionVersion: 'sv-1',
    },
  });
  let clockMs = 1_700_000_000_000;
  const pinService = createPinService({ db, now: () => clockMs, fieldValue: fakeFieldValue });
  const reqBase = { auth: { uid: 'nip_199001012020011001', token: { sessionVersion: 'sv-1' } } };

  await assert.rejects(
    pinService.setAttendancePin({ ...reqBase, data: { newPin: '123456' } }),
    (e) => e.code === 'invalid-argument'
  );

  await pinService.setAttendancePin({ ...reqBase, data: { newPin: '482913' } });
  const userDoc = db._store.get('users/nip_199001012020011001');
  assert.equal(userDoc.hasPin, true);
  assert.equal(userDoc.pin, undefined);
  assert.ok(db._store.get('userSecrets/nip_199001012020011001').pinHash);

  for (let i = 0; i < 4; i++) {
    await assert.rejects(
      pinService.verifyAttendancePin({ ...reqBase, data: { pin: '999999' } }),
      (e) => e.code === 'permission-denied'
    );
  }
  await assert.rejects(
    pinService.verifyAttendancePin({ ...reqBase, data: { pin: '999999' } }),
    (e) => e.code === 'resource-exhausted'
  );
  // Locked even for correct PIN until 15 min passes
  await assert.rejects(
    pinService.verifyAttendancePin({ ...reqBase, data: { pin: '482913' } }),
    (e) => e.code === 'resource-exhausted'
  );
  clockMs += 16 * 60 * 1000;
  const ok = await pinService.verifyAttendancePin({ ...reqBase, data: { pin: '482913' } });
  assert.equal(ok.verified, true);
});

test('attendance_service enforces WITA server time, holidays, geofence, WFH schedule, and ISHOMA', async () => {
  // 2026-11-26 is Thursday; 08:15 WITA = 00:15 UTC
  const thuMorning = new Date('2026-11-26T00:15:00.000Z');
  const parts = toWitaParts(thuMorning);
  assert.equal(parts.dateKey, '2026-11-26');
  assert.equal(parts.hour, 8);
  assert.equal(parts.minute, 15);
  assert.equal(parts.dayName, 'Kamis');

  const thuAfternoon = new Date('2026-11-26T08:00:00.000Z'); // 16:00 WITA
  const worked = computeWorkedMinutes(thuMorning, thuAfternoon);
  assert.equal(worked, 405); // 7h45m - 1h istirahat (12:00-13:00) = 6h45m = 405m

  // 2026-11-27 is Friday; 08:00–16:30 WITA minus 2h ISHOMA (11:30–13:30) = 6h30m = 390m
  const friMorning = new Date('2026-11-27T00:00:00.000Z'); // 08:00 WITA
  const friAfternoon = new Date('2026-11-27T08:30:00.000Z'); // 16:30 WITA
  assert.equal(computeWorkedMinutes(friMorning, friAfternoon), 390);

  const statusRes = evaluateAttendanceStatus({ enteredDate: thuMorning, exitedDate: thuAfternoon });
  assert.equal(statusRes.lateMinutes, 15);
  assert.equal(statusRes.earlyLeaveMinutes, 0);
  assert.equal(statusRes.status, 'Terlambat');
  assert.ok(haversineMeters(1.4748, 124.8421, 1.4748, 124.8421) < 1);
  assert.equal(isWfhAllowed('Jumat', 'keuangan', { keuangan: ['Selasa', 'Jumat'] }), true);
  assert.equal(isWfhAllowed('Jumat', 'Keuangan', { keuangan: ['Selasa', 'Jumat'] }), true);
  assert.equal(isWfhAllowed('Kamis', 'Keuangan', { keuangan: ['Selasa', 'Jumat'] }), false);
  // 2-group WFH split inside same subbagian (Kelompok A vs Kelompok B)
  const splitSchedule = {
    keuangan: ['Selasa', 'Jumat'],
    keuangan__A: ['Selasa', 'Kamis'],
    keuangan__B: ['Rabu', 'Jumat'],
  };
  assert.equal(isWfhAllowed('Selasa', 'keuangan', splitSchedule, 'A'), true);
  assert.equal(isWfhAllowed('Selasa', 'keuangan', splitSchedule, 'B'), false);
  assert.equal(isWfhAllowed('Rabu', 'keuangan', splitSchedule, 'B'), true);
  assert.equal(isWfhAllowed('Rabu', 'keuangan', splitSchedule, 'A'), false);

  const db = createFakeDb({
    'users/nip_199001012020011001': {
      uid: 'nip_199001012020011001',
      nip: '199001012020011001',
      name: 'Pegawai Uji',
      role: 'staff',
      departmentId: 'keuangan_umum_logistik',
      subdepartmentId: 'keuangan',
      active: true,
      mustChangePassword: false,
      sessionVersion: 'sv-1',
    },
    'settings/general': {
      latitude: 1.4748,
      longitude: 124.8421,
      radius: 100,
      wfhSchedule: { keuangan: ['Selasa', 'Jumat'] },
      holidays: [{ date: '2026-12-25', name: 'Hari Raya Natal' }],
    },
  });

  const authReq = { auth: { uid: 'nip_199001012020011001', token: { sessionVersion: 'sv-1' } } };

  // Fake GPS rejected
  const svcThu = createAttendanceService({ db, clock: () => thuMorning, fieldValue: fakeFieldValue });
  await assert.rejects(
    svcThu.recordAttendance({
      ...authReq,
      data: { action: 'check_in', authMethod: 'biometric', latitude: 1.4748, longitude: 124.8421, isMocked: true },
    }),
    (e) => e.code === 'permission-denied'
  );

  // Outside geofence rejected on WFO day (Thursday)
  await assert.rejects(
    svcThu.recordAttendance({
      ...authReq,
      data: { action: 'check_in', authMethod: 'biometric', latitude: 1.49, longitude: 124.86, accuracyMeters: 15 },
    }),
    (e) => e.code === 'failed-precondition'
  );

  // Valid WFO check-in
  const inRes = await svcThu.recordAttendance({
    ...authReq,
    data: {
      action: 'check_in',
      authMethod: 'biometric',
      latitude: 1.4749,
      longitude: 124.8421,
      accuracyMeters: 12,
      selfieUrl: 'https://firebasestorage.googleapis.com/v0/b/test/o/selfie.jpg',
    },
  });
  assert.equal(inRes.mode, 'WFO');
  assert.equal(inRes.lateMinutes, 15);
  assert.equal(inRes.status, 'Terlambat');

  // Duplicate check-in rejected
  await assert.rejects(
    svcThu.recordAttendance({
      ...authReq,
      data: { action: 'check_in', authMethod: 'biometric', latitude: 1.4749, longitude: 124.8421, accuracyMeters: 12 },
    }),
    (e) => e.code === 'already-exists'
  );

  // Valid check-out at 15:30 WITA (30 min early)
  const thuEarlyOut = new Date('2026-11-26T07:30:00.000Z');
  const svcOut = createAttendanceService({ db, clock: () => thuEarlyOut, fieldValue: fakeFieldValue });
  const outRes = await svcOut.recordAttendance({
    ...authReq,
    data: { action: 'check_out', authMethod: 'biometric', latitude: 1.4749, longitude: 124.8421, accuracyMeters: 10 },
  });
  assert.equal(outRes.earlyLeaveMinutes, 30);
  assert.equal(outRes.status, 'Terlambat & Pulang Cepat');

  // Holiday blocked (2026-12-25 is Friday) when not a Tahapan workday
  const svcHoliday = createAttendanceService({
    db,
    clock: () => new Date('2026-12-25T00:00:00.000Z'),
    fieldValue: fakeFieldValue,
  });
  await assert.rejects(
    svcHoliday.recordAttendance({ ...authReq, data: { action: 'check_in', authMethod: 'biometric' } }),
    (e) => e.code === 'failed-precondition'
  );

  // Holiday OPENED as Tahapan WFH day -> check-in allowed WITHOUT GPS/radius restriction!
  await db.doc('settings/general').update({
    tahapanWorkdays: [{ date: '2026-12-25', name: 'Tahapan Rekapitulasi Natal', mode: 'WFH' }],
  });
  const tahapanWfhRes = await svcHoliday.recordAttendance({
    ...authReq,
    data: { action: 'check_in', authMethod: 'biometric', latitude: 1.55, longitude: 124.95, accuracyMeters: 15 },
  });
  assert.equal(tahapanWfhRes.mode, 'WFH');
  assert.equal(tahapanWfhRes.dateKey, '2026-12-25');

  // Attendance time window checks: check_in 06:00-09:00 WITA, check_out <= 18:00 WITA
  assert.equal(isBeforeCheckInOpen({ hour: 5, minute: 59 }), true);
  assert.equal(isBeforeCheckInOpen({ hour: 6, minute: 0 }), false);
  assert.equal(isPastCheckInCutoff({ hour: 9, minute: 0 }), false);
  assert.equal(isPastCheckInCutoff({ hour: 9, minute: 1 }), true);
  assert.equal(isPastCheckOutCutoff({ hour: 18, minute: 0 }), false);
  assert.equal(isPastCheckOutCutoff({ hour: 18, minute: 1 }), true);

  // Check-in before 06:00 WITA on Monday (2026-11-30 05:50 WITA = 2026-11-29T21:50:00Z) is rejected
  const svcTooEarlyIn = createAttendanceService({
    db,
    clock: () => new Date('2026-11-29T21:50:00.000Z'),
    fieldValue: fakeFieldValue,
  });
  await assert.rejects(
    svcTooEarlyIn.recordAttendance({
      ...authReq,
      data: { action: 'check_in', authMethod: 'biometric', latitude: 1.4748, longitude: 124.8421, accuracyMeters: 10 },
    }),
    (e) => e.code === 'failed-precondition'
  );

  // Check-in past 09:00 WITA on Monday (2026-11-30 09:05 WITA = 01:05 UTC) is rejected
  const svcPastIn = createAttendanceService({
    db,
    clock: () => new Date('2026-11-30T01:05:00.000Z'),
    fieldValue: fakeFieldValue,
  });
  await assert.rejects(
    svcPastIn.recordAttendance({
      ...authReq,
      data: { action: 'check_in', authMethod: 'biometric', latitude: 1.4748, longitude: 124.8421, accuracyMeters: 10 },
    }),
    (e) => e.code === 'failed-precondition'
  );

  // Check-out past 18:00 WITA on Friday Tahapan (2026-12-25 18:05 WITA = 10:05 UTC) is rejected
  const svcPastOut = createAttendanceService({
    db,
    clock: () => new Date('2026-12-25T10:05:00.000Z'),
    fieldValue: fakeFieldValue,
  });
  await assert.rejects(
    svcPastOut.recordAttendance({
      ...authReq,
      data: { action: 'check_out', authMethod: 'biometric' },
    }),
    (e) => e.code === 'failed-precondition'
  );
});

test('user_service rejects missing sessionVersion and allows admin deactivation', async () => {
  const usersAuth = new Map([
    ['nip_199001012020011001', { uid: 'nip_199001012020011001', disabled: false, customClaims: { sessionVersion: 'sv-1' } }],
  ]);
  const fakeAuth = {
    async updateUser(uid, patch) {
      usersAuth.set(uid, { ...usersAuth.get(uid), ...patch });
    },
    async getUser(uid) {
      return usersAuth.get(uid);
    },
    async setCustomUserClaims(uid, claims) {
      usersAuth.set(uid, { ...usersAuth.get(uid), customClaims: claims });
    },
    async revokeRefreshTokens() {},
  };
  const db = createFakeDb({
    'users/admin-1': { isAdmin: true, active: true, mustChangePassword: false, sessionVersion: 'adm-1' },
    'users/legacy-no-sv': { isAdmin: true, active: true, mustChangePassword: false },
    'users/nip_199001012020011001': {
      uid: 'nip_199001012020011001',
      nip: '199001012020011001',
      name: 'Pegawai Uji',
      active: true,
      mustChangePassword: false,
      sessionVersion: 'sv-1',
    },
  });
  const svc = createUserService({ auth: fakeAuth, db, initialPassword: () => 'InitialPass123', fieldValue: fakeFieldValue });

  // Missing sessionVersion on profile must NOT pass undefined !== undefined check
  await assert.rejects(
    svc.setUserActive({ auth: { uid: 'legacy-no-sv', token: {} }, data: { uid: 'nip_199001012020011001', active: false } }),
    (e) => e.code === 'permission-denied'
  );

  const res = await svc.setUserActive({
    auth: { uid: 'admin-1', token: { sessionVersion: 'adm-1' } },
    data: { uid: 'nip_199001012020011001', active: false },
  });
  assert.equal(res.active, false);
  assert.equal(usersAuth.get('nip_199001012020011001').disabled, true);
  assert.equal(db._store.get('users/nip_199001012020011001').active, false);
});

test('no-unit roles skip department/subdepartment; register, approve, admin password edit, and changeOwnNip work', async () => {
  for (const role of ['pramubakti', 'jagat_saksana', 'jabatan_fungsional', 'kepala_divisi', 'sekretaris', 'ketua_kpu']) {
    const res = validateAssignment({
      nip: '199001012020011099',
      name: 'Pegawai Khusus',
      role,
      departmentId: null,
      subdepartmentId: null,
    });
    assert.equal(res.departmentId, null);
    assert.equal(res.subdepartmentId, null);
  }

  const usersAuth = new Map();
  const fakeAuth = {
    async createUser(u) {
      if (usersAuth.has(u.uid)) throw Object.assign(new Error('exists'), { code: 'auth/uid-already-exists' });
      usersAuth.set(u.uid, { ...u, customClaims: {} });
      return usersAuth.get(u.uid);
    },
    async updateUser(uid, patch) {
      usersAuth.set(uid, { ...usersAuth.get(uid), ...patch });
    },
    async getUser(uid) {
      return usersAuth.get(uid);
    },
    async getUserByEmail(email) {
      for (const u of usersAuth.values()) {
        if (u.email === email) return u;
      }
      throw Object.assign(new Error('not found'), { code: 'auth/user-not-found' });
    },
    async setCustomUserClaims(uid, claims) {
      usersAuth.set(uid, { ...usersAuth.get(uid), customClaims: claims });
    },
    async revokeRefreshTokens() {},
    async deleteUser(uid) {
      usersAuth.delete(uid);
    },
  };
  const db = createFakeDb({
    'users/admin-1': { isAdmin: true, active: true, mustChangePassword: false, sessionVersion: 'adm-1' },
  });
  const svc = createUserService({ auth: fakeAuth, db, initialPassword: () => 'InitialPass123', fieldValue: fakeFieldValue });

  // Self-registration for Pramubakti (no department/subdepartment)
  const reg = await svc.registerEmployee({
    data: {
      nip: '199501012022011005',
      name: 'Rudi Pramubakti',
      password: 'Password123',
      role: 'pramubakti',
      departmentId: null,
      subdepartmentId: null,
    },
  });
  assert.equal(reg.uid, 'nip_199501012022011005');
  assert.equal(reg.approvalStatus, 'pending');
  assert.equal(db._store.get('users/nip_199501012022011005').active, false);

  // Admin approves pending user
  const approved = await svc.approvePendingUser({
    auth: { uid: 'admin-1', token: { sessionVersion: 'adm-1' } },
    data: { uid: reg.uid },
  });
  assert.equal(approved.active, true);
  assert.equal(approved.approvalStatus, 'approved');
  assert.equal(db._store.get('users/nip_199501012022011005').active, true);

  // Admin edits user profile and changes password
  const edited = await svc.updateManagedUser({
    auth: { uid: 'admin-1', token: { sessionVersion: 'adm-1' } },
    data: {
      uid: reg.uid,
      nip: '199501012022011005',
      name: 'Rudi Pramubakti Senior',
      role: 'jagat_saksana',
      departmentId: null,
      subdepartmentId: null,
      newPassword: 'NewAdminSetPass123',
    },
  });
  assert.equal(edited.passwordUpdated, true);
  assert.equal(usersAuth.get(reg.uid).password, 'NewAdminSetPass123');

  // Employee changes own display name
  const latestSv = db._store.get('users/nip_199501012022011005').sessionVersion;
  const changedName = await svc.changeOwnName({
    auth: { uid: reg.uid, token: { sessionVersion: latestSv } },
    data: { newName: 'Rudi Pramubakti, S.Kom' },
  });
  assert.equal(changedName.name, 'Rudi Pramubakti, S.Kom');
  assert.equal(usersAuth.get(reg.uid).displayName, 'Rudi Pramubakti, S.Kom');
  assert.equal(db._store.get('users/nip_199501012022011005').name, 'Rudi Pramubakti, S.Kom');

  // Employee changes own NIP using updated sessionVersion
  const changedNip = await svc.changeOwnNip({
    auth: { uid: reg.uid, token: { sessionVersion: latestSv } },
    data: { newNip: '199501012022011099' },
  });
  assert.equal(changedNip.nip, '199501012022011099');
  assert.equal(usersAuth.get(reg.uid).email, '199501012022011099@nip.hadir.invalid');
  assert.equal(db._store.get('users/nip_199501012022011005').nip, '199501012022011099');

  // Admin resets user PIN
  db._store.set('userSecrets/nip_199501012022011005', { pinHash: 'abc', pinSalt: 'def' });
  await db.collection('users').doc(reg.uid).update({ hasPin: true });
  const pinReset = await svc.resetUserPin({
    auth: { uid: 'admin-1', token: { sessionVersion: 'adm-1' } },
    data: { uid: reg.uid },
  });
  assert.equal(pinReset.resetPin, true);
  assert.equal(db._store.get('users/nip_199501012022011005').hasPin, false);
  assert.equal(db._store.has('userSecrets/nip_199501012022011005'), false);

  // Active account cannot be permanently deleted until deactivated first
  await assert.rejects(
    svc.deleteInactiveUser({
      auth: { uid: 'admin-1', token: { sessionVersion: 'adm-1' } },
      data: { uid: reg.uid },
    }),
    (e) => e.code === 'failed-precondition'
  );

  // Seed leave requests for this user and for another user to verify cascade delete
  db._store.set('requests/req_user_1', {
    uid: reg.uid,
    nip: '199501012022011099',
    name: 'Rudi Pramubakti Senior',
    type: 'Cuti Tahunan',
    status: 'Disetujui',
  });
  db._store.set('requests/req_legacy_nip', {
    nip: '199501012022011099',
    name: 'Rudi Pramubakti Senior',
    type: 'Izin',
    status: 'Menunggu',
  });
  db._store.set('requests/req_other_user', {
    uid: 'other_user_uid',
    nip: '199501012022011099',
    name: 'Pegawai Lain',
    type: 'Izin',
    status: 'Disetujui',
  });
  db._store.set('attachments/att_user_1', {
    uid: reg.uid,
    contentType: 'application/pdf',
  });

  // Deactivate then permanently delete
  await svc.setUserActive({
    auth: { uid: 'admin-1', token: { sessionVersion: 'adm-1' } },
    data: { uid: reg.uid, active: false },
  });
  const deleted = await svc.deleteInactiveUser({
    auth: { uid: 'admin-1', token: { sessionVersion: 'adm-1' } },
    data: { uid: reg.uid },
  });
  assert.equal(deleted.deleted, true);
  assert.equal(deleted.deletedRequestsCount, 2);
  assert.equal(db._store.has('users/nip_199501012022011005'), false);
  assert.equal(db._store.has('requests/req_user_1'), false);
  assert.equal(db._store.has('requests/req_legacy_nip'), false);
  assert.equal(db._store.has('requests/req_other_user'), true);
  assert.equal(db._store.has('attachments/att_user_1'), false);
  assert.equal(usersAuth.has(reg.uid), false);
});
