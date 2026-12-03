import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import '../../core/storage/local_database.dart';
import '../../core/storage/local_session.dart';
import '../finance/finance_repository.dart';
import '../shipments/shipment_repository.dart';

/// Data layer Pengaturan berbasis SQLite lokal (`LocalDatabase`).
/// Semua data tetap terisolasi per `company_id` (FR-CMP-05, BR-10).

class Company {
  final String id, nama, npwp, alamat, mataUang;
  final double ppnPersen;
  const Company({
    required this.id,
    required this.nama,
    required this.npwp,
    required this.alamat,
    this.mataUang = 'IDR',
    this.ppnPersen = 11,
  });

  Company copyWith({
    String? nama,
    String? npwp,
    String? alamat,
    String? mataUang,
    double? ppnPersen,
  }) =>
      Company(
        id: id,
        nama: nama ?? this.nama,
        npwp: npwp ?? this.npwp,
        alamat: alamat ?? this.alamat,
        mataUang: mataUang ?? this.mataUang,
        ppnPersen: ppnPersen ?? this.ppnPersen,
      );
}

class Branch {
  final int? id;
  final String nama, kota;
  final bool pusat;
  final int pengguna;
  const Branch(this.nama, this.kota, {this.id, this.pusat = false, this.pengguna = 0});
}

/// Enam peran bawaan (FR-USR-02).
const kRoles = <String>[
  'Super Admin',
  'Owner / Direktur',
  'Finance Manager',
  'Operational Manager',
  'Sales / Marketing',
  'Staff',
];

/// Modul yang dikontrol RBAC (FR-USR-03, FR-USR-04).
const kModules = <String>[
  'Shipment',
  'Revenue',
  'Cost',
  'Laporan',
  'Customer',
  'Vendor',
  'Pengguna',
];

const kActions = <String>['Lihat', 'Buat', 'Ubah', 'Hapus'];

class AppUser {
  final int? id;
  final String nama, email, peran, cabang;
  final bool aktif;
  const AppUser(this.nama, this.email, this.peran, this.cabang,
      {this.id, this.aktif = true});

  AppUser copyWith({bool? aktif, String? peran}) =>
      AppUser(nama, email, peran ?? this.peran, cabang,
          id: id, aktif: aktif ?? this.aktif);

  String get initials {
    final p = nama.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (p.isEmpty) return 'U';
    if (p.length > 1) return (p[0][0] + p[1][0]).toUpperCase();
    return p[0].substring(0, p[0].length >= 2 ? 2 : 1).toUpperCase();
  }
}

enum FieldType { teks, angka, mataUang, tanggal, pilihan, centang, berkas }

extension FieldTypeLabel on FieldType {
  String get label => switch (this) {
        FieldType.teks => 'Teks',
        FieldType.angka => 'Angka',
        FieldType.mataUang => 'Mata uang',
        FieldType.tanggal => 'Tanggal',
        FieldType.pilihan => 'Pilihan',
        FieldType.centang => 'Centang',
        FieldType.berkas => 'Berkas',
      };
}

/// Entitas tempat custom field dipasang (FR-CF-03).
const kFieldTargets = <String>[
  'Shipment',
  'Revenue',
  'Cost',
  'Customer',
  'Vendor',
];

class CustomField {
  final int? id;
  final String nama, target;
  final FieldType tipe;
  final bool wajib, bisaDicari;
  const CustomField(this.nama, this.target, this.tipe,
      {this.id, this.wajib = false, this.bisaDicari = true});
}

class ActivityEntry {
  final String aktor, aksi, detail;
  final DateTime waktu;
  const ActivityEntry(this.aktor, this.aksi, this.detail, this.waktu);
}

class SettingsRepository {
  SettingsRepository._();
  static final instance = SettingsRepository._();

  final List<Company> companies = [];
  String activeCompanyId = 'c1';

  Company get active => companies.firstWhere(
        (c) => c.id == activeCompanyId,
        orElse: () => companies.isNotEmpty
            ? companies.first
            : const Company(
                id: 'c1',
                nama: 'Usaha Saya',
                npwp: '-',
                alamat: '-',
              ),
      );

  final List<Branch> branches = [];
  final List<AppUser> users = [];
  final Map<String, Map<String, Set<String>>> permissions = {};
  final List<CustomField> fields = [];
  List<ActivityEntry> activity = [];

  static FieldType _parseFieldType(String? name) =>
      FieldType.values.firstWhere(
        (e) => e.name == name,
        orElse: () => FieldType.teks,
      );

