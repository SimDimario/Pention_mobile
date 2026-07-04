import 'dart:io';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:path_provider/path_provider.dart';

class ReportPdfService {
  static Future<File> generateReport({
    required Map<String, dynamic>? simInfo,
    required Map<String, dynamic>? trajectory,
    required Map<String, dynamic>? classification,
    required Map<String, dynamic>? monitoring,
    required Map<String, dynamic>? bundle,
    required List<double>? spectrum,
  }) async {
    final doc = pw.Document();

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (context) => [
          pw.Header(
            level: 0,
            child: pw.Text(
              'PENTION-M – Forensic Detection Report',
              style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
            ),
          ),
          pw.SizedBox(height: 12),
          pw.Text(
            'Generato il: ${DateTime.now().toIso8601String()}',
            style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
          ),
          pw.SizedBox(height: 20),

          if (simInfo != null) _section('Simulation info', simInfo),
          if (trajectory != null)
            _section('Trajectory source localization',
                trajectory['predicted_source'] as Map<String, dynamic>? ?? {}),
          if (classification != null) _section('Classificazione sostanza', classification),
          if (monitoring != null) _section('Monitoring', monitoring),
          if (bundle != null) _sectionSafe('Forensic bundle', bundle),
          if (spectrum != null && spectrum.isNotEmpty) ...[
            pw.SizedBox(height: 16),
            pw.Text('EI Mass Spectrum',
                style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 4),
            pw.Text(
              'Valore massimo: ${spectrum.reduce((a, b) => a > b ? a : b).toStringAsFixed(2)}   '
                  'Punti: ${spectrum.length}',
              style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
            ),
            pw.SizedBox(height: 8),
            pw.Container(
              height: 160,
              width: double.infinity,
              padding: const pw.EdgeInsets.all(8),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey400),
                borderRadius: pw.BorderRadius.circular(6),
              ),
              child: pw.CustomPaint(
                size: const PdfPoint(500, 140),
                painter: (canvas, size) => _drawSpectrum(canvas, size, spectrum),
              ),
            ),
          ],
        ],
      ),
    );

    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/pention_report_${DateTime.now().millisecondsSinceEpoch}.pdf');
    await file.writeAsBytes(await doc.save());
    return file;
  }

  static pw.Widget _section(String title, Map<String, dynamic> data) {
    return pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 14),
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.grey400),
        borderRadius: pw.BorderRadius.circular(6),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(title, style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          for (final entry in data.entries)
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 2),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(entry.key, style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
                  pw.Text('${entry.value}', style: const pw.TextStyle(fontSize: 10)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static pw.Widget _sectionSafe(String title, Map<String, dynamic> data) {
    // Campi da escludere completamente perché troppo grandi/illeggibili
    const excludedKeys = {'event', 'corrected_map', 'concentration_tensor_3d'};

    final filteredEntries = data.entries.where((e) => !excludedKeys.contains(e.key));

    return pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 14),
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.grey400),
        borderRadius: pw.BorderRadius.circular(6),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(title, style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          for (final entry in filteredEntries)
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 4),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    entry.key,
                    style: pw.TextStyle(
                      fontSize: 9,
                      color: PdfColors.grey700,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    _safeStringify(entry.value),
                    style: const pw.TextStyle(fontSize: 9),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static String _safeStringify(dynamic value) {
    try {
      if (value == null) return '–';
      if (value is String) {
        return value.length > 120 ? '${value.substring(0, 120)}…' : value;
      }
      if (value is List) {
        if (value.length > 8) return '[${value.length} elementi]';
        return value.map((e) => e.toString()).join(', ');
      }
      if (value is Map) {
        if (value.length > 5) return '{${value.length} campi — omesso per lunghezza}';
        final s = value.entries.map((e) => '${e.key}: ${e.value}').join(', ');
        return s.length > 120 ? '${s.substring(0, 120)}…' : s;
      }
      return value.toString();
    } catch (_) {
      return '(non visualizzabile)';
    }
  }

  static void _drawSpectrum(PdfGraphics canvas, PdfPoint size, List<double> values) {
    if (values.isEmpty) return;

    const leftPad = 4.0;
    const bottomPad = 4.0;
    const topPad = 4.0;
    const rightPad = 4.0;

    final plotWidth = size.x - leftPad - rightPad;
    final plotHeight = size.y - topPad - bottomPad;

    final maxVal = values.reduce((a, b) => a > b ? a : b);
    final safeMax = maxVal == 0 ? 1.0 : maxVal;

    // Griglia orizzontale leggera
    canvas.setColor(PdfColors.grey200);
    canvas.setLineWidth(0.3);
    for (int i = 1; i <= 4; i++) {
      final y = topPad + plotHeight * (i / 4);
      canvas.moveTo(leftPad, y);
      canvas.lineTo(leftPad + plotWidth, y);
    }
    canvas.strokePath();

    // Linea dello spettro
    canvas.setColor(PdfColors.blue700);
    canvas.setLineWidth(1.2);
    final step = plotWidth / (values.length - 1);
    final firstY = topPad + plotHeight - (values[0] / safeMax) * plotHeight;
    canvas.moveTo(leftPad, firstY);
    for (int i = 1; i < values.length; i++) {
      final x = leftPad + i * step;
      final y = topPad + plotHeight - (values[i] / safeMax) * plotHeight;
      canvas.lineTo(x, y);
    }
    canvas.strokePath();
  }
}