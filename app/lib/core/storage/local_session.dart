import 'local_database.dart';

/// Sesi lokal pengguna di perangkat (tanpa token/server).
///
/// Menyimpan nama profil, peran tampilan, dan PIN kunci lokal opsional di
/// tabel `app_meta` pada [LocalDatabase].
class LocalSession {
  LocalSession._();
  static final instance = LocalSession._();

  String userName = 'Owner';
  String userRole = 'Owner / Direktur';
  String? pinCode;

  bool get hasPin => pinCode != null && pinCode!.isNotEmpty;

  Future<void> load() async {
    final db = LocalDatabase.instance;
    userName = (await db.getMeta('profile_name')) ?? 'Owner';
    userRole = (await db.getMeta('profile_role')) ?? 'Owner / Direktur';
    final savedPin = await db.getMeta('profile_pin');
    pinCode = (savedPin == null || savedPin.isEmpty) ? null : savedPin;
  }

  Future<void> saveProfile({
    required String name,
    String? role,
  }) async {
    final cleanName = name.trim().isEmpty ? 'Owner' : name.trim();
    userName = cleanName;
    if (role != null && role.trim().isNotEmpty) {
      userRole = role.trim();
    }
    final db = LocalDatabase.instance;
    await db.setMeta('profile_name', userName);
    await db.setMeta('profile_role', userRole);
    db.notifyChanged();
  }

  Future<void> setPin(String? newPin) async {
    final clean = newPin?.trim() ?? '';
    pinCode = clean.isEmpty ? null : clean;
    await LocalDatabase.instance.setMeta('profile_pin', clean);
    LocalDatabase.instance.notifyChanged();
  }

  bool verifyPin(String input) {
    if (!hasPin) return true;
    return input.trim() == pinCode;
  }
}
