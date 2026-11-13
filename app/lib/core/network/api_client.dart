import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;

/// HTTP client lintas-platform (Android, iOS `.ipa`, & Web/Safari iOS PWA)
/// berbasis `package:http` menuju backend NestJS (`/api/v1`).
///
/// Menangani:
/// - Resolusi host otomatis: `127.0.0.1:4100` (desktop / iOS / `adb reverse`)
///   dan `10.0.2.2:4100` (Android emulator default bridge), atau URL server
///   kustom yang diatur lewat layar Login.
/// - Header `x-company-id` untuk isolasi multi-perusahaan (PRD BR-10).
/// - Timeout cepat (`1500ms`) agar saat peranti benar-benar offline (mis. HP
///   klien tanpa koneksi ke server), repository langsung jatuh ke data
///   fallback tanpa jeda panjang.
/// Penanda bahwa server **menjawab** tetapi menolak aksesnya (401/403).
///
/// Dibedakan dari `null` (tidak terjangkau) supaya layar bisa berkata jujur
/// "Anda tidak punya akses" alih-alih diam-diam menampilkan data contoh.
class ApiDenied {
  final int status;
  final String message;
  const ApiDenied(this.status, this.message);

  bool get perluMasukUlang => status == 401;
}

class ApiClient {
  ApiClient._();
  static final instance = ApiClient._();

  static const _candidates = <String>[
    'http://127.0.0.1:4100/api/v1',
    'http://10.0.2.2:4100/api/v1',
  ];

  String? _resolvedBase;
  String? accessToken;
  String? companyId;
  /// Identitas pengguna yang sedang masuk, dipakai sapaan & sheet profil.
  String? userName;
  String? userRole;
  bool lastCallOnline = false;

  String get currentBaseUrl => _resolvedBase ?? _candidates.first;

  void setCustomBaseUrl(String? rawUrl) {
    final trimmed = rawUrl?.trim() ?? '';
    if (trimmed.isEmpty) {
      _resolvedBase = null;
      return;
    }
    var normalized =
        trimmed.endsWith('/') ? trimmed.substring(0, trimmed.length - 1) : trimmed;
    if (!normalized.endsWith('/api/v1')) {
      normalized = '$normalized/api/v1';
    }
    _resolvedBase = normalized;
  }

  Future<dynamic> get(String path, {Map<String, String>? query}) =>
      _request('GET', path, query: query);

  /// Unduh berkas biner (mis. laporan PDF/XLSX) memakai sesi yang sama.
  /// Mengembalikan null bila server tidak terjangkau atau menolak akses.
  Future<Uint8List?> download(String path, {Map<String, String>? query}) async {
    final bases = _resolvedBase != null
        ? <String>[_resolvedBase!, ..._candidates.where((c) => c != _resolvedBase)]
        : _candidates;
    final headers = <String, String>{
      if (companyId != null && companyId!.isNotEmpty) 'x-company-id': companyId!,
      if (accessToken != null && accessToken!.isNotEmpty)
        'Authorization': 'Bearer $accessToken',
    };
    for (final base in bases) {
      try {
        final uri = Uri.parse('$base$path').replace(queryParameters: query);
        // Unduhan berkas butuh waktu lebih dari timeout 1500ms permintaan JSON.
        final res = await http
            .get(uri, headers: headers)
            .timeout(const Duration(seconds: 20));
        lastCallOnline = true;
        if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
          _resolvedBase ??= base;
          return res.bodyBytes;
        }
        return null; // 401/403 tidak perlu dicoba ke host lain
      } catch (_) {
        continue;
      }
    }
    lastCallOnline = false;
    return null;
  }

  Future<dynamic> post(String path, {Map<String, dynamic>? body}) =>
      _request('POST', path, body: body);

  Future<dynamic> patch(String path, {Map<String, dynamic>? body}) =>
      _request('PATCH', path, body: body);

  Future<Map<String, dynamic>?> login(String email, String password) async {
    final res = await post('/auth/login', body: {
      'email': email.trim().isEmpty ? 'owner@nusantara.co.id' : email.trim(),
      'password': password.isEmpty ? 'demo1234' : password,
    });
    if (res is Map<String, dynamic>) {
      accessToken = res['accessToken'] as String?;
      final user = res['user'];
      if (user is Map<String, dynamic>) {
        // Backend mengirim perusahaan sebagai objek bersarang
        // (`user.company.id`). Bentuk datar `user.companyId` tetap diterima
        // supaya klien lama/baru sama-sama jalan.
        userName = user['name'] as String?;
        userRole = user['role'] as String?;
        final company = user['company'];
        companyId = company is Map<String, dynamic>
            ? company['id'] as String?
            : user['companyId'] as String?;
      }
      return res;
    }
    return null;
  }

  Future<dynamic> _request(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, dynamic>? body,
  }) async {
    final bases = _resolvedBase != null
        ? <String>[
            _resolvedBase!,
            ..._candidates.where((c) => c != _resolvedBase),
          ]
        : _candidates;

    final headers = <String, String>{
      'Accept': 'application/json',
      if (companyId != null && companyId!.isNotEmpty)
        'x-company-id': companyId!,
      if (accessToken != null && accessToken!.isNotEmpty)
        'Authorization': 'Bearer $accessToken',
      if (body != null) 'Content-Type': 'application/json; charset=utf-8',
    };
    final encodedBody = body != null ? jsonEncode(body) : null;

    for (final base in bases) {
      try {
        var uri = Uri.parse('$base$path');
        if (query != null && query.isNotEmpty) {
          uri = uri.replace(queryParameters: query);
        }
        const timeout = Duration(milliseconds: 1500);
        final http.Response res = switch (method) {
          'POST' => await http
              .post(uri, headers: headers, body: encodedBody)
              .timeout(timeout),
          'PATCH' => await http
              .patch(uri, headers: headers, body: encodedBody)
              .timeout(timeout),
          _ => await http.get(uri, headers: headers).timeout(timeout),
        };
        if (res.statusCode >= 200 && res.statusCode < 300) {
          _resolvedBase = base;
          lastCallOnline = true;
          final text = utf8.decode(res.bodyBytes);
          return text.isEmpty ? null : jsonDecode(text);
        }
        // Server menjawab tapi menolak: jangan coba host lain, dan jangan
        // disamakan dengan offline.
        if (res.statusCode == 401 || res.statusCode == 403) {
          _resolvedBase = base;
          lastCallOnline = true;
          String pesan = res.statusCode == 401
              ? 'Sesi berakhir. Silakan masuk ulang.'
              : 'Peran Anda tidak punya akses ke data ini.';
          try {
            final body = jsonDecode(utf8.decode(res.bodyBytes));
            if (body is Map && body['message'] is String) {
              pesan = body['message'] as String;
            }
          } catch (_) {
            // biarkan pesan bawaan
          }
          return ApiDenied(res.statusCode, pesan);
        }
      } catch (_) {
        // Coba kandidat berikutnya atau jatuh ke offline fallback di repository.
      }
    }
    lastCallOnline = false;
    return null;
  }
}
