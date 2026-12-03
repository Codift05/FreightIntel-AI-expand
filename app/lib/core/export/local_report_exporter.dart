import 'dart:convert';
import 'dart:typed_data';
import '../analytics/local_analytics_service.dart';

/// Generator laporan offline (PDF 1.4 murni Dart & CSV UTF-8 BOM) tanpa server.
class LocalReportExporter {
  LocalReportExporter._();

  static String _fmtJt(int jt) {
    final neg = jt < 0;
    final abs = jt.abs();
    if (abs >= 1000) {
      final m = (abs / 1000).toStringAsFixed(2).replaceAll('.', ',');
      return '${neg ? '-' : ''}Rp $m M ($abs jt)';
    }
    return '${neg ? '-' : ''}Rp $abs jt';
  }

  /// Menghasilkan dokumen CSV ber-BOM UTF-8 agar langsung terbaca rapi di Excel / Sheets.
  static Uint8List buildReportCsv({
    required String companyName,
    required ReportPeriodData report,
    required List<Map<String, Object?>> invoices,
  }) {
    final sb = StringBuffer();
    String esc(Object? v) {
      final s = '${v ?? ''}'.replaceAll('"', '""');
      return '"$s"';
    }

    final profit = report.pendapatan - report.biaya;
    final netCash = report.kasMasuk - report.kasKeluar;
    final saldoAkhir = report.saldoAwal + netCash;

    sb.writeln('Perusahaan,${esc(companyName)}');
    sb.writeln('Periode,${esc(report.label)}');
    sb.writeln('Diekspor,${esc(DateTime.now().toIso8601String())}');
    sb.writeln();
    sb.writeln('RINGKASAN LABA RUGI,Nilai (Rp Juta)');
    sb.writeln('Pendapatan,${report.pendapatan}');
    sb.writeln('Total Biaya,${report.biaya}');
    sb.writeln('Laba Kotor,$profit');
    sb.writeln();
    sb.writeln('RINGKASAN ARUS KAS,Nilai (Rp Juta)');
    sb.writeln('Kas Masuk,${report.kasMasuk}');
    sb.writeln('Kas Keluar,${report.kasKeluar}');
    sb.writeln('Arus Kas Bersih,$netCash');
    sb.writeln('Saldo Awal,${report.saldoAwal}');
    sb.writeln('Saldo Akhir,$saldoAkhir');
    sb.writeln();
    sb.writeln('RINCIAN BIAYA PER KATEGORI,Nilai (Rp Juta)');
    if (report.rincianBiaya.isEmpty) {
      sb.writeln('Belum ada biaya,0');
    } else {
      for (final b in report.rincianBiaya) {
        sb.writeln('${esc(b.nama)},${b.jt}');
      }
    }
    sb.writeln();
    sb.writeln('DAFTAR INVOICE TERCATAT');
    sb.writeln('No Invoice,Jenis,Tanggal,Mitra,Kategori,Shipment,DPP (jt),Dibayar (jt),Status');
    for (final inv in invoices) {
      sb.writeln([
        esc(inv['no']),
        esc(inv['type'] == 'cost' ? 'Biaya' : 'Pemasukan'),
        esc('${inv['invoice_date'] ?? ''}'.split('T').first),
        esc(inv['counterparty']),
        esc(inv['category']),
        esc(inv['shipment_no'] ?? '-'),
        inv['dpp_rupiah'] ?? 0,
        inv['paid_rupiah'] ?? 0,
        esc(inv['status']),
      ].join(','));
    }

    return Uint8List.fromList(<int>[0xEF, 0xBB, 0xBF, ...utf8.encode(sb.toString())]);
  }