  /// Muat seluruh profil perusahaan, cabang, pengguna, izin, custom field,
  /// dan log aktivitas dari SQLite lokal.
  Future<void> load() async {
    final ldb = LocalDatabase.instance;
    if (!ldb.isReady) return;

    activeCompanyId = await ldb.getActiveCompanyId();
    final companyRows = await ldb.db.query('companies');
    companies
      ..clear()
      ..addAll(companyRows.map((c) => Company(
            id: (c['id'] ?? 'c1') as String,
            nama: (c['nama'] ?? 'Perusahaan') as String,
            npwp: (c['npwp'] ?? '') as String,
            alamat: (c['alamat'] ?? '') as String,
            mataUang: (c['mata_uang'] ?? 'IDR') as String,
            ppnPersen: (c['ppn_persen'] as num?)?.toDouble() ?? 11.0,
          )));

    if (!companies.any((c) => c.id == activeCompanyId) && companies.isNotEmpty) {
      activeCompanyId = companies.first.id;
      await ldb.setMeta('active_company_id', activeCompanyId);
    }

    final branchRows = await ldb.db.query(
      'branches',
      where: 'company_id = ?',
      whereArgs: [activeCompanyId],
      orderBy: 'pusat DESC, id ASC',
    );
    branches
      ..clear()
      ..addAll(branchRows.map((b) => Branch(
            (b['nama'] ?? '') as String,
            (b['kota'] ?? '') as String,
            id: (b['id'] as num?)?.toInt(),
            pusat: ((b['pusat'] as num?)?.toInt() ?? 0) == 1,
            pengguna: (b['pengguna'] as num?)?.toInt() ?? 0,
          )));

    final userRows = await ldb.db.query(
      'users',
      where: 'company_id = ?',
      whereArgs: [activeCompanyId],
      orderBy: 'id ASC',
    );
    users
      ..clear()
      ..addAll(userRows.map((u) => AppUser(
            (u['nama'] ?? '') as String,
            (u['email'] ?? '') as String,
            (u['peran'] ?? 'Staff') as String,
            (u['cabang'] ?? 'Kantor Pusat') as String,
            id: (u['id'] as num?)?.toInt(),
            aktif: ((u['aktif'] as num?)?.toInt() ?? 1) == 1,
          )));

    permissions.clear();
    for (final r in kRoles) {
      permissions[r] = {for (final m in kModules) m: <String>{}};
    }
    final permRows = await ldb.db.query(
      'role_permissions',
      where: 'company_id = ?',
      whereArgs: [activeCompanyId],
    );
    for (final pRow in permRows) {
      final role = pRow['role'] as String?;
      final mod = pRow['module'] as String?;
      final raw = pRow['actions_json'] as String?;
      if (role == null || mod == null || raw == null) continue;
      final list = (jsonDecode(raw) as List).whereType<String>().toSet();
      permissions.putIfAbsent(role, () => {})[mod] = list;
    }

    final fieldRows = await ldb.db.query(
      'custom_fields',
      where: 'company_id = ?',
      whereArgs: [activeCompanyId],
      orderBy: 'id ASC',
    );
    fields
      ..clear()
      ..addAll(fieldRows.map((f) => CustomField(
            (f['nama'] ?? '') as String,
            (f['target'] ?? 'Shipment') as String,
            _parseFieldType(f['tipe'] as String?),
            id: (f['id'] as num?)?.toInt(),
            wajib: ((f['wajib'] as num?)?.toInt() ?? 0) == 1,
            bisaDicari: ((f['bisa_dicari'] as num?)?.toInt() ?? 1) == 1,
          )));

    final logRows = await ldb.db.query(
      'activity_logs',
      where: 'company_id = ?',
      whereArgs: [activeCompanyId],
      orderBy: 'id DESC',
      limit: 100,
    );
    activity = logRows.map((l) {
      final dt = DateTime.tryParse((l['waktu'] ?? '') as String);
      return ActivityEntry(
        (l['aktor'] ?? 'Sistem') as String,
        (l['aksi'] ?? '') as String,
        (l['detail'] ?? '') as String,
        dt ?? DateTime.now(),
      );
    }).toList();
  }

  Future<void> updateActive(Company c) async {
    final i = companies.indexWhere((e) => e.id == c.id);
    if (i >= 0) companies[i] = c;
    final ldb = LocalDatabase.instance;
    await ldb.db.update(
      'companies',
      {
        'nama': c.nama,
        'npwp': c.npwp,
        'alamat': c.alamat,
        'mata_uang': c.mataUang,
        'ppn_persen': c.ppnPersen,
      },
      where: 'id = ?',
      whereArgs: [c.id],
    );
    await ldb.addActivityLog(
      aktor: LocalSession.instance.userName,
      aksi: 'Ubah profil perusahaan',
      detail: c.nama,
      companyId: c.id,
    );
    await load();
    ldb.notifyChanged();
  }

