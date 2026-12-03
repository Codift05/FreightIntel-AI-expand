# FreightIntel AI

Aplikasi **mobile native (Flutter)** untuk manajemen keuangan, arus kas, pengiriman barang (**freight forwarding**), perhitungan laba-rugi otomatis, laporan PDF/CSV, dan analitik bisnis — berjalan **100% lokal di perangkat (offline-first)** tanpa backend maupun biaya hosting.

## Dokumentasi Lengkap
- [`docs/LOCAL_ARCHITECTURE.md`](docs/LOCAL_ARCHITECTURE.md) — **Arsitektur Local-First Native v2.0.0+3** (skema 10 tabel SQLite, alur analitik, generator PDF/CSV, backup & restore JSON, panduan modifikasi).
- [`docs/FRONTEND.md`](docs/FRONTEND.md) — Peta layar, status fitur, dan changelog perubahan frontend.
- [`app/DESIGN.md`](app/DESIGN.md) — Panduan design system, warna, tipografi, dan komponen UI.
- [`AGENTS.md`](AGENTS.md) — Konvensi & aturan pengembangan proyek.

## Teknologi (`app/`)
| Lapisan | Teknologi |
|---|---|
| UI Framework | **Flutter (Dart)**, Material 3, font lokal **Onest** |
| Database Lokal | **SQLite** (`sqflite` di Android/iOS, `sqflite_common_ffi` di test) |
| Ekspor Laporan | Generator **PDF 1.4** & **CSV UTF-8 BOM** murni Dart (`path_provider` + `open_filex`) |
| Backup & Keamanan | Ekspor/Impor Backup **JSON** (`freightintel-local-v1`) + **PIN kunci lokal** opsional |

## Fitur Utama
- **Dashboard & Tren 6 Bulan:** Laba bersih, pendapatan, biaya, piutang, hutang untuk periode Harian, Bulanan, dan Tahunan, plus grafik tren interaktif.
- **Manajemen Shipments & P&L Otomatis:** Daftar & detail pengiriman lengkap dengan kalkulasi laba-rugi otomatis dari invoice yang terhubung.
- **Keuangan & Cicilan:** Pencatatan pemasukan & biaya multi-mata uang (`IDR`/`USD`/`SGD`), pelunasan bertahap (`UNPAID` → `PARTIAL` → `PAID`), serta simulasi scan invoice.
- **Laporan & Ekspor Offline:** Laporan Laba Rugi, Arus Kas, dan Biaya per Kategori dengan ekspor langsung ke **PDF** dan **CSV (Excel)**.
- **Analitik Lokal:** Peringkat Customer, perbandingan tarif & performa Vendor, Insight & Tanya Data berbasis data perangkat.
- **Pengaturan & Backup:** Multi-perusahaan lokal terisolasi, cabang, pengguna, matriks izin peran, custom field, log aktivitas, ekspor/pulihkan backup JSON, serta opsi kosongkan data untuk mulai mencatat dari nol.

## Menjalankan & Menguji
```bash
cd app
flutter pub get --offline
dart analyze lib test
XDG_CONFIG_HOME=/tmp flutter test --no-pub
flutter run
# Build APK rilis Android:
flutter build apk --release
```

---
© FreightIntel AI