  /// Menghasilkan dokumen PDF 1.4 A4 siap cetak dari data laporan lokal.
  static Uint8List buildReportPdf({
    required String companyName,
    required String npwp,
    required ReportPeriodData report,
  }) {
    final profit = report.pendapatan - report.biaya;
    final margin = report.pendapatan == 0
        ? '0,0%'
        : '${(profit / report.pendapatan * 100).toStringAsFixed(1).replaceAll('.', ',')}%';
    final netCash = report.kasMasuk - report.kasKeluar;
    final saldoAkhir = report.saldoAwal + netCash;

    final lines = <_PdfLine>[
      _PdfLine(companyName, size: 16, bold: true, gapAfter: 4),
      if (npwp.trim().isNotEmpty) _PdfLine('NPWP: $npwp', size: 9.5, gapAfter: 2),
      _PdfLine('Laporan Keuangan - Periode ${report.label}', size: 12, bold: true, gapAfter: 4),
      _PdfLine(
        'Dibuat lokal pada ${LocalAnalyticsService.formatDayMonthYear(DateTime.now())}',
        size: 9,
        gapAfter: 14,
      ),
      _PdfLine('1. LABA RUGI', size: 11, bold: true, gapAfter: 6),
      _PdfLine('   Pendapatan            : ${_fmtJt(report.pendapatan)}'),
      _PdfLine('   Total Biaya           : ${_fmtJt(-report.biaya)}'),
      _PdfLine('   Laba Kotor (Margin $margin) : ${_fmtJt(profit)}', bold: true, gapAfter: 12),
      _PdfLine('2. ARUS KAS', size: 11, bold: true, gapAfter: 6),
      _PdfLine('   Kas Masuk             : ${_fmtJt(report.kasMasuk)}'),
      _PdfLine('   Kas Keluar            : ${_fmtJt(-report.kasKeluar)}'),
      _PdfLine('   Arus Kas Bersih       : ${_fmtJt(netCash)}', bold: true),
      _PdfLine('   Saldo Awal -> Akhir   : ${_fmtJt(report.saldoAwal)} -> ${_fmtJt(saldoAkhir)}', gapAfter: 12),
      _PdfLine('3. RINCIAN BIAYA PER KATEGORI', size: 11, bold: true, gapAfter: 6),
      if (report.rincianBiaya.isEmpty)
        _PdfLine('   Belum ada catatan biaya pada periode ini.')
      else
        for (final b in report.rincianBiaya)
          _PdfLine('   - ${b.nama.padRight(24)} : ${_fmtJt(b.jt)}'),
      _PdfLine('', gapAfter: 14),
      _PdfLine('FreightIntel AI - Penyimpanan Lokal Perangkat', size: 8.5),
    ];

    final streamBuf = StringBuffer('BT\n');
    double y = 795;
    for (final l in lines) {
      final fontRef = l.bold ? '/F2' : '/F1';
      final safe = _pdfEscape(l.text);
      streamBuf.writeln('$fontRef ${l.size.toStringAsFixed(1)} Tf');
      streamBuf.writeln('1 0 0 1 48 ${y.toStringAsFixed(1)} Tm');
      streamBuf.writeln('($safe) Tj');
      y -= l.size + l.gapAfter + 4;
      if (y < 48) break;
    }
    streamBuf.writeln('ET');

    final streamBytes = latin1.encode(streamBuf.toString());
    final objects = <String>[
      '1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n',
      '2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n',
      '3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R /F2 5 0 R >> >> /Contents 6 0 R >>\nendobj\n',
      '4 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>\nendobj\n',
      '5 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>\nendobj\n',
      '6 0 obj\n<< /Length ${streamBytes.length} >>\nstream\n${latin1.decode(streamBytes)}endstream\nendobj\n',
    ];

    final out = StringBuffer('%PDF-1.4\n');
    final offsets = <int>[0];
    for (final obj in objects) {
      offsets.add(out.length);
      out.write(obj);
    }
    final xrefStart = out.length;
    out.writeln('xref');
    out.writeln('0 ${objects.length + 1}');
    out.writeln('0000000000 65535 f ');
    for (var i = 1; i < offsets.length; i++) {
      out.writeln('${offsets[i].toString().padLeft(10, '0')} 00000 n ');
    }
    out.writeln('trailer');
    out.writeln('<< /Size ${objects.length + 1} /Root 1 0 R >>');
    out.writeln('startxref');
    out.writeln('$xrefStart');
    out.write('%%EOF');
    return Uint8List.fromList(latin1.encode(out.toString()));
  }

  static String _pdfEscape(String raw) {
    final ascii = raw
        .replaceAll('→', '->')
        .replaceAll('—', '-')
        .replaceAll('–', '-')
        .replaceAll(RegExp(r'[^\x20-\x7E]'), '?');
    return ascii
        .replaceAll('\\', '\\\\')
        .replaceAll('(', '\\(')
        .replaceAll(')', '\\)');
  }
}

class _PdfLine {
  final String text;
  final double size;
  final bool bold;
  final double gapAfter;
  const _PdfLine(
    this.text, {
    this.size = 10,
    this.bold = false,
    this.gapAfter = 3,
  });
}
