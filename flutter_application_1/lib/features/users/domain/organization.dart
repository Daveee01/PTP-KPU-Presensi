enum JobRole {
  ketuaKpu(
    'ketua_kpu',
    'Ketua KPU',
    requiresDepartment: false,
    requiresSubdepartment: false,
  ),
  sekretaris(
    'sekretaris',
    'Sekretaris',
    requiresDepartment: false,
    requiresSubdepartment: false,
  ),
  kepalaDivisi(
    'kepala_divisi',
    'Kepala Divisi',
    requiresDepartment: false,
    requiresSubdepartment: false,
  ),
  kepalaBagian(
    'kepala_bagian',
    'Kepala Bagian',
    requiresDepartment: true,
    requiresSubdepartment: false,
  ),
  kepalaSubBagian(
    'kepala_sub_bagian',
    'Kepala Subbagian',
    requiresDepartment: true,
    requiresSubdepartment: true,
  ),
  jabatanFungsional(
    'jabatan_fungsional',
    'Jabatan Fungsional',
    requiresDepartment: false,
    requiresSubdepartment: false,
  ),
  staff(
    'staff',
    'Staf Pelaksana',
    requiresDepartment: true,
    requiresSubdepartment: true,
  ),
  jagatSaksana(
    'jagat_saksana',
    'Jagat Saksana',
    requiresDepartment: false,
    requiresSubdepartment: false,
  ),
  pramubakti(
    'pramubakti',
    'Pramubakti',
    requiresDepartment: false,
    requiresSubdepartment: false,
  );

  final String id, label;
  final bool requiresDepartment;
  final bool requiresSubdepartment;

  const JobRole(
    this.id,
    this.label, {
    required this.requiresDepartment,
    required this.requiresSubdepartment,
  });

  static JobRole parse(String id) =>
      values.firstWhere((role) => role.id == id, orElse: () => JobRole.staff);
}

class Subdepartment {
  final String id, name;
  const Subdepartment(this.id, this.name);
}

class Department {
  final String id, name;
  final List<Subdepartment> subdepartments;
  const Department(this.id, this.name, this.subdepartments);
}

const departments = [
  Department('keuangan_umum_logistik', 'Bagian Keuangan Umum dan Logistik', [
    Subdepartment('keuangan', 'Keuangan'),
    Subdepartment('umum_logistik', 'Umum dan Logistik'),
  ]),
  Department('teknis_hukum', 'Bagian Teknis Penyelenggaraan Pemilu dan Hukum', [
    Subdepartment('teknis_pemilu', 'Teknis Penyelenggaraan Pemilu'),
    Subdepartment('hukum', 'Hukum'),
  ]),
  Department(
    'perencanaan_sdm',
    'Bagian Perencanaan, Data dan Informasi, Partisipasi, Hubungan Masyarakat dan Sumber Daya Manusia',
    [
      Subdepartment('perencanaan_data', 'Perencanaan Data dan Informasi'),
      Subdepartment(
        'partisipasi_humas_sdm',
        'Partisipasi, Hubungan Masyarakat dan Sumber Daya Manusia',
      ),
    ],
  ),
];

const List<String> kpuDivisions = [
  'Divisi Teknis Penyelenggaraan Pemilu',
  'Divisi Perencanaan, Data dan Informasi',
  'Divisi Keuangan, Umum, Rumah Tangga dan Logistik',
  'Divisi Hukum dan Pengawasan',
  'Divisi Sosialisasi, Pendidikan Pemilih, Partisipasi Masyarakat dan SDM',
];

const List<String> allUnitsAndPositions = [
  'Ketua KPU',
  'Sekretaris',
  'Kepala Divisi',
  'Kepala Bagian',
  'Kepala Subbagian',
  'Jabatan Fungsional',
  'Staf Pelaksana',
  'Jagat Saksana',
  'Pramubakti',
];

String nipEmail(String nip) => '${nip.trim()}@nip.hadir.invalid';
bool validNip(String nip) => RegExp(r'^\d{18}$').hasMatch(nip);
