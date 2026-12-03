# FreightIntel AI — Dokumentasi Arsitektur Local-First Native (v2.0.0+3)

> Dokumen referensi lengkap untuk arsitektur **100% lokal (on-device / offline-first)** aplikasi **FreightIntel AI** tanpa ketergantungan backend atau server hosting.

---

## 1. Gambaran Umum & Tujuan Perubahan

Sejak versi **`2.0.0+3`** (3 Desember 2026), aplikasi Flutter di [`app/`](../app) diubah dari model klien-server (yang bergantung pada NestJS + PostgreSQL) menjadi **aplikasi native standalone (local-first)**:

- **Tanpa server & tanpa biaya hosting:** seluruh penyimpanan, perhitungan laba-rugi, laporan, analitik, ekspor dokumen, dan keamanan sesi berjalan langsung di perangkat pengguna.
- **Privasi data penuh:** data keuangan tidak dikirim keluar perangkat. Setiap pengguna yang memasang APK/IPA memiliki basis data SQLite miliknya sendiri.
- **Data persisten & reaktif:** seluruh perubahan tersimpan permanen di berkas SQLite (`freightintel_local.db`) dan langsung memperbarui layar lain melalui `LocalDatabase.instance.changeTick`.
- **Siap dipakai sebagai tool publik maupun pribadi:** pengguna dapat langsung mencoba dengan data contoh bawaan, lalu menekan **"Kosongkan data transaksi"** di Pengaturan untuk mulai mencatat dari nol, serta mencadangkan/memulihkan seluruh data melalui berkas **Backup JSON**.

Folder backend dan artefak server lama telah dihapus dari repositori sehingga proyek kini sepenuhnya ramping untuk pengembangan aplikasi native lokal (`app/`).

---

## 2. Peta Modul Inti Lokal (`app/lib/core/`)

| Berkas | Peran Utama |
|---|---|
| [`lib/core/storage/local_database.dart`](../app/lib/core/storage/local_database.dart) | Engine SQLite lokal (`sqflite` di Android/iOS, `sqflite_common_ffi` di desktop/test), DDL skema v1, seeder data awal, sinkronisasi total shipment, ekspor/impor backup JSON (`freightintel-local-v1`), clear/reset data, dan `changeTick`. |
| [`lib/core/storage/local_session.dart`](../app/lib/core/storage/local_session.dart) | Mengelola profil pengguna aktif (`profile_name`, `profile_role`) dan PIN kunci lokal opsional (`profile_pin`) di tabel `app_meta`. |
| [`lib/core/analytics/local_analytics_service.dart`](../app/lib/core/analytics/local_analytics_service.dart) | Menghitung metrik Dashboard (`daily`/`monthly`/`yearly`), tren 6 bulan, rincian P&L per shipment, peringkat & risiko Customer, performa & indeks tarif Vendor, Laporan Bulanan/Tahunan, serta Insight & Tanya Data berbasis aturan deterministik. |
| [`lib/core/export/local_report_exporter.dart`](../app/lib/core/export/local_report_exporter.dart) | Generator berkas laporan murni Dart tanpa server: **PDF 1.4 A4** (`buildReportPdf`) dan **CSV UTF-8 BOM** (`buildReportCsv`) yang dapat langsung dibuka di penampil PDF atau Excel/Sheets perangkat. |

---

## 3. Skema Database SQLite (`freightintel_local.db`)

Versi skema saat ini: **`_schemaVersion = 1`**. Seluruh data operasional dan konfigurasi diisolasi oleh kolom `company_id`.

### 3.1 Tabel Konfigurasi & Organisasi
1. **`app_meta`**
   - `key TEXT PRIMARY KEY`, `value TEXT NOT NULL`
   - Menyimpan penanda `seeded`, `is_sample_data` (`'1'`/`'0'`), `active_company_id`, `profile_name`, `profile_role`, `profile_pin`.
2. **`companies`**
   - `id TEXT PRIMARY KEY`, `nama TEXT`, `npwp TEXT`, `alamat TEXT`, `mata_uang TEXT`, `ppn_persen REAL`
   - Mendukung multi-perusahaan lokal yang terisolasi satu sama lain.
3. **`branches`**
   - `id INTEGER PRIMARY KEY AUTOINCREMENT`, `company_id TEXT`, `nama TEXT`, `kota TEXT`, `pusat INTEGER`, `pengguna INTEGER`
4. **`users`**
   - `id INTEGER PRIMARY KEY AUTOINCREMENT`, `company_id TEXT`, `nama TEXT`, `email TEXT`, `peran TEXT`, `cabang TEXT`, `aktif INTEGER`
