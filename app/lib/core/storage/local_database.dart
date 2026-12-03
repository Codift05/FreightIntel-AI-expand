import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Penyimpanan SQLite lokal (100% offline-first, tanpa backend/hosting).
///
/// Seluruh data operasional (perusahaan, cabang, pengguna, peran, custom field,
/// shipment, invoice, pembayaran, notifikasi, dan log aktivitas) disimpan di
/// berkas SQLite perangkat dan diisolasi berdasarkan `company_id`.
class LocalDatabase {
  LocalDatabase._();
  static final instance = LocalDatabase._();

  static const int _schemaVersion = 1;
  static const String _dbFileName = 'freightintel_local.db';
  static const String backupSchemaId = 'freightintel-local-v1';

  Database? _db;

  /// Penanda reaktif setiap kali ada perubahan data lokal (create/update/clear/restore).
  final ValueNotifier<int> changeTick = ValueNotifier<int>(0);

  bool get isReady => _db != null;

  Database get db {
    final d = _db;
    if (d == null) {
      throw StateError('LocalDatabase belum diinisialisasi. Panggil init() dulu.');
    }
    return d;
  }

  void notifyChanged() => changeTick.value++;

  /// Membuka atau membuat database lokal dan mengisi data awal bila masih kosong.
  /// [pathOverride] dan [factoryOverride] dipakai oleh unit test (`sqflite_common_ffi`).
  Future<void> init({
    String? pathOverride,
    DatabaseFactory? factoryOverride,
  }) async {
    if (_db != null) return;
    if (kIsWeb) {
      throw UnsupportedError(
        'Penyimpanan SQLite lokal hanya mendukung target native (Android, iOS, Desktop).',
      );
    }

    if (factoryOverride != null) {
      databaseFactory = factoryOverride;
    }

    final dbPath = pathOverride ?? p.join(await getDatabasesPath(), _dbFileName);
    _db = await openDatabase(
      dbPath,
      version: _schemaVersion,
      onCreate: (db, version) async => _createSchema(db),
    );
    await _ensureSeeded();
  }

  /// Menutup database (dipakai untuk isolasi unit test).
  Future<void> closeForTest() async {
    await _db?.close();
    _db = null;
  }

