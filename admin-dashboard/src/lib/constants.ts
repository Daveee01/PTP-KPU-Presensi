import { HolidayItem, JobRoleId, WorkspaceData } from '@/types';
import { DEFAULT_WORK_HOURS } from './attendance-policy';

export const DEPARTMENTS = [
  {
    id: 'keuangan_umum_logistik',
    name: 'Bagian Keuangan, Umum dan Logistik',
    subdepartments: [
      { id: 'keuangan', name: 'Keuangan' },
      { id: 'umum_logistik', name: 'Umum dan Logistik' },
    ],
  },
  {
    id: 'teknis_hukum',
    name: 'Bagian Teknis Penyelenggaraan Pemilu dan Hukum',
    subdepartments: [
      { id: 'teknis_pemilu', name: 'Teknis Penyelenggaraan Pemilu' },
      { id: 'hukum', name: 'Hukum' },
    ],
  },
  {
    id: 'perencanaan_sdm',
    name: 'Bagian Perencanaan, Data & Informasi, Partisipasi, Humas & SDM',
    subdepartments: [
      { id: 'perencanaan_data', name: 'Perencanaan Data dan Informasi' },
      { id: 'partisipasi_humas_sdm', name: 'Partisipasi, Humas & SDM' },
    ],
  },
] as const;

export const ROLES: ReadonlyArray<{
  id: JobRoleId;
  label: string;
  requiresDepartment: boolean;
  requiresSubdepartment: boolean;
}> = [
    { id: 'ketua_kpu', label: 'Ketua KPU', requiresDepartment: false, requiresSubdepartment: false },
    { id: 'sekretaris', label: 'Sekretaris', requiresDepartment: false, requiresSubdepartment: false },
    { id: 'kepala_divisi', label: 'Kepala Divisi', requiresDepartment: false, requiresSubdepartment: false },
    { id: 'kepala_bagian', label: 'Kepala Bagian', requiresDepartment: true, requiresSubdepartment: false },
    { id: 'kepala_sub_bagian', label: 'Kepala Subbagian', requiresDepartment: true, requiresSubdepartment: true },
    { id: 'jabatan_fungsional', label: 'Jabatan Fungsional', requiresDepartment: false, requiresSubdepartment: false },
    { id: 'staff', label: 'Staf Pelaksana', requiresDepartment: true, requiresSubdepartment: true },
    { id: 'jagat_saksana', label: 'Jagat Saksana', requiresDepartment: false, requiresSubdepartment: false },
    { id: 'pramubakti', label: 'Pramubakti', requiresDepartment: false, requiresSubdepartment: false },
  ];

export const NO_UNIT_ROLES: ReadonlySet<JobRoleId> = new Set([
  'ketua_kpu',
  'sekretaris',
  'kepala_divisi',
  'jabatan_fungsional',
  'jagat_saksana',
  'pramubakti',
]);

export function isNoUnitRole(role?: string | null): boolean {
  return Boolean(role && NO_UNIT_ROLES.has(role as JobRoleId));
}

export function isNoUnitPosition(positionLabel?: string | null, role?: string | null): boolean {
  if (isNoUnitRole(role)) return true;
  const label = (positionLabel || '').trim().toLowerCase();
  if (!label) return false;
  return (
    label.includes('pramubakti') ||
    label.includes('jagat saksana') ||
    label.includes('jabatan fungsional') ||
    label.includes('fungsional') ||
    label.includes('kepala divisi') ||
    label.includes('ketua divisi') ||
    label.includes('kadiv') ||
    label.includes('sekretaris') ||
    label.includes('ketua kpu')
  );
}

export function inferRoleFromEmployee(params: {
  role?: string | null;
  positionLabel?: string | null;
  subdepartmentId?: string | null;
  division?: string | null;
}): JobRoleId {
  const rawRole = (params.role || '').trim();
  const text = `${params.positionLabel || ''} ${params.subdepartmentId || ''} ${params.division || ''}`
    .trim()
    .toLowerCase();

  // Check explicit specific role IDs first
  if (rawRole === 'ketua_kpu') return 'ketua_kpu';
  if (rawRole === 'sekretaris') return 'sekretaris';
  if (rawRole === 'kepala_divisi') return 'kepala_divisi';
  if (rawRole === 'jabatan_fungsional') return 'jabatan_fungsional';
  if (rawRole === 'jagat_saksana') return 'jagat_saksana';
  if (rawRole === 'pramubakti') return 'pramubakti';

  // Legacy accounts often stored role='staff' with positionLabel/subdepartmentId carrying the actual jabatan
  if (text.includes('ketua kpu')) return 'ketua_kpu';
  if (text.includes('sekretaris')) return 'sekretaris';
  if (text.includes('kepala divisi') || text.includes('ketua divisi') || text.includes('kadiv')) {
    return 'kepala_divisi';
  }
  if (text.includes('jabatan fungsional') || text.includes('fungsional')) return 'jabatan_fungsional';
  if (text.includes('jagat saksana')) return 'jagat_saksana';
  if (text.includes('pramubakti')) return 'pramubakti';

  if (rawRole === 'kepala_bagian' || text.includes('kepala bagian')) return 'kepala_bagian';
  if (rawRole === 'kepala_sub_bagian' || text.includes('kepala subbagian') || text.includes('kasubag')) {
    return 'kepala_sub_bagian';
  }
  return 'staff';
}

export function getRoleLabel(role: JobRoleId | string): string {
  return ROLES.find((r) => r.id === role)?.label ?? 'Staf Pelaksana';
}