5. **`role_permissions`**
   - `company_id TEXT`, `role TEXT`, `module TEXT`, `actions_json TEXT`
   - `PRIMARY KEY (company_id, role, module)`
6. **`custom_fields`**
   - `id INTEGER PRIMARY KEY AUTOINCREMENT`, `company_id TEXT`, `nama TEXT`, `target TEXT`, `tipe TEXT`, `wajib INTEGER`, `bisa_dicari INTEGER`
7. **`activity_logs`**
   - `id INTEGER PRIMARY KEY AUTOINCREMENT`, `company_id TEXT`, `aktor TEXT`, `aksi TEXT`, `detail TEXT`, `waktu TEXT` (ISO-8601)

### 3.2 Tabel Operasional & Keuangan
8. **`shipments`**
   - `id TEXT`, `company_id TEXT`, `client TEXT`, `route TEXT`, `type TEXT`, `revenue_jt INTEGER`, `profit_jt INTEGER`, `profit_up INTEGER`, `status TEXT`, `arsip INTEGER`, `container TEXT`, `etd TEXT`, `eta TEXT`, `created_at TEXT`
   - `PRIMARY KEY (id, company_id)`
   - Nilai `revenue_jt`, `profit_jt`, dan `profit_up` dihitung ulang otomatis lewat `LocalDatabase.recalculateShipmentTotals(companyId, shipmentNo)` setiap kali invoice yang terhubung ke `shipment_no` ditambahkan.
9. **`invoices`**
   - `no TEXT`, `company_id TEXT`, `type TEXT` (`'revenue'` / `'cost'`), `note TEXT`, `amount TEXT`, `status TEXT` (`'UNPAID'` / `'PARTIAL'` / `'PAID'`), `paid INTEGER`, `counterparty TEXT`, `shipment_no TEXT`, `category TEXT`, `invoice_date TEXT`, `dpp_rupiah INTEGER`, `ppn_rupiah INTEGER`, `paid_rupiah INTEGER`, `currency TEXT`, `exchange_rate INTEGER`, `created_at TEXT`
   - `PRIMARY KEY (no, company_id)`
10. **`notifications`**
    - `id INTEGER PRIMARY KEY AUTOINCREMENT`, `company_id TEXT`, `kind TEXT`, `title TEXT`, `body TEXT`, `time_label TEXT`, `is_read INTEGER`, `created_at TEXT`

---

## 4. Alur Data & Logika Bisnis Lokal

### 4.1 Inisialisasi Aplikasi (`lib/main.dart`)
Saat aplikasi dibuka:
1. `WidgetsFlutterBinding.ensureInitialized()`
2. `GoogleFonts.config.allowRuntimeFetching = false` (font `Onest` dimuat 100% dari bundel aset lokal).
3. `await LocalDatabase.instance.init()` membuka SQLite dan menjalankan `_ensureSeeded()` bila belum pernah diinisialisasi.
4. `await LocalSession.instance.load()` memuat profil & status PIN lokal.
5. `await SettingsRepository.instance.load()` memuat data perusahaan aktif.

### 4.2 Masuk Ruang Kerja (`LoginScreen`)
- Tanpa input URL server, tanpa email/password server.
- Pengguna cukup mengisi/memilih **Nama pengguna**, lalu menekan **"Masuk ruang kerja"**.
- Bila pengguna mengaktifkan **PIN kunci lokal** di Pengaturan, kolom **PIN lokal** muncul dan diverifikasi terhadap `LocalSession.instance.verifyPin(...)`.

### 4.3 Dashboard & Analitik (`LocalAnalyticsService`)
Seluruh metrik dihitung langsung dari tabel `invoices` dan `shipments` milik `active_company_id`:
- **Jendela Periode Nyata:**
  - `daily`: invoice bertanggal hari ini vs kemarin.
  - `monthly`: invoice pada bulan kalender berjalan vs bulan sebelumnya.
  - `yearly`: invoice pada tahun kalender berjalan vs tahun sebelumnya.
- **Piutang & Hutang (`receivablesJt` / `payablesJt`):** akumulasi sisa tagihan `(dpp_rupiah - paid_rupiah) * exchange_rate` untuk invoice `revenue` dan `cost` yang belum lunas.
- **Pertumbuhan (%):** bila nilai periode pembanding `0`, `revenueGrowthPct` / `profitGrowthPct` mengembalikan `null` sehingga badge persentase disembunyikan (tidak menampilkan angka `0%` yang menyesatkan).
- **Grafik Tren 6 Bulan:** menghitung total pemasukan & biaya per bulan selama 6 bulan terakhir (berakhir di bulan berjalan) dengan skala sumbu Y dinamis.
- **Customer & Vendor Analytics:**
  - Customer diurutkan dari total laba, margin %, persentase kelancaran pembayaran (`PAID / total invoice`), dan tren 6 bulan.
  - Vendor menghitung total biaya per vendor, rincian per kategori, dan `indeksTarif` (rasio rata-rata biaya vendor terhadap rata-rata biaya kategori yang sama) untuk mengestimasi `potensiHematJt`.