  Future<void> addBranch(Branch b) async {
    final ldb = LocalDatabase.instance;
    await ldb.db.insert('branches', {
      'company_id': activeCompanyId,
      'nama': b.nama,
      'kota': b.kota,
      'pusat': b.pusat ? 1 : 0,
      'pengguna': b.pengguna,
    });
    await ldb.addActivityLog(
      aktor: LocalSession.instance.userName,
      aksi: 'Tambah cabang',
      detail: '${b.nama} · ${b.kota}',
      companyId: activeCompanyId,
    );
    await load();
    ldb.notifyChanged();
  }

  Future<void> addUser(AppUser u) async {
    final ldb = LocalDatabase.instance;
    await ldb.db.insert('users', {
      'company_id': activeCompanyId,
      'nama': u.nama,
      'email': u.email,
      'peran': u.peran,
      'cabang': u.cabang,
      'aktif': u.aktif ? 1 : 0,
    });
    await ldb.addActivityLog(
      aktor: LocalSession.instance.userName,
      aksi: 'Tambah pengguna',
      detail: '${u.nama} (${u.peran})',
      companyId: activeCompanyId,
    );
    await load();
    ldb.notifyChanged();
  }

  Future<void> updateUser(int index, AppUser updated) async {
    if (index < 0 || index >= users.length) return;
    users[index] = updated;
    final ldb = LocalDatabase.instance;
    if (updated.id != null) {
      await ldb.db.update(
        'users',
        {
          'peran': updated.peran,
          'aktif': updated.aktif ? 1 : 0,
        },
        where: 'id = ? AND company_id = ?',
        whereArgs: [updated.id, activeCompanyId],
      );
    }
    await ldb.addActivityLog(
      aktor: LocalSession.instance.userName,
      aksi: 'Ubah pengguna',
      detail: '${updated.nama} · ${updated.peran} (${updated.aktif ? 'Aktif' : 'Nonaktif'})',
      companyId: activeCompanyId,
    );
    await load();
    ldb.notifyChanged();
  }

  Future<void> togglePermission(String role, String module, String action) async {
    final set = permissions.putIfAbsent(role, () => {}).putIfAbsent(module, () => {});
    if (set.contains(action)) {
      set.remove(action);
    } else {
      set.add(action);
    }
    final ldb = LocalDatabase.instance;
    await ldb.db.insert(
      'role_permissions',
      {
        'company_id': activeCompanyId,
        'role': role,
        'module': module,
        'actions_json': jsonEncode(set.toList()),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await ldb.addActivityLog(
      aktor: LocalSession.instance.userName,
      aksi: 'Ubah izin peran',
      detail: '$role · $module: $action',
      companyId: activeCompanyId,
    );
    await load();
    ldb.notifyChanged();
  }

  Future<void> addCustomField(CustomField f) async {
    final ldb = LocalDatabase.instance;
    await ldb.db.insert('custom_fields', {
      'company_id': activeCompanyId,
      'nama': f.nama,
      'target': f.target,
      'tipe': f.tipe.name,
      'wajib': f.wajib ? 1 : 0,
      'bisa_dicari': f.bisaDicari ? 1 : 0,
    });
    await ldb.addActivityLog(
      aktor: LocalSession.instance.userName,
      aksi: 'Tambah custom field',
      detail: '${f.target} · ${f.nama}',
      companyId: activeCompanyId,
    );
    await load();
    ldb.notifyChanged();
  }

  Future<void> removeCustomField(CustomField f) async {
    final ldb = LocalDatabase.instance;
    if (f.id != null) {
      await ldb.db.delete(
        'custom_fields',
        where: 'id = ? AND company_id = ?',
        whereArgs: [f.id, activeCompanyId],
      );
    } else {
      await ldb.db.delete(
        'custom_fields',
        where: 'company_id = ? AND nama = ? AND target = ?',
        whereArgs: [activeCompanyId, f.nama, f.target],
      );
    }
    await ldb.addActivityLog(
      aktor: LocalSession.instance.userName,
      aksi: 'Hapus custom field',
      detail: '${f.target} · ${f.nama}',
      companyId: activeCompanyId,
    );
    await load();
    ldb.notifyChanged();
  }

  /// Pindah perusahaan aktif di penyimpanan lokal dan bersihkan cache repository.
  Future<void> switchCompany(String companyId) async {
    activeCompanyId = companyId;
    await LocalDatabase.instance.setMeta('active_company_id', companyId);
    ShipmentRepository.instance.clearCache();
    FinanceRepository.instance.clearCache();
    await load();
    LocalDatabase.instance.notifyChanged();
  }
}
