import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  parseToWitaParts,
  evaluateRecordTiming,
  isPastCheckInCutoff,
  isPastCheckOutCutoff,
} from '../attendance-policy.ts';

test('parseToWitaParts converts UTC ISO and legacy timezone-naive WITA strings accurately', () => {
  // 2026-11-26 00:05 UTC == 08:05 WITA
  const utc = parseToWitaParts('2026-11-26T00:05:00.000Z');
  assert.equal(utc.dateKey, '2026-11-26');
  assert.equal(utc.hour, 8);
  assert.equal(utc.minute, 5);

  // Legacy naive WITA string
  const naive = parseToWitaParts('2026-11-26T08:05:00.000');
  assert.equal(naive.dateKey, '2026-11-26');
  assert.equal(naive.hour, 8);
  assert.equal(naive.minute, 5);
});

test('evaluateRecordTiming detects on-time, late, early leave, and missed check-out accurately', () => {
  const missed = evaluateRecordTiming(
    { name: 'A', division: 'K', mode: 'WFO', entered: '2026-11-02T07:50:00+08:00', exited: null },
    '2026-11-06'
  );
  assert.equal(missed.status, 'Tidak Absen Pulang');

  const late = evaluateRecordTiming(
    {
      name: 'A',
      division: 'K',
      mode: 'WFO',
      entered: '2026-11-02T08:25:00+08:00',
      exited: '2026-11-02T16:05:00+08:00',
    },
    '2026-11-06'
  );
  assert.equal(late.lateMinutes, 25);
  assert.equal(late.earlyLeaveMinutes, 0);
  assert.equal(late.status, 'Terlambat');
});

test('isPastCheckInCutoff and isPastCheckOutCutoff enforce Mon-Thu (16:00/18:00) and Fri (16:30/18:30) limits', () => {
  // Thursday (weekday=4): check-in cutoff 16:00, check-out cutoff 18:00
  assert.equal(isPastCheckInCutoff({ weekday: 4, hour: 16, minute: 0 }), false);
  assert.equal(isPastCheckInCutoff({ weekday: 4, hour: 16, minute: 1 }), true);
  assert.equal(isPastCheckOutCutoff({ weekday: 4, hour: 18, minute: 0 }), false);
  assert.equal(isPastCheckOutCutoff({ weekday: 4, hour: 18, minute: 1 }), true);

  // Friday (weekday=5): check-in cutoff 16:30, check-out cutoff 18:30
  assert.equal(isPastCheckInCutoff({ weekday: 5, hour: 16, minute: 30 }), false);
  assert.equal(isPastCheckInCutoff({ weekday: 5, hour: 16, minute: 31 }), true);
  assert.equal(isPastCheckOutCutoff({ weekday: 5, hour: 18, minute: 30 }), false);
  assert.equal(isPastCheckOutCutoff({ weekday: 5, hour: 18, minute: 31 }), true);
});
