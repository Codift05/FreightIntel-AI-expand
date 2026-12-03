import '../../features/customers/customer_repository.dart';
import '../../features/shipments/shipment_repository.dart';
import '../../features/vendors/vendor_repository.dart';
import '../storage/local_database.dart';

typedef TrendMonthPoint = ({String label, double revM, double costM});

typedef DashboardPeriodData = ({
  String periodKey,
  String dateLabel,
  int revenueJt,
  int costJt,
  int profitJt,
  int receivablesJt,
  int payablesJt,
  double marginPct,
  double? revenueGrowthPct,
  double? profitGrowthPct,
  String comparedTo,
  int shipmentCount,
});

typedef DashboardSnapshot = ({
  List<DashboardPeriodData> periods,
  List<TrendMonthPoint> trend,
  Shipment? featuredShipment,
  bool isStarterData,
});

typedef PnlLineItem = ({String label, int jt, String status});

typedef ShipmentPnlSnapshot = ({
  Shipment? shipment,
  List<PnlLineItem> revenues,
  List<PnlLineItem> costs,
});

typedef ReportPeriodData = ({
  String label,
  int pendapatan,
  int biaya,
  int kasMasuk,
  int kasKeluar,
  int saldoAwal,
  double? tumbuh,
  List<({String nama, int jt})> rincianBiaya,
});

typedef InsightCause = ({String name, String delta, String amount, bool bad});
typedef InsightRec = ({String title, String note, String impact});

typedef LocalInsightSnapshot = ({
  String headline,
  List<InsightCause> causes,
  List<InsightRec> recommendations,
  int predictedProfitJt,
  int lowBandJt,
  int highBandJt,
  bool hasData,
});

/// Layanan analitik lokal yang menghitung seluruh KPI Dashboard, P&L shipment,
/// laporan, peringkat customer/vendor, dan insight langsung dari SQLite perangkat.
class LocalAnalyticsService {
  LocalAnalyticsService._();
  static final instance = LocalAnalyticsService._();

  static const _shortMonths = [
    'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
    'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
  ];

  static const _fullMonths = [
    'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni',
    'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember',
  ];

  static String formatMonthYear(DateTime d) =>
      '${_fullMonths[d.month - 1]} ${d.year}';

  static String formatDayMonthYear(DateTime d) =>
      '${d.day} ${_shortMonths[d.month - 1]} ${d.year}';

  static DateTime _parseDate(dynamic raw) {
    if (raw is String) {
      final parsed = DateTime.tryParse(raw);
      if (parsed != null) return parsed;
    }
    return DateTime.now();
  }

