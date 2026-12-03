import '../../core/analytics/local_analytics_service.dart';

/// Data layer Vendor Analytics: dihitung lokal dari tabel invoices (biaya).
class Vendor {
  final String name, kind, city;
  final int shipments, costJt;
  final double tepatWaktuPct, indeksTarif; // 1.0 = rata-rata kategori
  final List<double> trend;
  final List<({String kategori, int jt})> rincian;

  const Vendor({
    required this.name,
    required this.kind,
    required this.city,
    required this.shipments,
    required this.costJt,
    required this.tepatWaktuPct,
    required this.indeksTarif,
    required this.trend,
    required this.rincian,
  });

  String get initials {
    final parts = name.split(' ').where((w) => w.length > 2).toList();
    if (parts.isEmpty) return name.isEmpty ? '?' : name.substring(0, 1);
    return parts.take(2).map((w) => w[0]).join().toUpperCase();
  }

  /// Selisih tarif terhadap rata-rata pasar, dalam persen (+ = lebih mahal).
  double get selisihTarifPct => (indeksTarif - 1) * 100;

  /// Potensi hemat bila tarif diturunkan ke rata-rata kategori (FR-VAN-03).
  int get potensiHematJt =>
      indeksTarif <= 1 ? 0 : (costJt - costJt / indeksTarif).round();

  String get performa => tepatWaktuPct >= 92
      ? 'Baik'
      : tepatWaktuPct >= 80
          ? 'Cukup'
          : 'Perlu perhatian';
}

class VendorRepository {
  VendorRepository._();
  static final instance = VendorRepository._();

  Future<List<Vendor>> fetch() =>
      LocalAnalyticsService.instance.computeVendors();
}
