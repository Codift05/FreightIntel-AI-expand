import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:freightintel/core/analytics/local_analytics_service.dart';
import 'package:freightintel/core/export/local_report_exporter.dart';
import 'package:freightintel/core/storage/local_database.dart';
import 'package:freightintel/core/storage/local_session.dart';
import 'package:freightintel/features/customers/customer_repository.dart';
import 'package:freightintel/features/finance/finance_repository.dart';
import 'package:freightintel/features/settings/settings_repository.dart';
import 'package:freightintel/features/shipments/shipment_repository.dart';
import 'package:freightintel/features/vendors/vendor_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  setUp(() async {
    await LocalDatabase.instance.closeForTest();
    ShipmentRepository.instance.clearCache();
    FinanceRepository.instance.clearCache();
    await LocalDatabase.instance.init(
      pathOverride: inMemoryDatabasePath,
      factoryOverride: databaseFactoryFfi,
    );
    await LocalSession.instance.load();
    await SettingsRepository.instance.load();
  });

  tearDown(() async {
    await LocalDatabase.instance.closeForTest();
  });

  test('Seed awal, isolasi perusahaan, dan persistensi shipment + invoice', () async {
    final initialShipments = await ShipmentRepository.instance.fetchPage(0);
    expect(initialShipments, isNotEmpty);

    await SettingsRepository.instance.switchCompany('c2');
    expect(SettingsRepository.instance.active.id, 'c2');
    final c2Shipments = await ShipmentRepository.instance.fetchPage(0);
    expect(c2Shipments.every((s) => s.id.startsWith('FI-2620-')), isTrue);

    await SettingsRepository.instance.switchCompany('c1');
    await LocalDatabase.instance.clearTransactionalData();
    ShipmentRepository.instance.clearCache();
    FinanceRepository.instance.clearCache();

    expect(await ShipmentRepository.instance.fetchPage(0), isEmpty);
    expect(await FinanceRepository.instance.fetch(), isEmpty);

    final created = await ShipmentRepository.instance.create(
      const Shipment(
        'FI-TEST-001',
        'PT Uji Mandiri',
        'Jakarta → Surabaya',
        'Trucking',
        'Rp 0 jt',
        'Rp 0 jt',
        true,
        'Booking',
      ),
    );
    expect(created.id, 'FI-TEST-001');

    await FinanceRepository.instance.add(
      Invoice(
        'INV/TEST/001',
        'Trucking · Hari ini',
        '+Rp 100 jt',
        'UNPAID',
        false,
        type: FinanceEntryType.revenue,
        counterparty: 'PT Uji Mandiri',
        shipmentNo: 'FI-TEST-001',
        category: 'Trucking',
        invoiceDate: DateTime.now(),
        dppRupiah: 100,
        ppnRupiah: 11,
        paidRupiah: 0,
      ),
    );
    await FinanceRepository.instance.add(
      Invoice(
        'BILL/TEST/001',
        'Trucking · Hari ini',
        '-Rp 60 jt',
        'PAID',
        true,
        type: FinanceEntryType.cost,
        counterparty: 'CV Vendor Uji',
        shipmentNo: 'FI-TEST-001',
        category: 'Trucking',
        invoiceDate: DateTime.now(),
        dppRupiah: 60,
        ppnRupiah: 6,
        paidRupiah: 60,
      ),
    );

    final pnl = await LocalAnalyticsService.instance.computeShipmentPnl('FI-TEST-001');
    expect(pnl.shipment?.revenue, 'Rp 100 jt');
    expect(pnl.shipment?.profit, 'Rp 40 jt');
    expect(pnl.revenues.length, 1);
    expect(pnl.costs.length, 1);

    await FinanceRepository.instance.recordPayment('INV/TEST/001', 30);
    var invoices = await FinanceRepository.instance.fetch();
    var inv = invoices.firstWhere((e) => e.no == 'INV/TEST/001');
    expect(inv.status, 'PARTIAL');
    expect(inv.paidRupiah, 30);

    await FinanceRepository.instance.recordPayment('INV/TEST/001', 70);
    invoices = await FinanceRepository.instance.fetch();
    inv = invoices.firstWhere((e) => e.no == 'INV/TEST/001');
    expect(inv.status, 'PAID');
    expect(inv.paid, isTrue);

    final dash = await LocalAnalyticsService.instance.computeDashboard();
    final monthly = dash.periods[1];
    expect(monthly.revenueJt, 100);
    expect(monthly.costJt, 60);
    expect(monthly.profitJt, 40);
    expect(monthly.receivablesJt, 0);

    final customers = await CustomerRepository.instance.fetch();
    expect(customers.single.name, 'PT Uji Mandiri');
    final vendors = await VendorRepository.instance.fetch();
    expect(vendors.single.name, 'CV Vendor Uji');
  });

  test('Export PDF/CSV lokal, backup/restore JSON, dan PIN sesi lokal', () async {
    await LocalSession.instance.saveProfile(name: 'Andi', role: 'Owner / Direktur');
    await LocalSession.instance.setPin('1234');
    expect(LocalSession.instance.verifyPin('1234'), isTrue);
    expect(LocalSession.instance.verifyPin('0000'), isFalse);

    final reports = await LocalAnalyticsService.instance.computeReports(yearly: false);
    final pdfBytes = LocalReportExporter.buildReportPdf(
      companyName: SettingsRepository.instance.active.nama,
      npwp: SettingsRepository.instance.active.npwp,
      report: reports.first,
    );
    final pdfHeader = latin1.decode(pdfBytes.take(8).toList());
    final pdfTail = latin1.decode(pdfBytes.skip(pdfBytes.length - 5).toList());
    expect(pdfHeader, '%PDF-1.4');
    expect(pdfTail, '%%EOF');

    final csvBytes = LocalReportExporter.buildReportCsv(
      companyName: SettingsRepository.instance.active.nama,
      report: reports.first,
      invoices: await FinanceRepository.instance.fetchRawRows(),
    );
    expect(csvBytes.take(3).toList(), [0xEF, 0xBB, 0xBF]);
    final csvText = utf8.decode(csvBytes.skip(3).toList());
    expect(csvText, contains('RINGKASAN LABA RUGI'));

    final backupJson = await LocalDatabase.instance.exportBackupJson();
    await LocalDatabase.instance.clearTransactionalData();
    ShipmentRepository.instance.clearCache();
    expect(await ShipmentRepository.instance.fetchPage(0), isEmpty);

    await LocalDatabase.instance.importBackupJson(backupJson);
    ShipmentRepository.instance.clearCache();
    expect(await ShipmentRepository.instance.fetchPage(0), isNotEmpty);
  });
}
