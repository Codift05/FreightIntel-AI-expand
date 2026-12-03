import 'package:flutter/material.dart';
import '../../core/illustrations.dart';
import '../../core/storage/local_session.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/logo_mark.dart';
import '../home/home_shell.dart';
import '../settings/settings_repository.dart';

/// Layar masuk ruang kerja lokal (tanpa server / tanpa internet).
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  late final TextEditingController _nameCtrl =
      TextEditingController(text: LocalSession.instance.userName);
  final _pinCtrl = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_loading) return;
    final session = LocalSession.instance;
    if (session.hasPin && !session.verifyPin(_pinCtrl.text)) {
      setState(() => _error = 'PIN lokal tidak cocok.');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });
    await session.saveProfile(name: _nameCtrl.text);
    await SettingsRepository.instance.load();
    if (!mounted) return;
    setState(() => _loading = false);
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const HomeShell()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasPin = LocalSession.instance.hasPin;
    final company = SettingsRepository.instance.active.nama;
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadii.card),
                  child: Image.asset(Illus.loginHero, fit: BoxFit.cover),
                ),
                const SizedBox(height: 22),
                const Center(child: Wordmark(fontSize: 28)),
                const SizedBox(height: 6),
                Center(
                  child: Text(
                    'Manajemen keuangan & pengiriman kargo',
                    style: labelStyle(),
                  ),
                ),
                const SizedBox(height: 32),
                _field('Nama pengguna', Icons.person_outline_rounded, _nameCtrl),
                if (hasPin) ...[
                  const SizedBox(height: 14),
                  _field(
                    'PIN lokal',
                    Icons.lock_outline_rounded,
                    _pinCtrl,
                    obscure: true,
                    keyboardType: TextInputType.number,
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _error!,
                    style: const TextStyle(
                      color: AppColors.loss,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 22),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.lime,
                    foregroundColor: AppColors.ink,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                    ),
                  ),
                  onPressed: _loading ? null : _submit,
                  child: Text(
                    _loading ? 'Membuka ruang kerja...' : 'Masuk ruang kerja',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Center(
                  child: Text(
                    'Mode lokal di perangkat · $company',
                    textAlign: TextAlign.center,
                    style: labelStyle().copyWith(
                      letterSpacing: 0,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _field(
    String label,
    IconData icon,
    TextEditingController ctrl, {
    bool obscure = false,
    TextInputType? keyboardType,
  }) =>
      TextField(
        controller: ctrl,
        obscureText: obscure,
        keyboardType: keyboardType,
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: Icon(icon, color: AppColors.muted),
          filled: true,
          fillColor: AppColors.surfaceAlt,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppRadii.input),
            borderSide: BorderSide.none,
          ),
        ),
      );
}
