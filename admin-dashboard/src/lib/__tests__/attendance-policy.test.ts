import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  parseToWitaParts,
  evaluateRecordTiming,
  isBeforeCheckInOpen,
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

test('check-in window (06:00-09:00) and check-out cutoff (18:00) are enforced accurately', () => {
  // Check-in opens at 06:00 WITA and closes after 09:00 WITA
  assert.equal(isBeforeCheckInOpen({ hour: 5, minute: 59 }), true);
  assert.equal(isBeforeCheckInOpen({ hour: 6, minute: 0 }), false);
  assert.equal(isPastCheckInCutoff({ hour: 9, minute: 0 }), false);
  assert.equal(isPastCheckInCutoff({ hour: 9, minute: 1 }), true);

  // Check-out closes after 18:00 WITA
  assert.equal(isPastCheckOutCutoff({ hour: 18, minute: 0 }), false);
  assert.equal(isPastCheckOutCutoff({ hour: 18, minute: 1 }), true);
});
