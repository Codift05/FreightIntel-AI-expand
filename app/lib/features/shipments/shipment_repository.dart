import '../../core/storage/local_database.dart';
import '../../core/storage/local_session.dart';

/// Data layer Shipments berbasis SQLite lokal (`LocalDatabase`).
class Shipment {
  final String id, client, route, type, revenue, profit, status;
  final bool profitUp;
  final bool arsip;
  final String container;
  final String etd;
  final String eta;

  const Shipment(
    this.id,
    this.client,
    this.route,
    this.type,
    this.revenue,
    this.profit,
    this.profitUp,
    this.status, {
    this.arsip = false,
    this.container = '1 x 40ft HC',
    this.etd = '12 Okt 2026',
    this.eta = '28 Okt 2026',
  });

  factory Shipment.fromRow(Map<String, Object?> r) {
    final rev = (r['revenue_jt'] as num?)?.toInt() ?? 0;
    final prof = (r['profit_jt'] as num?)?.toInt() ?? 0;
    final up = ((r['profit_up'] as num?)?.toInt() ?? (prof >= 0 ? 1 : 0)) == 1;
    return Shipment(
      (r['id'] ?? '') as String,
      (r['client'] ?? '') as String,
      (r['route'] ?? '') as String,
      (r['type'] ?? 'Ocean Freight') as String,
      'Rp $rev jt',
      '${prof < 0 ? '-' : ''}Rp ${prof.abs()} jt',
      up,
      (r['status'] ?? 'Booking') as String,
      arsip: ((r['arsip'] as num?)?.toInt() ?? 0) == 1,
      container: (r['container'] ?? '1 x 40ft HC') as String,
      etd: (r['etd'] ?? '-') as String,
      eta: (r['eta'] ?? '-') as String,
    );
  }

  Shipment copyWith({
    String? client,
    String? route,
    String? type,
    String? revenue,
    String? profit,
    bool? profitUp,
    String? status,
    bool? arsip,
    String? container,
    String? etd,
    String? eta,
  }) =>
      Shipment(
        id,
        client ?? this.client,
        route ?? this.route,
        type ?? this.type,
        revenue ?? this.revenue,
        profit ?? this.profit,
        profitUp ?? this.profitUp,
        status ?? this.status,
        arsip: arsip ?? this.arsip,
        container: container ?? this.container,
        etd: etd ?? this.etd,
        eta: eta ?? this.eta,
      );
}

/// Urutan siklus status shipment (PRD §9.2).
const kShipmentStatuses = [
  'Booking',
  'In Transit',
  'Arrived',
  'Customs',
  'Delivered',
  'Completed',
];

class ShipmentRepository {
  ShipmentRepository._();
  static final instance = ShipmentRepository._();

  static const pageSize = 6;

  final List<Shipment> _cache = [];
  bool get hasCache => _cache.isNotEmpty;
  List<Shipment> get cached => List.unmodifiable(_cache);

  void clearCache() => _cache.clear();

  static int _parseJt(String text) =>
      int.tryParse(text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  /// Simpan shipment baru ke SQLite lokal dan masukkan ke awal cache.
  Future<Shipment> create(Shipment draft) async {
    final ldb = LocalDatabase.instance;
    final cid = await ldb.getActiveCompanyId();
    final revJt = _parseJt(draft.revenue);
    final profRaw = _parseJt(draft.profit);
    final profJt = draft.profit.trim().startsWith('-') ? -profRaw : profRaw;

    await ldb.db.insert('shipments', {
      'id': draft.id,
      'company_id': cid,
      'client': draft.client,
      'route': draft.route,
      'type': draft.type,
      'revenue_jt': revJt,
      'profit_jt': profJt,
      'profit_up': profJt >= 0 ? 1 : 0,
      'status': draft.status,
      'arsip': draft.arsip ? 1 : 0,
      'container': draft.container,
      'etd': draft.etd,
      'eta': draft.eta,
      'created_at': DateTime.now().toIso8601String(),
    });
    await ldb.addActivityLog(
      aktor: LocalSession.instance.userName,
      aksi: 'Buat shipment',
      detail: '${draft.id} · ${draft.client}',
      companyId: cid,
    );
    _cache.insert(0, draft);
    ldb.notifyChanged();
    return draft;
  }

  /// Perbarui shipment di cache dan SQLite lokal.
  Future<void> update(Shipment s) async {
    final i = _cache.indexWhere((e) => e.id == s.id);
    if (i >= 0) _cache[i] = s;
    final ldb = LocalDatabase.instance;
    final cid = await ldb.getActiveCompanyId();
    await ldb.db.update(
      'shipments',
      {
        'client': s.client,
        'route': s.route,
        'type': s.type,
        'status': s.status,
        'arsip': s.arsip ? 1 : 0,
        'container': s.container,
        'etd': s.etd,
        'eta': s.eta,
      },
      where: 'company_id = ? AND id = ?',
      whereArgs: [cid, s.id],
    );
    await ldb.addActivityLog(
      aktor: LocalSession.instance.userName,
      aksi: s.arsip ? 'Arsipkan shipment' : 'Ubah shipment',
      detail: '${s.id} → ${s.status}',
      companyId: cid,
    );
    ldb.notifyChanged();
  }

  /// Ambil satu halaman shipment dari SQLite lokal.
  Future<List<Shipment>> fetchPage(int page) async {
    final ldb = LocalDatabase.instance;
    final cid = await ldb.getActiveCompanyId();
    final rows = await ldb.db.query(
      'shipments',
      where: 'company_id = ?',
      whereArgs: [cid],
      orderBy: 'created_at DESC',
      limit: pageSize,
      offset: page * pageSize,
    );
    final slice = rows.map(Shipment.fromRow).toList();
    if (page == 0) _cache.clear();
    for (final s in slice) {
      if (!_cache.any((e) => e.id == s.id)) _cache.add(s);
    }
    return slice;
  }

  /// Ambil seluruh shipment aktif untuk dropdown pemetaan transaksi.
  Future<List<Shipment>> fetchAllActive() async {
    final ldb = LocalDatabase.instance;
    final cid = await ldb.getActiveCompanyId();
    final rows = await ldb.db.query(
      'shipments',
      where: 'company_id = ? AND arsip = 0',
      whereArgs: [cid],
      orderBy: 'created_at DESC',
    );
    return rows.map(Shipment.fromRow).toList();
  }
}
