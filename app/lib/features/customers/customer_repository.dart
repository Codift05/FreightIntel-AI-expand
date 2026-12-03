import '../../core/analytics/local_analytics_service.dart';

/// Data layer Customer Analytics: dihitung lokal dari tabel shipments & invoices.
class Customer {
  final String name, city, sejak;
  final int shipments, revenueJt, profitJt;
  final double marginPct, tepatWaktuPct;
  final List<double> trend; // 6 bulan terakhir, relatif
  final List<({String id, String route, int profitJt})> recent;

  const Customer({
    required this.name,
    required this.city,
    required this.sejak,
    required this.shipments,
    required this.revenueJt,
    required this.profitJt,
    required this.marginPct,
    required this.tepatWaktuPct,
    required this.trend,
    required this.recent,
  });

  /// Inisial untuk avatar huruf (tanpa foto palsu).
  String get initials {
    final parts = name.split(' ').where((w) => w.length > 2).toList();
    if (parts.isEmpty) return name.isEmpty ? '?' : name.substring(0, 1);
    return parts.take(2).map((w) => w[0]).join().toUpperCase();
  }

  /// Risiko bayar sederhana dari ketepatan waktu (FR-CAN-03).
  String get risiko => tepatWaktuPct >= 90
      ? 'Rendah'
      : tepatWaktuPct >= 75
          ? 'Sedang'
          : 'Tinggi';
}

class CustomerRepository {
  CustomerRepository._();
  static final instance = CustomerRepository._();

  Future<List<Customer>> fetch() =>
      LocalAnalyticsService.instance.computeCustomers();
}
