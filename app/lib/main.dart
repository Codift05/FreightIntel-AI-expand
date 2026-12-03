import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'core/storage/local_database.dart';
import 'core/storage/local_session.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/login_screen.dart';
import 'features/settings/settings_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  await LocalDatabase.instance.init();
  await LocalSession.instance.load();
  await SettingsRepository.instance.load();
  runApp(const FreightIntelApp());
}

class FreightIntelApp extends StatelessWidget {
  const FreightIntelApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FreightIntel AI',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: const LoginScreen(),
    );
  }
}
