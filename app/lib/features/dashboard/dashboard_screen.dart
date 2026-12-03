import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import '../../core/analytics/local_analytics_service.dart';
import '../../core/illustrations.dart';
import '../../core/storage/local_database.dart';
import '../../core/storage/local_session.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/mode_icon.dart';
import '../../core/widgets/pressable.dart';
import '../auth/login_screen.dart';
import '../notifications/notification_screen.dart';
import '../settings/settings_repository.dart';
import '../settings/settings_screen.dart';
import '../shipments/shipment_detail_screen.dart';
import '../shipments/shipment_repository.dart';

typedef _PData = ({
  String name,
  String dateLabel,
  String hero,
  String profit,
  String profitFull,
  String sub,
  String? pl,
  bool plUp,
  String? revDelta,
  bool revUp,
  String? costDelta,
  bool costUp,
  String deltaNote,
  String rev,
  String revU,
  String cost,
  String costU,
  String piu,
  String piuU,
  String hut,
  String hutU,
});

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _pc = PageController(initialPage: 1);
  static const _labels = ['Harian', 'Bulanan', 'Tahunan'];

  List<_PData> _periods = _emptyPeriods();
  List<TrendMonthPoint> _trend = const [];
  Shipment? _featured;
  bool _isStarterData = true;

  static List<_PData> _emptyPeriods() {
    final now = DateTime.now();
    return [
      _buildEmptyPeriod('Harian', LocalAnalyticsService.formatDayMonthYear(now),
          'Laba bersih hari ini', 'vs kemarin'),
      _buildEmptyPeriod('Bulanan', LocalAnalyticsService.formatMonthYear(now),
          'Laba bersih bulan ini', 'vs bulan lalu'),
      _buildEmptyPeriod(
          'Tahunan', 'Tahun ${now.year}', 'Laba bersih tahun ini', 'vs tahun lalu'),
    ];
  }

  static _PData _buildEmptyPeriod(
    String name,
    String dateLabel,
    String hero,
    String deltaNote,
  ) =>
      (
        name: name,
        dateLabel: dateLabel,
        hero: hero,
        profit: 'Rp 0 jt',
        profitFull: 'Rp 0',
        sub: 'Margin 0,0% · 0 shipment',
        pl: null,
        plUp: true,
        revDelta: null,
        revUp: true,
        costDelta: null,
        costUp: true,
        deltaNote: deltaNote,
        rev: 'Rp 0',
        revU: 'jt',
        cost: 'Rp 0',
        costU: 'jt',
        piu: 'Rp 0',
        piuU: 'jt',
        hut: 'Rp 0',
        hutU: 'jt',
      );

  @override
  void initState() {
    super.initState();
    LocalDatabase.instance.changeTick.addListener(_onDataChanged);
    _loadLocalSummary();
  }

  void _onDataChanged() {
    if (mounted) _loadLocalSummary();
  }

  static String? _pct(double? v) {
    if (v == null) return null;
    return '${v.abs().toStringAsFixed(1).replaceAll('.', ',')}%';
  }

  static (String val, String unit) _fmtStat(int jt) {
    final neg = jt < 0 ? '-' : '';
    final abs = jt.abs();
    if (abs >= 1000) {
      final m = (abs / 1000).toStringAsFixed(1).replaceAll('.', ',');
      return ('${neg}Rp $m', 'M');
    }
    return ('${neg}Rp $abs', 'jt');
  }

  static String _fmtCompact(int jt) {
    final neg = jt < 0 ? '-' : '';
    final abs = jt.abs();
    if (abs >= 1000) {
      return '${neg}Rp ${(abs / 1000).toStringAsFixed(1).replaceAll('.', ',')} M';
    }
    return '${neg}Rp $abs jt';
  }

  static String _fmtFull(int jt) {
    if (jt == 0) return 'Rp 0';
    final neg = jt < 0 ? '-' : '';
    final raw = (jt.abs() * 1000000).toString();
    final buf = StringBuffer();
    for (var i = 0; i < raw.length; i++) {
      if (i > 0 && (raw.length - i) % 3 == 0) buf.write('.');
      buf.write(raw[i]);
    }
    return '${neg}Rp $buf';
  }

  Future<void> _loadLocalSummary() async {
    final snap = await LocalAnalyticsService.instance.computeDashboard();
    if (!mounted) return;

    const meta = [
      (name: 'Harian', hero: 'Laba bersih hari ini'),
      (name: 'Bulanan', hero: 'Laba bersih bulan ini'),
      (name: 'Tahunan', hero: 'Laba bersih tahun ini'),
    ];

    final next = <_PData>[];
    for (var i = 0; i < snap.periods.length; i++) {
      final m = snap.periods[i];
      final rev = _fmtStat(m.revenueJt);
      final cost = _fmtStat(m.costJt);
      final piu = _fmtStat(m.receivablesJt);
      final hut = _fmtStat(m.payablesJt);
      final marginStr = m.marginPct.toStringAsFixed(1).replaceAll('.', ',');

      next.add((
        name: meta[i].name,
        dateLabel: m.dateLabel,
        hero: meta[i].hero,
        profit: _fmtCompact(m.profitJt),
        profitFull: _fmtFull(m.profitJt),
        sub: 'Margin $marginStr% · ${m.shipmentCount} shipment',
        pl: _pct(m.profitGrowthPct),
        plUp: (m.profitGrowthPct ?? 0) >= 0,
        revDelta: _pct(m.revenueGrowthPct),
        revUp: (m.revenueGrowthPct ?? 0) >= 0,
        costDelta: null,
        costUp: true,
        deltaNote: 'vs ${m.comparedTo}',
        rev: rev.$1,
        revU: rev.$2,
        cost: cost.$1,
        costU: cost.$2,
        piu: piu.$1,
        piuU: piu.$2,
        hut: hut.$1,
        hutU: hut.$2,
      ));
    }

    setState(() {
      _periods = next;
      _trend = snap.trend;
      _featured = snap.featuredShipment;
      _isStarterData = snap.isStarterData;
    });
  }

  @override
  void dispose() {
    LocalDatabase.instance.changeTick.removeListener(_onDataChanged);
    _pc.dispose();
    super.dispose();
  }

  void _goto(int i) => _pc.animateToPage(i, duration: 320.ms, curve: kEaseOut);

  void _openProfileSheet(BuildContext context) {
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
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    clipBehavior: Clip.antiAlias,
                    decoration: const BoxDecoration(
                        color: AppColors.greenSoft, shape: BoxShape.circle),
                    child: Image.asset(Illus.avatarOwner, fit: BoxFit.cover),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${LocalSession.instance.userName} · ${SettingsRepository.instance.active.nama}',
                          style: numStyle(size: 15),
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'Penyimpanan lokal perangkat',
                          style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Pressable(
                semanticLabel: 'Pengaturan',
                onTap: () async {
                  Navigator.of(ctx).pop();
                  await Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const SettingsScreen()),
                  );
                  if (mounted) _loadLocalSummary();
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 14),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceAlt,
                    borderRadius: BorderRadius.circular(AppRadii.tile),
                  ),
                  child: const Row(
                    children: [
                      Icon(IconsaxPlusLinear.setting_2,
                          size: 19, color: AppColors.ink),
                      SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Pengaturan',
                                style: TextStyle(
                                    color: AppColors.ink,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700)),
                            SizedBox(height: 2),
                            Text(
                                'Perusahaan, backup JSON, pengguna, PIN lokal',
                                style: TextStyle(
                                    color: AppColors.muted, fontSize: 11.5)),
                          ],
                        ),
                      ),
                      Icon(IconsaxPlusLinear.arrow_right_3,
                          size: 16, color: AppColors.muted),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.inkDeep,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadii.pill)),
                ),
                onPressed: () {
                  Navigator.of(ctx).pop();
                  Navigator.of(context).pushAndRemoveUntil(
                    MaterialPageRoute(builder: (_) => const LoginScreen()),
                    (route) => false,
                  );
                },
                icon: const Icon(IconsaxPlusLinear.logout, size: 18),
                label: const Text('Kunci / ganti profil',
                    style:
                        TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: _header(context),
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: _PeriodChips(controller: _pc, items: _labels, onTap: _goto),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: PageView.builder(
              controller: _pc,
              allowImplicitScrolling: true,
              itemCount: _periods.length,
              itemBuilder: (_, i) => _PeriodPage(
                _periods[i],
                trend: _trend,
                featured: _featured,
                isStarterData: _isStarterData,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(BuildContext context) => Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                RichText(
                  text: TextSpan(
                    style: const TextStyle(
                        fontSize: 20,
                        color: AppColors.ink,
                        fontWeight: FontWeight.w500),
                    children: [
                      const TextSpan(text: 'Halo, '),
                      TextSpan(
                        text:
                            '${LocalSession.instance.userName.split(' ').first}!',
                        style: numStyle(size: 20),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: _isStarterData ? AppColors.warning : AppColors.green,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _isStarterData
                          ? 'Data contoh awal · Tersimpan lokal'
                          : 'Data lokal · ${SettingsRepository.instance.active.nama}',
                      style:
                          const TextStyle(color: AppColors.muted, fontSize: 12.5),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Pressable(
            semanticLabel: 'Notifikasi',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const NotificationScreen()),
            ),
            child: Container(
              width: 42,
              height: 42,
              decoration: const BoxDecoration(
                color: AppColors.surface,
                shape: BoxShape.circle,
              ),
              child: const Icon(IconsaxPlusLinear.notification,
                  color: AppColors.ink, size: 21),
            ),
          ),
          const SizedBox(width: 10),
          Pressable(
            semanticLabel: 'Menu akun & pengaturan',
            onTap: () => _openProfileSheet(context),
            child: Container(
              width: 42,
              height: 42,
              clipBehavior: Clip.antiAlias,
              decoration: const BoxDecoration(
                color: AppColors.greenSoft,
                shape: BoxShape.circle,
              ),
              child: Image.asset(Illus.avatarOwner, fit: BoxFit.cover),
            ),
          ),
        ],
      );
}

class _PeriodPage extends StatefulWidget {
  final _PData p;
  final List<TrendMonthPoint> trend;
  final Shipment? featured;
  final bool isStarterData;

  const _PeriodPage(
    this.p, {
    required this.trend,
    required this.featured,
    required this.isStarterData,
  });

  @override
  State<_PeriodPage> createState() => _PeriodPageState();
}

class _PeriodPageState extends State<_PeriodPage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final p = widget.p;
    final feat = widget.featured;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 2, 20, 116),
      children: [
        HighlightCard(
          bannerLeft: 'Portofolio Laba',
          bannerRight: p.dateLabel,
          label: p.hero,
          value: p.profit,
          valueFull: p.profitFull,
          sub: p.sub,
          delta: p.pl,
          deltaUp: p.plUp,
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
                child: StatTile(
                    label: 'Pendapatan',
                    value: p.rev,
                    unit: p.revU,
                    delta: p.revDelta,
                    deltaUp: p.revUp,
                    deltaGood: p.revUp,
                    deltaNote: p.deltaNote)),
            const SizedBox(width: 14),
            Expanded(
                child: StatTile(
                    label: 'Biaya',
                    value: p.cost,
                    unit: p.costU,
                    valueColor: AppColors.loss,
                    delta: p.costDelta,
                    deltaUp: p.costUp,
                    deltaGood: false,
                    deltaNote: p.deltaNote)),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
                child: StatTile(
                    label: 'Piutang',
                    value: p.piu,
                    unit: p.piuU,
                    delta: null,
                    deltaNote: p.deltaNote)),
            const SizedBox(width: 14),
            Expanded(
                child: StatTile(
                    label: 'Hutang',
                    value: p.hut,
                    unit: p.hutU,
                    delta: null,
                    deltaNote: p.deltaNote)),
          ],
        ),
        const SizedBox(height: 16),
        _InteractiveTrendCard(points: widget.trend),
        const SizedBox(height: 18),
        if (feat != null) ...[
          Row(
            children: [
              Expanded(
                  child: Text('Sorotan Pengiriman', style: numStyle(size: 16))),
              Pressable(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                      builder: (_) => ShipmentDetailScreen(feat)),
                ),
                child: const Text('Lihat detail',
                    style: TextStyle(
                        color: AppColors.inkSoft,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _FeaturedShipmentNote(
            shipment: feat,
            dateLabel: p.dateLabel,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => ShipmentDetailScreen(feat)),
            ),
          ),
          const SizedBox(height: 14),
        ],
        Text(
          widget.isStarterData
              ? 'Masih memuat data contoh awal. Anda dapat mengosongkannya di Pengaturan.'
              : 'Seluruh angka dihitung dari catatan lokal di perangkat ini.',
          style: const TextStyle(color: AppColors.muted, fontSize: 12),
        ),
      ],
    );
  }
}

