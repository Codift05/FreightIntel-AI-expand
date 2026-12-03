import 'package:sqflite/sqflite.dart';
import '../../core/storage/local_database.dart';
import '../../core/storage/local_session.dart';
import '../shipments/shipment_repository.dart';

/// Data layer Finance berbasis SQLite lokal (`LocalDatabase`).
enum FinanceEntryType { revenue, cost }

class Invoice {
  final String no, note, amount, status;
  final bool paid;
  final FinanceEntryType? type;
  final String? counterparty, shipmentNo, category;
  final DateTime? invoiceDate;
  final int? dppRupiah, ppnRupiah, paidRupiah;
  final String currency;
  final int exchangeRate;

  const Invoice(
    this.no,
    this.note,
    this.amount,
    this.status,
    this.paid, {
    this.type,
    this.counterparty,
    this.shipmentNo,
    this.category,
    this.invoiceDate,
    this.dppRupiah,
    this.ppnRupiah,
    this.paidRupiah,
    this.currency = 'IDR',
    this.exchangeRate = 1,
  });

  factory Invoice.fromRow(Map<String, Object?> r) => Invoice(
        (r['no'] ?? '') as String,
        (r['note'] ?? '') as String,
        (r['amount'] ?? '+Rp 0 jt') as String,
        (r['status'] ?? 'UNPAID') as String,
        ((r['paid'] as num?)?.toInt() ?? 0) == 1,
        type: r['type'] == 'cost'
            ? FinanceEntryType.cost
            : FinanceEntryType.revenue,
        counterparty: r['counterparty'] as String?,
        shipmentNo: r['shipment_no'] as String?,
        category: r['category'] as String?,
        invoiceDate: r['invoice_date'] is String
            ? DateTime.tryParse(r['invoice_date'] as String)
            : null,
        dppRupiah: (r['dpp_rupiah'] as num?)?.toInt(),
        ppnRupiah: (r['ppn_rupiah'] as num?)?.toInt(),
        paidRupiah: (r['paid_rupiah'] as num?)?.toInt(),
        currency: (r['currency'] ?? 'IDR') as String,
        exchangeRate: (r['exchange_rate'] as num?)?.toInt() ?? 1,
      );

  /// Nilai tagihan dalam juta (dari DPP, atau parse dari string amount).
  int get totalJt =>
      dppRupiah ?? int.tryParse(amount.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
  bool get partial => status == 'PARTIAL';

  Invoice copyWith({String? status, bool? paid, int? paidRupiah}) => Invoice(
        no,
        note,
        amount,
        status ?? this.status,
        paid ?? this.paid,
        type: type,
        counterparty: counterparty,
        shipmentNo: shipmentNo,
        category: category,
        invoiceDate: invoiceDate,
        dppRupiah: dppRupiah,
        ppnRupiah: ppnRupiah,
        paidRupiah: paidRupiah ?? this.paidRupiah,
        currency: currency,
        exchangeRate: exchangeRate,
      );
}

class FinanceRepository {
  FinanceRepository._();
  static final instance = FinanceRepository._();

  List<Invoice>? _cache;
  bool get hasCache => _cache != null;
  List<Invoice> get cached => _cache ?? const [];

  void clearCache() => _cache = null;

  /// Catat invoice/transaksi baru ke SQLite lokal dan hitung ulang P&L shipment terkait.
  Future<void> add(Invoice entry) async {
    final existing = _cache ?? const <Invoice>[];
    _cache = [entry, ...existing];

    final ldb = LocalDatabase.instance;
    final cid = await ldb.getActiveCompanyId();
    final isCost = entry.type == FinanceEntryType.cost;
    final dpp = entry.totalJt;
    final paidAmt = entry.paidRupiah ?? (entry.paid ? dpp : 0);

    await ldb.db.insert(
      'invoices',
      {
        'no': entry.no,
        'company_id': cid,
        'type': isCost ? 'cost' : 'revenue',
        'note': entry.note,
        'amount': entry.amount,
        'status': entry.status,
        'paid': entry.paid ? 1 : 0,
        'counterparty': entry.counterparty ?? 'Umum',
        'shipment_no': entry.shipmentNo,
        'category': entry.category ?? 'Ocean Freight',
        'invoice_date': (entry.invoiceDate ?? DateTime.now()).toIso8601String(),
        'dpp_rupiah': dpp,
        'ppn_rupiah': entry.ppnRupiah ?? 0,
        'paid_rupiah': paidAmt,
        'currency': entry.currency,
        'exchange_rate': entry.exchangeRate,
        'created_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );

    if (entry.shipmentNo != null && entry.shipmentNo!.isNotEmpty) {
      await ldb.recalculateShipmentTotals(cid, entry.shipmentNo!);
      ShipmentRepository.instance.clearCache();
    }

    await ldb.addActivityLog(
      aktor: LocalSession.instance.userName,
      aksi: isCost ? 'Catat biaya' : 'Catat pemasukan',
      detail: '${entry.no} · ${entry.amount}',
      companyId: cid,
    );
    ldb.notifyChanged();
  }

  /// Catat pembayaran (cicilan) sebesar [addJt] juta untuk invoice [no].
  /// Status menjadi PAID bila lunas, PARTIAL bila sebagian (BR-06).
  Future<void> recordPayment(String no, int addJt) async {
    final list = (_cache ?? await fetch()).toList();
    final i = list.indexWhere((e) => e.no == no);
    if (i < 0) return;
    final inv = list[i];
    final paidNow = (inv.paidRupiah ?? 0) + addJt;
    final full = paidNow >= inv.totalJt;
    final newStatus = full ? 'PAID' : 'PARTIAL';
    final newPaidAmt = full ? inv.totalJt : paidNow;

    list[i] = inv.copyWith(
      status: newStatus,
      paid: full,
      paidRupiah: newPaidAmt,
    );
    _cache = list;

    final ldb = LocalDatabase.instance;
    final cid = await ldb.getActiveCompanyId();
    await ldb.db.update(
      'invoices',
      {
        'status': newStatus,
        'paid': full ? 1 : 0,
        'paid_rupiah': newPaidAmt,
      },
      where: 'company_id = ? AND no = ?',
      whereArgs: [cid, no],
    );

    await ldb.addActivityLog(
      aktor: LocalSession.instance.userName,
      aksi: 'Catat pembayaran',
      detail: '$no · Rp $addJt jt',
      companyId: cid,
    );
    ldb.notifyChanged();
  }

  Future<List<Invoice>> fetch() async {
    final ldb = LocalDatabase.instance;
    final cid = await ldb.getActiveCompanyId();
    final rows = await ldb.db.query(
      'invoices',
      where: 'company_id = ?',
      whereArgs: [cid],
      orderBy: 'invoice_date DESC, created_at DESC',
    );
    return _cache = rows.map(Invoice.fromRow).toList();
  }

  Future<List<Map<String, Object?>>> fetchRawRows() async {
    final ldb = LocalDatabase.instance;
    final cid = await ldb.getActiveCompanyId();
    return ldb.db.query(
      'invoices',
      where: 'company_id = ?',
      whereArgs: [cid],
      orderBy: 'invoice_date DESC, created_at DESC',
    );
  }
}
