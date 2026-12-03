import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import '../../core/illustrations.dart';
import '../../core/storage/local_database.dart';
import '../../core/storage/local_session.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/screen_header.dart';
import '../auth/login_screen.dart';
import '../finance/finance_repository.dart';
import '../shipments/shipment_repository.dart';
import 'activity_log_screen.dart';
import 'branches_screen.dart';
import 'company_screen.dart';
import 'custom_fields_screen.dart';
import 'role_permissions_screen.dart';
import 'settings_repository.dart';
import 'users_screen.dart';

/// Pusat pengaturan: perusahaan, backup lokal, PIN, pengguna, izin, custom field, log.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _repo = SettingsRepository.instance;

  @override
  void initState() {
    super.initState();
    _repo.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => screen),
    );
    if (mounted) setState(() {});
  }

  void _switchCompany() {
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
              Text('Pindah perusahaan', style: numStyle(size: 16)),
              const SizedBox(height: 6),
              const Text(
                  'Data shipment, keuangan, dan laporan ikut berganti. Antar perusahaan tidak saling terlihat.',
                  style: TextStyle(
                      color: AppColors.muted, fontSize: 12.5, height: 1.4)),
              const SizedBox(height: 16),
              for (final c in _repo.companies)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Pressable(
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      await _repo.switchCompany(c.id);
                      if (!mounted) return;
                      setState(() {});
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Perusahaan aktif: ${c.nama}')),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 14),
                      decoration: BoxDecoration(
                        color: c.id == _repo.activeCompanyId
                            ? AppColors.greenSoft
                            : AppColors.surfaceAlt,
                        borderRadius: BorderRadius.circular(AppRadii.tile),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(c.nama, style: numStyle(size: 14)),
                                const SizedBox(height: 2),
                                Text(c.npwp,
                                    style: const TextStyle(
                                        color: AppColors.muted,
                                        fontSize: 12)),
                              ],
                            ),
                          ),
                          if (c.id == _repo.activeCompanyId)
                            const Icon(IconsaxPlusBold.tick_circle,
                                size: 20, color: AppColors.greenInk),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _exportBackup() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final jsonStr = await LocalDatabase.instance.exportBackupJson();
      final dir = await getApplicationDocumentsDirectory();
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final file = File('${dir.path}/FreightIntel-Backup-$stamp.json');
      await file.writeAsString(jsonStr);
      await Clipboard.setData(ClipboardData(text: jsonStr));
      await OpenFilex.open(file.path);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
              'Backup tersimpan di ${file.path} dan disalin ke clipboard.'),
        ),
      );
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text('Gagal mengekspor backup: $e')),
        );
      }
    }
  }

  Future<void> _restoreBackup() async {
    final ctrl = TextEditingController();
    final raw = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColors.surface,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Pulihkan backup JSON', style: numStyle(size: 16)),
                const SizedBox(height: 6),
                const Text(
                  'Tempel isi berkas backup JSON FreightIntel lokal. Seluruh data saat ini akan digantikan oleh isi backup.',
                  style: TextStyle(
                      color: AppColors.muted, fontSize: 12.5, height: 1.4),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: ctrl,
                  maxLines: 6,
                  style: const TextStyle(color: AppColors.ink, fontSize: 12.5),
                  decoration: InputDecoration(
                    hintText: '{"schema": "freightintel-local-v1", ...}',
                    filled: true,
                    fillColor: AppColors.surfaceAlt,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadii.input),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.lime,
                    foregroundColor: AppColors.ink,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadii.pill)),
                  ),
                  onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
                  child: const Text('Pulihkan sekarang',
                      style:
                          TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    ctrl.dispose();
    if (raw == null || raw.isEmpty || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await LocalDatabase.instance.importBackupJson(raw);
      ShipmentRepository.instance.clearCache();
      FinanceRepository.instance.clearCache();
      await LocalSession.instance.load();
      await _repo.load();
      if (!mounted) return;
      setState(() {});
      messenger.showSnackBar(
        const SnackBar(content: Text('Data backup berhasil dipulihkan.')),
      );
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text('Backup gagal dipulihkan: $e')),
        );
      }
    }
  }

  Future<void> _configurePin() async {
    final ctrl = TextEditingController(text: LocalSession.instance.pinCode ?? '');
    final pin = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColors.surface,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('PIN kunci lokal', style: numStyle(size: 16)),
                const SizedBox(height: 6),
                const Text(
                  'Isi 4–6 angka untuk mengunci layar masuk, atau kosongkan untuk menonaktifkan PIN.',
                  style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: ctrl,
                  keyboardType: TextInputType.number,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: 'PIN (opsional)',
                    filled: true,
                    fillColor: AppColors.surfaceAlt,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadii.input),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.lime,
                    foregroundColor: AppColors.ink,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadii.pill)),
                  ),
                  onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
                  child: const Text('Simpan PIN',
                      style:
                          TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    ctrl.dispose();
    if (pin == null || !mounted) return;
    await LocalSession.instance.setPin(pin);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(LocalSession.instance.hasPin
            ? 'PIN lokal diaktifkan.'
            : 'PIN lokal dinonaktifkan.'),
      ),
    );
  }

  Future<void> _confirmClearTransactions() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.tile)),
        title: Text('Kosongkan data transaksi?', style: numStyle(size: 16)),
        content: const Text(
          'Seluruh shipment, invoice, notifikasi, dan log pada perusahaan aktif akan dihapus agar Anda bisa mulai mencatat dari nol.',
          style: TextStyle(color: AppColors.inkSoft, fontSize: 13.5, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal', style: TextStyle(color: AppColors.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Kosongkan',
                style: TextStyle(
                    color: AppColors.loss, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await LocalDatabase.instance.clearTransactionalData();
    ShipmentRepository.instance.clearCache();
    FinanceRepository.instance.clearCache();
    await _repo.load();
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Data transaksi dikosongkan. Siap mencatat dari awal.')),
    );
  }

  Future<void> _confirmResetSample() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.tile)),
        title: Text('Isi ulang data contoh?', style: numStyle(size: 16)),
        content: const Text(
          'Database lokal akan dikembalikan ke data contoh awal (2 perusahaan, 12+ shipment, dan invoice contoh).',
          style: TextStyle(color: AppColors.inkSoft, fontSize: 13.5, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal', style: TextStyle(color: AppColors.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Isi ulang',
                style: TextStyle(
                    color: AppColors.ink, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await LocalDatabase.instance.resetToSampleData();
    ShipmentRepository.instance.clearCache();
    FinanceRepository.instance.clearCache();
    await _repo.load();
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Data contoh berhasil dipulihkan.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = _repo.active;
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: Column(
          children: [
            const ScreenHeader('Pengaturan',
                subtitle: 'Perusahaan, backup lokal, dan akses'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                children: [
                  _companyCard(c),
                  const SizedBox(height: 24),
                  Text('Perusahaan', style: numStyle(size: 15)),
                  const SizedBox(height: 10),
                  _group([
                    _row(IconsaxPlusLinear.buildings, 'Profil perusahaan',
                        'Nama, NPWP, alamat, mata uang & PPN',
                        () => _open(const CompanyScreen())),
                    _row(IconsaxPlusLinear.hierarchy_square, 'Cabang',
                        '${_repo.branches.length} cabang terdaftar',
                        () => _open(const BranchesScreen())),
                  ]),
                  const SizedBox(height: 24),
                  Text('Pengguna & akses', style: numStyle(size: 15)),
                  const SizedBox(height: 10),
                  _group([
                    _row(IconsaxPlusLinear.profile_2user, 'Pengguna',
                        '${_repo.users.where((u) => u.aktif).length} aktif dari ${_repo.users.length}',
                        () => _open(const UsersScreen())),
                    _row(IconsaxPlusLinear.lock_1, 'Peran & izin',
                        '${kRoles.length} peran bawaan',
                        () => _open(const RolePermissionsScreen())),
                    _row(IconsaxPlusLinear.shield_tick, 'PIN kunci lokal',
                        LocalSession.instance.hasPin
                            ? 'Aktif saat masuk ruang kerja'
                            : 'Tidak aktif (opsional)',
                        _configurePin),
                    _row(IconsaxPlusLinear.clock, 'Log aktivitas',
                        'Riwayat perubahan di perangkat',
                        () => _open(const ActivityLogScreen())),
                  ]),
                  const SizedBox(height: 24),
                  Text('Data & backup lokal', style: numStyle(size: 15)),
                  const SizedBox(height: 10),
                  _group([
                    _row(IconsaxPlusLinear.category, 'Custom field',
                        '${_repo.fields.length} field aktif',
                        () => _open(const CustomFieldsScreen())),
                    _row(IconsaxPlusLinear.export_1, 'Ekspor backup JSON',
                        'Simpan salinan seluruh data ke perangkat',
                        _exportBackup),
                    _row(IconsaxPlusLinear.import_1, 'Pulihkan backup JSON',
                        'Impor ulang data dari berkas backup',
                        _restoreBackup),
                    _row(IconsaxPlusLinear.trash, 'Kosongkan data transaksi',
                        'Hapus contoh dan mulai catat dari nol',
                        _confirmClearTransactions),
                    _row(IconsaxPlusLinear.refresh_2, 'Isi ulang data contoh',
                        'Kembalikan dataset bawaan untuk uji coba',
                        _confirmResetSample),
                  ]),
                  const SizedBox(height: 24),
                  Pressable(
                    semanticLabel: 'Kunci atau ganti profil',
                    onTap: () => Navigator.of(context).pushAndRemoveUntil(
                      MaterialPageRoute(builder: (_) => const LoginScreen()),
                      (route) => false,
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                        boxShadow: AppShadows.soft,
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(IconsaxPlusLinear.logout,
                              size: 18, color: AppColors.loss),
                          SizedBox(width: 8),
                          Text('Kunci / ganti profil',
                              style: TextStyle(
                                  color: AppColors.loss,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const DemoNote(
                      text:
                          'Seluruh data tersimpan permanen secara lokal di perangkat ini tanpa koneksi server.'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _companyCard(Company c) => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: AppColors.inkDeep,
          borderRadius: BorderRadius.circular(AppRadii.card),
        ),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              clipBehavior: Clip.antiAlias,
              decoration: const BoxDecoration(
                  color: AppColors.greenSoft, shape: BoxShape.circle),
              child: Image.asset(Illus.avatarOwner, fit: BoxFit.cover),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Perusahaan aktif',
                      style: TextStyle(
                          color: AppColors.onDark, fontSize: 12)),
                  const SizedBox(height: 4),
                  Text(c.nama,
                      style: numStyle(size: 16, color: Colors.white)),
                ],
              ),
            ),
            Pressable(
              semanticLabel: 'Pindah perusahaan',
              onTap: _switchCompany,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: AppColors.lime,
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                ),
                child: const Text('Ganti',
                    style: TextStyle(
                        color: AppColors.ink,
                        fontSize: 12,
                        fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ),
      );

  Widget _group(List<Widget> rows) => AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) const Divider(height: 1, color: AppColors.line),
              rows[i],
            ],
          ],
        ),
      );

  Widget _row(IconData icon, String title, String sub, VoidCallback onTap) =>
      Pressable(
        semanticLabel: title,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Row(
            children: [
              Icon(icon, size: 20, color: AppColors.ink),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(
                            color: AppColors.ink,
                            fontSize: 14,
                            fontWeight: FontWeight.w600)),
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
}
