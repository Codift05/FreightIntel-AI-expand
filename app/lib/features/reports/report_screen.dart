import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import '../../core/analytics/local_analytics_service.dart';
import '../../core/export/local_report_exporter.dart';
import '../../core/storage/local_database.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/screen_header.dart';
import '../finance/finance_repository.dart';
import '../settings/settings_repository.dart';

/// Laporan keuangan bulanan & tahunan + export lokal (PDF & CSV).
class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key});

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  bool _tahunan = false;
  int _idx = 0;
  List<ReportPeriodData> _list = const [
    (
      label: 'Memuat...',
      pendapatan: 0,
      biaya: 0,
      kasMasuk: 0,
      kasKeluar: 0,
      saldoAwal: 0,
      tumbuh: null,
      rincianBiaya: [],
    ),
  ];

  @override
  void initState() {
    super.initState();
    LocalDatabase.instance.changeTick.addListener(_muat);
    _muat();
  }

  @override
  void dispose() {
    LocalDatabase.instance.changeTick.removeListener(_muat);
    super.dispose();
  }

  Future<void> _muat() async {
    final rows =
        await LocalAnalyticsService.instance.computeReports(yearly: _tahunan);
    if (!mounted || rows.isEmpty) return;
    setState(() {
      _list = rows;
      _idx = _idx.clamp(0, rows.length - 1);
    });
  }

  ReportPeriodData get _p => _list[_idx.clamp(0, _list.length - 1)];

  void _switchMode(bool tahunan) {
    setState(() => (_tahunan = tahunan, _idx = 0));
    _muat();
  }

  void _openExport() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppColors.surface,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Export ${_p.label}', style: numStyle(size: 16)),
              const SizedBox(height: 6),
              const Text(
                  'Berkas dibuat langsung di perangkat ini tanpa koneksi server.',
                  style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
              const SizedBox(height: 16),
              _exportRow(ctx, IconsaxPlusLinear.document_text, 'PDF',
                  'Laporan ringkas siap cetak'),
              const SizedBox(height: 10),
              _exportRow(ctx, IconsaxPlusLinear.document_download, 'CSV (Excel)',
                  'Tabel laporan & rincian transaksi'),
            ],
          ),
        ),
      ),
    );
  }

  /// Buat berkas laporan langsung di perangkat lalu buka dengan aplikasi bawaan.
  Future<void> _unduh(String format) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(content: Text('Menyiapkan berkas $format...')),
    );
    try {
      final isPdf = format == 'PDF';
      final ext = isPdf ? 'pdf' : 'csv';
      final company = SettingsRepository.instance.active;
      final bytes = isPdf
          ? LocalReportExporter.buildReportPdf(
              companyName: company.nama,
              npwp: company.npwp,
              report: _p,
            )
          : LocalReportExporter.buildReportCsv(
              companyName: company.nama,
              report: _p,
              invoices: await FinanceRepository.instance.fetchRawRows(),
            );

      final dir = await getApplicationDocumentsDirectory();
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final file = File('${dir.path}/Laporan-FreightIntel-$stamp.$ext');
      await file.writeAsBytes(bytes);
      final res = await OpenFilex.open(file.path);
      if (res.type != ResultType.done && mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text('Berkas tersimpan di ${file.path}')),
        );
      }
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text('Berkas gagal dibuat: $e')),
        );
      }
    }
  }

  Widget _exportRow(
          BuildContext ctx, IconData icon, String title, String sub) =>
      Pressable(
        onTap: () {
          Navigator.of(ctx).pop();
          _unduh(title);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: AppColors.surfaceAlt,
            borderRadius: BorderRadius.circular(AppRadii.tile),
          ),
          child: Row(
            children: [
              Icon(icon, size: 20, color: AppColors.ink),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: numStyle(size: 14)),
                    const SizedBox(height: 2),
                    Text(sub,
                        style: const TextStyle(
                            color: AppColors.muted, fontSize: 12)),
                  ],
                ),
              ),
              const Icon(IconsaxPlusLinear.arrow_right_3,
                  size: 16, color: AppColors.muted),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = _p;
    final laba = p.pendapatan - p.biaya;
    final margin = p.pendapatan == 0 ? 0.0 : laba * 100 / p.pendapatan;
    final saldoAkhir = p.saldoAwal + p.kasMasuk - p.kasKeluar;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: Column(
          children: [
            ScreenHeader(
              'Laporan keuangan',
              subtitle: _tahunan ? 'Ringkasan tahunan' : 'Ringkasan bulanan',
              action: HeaderAction(
                icon: IconsaxPlusLinear.export_1,
                label: 'Export laporan',
                onTap: _openExport,
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                children: [
                  _modeSwitch(),
                  const SizedBox(height: 12),
                  _periodChips(),
                  const SizedBox(height: 18),
                  _hero(laba, margin),
                  const SizedBox(height: 24),
                  Text('Laba rugi', style: numStyle(size: 15)),
                  const SizedBox(height: 10),
                  AppCard(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _line('Pendapatan', p.pendapatan),
                        const Divider(height: 1, color: AppColors.line),
                        _line('Biaya', -p.biaya),
                        const Divider(height: 1, color: AppColors.line),
                        _line('Laba kotor', laba, strong: true),
                        const Divider(height: 1, color: AppColors.line),
                        _lineText(
                            'Margin', '${margin.toStringAsFixed(1)}%'),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text('Arus kas', style: numStyle(size: 15)),
                  const SizedBox(height: 10),
                  AppCard(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _line('Saldo awal', p.saldoAwal),
                        const Divider(height: 1, color: AppColors.line),
                        _line('Kas masuk', p.kasMasuk),
                        const Divider(height: 1, color: AppColors.line),
                        _line('Kas keluar', -p.kasKeluar),
                        const Divider(height: 1, color: AppColors.line),
                        _line('Saldo akhir', saldoAkhir, strong: true),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text('Biaya per kategori', style: numStyle(size: 15)),
                  const SizedBox(height: 10),
                  _costBars(p),
                  const SizedBox(height: 16),
                  const DemoNote(
                      text:
                          'Angka dihitung dari data lokal perangkat. Berkas export memakai data yang sama.'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _modeSwitch() => Row(
        children: [
          for (final (i, label) in ['Bulanan', 'Tahunan'].indexed)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Pressable(
                onTap: () => _switchMode(i == 1),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  curve: kEaseOut,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    color: (_tahunan ? 1 : 0) == i
                        ? AppColors.ink
                        : AppColors.surface,
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                    boxShadow:
                        (_tahunan ? 1 : 0) == i ? null : AppShadows.soft,
                  ),
                  child: Text(label,
                      style: TextStyle(
                          color: (_tahunan ? 1 : 0) == i
                              ? Colors.white
                              : AppColors.muted,
                          fontSize: 13,
                          fontWeight: FontWeight.w700)),
                ),
              ),
            ),
        ],
      );

  Widget _periodChips() => SizedBox(
        height: 34,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (final (i, p) in _list.indexed)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Pressable(
                  onTap: () {
                    setState(() => _idx = i);
                    _muat();
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    curve: kEaseOut,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      color: _idx == i
                          ? AppColors.lime
                          : AppColors.surface,
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                      boxShadow: _idx == i ? null : AppShadows.soft,
                    ),
                    child: Text(p.label,
                        style: TextStyle(
                            color:
                                _idx == i ? AppColors.ink : AppColors.muted,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700)),
                  ),
                ),
              ),
          ],
        ),
      );

  Widget _hero(int laba, double margin) => Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppColors.inkDeep,
          borderRadius: BorderRadius.circular(AppRadii.card),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Laba ${_p.label}',
                style: const TextStyle(
                    color: AppColors.onDark, fontSize: 12.5)),
            const SizedBox(height: 8),
            Text(_rp(laba), style: numStyle(size: 30, color: Colors.white)),
            const SizedBox(height: 12),
            Row(
              children: [
                if (_p.tumbuh != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: (_p.tumbuh! >= 0
                              ? AppColors.greenBright
                              : AppColors.loss)
                          .withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                            _p.tumbuh! >= 0
                                ? Icons.arrow_drop_up
                                : Icons.arrow_drop_down,
                            size: 18,
                            color: _p.tumbuh! >= 0
                                ? AppColors.greenBright
                                : AppColors.loss),
                        Text(
                            '${_p.tumbuh!.abs().toStringAsFixed(1)}% vs periode lalu',
                            style: TextStyle(
                                color: _p.tumbuh! >= 0
                                    ? AppColors.greenBright
                                    : AppColors.loss,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                const SizedBox(width: 10),
                Text('margin ${margin.toStringAsFixed(1)}%',
                    style: const TextStyle(
                        color: AppColors.onDark, fontSize: 12)),
              ],
            ),
          ],
        ),
      );

  Widget _line(String label, int jt, {bool strong = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: Row(
          children: [
            Expanded(
              child: Text(label,
                  style: TextStyle(
                      color: AppColors.ink,
                      fontSize: 13.5,
                      fontWeight:
                          strong ? FontWeight.w700 : FontWeight.w500)),
            ),
            Text(_rp(jt),
                style: numStyle(
                    size: strong ? 15 : 13.5,
                    color: jt < 0 ? AppColors.loss : AppColors.ink)),
          ],
        ),
      );

  Widget _lineText(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: Row(
          children: [
            Expanded(
              child: Text(label,
                  style: const TextStyle(
                      color: AppColors.ink,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500)),
            ),
            Text(value, style: numStyle(size: 13.5)),
          ],
        ),
      );

  Widget _costBars(ReportPeriodData p) {
    if (p.rincianBiaya.isEmpty) {
      return const AppCard(
        child: Text(
          'Belum ada catatan biaya pada periode ini.',
          style: TextStyle(color: AppColors.muted, fontSize: 13),
        ),
      );
    }
    final maks = p.rincianBiaya.fold<int>(1, (m, e) => e.jt > m ? e.jt : m);
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final e in p.rincianBiaya)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(e.nama,
                            style: const TextStyle(
                                color: AppColors.ink,
                                fontSize: 13,
                                fontWeight: FontWeight.w600)),
                      ),
                      Text(_rp(e.jt), style: numStyle(size: 13)),
                    ],
                  ),
                  const SizedBox(height: 7),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                    child: LinearProgressIndicator(
                      value: e.jt / maks,
                      minHeight: 8,
                      backgroundColor: AppColors.line,
                      valueColor:
                          const AlwaysStoppedAnimation(AppColors.ink),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Format ringkas: juta sampai 1000, selebihnya miliar 1 desimal.
  static String _rp(int jt) {
    final neg = jt < 0;
    final v = jt.abs();
    final s = v >= 1000
        ? 'Rp ${(v / 1000).toStringAsFixed(1)} M'
        : 'Rp $v jt';
    return neg ? '-$s' : s;
  }
}
