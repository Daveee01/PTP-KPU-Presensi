import type { Attendance, WorkHoursPolicy } from '../types';

export const WITA_OFFSET_MS = 8 * 60 * 60 * 1000;
export const CHECK_IN_OPEN_MINUTES = 6 * 60; // 06:00 WITA
export const CHECK_IN_CLOSE_MINUTES = 9 * 60; // 09:00 WITA
export const CHECK_OUT_CLOSE_MINUTES = 18 * 60; // 18:00 WITA

export const DEFAULT_WORK_HOURS: WorkHoursPolicy = {
  startHour: 8,
  startMinute: 0,
  endHourMonThu: 16,
  endMinuteMonThu: 0,
  endHourFri: 16,
  endMinuteFri: 30,
  toleranceMinutes: 0,
};

export interface WitaParts {
  year: number;
  month: number; // 1-12
  day: number; // 1-31
  hour: number;
  minute: number;
  second: number;
  weekday: number; // 0=Sun..6=Sat
  dateKey: string; // YYYY-MM-DD
  timeLabel: string; // HH:mm
  timeWithSecondsLabel: string; // HH:mm:ss
}

const pad2 = (n: number) => String(n).padStart(2, '0');

/**
 * Parses an ISO string safely into WITA (UTC+8) components.
 * Supports explicit offset strings ("...+08:00", "...Z") and legacy timezone-naive strings
 * produced by earlier Flutter builds ("2026-11-26T08:05:00.000", already WITA wall-clock).
 */
export function parseToWitaParts(input: string | Date): WitaParts {
  if (input instanceof Date) {
    const shifted = new Date(input.getTime() + WITA_OFFSET_MS);
    const year = shifted.getUTCFullYear();
    const month = shifted.getUTCMonth() + 1;
    const day = shifted.getUTCDate();
    const hour = shifted.getUTCHours();
    const minute = shifted.getUTCMinutes();
    const second = shifted.getUTCSeconds();
    return {
      year,
      month,
      day,
      hour,
      minute,
      second,
      weekday: shifted.getUTCDay(),
      dateKey: `${year}-${pad2(month)}-${pad2(day)}`,
      timeLabel: `${pad2(hour)}:${pad2(minute)}`,
      timeWithSecondsLabel: `${pad2(hour)}:${pad2(minute)}:${pad2(second)}`,
    };
  }

  const trimmed = String(input || '').trim();
  const hasExplicitZone = /(?:Z|[+-]\d{2}:?\d{2})$/i.test(trimmed);
  const normalized = hasExplicitZone ? trimmed : `${trimmed}+08:00`;
  const parsed = new Date(normalized);
  if (Number.isNaN(parsed.getTime())) {
    return parseToWitaParts(new Date());
  }
  return parseToWitaParts(parsed);
}

export function getWitaTodayKey(now: Date = new Date()): string {
  return parseToWitaParts(now).dateKey;
}

export function formatWitaDateLabel(dateKey: string): string {
  const [y, m, d] = dateKey.split('-').map(Number);
  if (!y || !m || !d) return dateKey;
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
  return `${d} ${months[m - 1] || m} ${y}`;
}

export function formatWitaFullDate(now: Date = new Date()): string {
  const p = parseToWitaParts(now);
  const days = ['Minggu', 'Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu'];
  const months = [
    'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni',
    'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember',
  ];
  return `${days[p.weekday]}, ${p.day} ${months[p.month - 1]} ${p.year}`;
}

export function evaluateRecordTiming(
  rec: Attendance,
  todayWitaKey: string,
  workHours: WorkHoursPolicy = DEFAULT_WORK_HOURS
) {
  const entered = parseToWitaParts(rec.entered);
  const startCutoff = workHours.startHour * 60 + workHours.startMinute + (workHours.toleranceMinutes || 0);
  const enteredMin = entered.hour * 60 + entered.minute;
  const lateMinutes =
    typeof rec.lateMinutes === 'number' ? rec.lateMinutes : Math.max(0, enteredMin - startCutoff);

  const isPast = entered.dateKey < todayWitaKey;
  const isMissedCheckOut = !rec.exited && isPast;
  const isTodayOpen = !rec.exited && entered.dateKey === todayWitaKey;

  let earlyLeaveMinutes = typeof rec.earlyLeaveMinutes === 'number' ? rec.earlyLeaveMinutes : 0;
  let exitedParts: WitaParts | null = null;
  if (rec.exited) {
    exitedParts = parseToWitaParts(rec.exited);
    if (typeof rec.earlyLeaveMinutes !== 'number') {
      const isFri = entered.weekday === 5;
      const targetEnd = isFri
        ? workHours.endHourFri * 60 + workHours.endMinuteFri
        : workHours.endHourMonThu * 60 + workHours.endMinuteMonThu;
      const outMin = exitedParts.hour * 60 + exitedParts.minute;
      earlyLeaveMinutes = exitedParts.dateKey === entered.dateKey ? Math.max(0, targetEnd - outMin) : 0;
    }
  }

  let status:
    | 'Tepat Waktu'
    | 'Terlambat'
    | 'Pulang Cepat'
    | 'Terlambat & Pulang Cepat'
    | 'Tidak Absen Pulang'
    | 'Belum Absen Pulang';

  if (isMissedCheckOut) {
    status = 'Tidak Absen Pulang';
  } else if (lateMinutes > 0 && earlyLeaveMinutes > 0) {
    status = 'Terlambat & Pulang Cepat';
  } else if (lateMinutes > 0) {
    status = 'Terlambat';
  } else if (earlyLeaveMinutes > 0) {
    status = 'Pulang Cepat';
  } else if (isTodayOpen) {
    status = 'Tepat Waktu';
  } else {
    status = 'Tepat Waktu';
  }

  return {
    dateKey: entered.dateKey,
    enteredParts: entered,
    exitedParts,
    lateMinutes,
    earlyLeaveMinutes,
    isMissedCheckOut,
    isTodayOpen,
    status,
  };
}

export function getWorkdayEndMinutes(
  weekday: number,
  workHours: WorkHoursPolicy = DEFAULT_WORK_HOURS
): number {
  const isFri = weekday === 5;
  return isFri
    ? workHours.endHourFri * 60 + workHours.endMinuteFri
    : workHours.endHourMonThu * 60 + workHours.endMinuteMonThu;
}

export function formatMinutesClock(totalMinutes: number): string {
  const clamped = Math.min(23 * 60 + 59, Math.max(0, totalMinutes));
  const h = Math.floor(clamped / 60);
  const m = clamped % 60;
  return `${pad2(h)}:${pad2(m)}`;
}

export function isBeforeCheckInOpen(
  wita: Pick<WitaParts, 'hour' | 'minute'>
): boolean {
  const nowMin = wita.hour * 60 + wita.minute;
  return nowMin < CHECK_IN_OPEN_MINUTES;
}

export function isPastCheckInCutoff(
  wita: Pick<WitaParts, 'hour' | 'minute'>
): boolean {
  const nowMin = wita.hour * 60 + wita.minute;
  return nowMin > CHECK_IN_CLOSE_MINUTES;
}

export function isPastCheckOutCutoff(
  wita: Pick<WitaParts, 'hour' | 'minute'>
): boolean {
  const nowMin = wita.hour * 60 + wita.minute;
  return nowMin > CHECK_OUT_CLOSE_MINUTES;
}
