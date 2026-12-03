import 'package:flutter/material.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import '../../core/illustrations.dart';
import '../../core/storage/local_database.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/screen_header.dart';

/// Pusat notifikasi in-app (PRD FR-NOT-01..05):
/// - FR-NOT-01: Reminder invoice jatuh tempo (piutang)
/// - FR-NOT-02: Reminder hutang vendor
/// - FR-NOT-03: Peringatan shipment delay
/// - FR-NOT-04: Peringatan kas rendah
/// - FR-NOT-05: Pusat notifikasi in-app (baca/belum baca)
class NotificationScreen extends StatefulWidget {
  const NotificationScreen({super.key});

  @override
  State<NotificationScreen> createState() => _NotificationScreenState();
}

class _NotificationScreenState extends State<NotificationScreen> {
  final _items = <_Notif>[];

  bool get _hasUnread => _items.any((e) => !e.read);

  @override
  void initState() {
    super.initState();
    _loadNotifications();
  }

  static (IconData, Color) _styleForKind(String? kind) => switch (kind) {
        'INVOICE_DUE' => (IconsaxPlusBold.receipt_item, AppColors.warning),
        'VENDOR_PAYABLE' => (IconsaxPlusBold.money_send, AppColors.loss),
        'LOW_CASH' => (IconsaxPlusBold.wallet_remove, AppColors.loss),
        'SHIPMENT_DELAY' => (IconsaxPlusBold.truck, AppColors.ink),
        _ => (IconsaxPlusBold.wallet_money, AppColors.greenInk),
      };

  Future<void> _loadNotifications() async {
    final ldb = LocalDatabase.instance;
    final cid = await ldb.getActiveCompanyId();
    final rows = await ldb.db.query(
      'notifications',
      where: 'company_id = ?',
      whereArgs: [cid],
      orderBy: 'id DESC',
    );
    if (!mounted) return;
    final list = rows.map((n) {
      final (icon, color) = _styleForKind(n['kind'] as String?);
      return _Notif(
        icon,
        color,
        (n['title'] ?? 'Notifikasi') as String,
        (n['body'] ?? '') as String,
        (n['time_label'] ?? 'Baru saja') as String,
        id: (n['id'] as num?)?.toInt(),
        read: ((n['is_read'] as num?)?.toInt() ?? 0) == 1,
      );
    }).toList();
    setState(() {
      _items
        ..clear()
        ..addAll(list);
    });
  }

  Future<void> _markAllRead() async {
    setState(() {
      for (final n in _items) {
        n.read = true;
      }
    });
    final ldb = LocalDatabase.instance;
    final cid = await ldb.getActiveCompanyId();
    await ldb.db.update(
      'notifications',
      {'is_read': 1},
      where: 'company_id = ?',
      whereArgs: [cid],
    );
  }

  Future<void> _markOneRead(_Notif n) async {
    if (n.read) return;
    setState(() => n.read = true);
    if (n.id != null) {
      await LocalDatabase.instance.db.update(
        'notifications',
        {'is_read': 1},
        where: 'id = ?',
        whereArgs: [n.id],
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final unreadCount = _items.where((e) => !e.read).length;
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: Column(
          children: [
            ScreenHeader(
              'Notifikasi',
              subtitle: unreadCount > 0
                  ? '$unreadCount belum dibaca'
                  : 'Semua sudah dibaca',
              action: _hasUnread
                  ? HeaderAction(
                      icon: IconsaxPlusLinear.tick_circle,
                      label: 'Baca semua',
                      onTap: _markAllRead,
                    )
                  : null,
            ),
            Expanded(
              child: _items.isEmpty
                  ? const EmptyState(
                      asset: Illus.emptyFinance,
                      title: 'Belum ada notifikasi',
                      message:
                          'Pengingat piutang, hutang vendor, kas, dan shipment akan tampil di sini.',
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                      itemCount: _items.length + 1,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, i) {
                        if (i == _items.length) {
                          return const Padding(
                            padding: EdgeInsets.only(top: 4),
                            child: DemoNote(
                              text:
                                  'Ketuk kartu notifikasi untuk menandai sudah dibaca.',
                            ),
                          );
                        }
                        final n = _items[i];
                        return AppCard(
                          shadow: AppShadows.soft,
                          onTap: () => _markOneRead(n),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                margin: const EdgeInsets.only(right: 12),
                                decoration: BoxDecoration(
                                    color: n.color.withValues(alpha: 0.12),
                                    shape: BoxShape.circle),
                                child: Icon(n.icon, size: 19, color: n.color),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(n.title,
                                              style: numStyle(size: 14).copyWith(
                                                  fontWeight: n.read
                                                      ? FontWeight.w600
                                                      : FontWeight.w700)),
                                        ),
                                        if (!n.read)
                                          Container(
                                            width: 8,
                                            height: 8,
                                            decoration: const BoxDecoration(
                                                color: AppColors.green,
                                                shape: BoxShape.circle),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Text(n.body,
                                        style: const TextStyle(
                                            color: AppColors.inkSoft,
                                            fontSize: 13,
                                            height: 1.35)),
                                    const SizedBox(height: 4),
                                    Text(n.time, style: labelStyle()),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Notif {
  final int? id;
  final IconData icon;
  final Color color;
  final String title, body, time;
  bool read;
  _Notif(this.icon, this.color, this.title, this.body, this.time,
      {this.id, this.read = false});
}