  static Shipment _rowToShipment(Map<String, Object?> r) {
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

  static int _invoiceIdrValue(Map<String, Object?> inv, String key) {
    final base = (inv[key] as num?)?.toInt() ?? 0;
    final rate = (inv['exchange_rate'] as num?)?.toInt() ?? 1;
    return base * (rate <= 0 ? 1 : rate);
  }

  static bool _inDay(DateTime d, DateTime ref) =>
      d.year == ref.year && d.month == ref.month && d.day == ref.day;

  static bool _inMonth(DateTime d, DateTime ref) =>
      d.year == ref.year && d.month == ref.month;

  static bool _inYear(DateTime d, DateTime ref) => d.year == ref.year;

  static double? _growthPct(int current, int previous) {
    if (previous == 0) return null;
    return ((current - previous) / previous.abs()) * 100.0;
  }

  Future<DashboardSnapshot> computeDashboard({DateTime? nowOverride}) async {
    final ldb = LocalDatabase.instance;
    final cid = await ldb.getActiveCompanyId();
    final now = nowOverride ?? DateTime.now();
    final invoices = await ldb.db.query(
      'invoices',
      where: 'company_id = ?',
      whereArgs: [cid],
    );
    final shipments = await ldb.db.query(
      'shipments',
      where: 'company_id = ? AND arsip = 0',
      whereArgs: [cid],
      orderBy: 'profit_jt DESC, created_at DESC',
    );
    final starter = await ldb.isUsingStarterData();

    var openAr = 0;
    var openAp = 0;
    for (final inv in invoices) {
      final total = _invoiceIdrValue(inv, 'dpp_rupiah');
      final paid = _invoiceIdrValue(inv, 'paid_rupiah');
      final rem = (total - paid).clamp(0, total);
      if (inv['type'] == 'cost') {
        openAp += rem;
      } else {
        openAr += rem;
      }
    }

    DashboardPeriodData buildPeriod({
      required String key,
      required String dateLabel,
      required String comparedTo,
      required bool Function(DateTime d) inCur,
      required bool Function(DateTime d) inPrev,
    }) {
      var curRev = 0;
      var curCost = 0;
      var prevRev = 0;
      var prevCost = 0;
      final curShp = <String>{};

      for (final inv in invoices) {
        final dt = _parseDate(inv['invoice_date']);
        final amt = _invoiceIdrValue(inv, 'dpp_rupiah');
        final isCost = inv['type'] == 'cost';
        if (inCur(dt)) {
          if (isCost) {
            curCost += amt;
          } else {
            curRev += amt;
          }
          final sn = inv['shipment_no'] as String?;
          if (sn != null && sn.isNotEmpty) curShp.add(sn);
        } else if (inPrev(dt)) {
          if (isCost) {
            prevCost += amt;
          } else {
            prevRev += amt;
          }
        }
      }

      final curProfit = curRev - curCost;
      final prevProfit = prevRev - prevCost;
      final margin = curRev == 0 ? 0.0 : (curProfit / curRev) * 100.0;
      final shpCount =
          curShp.isNotEmpty ? curShp.length : (key == 'yearly' ? shipments.length : 0);

      return (
        periodKey: key,
        dateLabel: dateLabel,
        revenueJt: curRev,
        costJt: curCost,
        profitJt: curProfit,
        receivablesJt: openAr,
        payablesJt: openAp,
        marginPct: margin,
        revenueGrowthPct: _growthPct(curRev, prevRev),
        profitGrowthPct: _growthPct(curProfit, prevProfit),
        comparedTo: comparedTo,
        shipmentCount: shpCount,
      );
    }

    final yesterday = now.subtract(const Duration(days: 1));
    final prevMonth = DateTime(now.year, now.month - 1, 1);
    final prevYear = DateTime(now.year - 1, 1, 1);

    final periods = [
      buildPeriod(
        key: 'daily',
        dateLabel: formatDayMonthYear(now),
        comparedTo: 'kemarin',
        inCur: (d) => _inDay(d, now),
        inPrev: (d) => _inDay(d, yesterday),
      ),
      buildPeriod(
        key: 'monthly',
        dateLabel: formatMonthYear(now),
        comparedTo: 'bulan lalu',
        inCur: (d) => _inMonth(d, now),
        inPrev: (d) => _inMonth(d, prevMonth),
      ),
      buildPeriod(
        key: 'yearly',
        dateLabel: 'Tahun ${now.year}',
        comparedTo: 'tahun lalu',
        inCur: (d) => _inYear(d, now),
        inPrev: (d) => _inYear(d, prevYear),
      ),
    ];

    final trend = <TrendMonthPoint>[];
    for (var offset = 5; offset >= 0; offset--) {
      final target = DateTime(now.year, now.month - offset, 1);
      var mRev = 0;
      var mCost = 0;
      for (final inv in invoices) {
        final dt = _parseDate(inv['invoice_date']);
        if (_inMonth(dt, target)) {
          final amt = _invoiceIdrValue(inv, 'dpp_rupiah');
          if (inv['type'] == 'cost') {
            mCost += amt;
          } else {
            mRev += amt;
          }
        }
      }
      trend.add((
        label: _shortMonths[target.month - 1],
        revM: mRev / 1000.0,
        costM: mCost / 1000.0,
      ));
    }

    return (
      periods: periods,
      trend: trend,
      featuredShipment: shipments.isNotEmpty ? _rowToShipment(shipments.first) : null,
      isStarterData: starter,
    );
  }

  Future<ShipmentPnlSnapshot> computeShipmentPnl(String shipmentId) async {
    final ldb = LocalDatabase.instance;
    final cid = await ldb.getActiveCompanyId();
    final shpRows = await ldb.db.query(
      'shipments',
      where: 'company_id = ? AND id = ?',
      whereArgs: [cid, shipmentId],
      limit: 1,
    );
    final invRows = await ldb.db.query(
      'invoices',
      where: 'company_id = ? AND shipment_no = ?',
      whereArgs: [cid, shipmentId],
      orderBy: 'invoice_date DESC',
    );

    final revs = <PnlLineItem>[];
    final costs = <PnlLineItem>[];
    for (final r in invRows) {
      final status = switch (r['status']) {
        'PAID' => 'Lunas',
        'PARTIAL' => 'Cicilan',
        _ => 'Belum lunas',
      };
      final jt = _invoiceIdrValue(r, 'dpp_rupiah');
      if (r['type'] == 'cost') {
        costs.add((
          label: '${r['category'] ?? 'Biaya'} (${r['counterparty'] ?? '-'})',
          jt: jt,
          status: status,
        ));
      } else {
        revs.add((
          label: '${r['category'] ?? 'Pendapatan'} (${r['no'] ?? '-'})',
          jt: jt,
          status: status,
        ));
      }
    }

    return (
      shipment: shpRows.isNotEmpty ? _rowToShipment(shpRows.first) : null,
      revenues: revs,
      costs: costs,
    );
  }

  Future<List<Customer>> computeCustomers() async {
    final ldb = LocalDatabase.instance;
    final cid = await ldb.getActiveCompanyId();
    final now = DateTime.now();
    final shipments = await ldb.db.query(
      'shipments',
      where: 'company_id = ? AND arsip = 0',
      whereArgs: [cid],
      orderBy: 'created_at DESC',
    );
    final invoices = await ldb.db.query(
      'invoices',
      where: 'company_id = ? AND type = ?',
      whereArgs: [cid, 'revenue'],
    );

    final grouped = <String, _CustomerAcc>{};
    for (final s in shipments) {
      final name = (s['client'] ?? 'Pelanggan') as String;
      final acc = grouped.putIfAbsent(name, () => _CustomerAcc(name));
      acc.shipments++;
      final route = (s['route'] ?? '') as String;
      acc.city = route.split('→').first.trim();
      final rev = (s['revenue_jt'] as num?)?.toInt() ?? 0;
      final prof = (s['profit_jt'] as num?)?.toInt() ?? 0;
      acc.revenueJt += rev;
      acc.profitJt += prof;
      acc.recent.add((
        id: (s['id'] ?? '') as String,
        route: route,
        profitJt: prof,
      ));
    }

    for (final inv in invoices) {
      final name = (inv['counterparty'] ?? 'Pelanggan') as String;
      final acc = grouped.putIfAbsent(name, () => _CustomerAcc(name));
      acc.invoiceCount++;
      if (inv['status'] == 'PAID') acc.paidCount++;
      final dt = _parseDate(inv['invoice_date']);
      for (var i = 0; i < 6; i++) {
        final target = DateTime(now.year, now.month - (5 - i), 1);
        if (_inMonth(dt, target)) {
          acc.monthlyRev[i] += _invoiceIdrValue(inv, 'dpp_rupiah');
        }
      }
      if (acc.sinceYear == null || dt.year < acc.sinceYear!) {
        acc.sinceYear = dt.year;
      }
      // Jika invoice belum terhubung ke shipment mana pun, hitung ke total revenue customer.
      final sn = inv['shipment_no'] as String?;
      if (sn == null || sn.isEmpty) {
        final amt = _invoiceIdrValue(inv, 'dpp_rupiah');
        acc.revenueJt += amt;
        acc.profitJt += amt;
      }
    }

    final result = <Customer>[];
    for (final acc in grouped.values) {
      final maxM = acc.monthlyRev.reduce((a, b) => a > b ? a : b);
      final trend = maxM == 0
          ? const [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
          : acc.monthlyRev.map((v) => v / maxM).toList();
      final margin =
          acc.revenueJt == 0 ? 0.0 : (acc.profitJt / acc.revenueJt) * 100.0;
      final onTime = acc.invoiceCount == 0
          ? 100.0
          : (acc.paidCount / acc.invoiceCount) * 100.0;

      result.add(Customer(
        name: acc.name,
        city: acc.city.isEmpty ? 'Indonesia' : acc.city,
        sejak: 'Sejak ${acc.sinceYear ?? now.year}',
        shipments: acc.shipments,
        revenueJt: acc.revenueJt,
        profitJt: acc.profitJt,
        marginPct: margin,
        tepatWaktuPct: onTime,
        trend: trend,
        recent: acc.recent.take(3).toList(),
      ));
    }
    result.sort((a, b) => b.profitJt.compareTo(a.profitJt));
    return result;
  }

  Future<List<Vendor>> computeVendors() async {
    final ldb = LocalDatabase.instance;
    final cid = await ldb.getActiveCompanyId();
    final now = DateTime.now();
    final invoices = await ldb.db.query(
      'invoices',
      where: 'company_id = ? AND type = ?',
      whereArgs: [cid, 'cost'],
      orderBy: 'invoice_date DESC',
    );

    final grouped = <String, _VendorAcc>{};
    final catTotals = <String, List<int>>{};

    for (final inv in invoices) {
      final name = (inv['counterparty'] ?? 'Vendor') as String;
      final cat = (inv['category'] ?? 'Operasional') as String;
      final amt = _invoiceIdrValue(inv, 'dpp_rupiah');
      final acc = grouped.putIfAbsent(name, () => _VendorAcc(name, cat));
      acc.jobs++;
      acc.costJt += amt;
      if (inv['status'] == 'PAID') acc.paidCount++;
      acc.byCategory[cat] = (acc.byCategory[cat] ?? 0) + amt;
      catTotals.putIfAbsent(cat, () => []).add(amt);

      final dt = _parseDate(inv['invoice_date']);
      for (var i = 0; i < 6; i++) {
        final target = DateTime(now.year, now.month - (5 - i), 1);
        if (_inMonth(dt, target)) {
          acc.monthlyCost[i] += amt;
        }
      }
    }

    final catAvg = <String, double>{
      for (final e in catTotals.entries)
        e.key: e.value.reduce((a, b) => a + b) / e.value.length,
    };

    final result = <Vendor>[];
    for (final acc in grouped.values) {
      final avgJobCost = acc.jobs == 0 ? 0.0 : acc.costJt / acc.jobs;
      final marketAvg = catAvg[acc.kind] ?? avgJobCost;
      final index = marketAvg <= 0 ? 1.0 : (avgJobCost / marketAvg).clamp(0.75, 1.45);
      final maxM = acc.monthlyCost.reduce((a, b) => a > b ? a : b);
      final trend = maxM == 0
          ? const [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
          : acc.monthlyCost.map((v) => v / maxM).toList();
      final onTime = acc.jobs == 0 ? 100.0 : (acc.paidCount / acc.jobs) * 100.0;

      result.add(Vendor(
        name: acc.name,
        kind: acc.kind,
        city: 'Indonesia',
        shipments: acc.jobs,
        costJt: acc.costJt,
        tepatWaktuPct: onTime,
        indeksTarif: double.parse(index.toStringAsFixed(2)),
        trend: trend,
        rincian: [
          for (final e in acc.byCategory.entries) (kategori: e.key, jt: e.value),
        ],
      ));
    }
    result.sort((a, b) => b.costJt.compareTo(a.costJt));
    return result;
  }

  Future<List<ReportPeriodData>> computeReports({required bool yearly}) async {
    final ldb = LocalDatabase.instance;
    final cid = await ldb.getActiveCompanyId();
    final now = DateTime.now();
    final invoices = await ldb.db.query(
      'invoices',
      where: 'company_id = ?',
      whereArgs: [cid],
    );

    ReportPeriodData buildForFilter({
      required String label,
      required bool Function(DateTime d) match,
      required bool Function(DateTime d) matchPrev,
      required bool Function(DateTime d) matchBefore,
    }) {
      var rev = 0;
      var cost = 0;
      var cashIn = 0;
      var cashOut = 0;
      var saldoAwal = 0;
      var prevProfit = 0;
      var hasPrev = false;
      final catCost = <String, int>{};

      for (final inv in invoices) {
        final dt = _parseDate(inv['invoice_date']);
        final dpp = _invoiceIdrValue(inv, 'dpp_rupiah');
        final paid = _invoiceIdrValue(inv, 'paid_rupiah');
        final isCost = inv['type'] == 'cost';

        if (match(dt)) {
          if (isCost) {
            cost += dpp;
            cashOut += paid;
            final cat = (inv['category'] ?? 'Operasional') as String;
            catCost[cat] = (catCost[cat] ?? 0) + dpp;
          } else {
            rev += dpp;
            cashIn += paid;
          }
        } else if (matchPrev(dt)) {
          hasPrev = true;
          prevProfit += isCost ? -dpp : dpp;
        }
        if (matchBefore(dt)) {
          saldoAwal += isCost ? -paid : paid;
        }
      }

      final profit = rev - cost;
      final growth = !hasPrev ? null : _growthPct(profit, prevProfit);
      final cats = [
        for (final e in catCost.entries) (nama: e.key, jt: e.value),
      ]..sort((a, b) => b.jt.compareTo(a.jt));

      return (
        label: label,
        pendapatan: rev,
        biaya: cost,
        kasMasuk: cashIn,
        kasKeluar: cashOut,
        saldoAwal: saldoAwal < 0 ? 0 : saldoAwal,
        tumbuh: growth,
        rincianBiaya: cats,
      );
    }

    if (yearly) {
      return [
        for (final y in [now.year, now.year - 1])
          buildForFilter(
            label: y == now.year ? '$y (berjalan)' : '$y',
            match: (d) => d.year == y,
            matchPrev: (d) => d.year == y - 1,
            matchBefore: (d) => d.year < y,
          ),
      ];
    }

    return [
      for (var i = 0; i < 6; i++)
        () {
          final target = DateTime(now.year, now.month - i, 1);
          final prev = DateTime(now.year, now.month - i - 1, 1);
          return buildForFilter(
            label: formatMonthYear(target),
            match: (d) => _inMonth(d, target),
            matchPrev: (d) => _inMonth(d, prev),
            matchBefore: (d) => d.isBefore(target),
          );
        }(),
    ];
  }

  Future<LocalInsightSnapshot> computeInsights() async {
    final dash = await computeDashboard();
    final monthly = dash.periods[1];
    final vendors = await computeVendors();
    final reports = await computeReports(yearly: false);
    final currentReport = reports.first;

    if (monthly.revenueJt == 0 && monthly.costJt == 0 && vendors.isEmpty) {
      return (
        headline: 'Belum ada transaksi tercatat di bulan ini.',
        causes: const <InsightCause>[],
        recommendations: const <InsightRec>[
          (
            title: 'Catat shipment atau invoice pertama',
            note: 'Ringkasan margin, vendor termahal, dan proyeksi laba muncul otomatis setelah ada data.',
            impact: 'siap dipakai',
          ),
        ],
        predictedProfitJt: 0,
        lowBandJt: 0,
        highBandJt: 0,
        hasData: false,
      );
    }

    final growth = monthly.profitGrowthPct;
    final margin = monthly.marginPct.toStringAsFixed(1).replaceAll('.', ',');
    final headline = growth == null
        ? 'Laba bulan ini Rp ${monthly.profitJt} jt dengan margin $margin%.'
        : 'Laba bulan ini ${growth >= 0 ? 'naik' : 'turun'} ${growth.abs().toStringAsFixed(1).replaceAll('.', ',')}%, margin terjaga di $margin%.';

    final causes = <InsightCause>[];
    for (final cat in currentReport.rincianBiaya.take(2)) {
      final share = currentReport.biaya == 0
          ? 0
          : ((cat.jt / currentReport.biaya) * 100).round();
      causes.add((
        name: 'Biaya ${cat.nama}',
        delta: '$share% porsi',
        amount: 'Rp ${cat.jt} jt',
        bad: share >= 35,
      ));
    }
    if (monthly.receivablesJt > 0) {
      causes.add((
        name: 'Piutang belum lunas',
        delta: 'perlu tagih',
        amount: 'Rp ${monthly.receivablesJt} jt',
        bad: true,
      ));
    }

    final recs = <InsightRec>[];
    final topExpensive = vendors.where((v) => v.potensiHematJt > 0).toList();
    if (topExpensive.isNotEmpty) {
      final v = topExpensive.first;
      recs.add((
        title: 'Evaluasi tarif ${v.name}',
        note: 'Tarif ${v.selisihTarifPct.toStringAsFixed(0)}% di atas rata-rata kategori ${v.kind}.',
        impact: 'hemat Rp ${v.potensiHematJt} jt',
      ));
    }
    if (monthly.receivablesJt > 0) {
      recs.add((
        title: 'Follow up tagihan piutang aktif',
        note: 'Mempercepat pelunasan menjaga arus kas operasional tetap aman.',
        impact: 'kas +Rp ${monthly.receivablesJt} jt',
      ));
    }
    if (recs.isEmpty) {
      recs.add((
        title: 'Pertahankan efisiensi biaya saat ini',
        note: 'Seluruh biaya dan penagihan berada dalam kondisi sehat.',
        impact: 'margin $margin%',
      ));
    }

    final nonZeroTrend = dash.trend
        .where((t) => t.revM > 0 || t.costM > 0)
        .map((t) => ((t.revM - t.costM) * 1000).round())
        .toList();
    final avgProfit = nonZeroTrend.isEmpty
        ? monthly.profitJt
        : (nonZeroTrend.reduce((a, b) => a + b) / nonZeroTrend.length).round();
    final spread = (avgProfit.abs() * 0.12).round().clamp(5, 250);

    return (
      headline: headline,
      causes: causes,
      recommendations: recs,
      predictedProfitJt: avgProfit,
      lowBandJt: avgProfit - spread,
      highBandJt: avgProfit + spread,
      hasData: true,
    );
  }

  Future<String> answerQuestion(String rawQuestion) async {
    final q = rawQuestion.toLowerCase();
    final dash = await computeDashboard();
    final monthly = dash.periods[1];
    final yearly = dash.periods[2];
    final customers = await computeCustomers();
    final vendors = await computeVendors();

    if (q.contains('customer') || q.contains('pelanggan') || q.contains('untung')) {
      if (customers.isEmpty) {
        return 'Belum ada data customer yang tercatat di perangkat ini.';
      }
      final top = customers.first;
      return 'Customer paling menguntungkan saat ini adalah ${top.name} dengan laba Rp ${top.profitJt} jt dari ${top.shipments} pengiriman (margin ${top.marginPct.toStringAsFixed(1).replaceAll('.', ',')}%).';
    }

    if (q.contains('vendor') || q.contains('biaya') || q.contains('mahal') || q.contains('hemat')) {
      if (vendors.isEmpty) {
        return 'Belum ada catatan biaya vendor di perangkat ini.';
      }
      final top = vendors.first;
      final pricey = vendors.where((v) => v.potensiHematJt > 0).toList();
      if (pricey.isNotEmpty) {
        final p = pricey.first;
        return 'Vendor dengan biaya terbesar adalah ${top.name} (Rp ${top.costJt} jt). Peluang hemat terbesar ada di ${p.name} sekitar Rp ${p.potensiHematJt} jt karena tarifnya di atas rata-rata kategori ${p.kind}.';
      }
      return 'Vendor dengan total biaya terbesar saat ini adalah ${top.name} sebesar Rp ${top.costJt} jt dari ${top.shipments} pekerjaan.';
    }

    if (q.contains('piutang') || q.contains('hutang') || q.contains('kas') || q.contains('tagihan')) {
      return 'Total piutang yang masih menunggu pelunasan adalah Rp ${monthly.receivablesJt} jt, sedangkan hutang biaya tercatat Rp ${monthly.payablesJt} jt.';
    }

    if (q.contains('prediksi') || q.contains('proyeksi') || q.contains('bulan depan')) {
      final ins = await computeInsights();
      return 'Berdasarkan rata-rata histori 6 bulan terakhir di perangkat ini, proyeksi laba bulan depan berada di kisaran Rp ${ins.lowBandJt} jt sampai Rp ${ins.highBandJt} jt (titik tengah Rp ${ins.predictedProfitJt} jt).';
    }

    return 'Ringkasan data lokal Anda: bulan ini tercatat pendapatan Rp ${monthly.revenueJt} jt, biaya Rp ${monthly.costJt} jt, dan laba Rp ${monthly.profitJt} jt (akumulasi tahun ini Rp ${yearly.profitJt} jt). Tanyakan soal customer, vendor, piutang/hutang, atau prediksi bulan depan untuk rincian lebih spesifik.';
  }
}

class _CustomerAcc {
  final String name;
  String city = '';
  int shipments = 0;
  int revenueJt = 0;
  int profitJt = 0;
  int invoiceCount = 0;
  int paidCount = 0;
  int? sinceYear;
  final List<int> monthlyRev = List.filled(6, 0);
  final List<({String id, String route, int profitJt})> recent = [];

  _CustomerAcc(this.name);
}

class _VendorAcc {
  final String name;
  final String kind;
  int jobs = 0;
  int costJt = 0;
  int paidCount = 0;
  final Map<String, int> byCategory = {};
  final List<int> monthlyCost = List.filled(6, 0);

  _VendorAcc(this.name, this.kind);
}