- **Insight & Tanya Data:**
  - `computeInsights()` membaca laba bulan berjalan, porsi kategori biaya terbesar, piutang belum lunas, vendor berpotensi hemat, serta pita proyeksi laba bulan depan dari rata-rata 6 bulan terakhir.
  - `answerQuestion()` menjawab pertanyaan tentang customer, vendor, piutang/hutang, dan prediksi langsung dari angka database perangkat (tanpa API key LLM eksternal).

### 4.4 Export Laporan Lokal (`LocalReportExporter`)
Pada layar **Laporan keuangan** (`ReportScreen`), tombol **Export**:
- **PDF:** memanggil `LocalReportExporter.buildReportPdf(...)` untuk menyusun dokumen **PDF 1.4** ukuran A4 (header perusahaan & NPWP, Laba Rugi, Arus Kas, dan Rincian Biaya per Kategori) lalu menyimpannya ke direktori dokumen aplikasi via `path_provider` dan membukanya lewat `open_filex`.
- **CSV (Excel):** memanggil `LocalReportExporter.buildReportCsv(...)` untuk membuat berkas `.csv` ber-BOM UTF-8 yang memuat ringkasan laporan plus daftar seluruh invoice tercatat.

### 4.5 Backup, Pulihkan, Kosongkan & Reset Data (`SettingsScreen`)
Di bawah bagian **Data & backup lokal**:
- **Ekspor backup JSON:** memanggil `LocalDatabase.instance.exportBackupJson()` (mengemas seluruh 10 tabel ke format `freightintel-local-v1`), menyimpannya sebagai `FreightIntel-Backup-<timestamp>.json`, menyalin JSON ke clipboard, dan membukanya.
- **Pulihkan backup JSON:** pengguna menempelkan teks JSON backup ke sheet pemulihan, divalidasi oleh `importBackupJson()`, lalu dipulihkan secara atomik dalam satu transaksi SQLite.
- **Kosongkan data transaksi:** menghapus `shipments`, `invoices`, `notifications`, dan `activity_logs` pada perusahaan aktif serta menandai `is_sample_data = '0'` agar pengguna bisa mencatat data usahanya sendiri dari nol.
- **Isi ulang data contoh:** memanggil `resetToSampleData()` untuk mengembalikan dataset contoh bawaan kapan saja.

---

## 5. Panduan Pengembangan & Modifikasi Lanjutan

Jika Anda ingin memodifikasi banyak fitur (menambah kolom, mengubah domain pencatatan, atau menambah layar):

1. **Menambah kolom / tabel baru:**
   - Tambahkan DDL di `_createSchema` pada `lib/core/storage/local_database.dart`.
   - Naikkan `_schemaVersion` (dari `1` ke `2`, dst.) dan tambahkan handler `onUpgrade: (db, oldVersion, newVersion) async { ... }` dengan `ALTER TABLE` / `CREATE TABLE` agar data pengguna yang sudah ada tidak hilang saat update APK.
   - Jika menambah tabel baru, masukkan juga nama tabel tersebut ke daftar tabel di `exportBackupJson()` dan `importBackupJson()`.
2. **Menjaga UI tetap sinkron:**
   - Setiap metode tulis ke SQLite wajib memanggil `LocalDatabase.instance.notifyChanged()` agar layar Dashboard, Shipments, Finance, Reports, dan Insight otomatis memuat ulang data terbaru.
3. **Menjaga aturan desain (`app/DESIGN.md`):**
   - Gunakan token dari `lib/core/theme/app_theme.dart` (`AppColors`, `AppRadii`, `AppShadows`, `numStyle`, `labelStyle`).
   - Pertahankan Bahasa Indonesia sentence case dan penanda jujur (`DemoNote`) untuk simulasi yang tersisa (seperti layar `InvoiceOcrScreen` yang masih berupa simulasi OCR sebelum integrasi kamera/ML Kit on-device).
4. **Menjalankan verifikasi & pengujian:**
   ```bash
   cd app
   flutter pub get --offline
   dart analyze lib test
   XDG_CONFIG_HOME=/tmp flutter test --no-pub
   flutter build apk --release
   ```