class _FeaturedShipmentNote extends StatelessWidget {
  final Shipment shipment;
  final String dateLabel;
  final VoidCallback onTap;

  const _FeaturedShipmentNote({
    required this.shipment,
    required this.dateLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: RichText(
                  text: TextSpan(
                    style: numStyle(size: 15),
                    children: [
                      TextSpan(text: '${shipment.id} '),
                      TextSpan(
                        text: '(${shipment.client})',
                        style: const TextStyle(
                            color: AppColors.muted,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
              ),
              ModeIcon(shipment.type, size: 34),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Rute ${shipment.route} (${shipment.type}) mencatat laba kotor ${shipment.profit} dari pendapatan ${shipment.revenue}.',
            style: const TextStyle(
                color: AppColors.inkSoft, fontSize: 13, height: 1.4),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Divider(height: 1, color: AppColors.line),
          ),
          Row(
            children: [
              Text(dateLabel,
                  style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 12,
                      fontWeight: FontWeight.w500)),
              const Spacer(),
              Text(shipment.status,
                  style: const TextStyle(
                      color: AppColors.ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w700)),
            ],
          ),
        ],
      ),
    );
  }
}

class _PeriodChips extends StatelessWidget {
  final PageController controller;
  final List<String> items;
  final ValueChanged<int> onTap;
  const _PeriodChips(
      {required this.controller, required this.items, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final segW = c.maxWidth / items.length;
        return SizedBox(
          height: 36,
          child: AnimatedBuilder(
            animation: controller,
            builder: (_, _) {
              final page = (controller.hasClients &&
                      controller.positions.isNotEmpty &&
                      controller.page != null)
                  ? controller.page!.clamp(0.0, (items.length - 1).toDouble())
                  : controller.initialPage.toDouble();
              return Stack(
                children: [
                  Positioned(
                    left: page * segW + 6,
                    top: 0,
                    bottom: 0,
                    width: segW - 12,
                    child: Container(
                      decoration: BoxDecoration(
                        color: AppColors.inkDeep,
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                      ),
                    ),
                  ),
                  Row(
                    children: List.generate(items.length, (i) {
                      final sel = (1 - (page - i).abs()).clamp(0.0, 1.0);
                      return Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onTap(i),
                          child: Center(
                            child: Text(items[i],
                                style: TextStyle(
                                    color: Color.lerp(
                                        AppColors.muted, Colors.white, sel),
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13)),
                          ),
                        ),
                      );
                    }),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

class _InteractiveTrendCard extends StatefulWidget {
  final List<TrendMonthPoint> points;
  const _InteractiveTrendCard({required this.points});

  @override
  State<_InteractiveTrendCard> createState() => _InteractiveTrendCardState();
}

class _InteractiveTrendCardState extends State<_InteractiveTrendCard> {
  int _selected = 5;

  String _fmtM(double valM) {
    if (valM < 1.0) {
      return 'Rp ${(valM * 1000).round()} jt';
    }
    return 'Rp ${valM.toStringAsFixed(1).replaceAll('.', ',')} M';
  }

  String _fmtAxis(double valM) {
    if (valM <= 0) return '0';
    if (valM < 1.0) return '${(valM * 1000).round()}jt';
    return '${valM.toStringAsFixed(1).replaceAll('.', ',')}M';
  }

  @override
  Widget build(BuildContext context) {
    final pts = widget.points.isEmpty
        ? const [
            (label: '-', revM: 0.0, costM: 0.0),
          ]
        : widget.points;
    final idx = _selected.clamp(0, pts.length - 1);
    final revVals = pts.map((e) => e.revM).toList();
    final maxV = math.max(0.5, revVals.fold<double>(0.0, math.max) * 1.15);
    const minV = 0.0;

    return AppCard(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                  child: Text('Tren Pendapatan & Biaya',
                      style: numStyle(size: 15))),
              Text('Ketuk bulan', style: labelStyle().copyWith(fontSize: 12)),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 196,
            child: Row(
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapDown: (d) {
                          final step = box.maxWidth / pts.length;
                          final picked = (d.localPosition.dx / step)
                              .floor()
                              .clamp(0, pts.length - 1);
                          setState(() => _selected = picked);
                        },
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Positioned.fill(
                              child: CustomPaint(
                                painter: _ReferenceChartPainter(
                                  values: revVals,
                                  minV: minV,
                                  maxV: maxV,
                                  selectedIndex: idx,
                                ),
                              ),
                            ),
                            Positioned(
                              left: (idx <= pts.length ~/ 2 - 1) ? 8 : null,
                              right: (idx > pts.length ~/ 2 - 1) ? 24 : null,
                              bottom: 28,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 10),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF2B2D31),
                                  borderRadius: BorderRadius.circular(14),
                                  boxShadow: AppShadows.soft,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _tooltipRow('Masuk', true,
                                        _fmtM(pts[idx].revM), AppColors.greenBright),
                                    const SizedBox(height: 5),
                                    _tooltipRow('Biaya', false,
                                        _fmtM(pts[idx].costM), AppColors.loss),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final frac in const [1.0, 0.75, 0.5, 0.25, 0.0])
                      Text(
                        _fmtAxis(maxV * frac),
                        style: const TextStyle(
                            color: AppColors.muted,
                            fontSize: 11,
                            fontWeight: FontWeight.w600),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(right: 34),
            child: Row(
              children: List.generate(pts.length, (i) {
                final active = i == idx;
                return Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _selected = i),
                    child: Center(
                      child: Text(
                        pts[i].label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              active ? FontWeight.w800 : FontWeight.w500,
                          color: active ? AppColors.ink : AppColors.muted,
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tooltipRow(String label, bool up, String val, Color arrowColor) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 42,
          child: Text(label,
              style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.70),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500)),
        ),
        Icon(up ? Icons.arrow_drop_up_rounded : Icons.arrow_drop_down_rounded,
            size: 16, color: arrowColor),
        const SizedBox(width: 6),
        Text(val,
            style: numStyle(
                size: 12, weight: FontWeight.w700, color: Colors.white)),
      ],
    );
  }
}

class _ReferenceChartPainter extends CustomPainter {
  final List<double> values;
  final double minV;
  final double maxV;
  final int selectedIndex;

  const _ReferenceChartPainter({
    required this.values,
    required this.minV,
    required this.maxV,
    required this.selectedIndex,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    const padTop = 10.0;
    const padBottom = 10.0;
    final h = size.height - padTop - padBottom;
    final span = (maxV - minV) <= 0 ? 1.0 : (maxV - minV);

    double px(int i) => (size.width / values.length) * (i + 0.5);
    double py(double v) =>
        padTop + h * (1 - ((v - minV) / span).clamp(0.0, 1.0));

    final gridPaint = Paint()
      ..color = AppColors.line.withValues(alpha: 0.65)
      ..strokeWidth = 1;
    for (var r = 0; r < 4; r++) {
      final y = padTop + (h / 3) * r;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final path = Path()..moveTo(px(0), py(values[0]));
    for (var i = 0; i < values.length - 1; i++) {
      final x0 = px(i);
      final y0 = py(values[i]);
      final x1 = px(i + 1);
      final y1 = py(values[i + 1]);
      final cx = (x0 + x1) / 2;
      path.cubicTo(cx, y0, cx, y1, x1, y1);
    }

    final fill = Path.from(path)
      ..lineTo(px(values.length - 1), size.height)
      ..lineTo(px(0), size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            AppColors.green.withValues(alpha: 0.18),
            AppColors.green.withValues(alpha: 0.0),
          ],
        ).createShader(Offset.zero & size),
    );

    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.green
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );

    final sx = px(selectedIndex);
    final sy = py(values[selectedIndex]);
    final dashPaint = Paint()
      ..color = AppColors.inkSoft.withValues(alpha: 0.55)
      ..strokeWidth = 1.2;
    for (double y = 0; y < size.height; y += 8) {
      canvas.drawLine(
          Offset(sx, y), Offset(sx, (y + 4).clamp(0, size.height)), dashPaint);
    }
    for (double x = 0; x < size.width; x += 8) {
      canvas.drawLine(
          Offset(x, sy), Offset((x + 4).clamp(0, size.width), sy), dashPaint);
    }

    canvas.drawCircle(Offset(sx, sy), 6.5, Paint()..color = Colors.white);
    canvas.drawCircle(Offset(sx, sy), 4.5, Paint()..color = AppColors.green);
  }

  @override
  bool shouldRepaint(covariant _ReferenceChartPainter old) =>
      old.selectedIndex != selectedIndex ||
      old.values != values ||
      old.maxV != maxV;
}
