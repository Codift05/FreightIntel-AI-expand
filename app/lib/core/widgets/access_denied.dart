import 'package:flutter/material.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import '../theme/app_theme.dart';
import 'pressable.dart';

/// Ditampilkan saat server menjawab 401/403.
///
/// Sengaja menggantikan isi layar sepenuhnya: menampilkan angka contoh di
/// samping pesan penolakan akan membuat data demo terbaca sebagai data
/// perusahaan (lihat AGENTS.md - angka demo wajib ditandai jujur).
class AccessDenied extends StatelessWidget {
  final String pesan;
  final bool perluMasukUlang;
  final VoidCallback? onCobaLagi;

  const AccessDenied({
    super.key,
    required this.pesan,
    this.perluMasukUlang = false,
    this.onCobaLagi,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: const BoxDecoration(
                  color: AppColors.surfaceAlt, shape: BoxShape.circle),
              child: Icon(
                  perluMasukUlang
                      ? IconsaxPlusLinear.login_1
                      : IconsaxPlusLinear.lock_1,
                  size: 24,
                  color: AppColors.muted),
            ),
            const SizedBox(height: 16),
            Text(perluMasukUlang ? 'Sesi berakhir' : 'Tidak punya akses',
                style: numStyle(size: 16)),
            const SizedBox(height: 8),
            Text(pesan,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: AppColors.muted, fontSize: 13, height: 1.45)),
            if (onCobaLagi != null) ...[
              const SizedBox(height: 18),
              Pressable(
                onTap: onCobaLagi!,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                    boxShadow: AppShadows.soft,
                  ),
                  child: const Text('Coba lagi',
                      style: TextStyle(
                          color: AppColors.ink,
                          fontSize: 13,
                          fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