  Future<void> _createSchema(Database db) async {
    await db.execute('''
      CREATE TABLE app_meta (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE companies (
        id TEXT PRIMARY KEY,
        nama TEXT NOT NULL,
        npwp TEXT NOT NULL,
        alamat TEXT NOT NULL,
        mata_uang TEXT NOT NULL,
        ppn_persen REAL NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE branches (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id TEXT NOT NULL,
        nama TEXT NOT NULL,
        kota TEXT NOT NULL,
        pusat INTEGER NOT NULL,
        pengguna INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE users (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id TEXT NOT NULL,
        nama TEXT NOT NULL,
        email TEXT NOT NULL,
        peran TEXT NOT NULL,
        cabang TEXT NOT NULL,
        aktif INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE role_permissions (
        company_id TEXT NOT NULL,
        role TEXT NOT NULL,
        module TEXT NOT NULL,
        actions_json TEXT NOT NULL,
        PRIMARY KEY (company_id, role, module)
      )
    ''');
    await db.execute('''
      CREATE TABLE custom_fields (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id TEXT NOT NULL,
        nama TEXT NOT NULL,
        target TEXT NOT NULL,
        tipe TEXT NOT NULL,
        wajib INTEGER NOT NULL,
        bisa_dicari INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE activity_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id TEXT NOT NULL,
        aktor TEXT NOT NULL,
        aksi TEXT NOT NULL,
        detail TEXT NOT NULL,
        waktu TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE shipments (
        id TEXT NOT NULL,
        company_id TEXT NOT NULL,
        client TEXT NOT NULL,
        route TEXT NOT NULL,
        type TEXT NOT NULL,
        revenue_jt INTEGER NOT NULL,
        profit_jt INTEGER NOT NULL,
        profit_up INTEGER NOT NULL,
        status TEXT NOT NULL,
        arsip INTEGER NOT NULL,
        container TEXT NOT NULL,
        etd TEXT NOT NULL,
        eta TEXT NOT NULL,
        created_at TEXT NOT NULL,
        PRIMARY KEY (id, company_id)
      )
    ''');
    await db.execute('''
      CREATE TABLE invoices (
        no TEXT NOT NULL,
        company_id TEXT NOT NULL,
        type TEXT NOT NULL,
        note TEXT NOT NULL,
        amount TEXT NOT NULL,
        status TEXT NOT NULL,
        paid INTEGER NOT NULL,
        counterparty TEXT NOT NULL,
        shipment_no TEXT,
        category TEXT NOT NULL,
        invoice_date TEXT NOT NULL,
        dpp_rupiah INTEGER NOT NULL,
        ppn_rupiah INTEGER NOT NULL,
        paid_rupiah INTEGER NOT NULL,
        currency TEXT NOT NULL,
        exchange_rate INTEGER NOT NULL,
        created_at TEXT NOT NULL,
        PRIMARY KEY (no, company_id)
      )
    ''');
    await db.execute('''
      CREATE TABLE notifications (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id TEXT NOT NULL,
        kind TEXT NOT NULL,
        title TEXT NOT NULL,
        body TEXT NOT NULL,
        time_label TEXT NOT NULL,
        is_read INTEGER NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');
  }

  Future<String?> getMeta(String key) async {
    final rows = await db.query(
      'app_meta',
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  Future<void> setMeta(String key, String value) async {
    await db.insert(
      'app_meta',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<String> getActiveCompanyId() async {
    return (await getMeta('active_company_id')) ?? 'c1';
  }

  Future<bool> isUsingStarterData() async {
    return (await getMeta('is_sample_data')) == '1';
  }

  Future<void> _ensureSeeded() async {
    final seeded = await getMeta('seeded');
    if (seeded == '1') return;
    await resetToSampleData(notify: false);
  }

  /// Mengisi ulang database dengan data contoh siap pakai untuk eksplorasi tool.
  Future<void> resetToSampleData({bool notify = true}) async {
    final now = DateTime.now();
    await db.transaction((txn) async {
      for (final table in const [
        'notifications',
        'invoices',
        'shipments',
        'activity_logs',
        'custom_fields',
        'role_permissions',
        'users',
        'branches',
        'companies',
      ]) {
        await txn.delete(table);
      }

      await _insertMetaTxn(txn, 'seeded', '1');
      await _insertMetaTxn(txn, 'is_sample_data', '1');
      await _insertMetaTxn(txn, 'active_company_id', 'c1');
      await _insertMetaTxn(
        txn,
        'profile_name',
        (await _getMetaTxn(txn, 'profile_name')) ?? 'Owner',
      );
      await _insertMetaTxn(
        txn,
        'profile_role',
        (await _getMetaTxn(txn, 'profile_role')) ?? 'Owner / Direktur',
      );

      await txn.insert('companies', {
        'id': 'c1',
        'nama': 'PT Nusantara Freight',
        'npwp': '01.234.567.8-091.000',
        'alamat': 'Jl. Yos Sudarso No. 12, Jakarta Utara',
        'mata_uang': 'IDR',
        'ppn_persen': 11.0,
      });
      await txn.insert('companies', {
        'id': 'c2',
        'nama': 'PT Samudra Kargo Mandiri',
        'npwp': '02.887.123.4-052.000',
        'alamat': 'Jl. Perak Timur No. 88, Surabaya',
        'mata_uang': 'IDR',
        'ppn_persen': 11.0,
      });

      await _seedCompanyOrgTxn(txn, 'c1', now);
      await _seedCompanyOrgTxn(txn, 'c2', now, secondary: true);
      await _seedOperationsTxn(txn, 'c1', now);
      await _seedOperationsTxn(txn, 'c2', now, secondary: true);
    });
    if (notify) notifyChanged();
  }

  /// Menghapus seluruh data transaksi (shipment, invoice, notifikasi, log)
  /// pada perusahaan aktif agar pengguna bisa mulai mencatat dari nol.
  Future<void> clearTransactionalData() async {
    final companyId = await getActiveCompanyId();
    await db.transaction((txn) async {
      await txn.delete('shipments', where: 'company_id = ?', whereArgs: [companyId]);
      await txn.delete('invoices', where: 'company_id = ?', whereArgs: [companyId]);
      await txn.delete('notifications', where: 'company_id = ?', whereArgs: [companyId]);
      await txn.delete('activity_logs', where: 'company_id = ?', whereArgs: [companyId]);
      await _insertMetaTxn(txn, 'is_sample_data', '0');
    });
    await addActivityLog(
      aktor: (await getMeta('profile_name')) ?? 'Pengguna',
      aksi: 'Kosongkan data',
      detail: 'Memulai pencatatan bersih di perangkat',
    );
    notifyChanged();
  }

  Future<void> addActivityLog({
    required String aktor,
    required String aksi,
    required String detail,
    String? companyId,
  }) async {
    final cid = companyId ?? await getActiveCompanyId();
    await db.insert('activity_logs', {
      'company_id': cid,
      'aktor': aktor,
      'aksi': aksi,
      'detail': detail,
      'waktu': DateTime.now().toIso8601String(),
    });
  }

  /// Sinkronkan nilai total pendapatan & laba pada baris shipment berdasarkan
  /// seluruh invoice yang terhubung ke [shipmentNo].
  Future<void> recalculateShipmentTotals(String companyId, String shipmentNo) async {
    final invRows = await db.query(
      'invoices',
      where: 'company_id = ? AND shipment_no = ?',
      whereArgs: [companyId, shipmentNo],
    );
    if (invRows.isEmpty) return;

    var rev = 0;
    var cost = 0;
    for (final row in invRows) {
      final dpp = (row['dpp_rupiah'] as num?)?.toInt() ?? 0;
      if (row['type'] == 'cost') {
        cost += dpp;
      } else {
        rev += dpp;
      }
    }
    final profit = rev - cost;
    await db.update(
      'shipments',
      {
        'revenue_jt': rev,
        'profit_jt': profit,
        'profit_up': profit >= 0 ? 1 : 0,
      },
      where: 'company_id = ? AND id = ?',
      whereArgs: [companyId, shipmentNo],
    );
  }

  /// Ekspor seluruh isi database lokal ke string JSON terstruktur untuk backup.
  Future<String> exportBackupJson() async {
    const tables = [
      'app_meta',
      'companies',
      'branches',
      'users',
      'role_permissions',
      'custom_fields',
      'activity_logs',
      'shipments',
      'invoices',
      'notifications',
    ];
    final payload = <String, dynamic>{
      'schema': backupSchemaId,
      'exportedAt': DateTime.now().toIso8601String(),
      'tables': <String, dynamic>{
        for (final t in tables) t: await db.query(t),
      },
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// Memulihkan seluruh data lokal dari JSON hasil [exportBackupJson].
  Future<void> importBackupJson(String rawJson) async {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Format JSON backup tidak dikenali.');
    }
    if (decoded['schema'] != backupSchemaId ||
        decoded['tables'] is! Map<String, dynamic>) {
      throw const FormatException('Berkas backup bukan format FreightIntel lokal v1.');
    }
    final tables = decoded['tables'] as Map<String, dynamic>;
    const clearOrder = [
      'notifications',
      'invoices',
      'shipments',
      'activity_logs',
      'custom_fields',
      'role_permissions',
      'users',
      'branches',
      'companies',
      'app_meta',
    ];
    const insertOrder = [
      'app_meta',
      'companies',
      'branches',
      'users',
      'role_permissions',
      'custom_fields',
      'activity_logs',
      'shipments',
      'invoices',
      'notifications',
    ];

    await db.transaction((txn) async {
      for (final t in clearOrder) {
        await txn.delete(t);
      }
      for (final t in insertOrder) {
        final rows = tables[t];
        if (rows is! List) continue;
        for (final row in rows) {
          if (row is Map<String, dynamic>) {
            await txn.insert(t, row, conflictAlgorithm: ConflictAlgorithm.replace);
          }
        }
      }
      await _insertMetaTxn(txn, 'seeded', '1');
    });
    notifyChanged();
  }

  static Future<String?> _getMetaTxn(Transaction txn, String key) async {
    final rows = await txn.query(
      'app_meta',
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  static Future<void> _insertMetaTxn(
    Transaction txn,
    String key,
    String value,
  ) async {
    await txn.insert(
      'app_meta',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  static Future<void> _seedCompanyOrgTxn(
    Transaction txn,
    String cid,
    DateTime now, {
    bool secondary = false,
  }) async {
    final branches = secondary
        ? [
            ('Kantor Surabaya', 'Surabaya', 1, 6),
            ('Cabang Makassar', 'Makassar', 0, 3),
          ]
        : [
            ('Kantor Pusat', 'Jakarta', 1, 9),
            ('Cabang Surabaya', 'Surabaya', 0, 5),
            ('Cabang Medan', 'Medan', 0, 3),
          ];
    for (final b in branches) {
      await txn.insert('branches', {
        'company_id': cid,
        'nama': b.$1,
        'kota': b.$2,
        'pusat': b.$3,
        'pengguna': b.$4,
      });
    }

    final users = secondary
        ? [
            ('Hendra Wijaya', 'hendra@samudra.co.id', 'Owner / Direktur', 'Kantor Surabaya', 1),
            ('Sari Melati', 'sari@samudra.co.id', 'Finance Manager', 'Kantor Surabaya', 1),
          ]
        : [
            ('Budi Santoso', 'budi@nusantara.co.id', 'Owner / Direktur', 'Kantor Pusat', 1),
            ('Rina Wijaya', 'rina@nusantara.co.id', 'Finance Manager', 'Kantor Pusat', 1),
            ('Agus Pratama', 'agus@nusantara.co.id', 'Operational Manager', 'Cabang Surabaya', 1),
            ('Dewi Lestari', 'dewi@nusantara.co.id', 'Sales / Marketing', 'Kantor Pusat', 1),
            ('Hendra Kurnia', 'hendra@nusantara.co.id', 'Staff', 'Cabang Medan', 0),
          ];
    for (final u in users) {
      await txn.insert('users', {
        'company_id': cid,
        'nama': u.$1,
        'email': u.$2,
        'peran': u.$3,
        'cabang': u.$4,
        'aktif': u.$5,
      });
    }

    const roles = [
      'Super Admin',
      'Owner / Direktur',
      'Finance Manager',
      'Operational Manager',
      'Sales / Marketing',
      'Staff',
    ];
    const modules = [
      'Shipment',
      'Revenue',
      'Cost',
      'Laporan',
      'Customer',
      'Vendor',
      'Pengguna',
    ];
    const actions = ['Lihat', 'Buat', 'Ubah', 'Hapus'];

    for (final r in roles) {
      for (final m in modules) {
        final allowed = switch (r) {
          'Super Admin' || 'Owner / Direktur' => actions,
          'Finance Manager' => m == 'Revenue' || m == 'Cost' || m == 'Laporan'
              ? actions
              : m == 'Pengguna'
                  ? <String>[]
                  : ['Lihat'],
          'Operational Manager' => m == 'Shipment' || m == 'Vendor'
              ? actions
              : m == 'Pengguna'
                  ? <String>[]
                  : ['Lihat'],
          'Sales / Marketing' => m == 'Customer' || m == 'Revenue'
              ? ['Lihat', 'Buat', 'Ubah']
              : m == 'Pengguna'
                  ? <String>[]
                  : ['Lihat'],
          _ => m == 'Pengguna' ? <String>[] : ['Lihat'],
        };
        await txn.insert('role_permissions', {
          'company_id': cid,
          'role': r,
          'module': m,
          'actions_json': jsonEncode(allowed),
        });
      }
    }

    const fields = [
      ('Nomor kontainer', 'Shipment', 'teks', 0, 1),
      ('Jenis kontainer', 'Shipment', 'pilihan', 0, 1),
      ('ETD', 'Shipment', 'tanggal', 1, 1),
      ('ETA', 'Shipment', 'tanggal', 0, 1),
      ('Nomor PO customer', 'Revenue', 'teks', 0, 1),
      ('Bukti bayar', 'Cost', 'berkas', 0, 0),
      ('Limit kredit', 'Customer', 'mataUang', 0, 1),
      ('Vendor terverifikasi', 'Vendor', 'centang', 0, 1),
    ];
    for (final f in fields) {
      await txn.insert('custom_fields', {
        'company_id': cid,
        'nama': f.$1,
        'target': f.$2,
        'tipe': f.$3,
        'wajib': f.$4,
        'bisa_dicari': f.$5,
      });
    }

    final logs = [
      ('Rina Wijaya', 'Catat pembayaran', 'INV/2610/009 · Rp 40 jt', now.subtract(const Duration(hours: 3))),
      ('Agus Pratama', 'Ubah status shipment', 'FI-2610-021 → In Transit', now.subtract(const Duration(hours: 6))),
      ('Budi Santoso', 'Inisialisasi lokal', 'Penyimpanan perangkat aktif', now.subtract(const Duration(days: 1))),
    ];
    for (final l in logs) {
      await txn.insert('activity_logs', {
        'company_id': cid,
        'aktor': l.$1,
        'aksi': l.$2,
        'detail': l.$3,
        'waktu': l.$4.toIso8601String(),
      });
    }
  }

  static Future<void> _seedOperationsTxn(
    Transaction txn,
    String cid,
    DateTime now, {
    bool secondary = false,
  }) async {
    const routes = [
      ['Jakarta', 'Rotterdam'],
      ['Singapore', 'Surabaya'],
      ['Jakarta', 'Tokyo'],
      ['Hamburg', 'Jakarta'],
      ['Shanghai', 'Belawan'],
      ['Surabaya', 'Busan'],
    ];
    const clients = [
      'PT Garuda Trading',
      'PT Astra Export',
      'PT Sinar Abadi',
      'CV Harum Jaya',
      'PT Mega Logistik',
    ];
    const vendors = [
      ('CV Mitra Laut', 'Trucking'),
      ('PT Samudra Line', 'Ocean Freight'),
      ('PT Bea Cepat', 'Handling'),
      ('PT Angkasa Kargo', 'Air Freight'),
      ('UD Gudang Sentosa', 'Handling'),
    ];
    const modes = ['Ocean Freight', 'Air Freight', 'Trucking', 'Handling'];
    const statuses = [
      'Booking',
      'In Transit',
      'Arrived',
      'Customs',
      'Delivered',
      'Completed',
    ];

    final count = secondary ? 6 : 12;
    for (var i = 0; i < count; i++) {
      final monthOffset = i % 6; // tersebar di 6 bulan terakhir (termasuk bulan ini)
      final invDate = monthOffset == 0 && i == 0
          ? now
          : DateTime(now.year, now.month - monthOffset, (i * 3 % 22) + 2);
      final r = routes[i % routes.length];
      final client = clients[i % clients.length];
      final vendor = vendors[i % vendors.length];
      final mode = modes[i % modes.length];
      final id =
          'FI-${secondary ? '2620' : '2610'}-${(1000 + i * 137).toRadixString(16).toUpperCase().padLeft(4, '0')}';

      final revJt = (secondary ? 70 : 120) + (i * 29) % 190;
      final costJt = i == 2
          ? revJt + 24 // satu shipment contoh merugi
          : (revJt * (0.64 + (i % 3) * 0.06)).round();
      final profitJt = revJt - costJt;

      await txn.insert('shipments', {
        'id': id,
        'company_id': cid,
        'client': client,
        'route': '${r[0]} → ${r[1]}',
        'type': mode,
        'revenue_jt': revJt,
        'profit_jt': profitJt,
        'profit_up': profitJt >= 0 ? 1 : 0,
        'status': statuses[i % statuses.length],
        'arsip': 0,
        'container': i % 2 == 0 ? '1 x 40ft HC' : '2 x 20ft GP',
        'etd': _fmtDay(invDate),
        'eta': _fmtDay(invDate.add(const Duration(days: 14))),
        'created_at': invDate.toIso8601String(),
      });

      final revPaid = i % 4 != 2;
      final revPartial = !revPaid && i % 2 == 0;
      final revStatus = revPaid ? 'PAID' : (revPartial ? 'PARTIAL' : 'UNPAID');
      final revPaidAmt = revPaid ? revJt : (revPartial ? (revJt ~/ 2) : 0);
      final revNo =
          'INV/${invDate.year % 100}${invDate.month.toString().padLeft(2, '0')}/${(i + 1).toString().padLeft(3, '0')}';

      await txn.insert('invoices', {
        'no': revNo,
        'company_id': cid,
        'type': 'revenue',
        'note': '$mode · ${_isoDate(invDate)}',
        'amount': '+Rp $revJt jt',
        'status': revStatus,
        'paid': revPaid ? 1 : 0,
        'counterparty': client,
        'shipment_no': id,
        'category': mode,
        'invoice_date': invDate.toIso8601String(),
        'dpp_rupiah': revJt,
        'ppn_rupiah': (revJt * 0.11).round(),
        'paid_rupiah': revPaidAmt,
        'currency': 'IDR',
        'exchange_rate': 1,
        'created_at': invDate.toIso8601String(),
      });

      final costDate = invDate.add(const Duration(days: 1));
      final costPaid = i % 3 != 1;
      final costStatus = costPaid ? 'PAID' : 'UNPAID';
      final costNo =
          'BILL/${costDate.year % 100}${costDate.month.toString().padLeft(2, '0')}/${(i + 1).toString().padLeft(3, '0')}';

      await txn.insert('invoices', {
        'no': costNo,
        'company_id': cid,
        'type': 'cost',
        'note': '${vendor.$2} · ${_isoDate(costDate)}',
        'amount': '-Rp $costJt jt',
        'status': costStatus,
        'paid': costPaid ? 1 : 0,
        'counterparty': vendor.$1,
        'shipment_no': id,
        'category': vendor.$2,
        'invoice_date': costDate.toIso8601String(),
        'dpp_rupiah': costJt,
        'ppn_rupiah': (costJt * 0.11).round(),
        'paid_rupiah': costPaid ? costJt : 0,
        'currency': 'IDR',
        'exchange_rate': 1,
        'created_at': costDate.toIso8601String(),
      });
    }

    final notifs = [
      (
        'INVOICE_DUE',
        'Invoice jatuh tempo',
        'Periksa tagihan piutang yang masih berstatus Belum lunas atau Cicilan.',
        'Hari ini',
        0,
      ),
      (
        'VENDOR_PAYABLE',
        'Hutang vendor perlu dicek',
        'Ada tagihan biaya operasional vendor yang belum dilunasi.',
        'Kemarin',
        0,
      ),
      (
        'SHIPMENT_DELAY',
        'Pantau status Customs',
        'Beberapa pengiriman berada di tahap kepabeanan.',
        '2 hari lalu',
        1,
      ),
    ];
    for (final n in notifs) {
      await txn.insert('notifications', {
        'company_id': cid,
        'kind': n.$1,
        'title': n.$2,
        'body': n.$3,
        'time_label': n.$4,
        'is_read': n.$5,
        'created_at': now.toIso8601String(),
      });
    }
  }

  static String _isoDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String _fmtDay(DateTime d) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
      'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
    ];
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }
}