export const POSITION_LABELS = [
  'Ketua KPU',
  'Sekretaris',
  'Kepala Divisi',
  'Kepala Bagian',
  'Kepala Subbagian',
  'Jabatan Fungsional',
  'Staf Pelaksana',
  'Jagat Saksana',
  'Pramubakti',
] as const;

export const DIVISIONS = [
  'Divisi Teknis Penyelenggaraan Pemilu',
  'Divisi Perencanaan, Data dan Informasi',
  'Divisi Keuangan, Umum, Rumah Tangga dan Logistik',
  'Divisi Hukum dan Pengawasan',
  'Divisi Sosialisasi, Pendidikan Pemilih, Partisipasi Masyarakat dan SDM',
] as const;

export const ALL_SUBDEPARTMENTS = DEPARTMENTS.flatMap((d) =>
  d.subdepartments.map((s) => ({ ...s, departmentId: d.id, departmentName: d.name }))
);

export const WFH_DAYS = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat'] as const;

export const LEAVE_TYPES = [
  'Izin',
  'Cuti Tahunan',
  'Cuti Sakit',
  'Perjalanan Dinas',
  'Koreksi Absen',
] as const;

export const DEFAULT_HOLIDAYS: HolidayItem[] = [
  { date: '2026-01-01', name: 'Tahun Baru Masehi 2026' },
  { date: '2026-08-17', name: 'Hari Kemerdekaan RI ke-81' },
  { date: '2026-12-25', name: 'Hari Raya Natal' },
];

export function resolveUnitDisplay(params: {
  departmentId?: string | null;
  subdepartmentId?: string | null;
  positionLabel?: string | null;
  role?: string | null;
}): string {
  if (params.positionLabel && params.positionLabel.trim()) {
    return params.positionLabel.trim();
  }
  if (isNoUnitRole(params.role)) {
    return getRoleLabel(params.role!);
  }
  if (params.subdepartmentId) {
    const sub = ALL_SUBDEPARTMENTS.find((s) => s.id === params.subdepartmentId);
    if (sub) return sub.name;
    // Legacy documents may store raw display string in subdepartmentId
    return params.subdepartmentId;
  }
  const dept = DEPARTMENTS.find((d) => d.id === params.departmentId);
  if (dept) return dept.name;
  const roleObj = ROLES.find((r) => r.id === params.role);
  return roleObj?.label ?? 'Sekretariat KPU Sulut';
}

export function resolveSubdepartmentSlug(subdepartmentId?: string | null): string | null {
  if (!subdepartmentId) return null;
  const direct = ALL_SUBDEPARTMENTS.find((s) => s.id === subdepartmentId);
  if (direct) return direct.id;
  const lower = subdepartmentId.toLowerCase();
  if (lower.includes('keuangan')) return 'keuangan';
  if (lower.includes('umum') || lower.includes('logistik')) return 'umum_logistik';
  if (lower.includes('teknis')) return 'teknis_pemilu';
  if (lower.includes('hukum')) return 'hukum';
  if (lower.includes('perencanaan') || lower.includes('data')) return 'perencanaan_data';
  if (lower.includes('partisipasi') || lower.includes('humas') || lower.includes('sdm')) {
    return 'partisipasi_humas_sdm';
  }
  return null;
}

export function sortWfhDays(days?: string[] | null): string[] {
  if (!Array.isArray(days)) return [];
  const set = new Set(days);
  return WFH_DAYS.filter((d) => set.has(d));
}

export function isSubdeptSplitWfh(
  subdepartmentId: string | null | undefined,
  wfhSchedule: Record<string, string[]>
): boolean {
  const slug = resolveSubdepartmentSlug(subdepartmentId);
  if (!slug || !wfhSchedule) return false;
  return Array.isArray(wfhSchedule[`${slug}__A`]) || Array.isArray(wfhSchedule[`${slug}__B`]);
}

export function formatWfhDays(days?: string[] | null): string {
  const ordered = sortWfhDays(days);
  return ordered.length > 0 ? ordered.join(', ') : 'WFO semua hari';
}

export function resolveEmployeeWfhDays(
  subdepartmentId: string | null | undefined,
  wfhGroup: string | null | undefined,
  wfhSchedule: Record<string, string[]>
): string[] {
  const slug = resolveSubdepartmentSlug(subdepartmentId);
  if (!slug || !wfhSchedule) return [];
  const cleanGroup = wfhGroup === 'A' || wfhGroup === 'B' ? wfhGroup : null;
  if (cleanGroup) {
    const groupKey = `${slug}__${cleanGroup}`;
    if (Array.isArray(wfhSchedule[groupKey])) {
      return sortWfhDays(wfhSchedule[groupKey]);
    }
  }
  return sortWfhDays(wfhSchedule[slug]);
}

export const INITIAL_DATA: WorkspaceData = {
  records: [],
  requests: [],
  employees: [],
  wfhSchedule: {
    keuangan: ['Selasa', 'Jumat'],
    umum_logistik: ['Selasa', 'Jumat'],
    teknis_pemilu: ['Selasa', 'Jumat'],
    hukum: ['Selasa', 'Jumat'],
    perencanaan_data: ['Selasa', 'Jumat'],
    partisipasi_humas_sdm: ['Selasa', 'Jumat'],
  },
  workHours: DEFAULT_WORK_HOURS,
  holidays: DEFAULT_HOLIDAYS,
  tahapanActive: false,
  tahapanDefaultMode: 'WFO',
  tahapanOverrideWfh: false,
  tahapanWorkdays: [],
  latitude: 1.4748,
  longitude: 124.8421,
  radius: 100,
};
