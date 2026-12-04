import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../../design/print/print_paper.dart';
import '../../../../design/tokens/omni_print_type.dart';
import '../../domain/kho_adjust_slip.dart';

/// Dựng PHIẾU ĐIỀU CHỈNH khổ A4 dọc (theo web `AdjustPrintDialog`, PR web
/// #209). Hàm thuần: không gọi plugin in — màn xem trước / chia sẻ / in dùng
/// byte trả về. Logo hỏng không làm hỏng phiếu: dựng lại bằng ô chữ cái.
Future<Uint8List> buildKhoAdjustPdf(
  KhoAdjustSlip slip, {
  required PrintFonts fonts,
  bool compress = true,
}) => printWithLogoFallback(
  hasLogo: slip.logo != null,
  build: () => _build(slip, fonts, compress),
  withoutLogo: () => _build(slip.withoutLogo(), fonts, compress),
);

Future<Uint8List> _build(KhoAdjustSlip slip, PrintFonts fonts, bool compress) {
  final doc = pw.Document(
    compress: compress,
    title: '${slip.title} ${slip.code}',
    author: slip.company,
    theme: fonts.theme,
  );
  doc.addPage(
    pw.MultiPage(
      // Lề như web: 14 mm trên dưới, 16 mm hai bên.
      pageFormat: PdfPageFormat.a4.copyWith(
        marginLeft: 16 * PdfPageFormat.mm,
        marginRight: 16 * PdfPageFormat.mm,
        marginTop: 14 * PdfPageFormat.mm,
        marginBottom: 14 * PdfPageFormat.mm,
      ),
      build: (_) => [
        _header(slip),
        pw.SizedBox(height: 16),
        _title(slip),
        pw.SizedBox(height: 8),
        _info(slip),
        pw.SizedBox(height: 10),
        _table(slip),
        pw.SizedBox(height: 22),
        printSignatures(
          slip.signatures,
          hint: '(Ký, ghi rõ họ tên)',
          nameSize: OmniPrintType.a4Body,
          hintSize: OmniPrintType.a4Note,
          space: 68,
        ),
      ],
      footer: (ctx) => printPageNumber(ctx, size: OmniPrintType.a4Note),
    ),
  );
  return doc.save();
}

/// Đầu phiếu: logo (chưa có thì ô chữ cái) + tên công ty + địa chỉ, gạch
/// đậm dưới (web: viền 2 px).
pw.Widget _header(KhoAdjustSlip s) => pw.Container(
  padding: const pw.EdgeInsets.only(bottom: 9),
  decoration: pw.BoxDecoration(
    border: pw.Border(bottom: pw.BorderSide(color: PrintPaper.ink, width: 1.5)),
  ),
  child: pw.Row(
    children: [
      printLogo(s.logo, s.initial),
      pw.SizedBox(width: 8),
      pw.Expanded(
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              s.company,
              style: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                fontSize: OmniPrintType.a4Company,
                color: PrintPaper.ink,
              ),
            ),
            if ((s.address ?? '').trim().isNotEmpty)
              pw.Text(
                s.address!.trim(),
                style: pw.TextStyle(
                  fontSize: OmniPrintType.a4Muted,
                  color: PrintPaper.muted,
                ),
              ),
          ],
        ),
      ),
    ],
  ),
);

pw.Widget _title(KhoAdjustSlip s) => pw.Center(
  child: pw.Column(
    children: [
      pw.Text(
        s.title.toUpperCase(),
        textAlign: pw.TextAlign.center,
        style: pw.TextStyle(
          fontWeight: pw.FontWeight.bold,
          fontSize: OmniPrintType.a4Title,
          color: PrintPaper.ink,
        ),
      ),
      pw.SizedBox(height: 3),
      pw.Text(
        s.dateLine,
        style: pw.TextStyle(
          fontSize: OmniPrintType.a4Muted,
          color: PrintPaper.muted,
        ),
      ),
    ],
  ),
);

/// Bảng thông tin: nhãn cột 98 pt (web 130 px), giá trị trống vẫn chừa dòng.
pw.Widget _info(KhoAdjustSlip s) => pw.Table(
  columnWidths: const {0: pw.FixedColumnWidth(98), 1: pw.FlexColumnWidth()},
  children: [
    for (final (k, v) in s.info)
      pw.TableRow(
        children: [
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 2.5),
            child: pw.Text(
              k,
              style: pw.TextStyle(
                fontSize: OmniPrintType.a4Body,
                color: PrintPaper.muted,
              ),
            ),
          ),
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 2.5),
            child: pw.Text(
              v.isEmpty ? ' ' : v,
              style: pw.TextStyle(
                fontSize: OmniPrintType.a4Body,
                color: PrintPaper.ink,
              ),
            ),
          ),
        ],
      ),
  ],
);

pw.Widget _table(KhoAdjustSlip s) {
  final priced = s.priced;
  final head = pw.TextStyle(
    fontSize: OmniPrintType.a4Body,
    fontWeight: pw.FontWeight.bold,
    color: PrintPaper.ink,
  );
  final cell = pw.TextStyle(
    fontSize: OmniPrintType.a4Body,
    color: PrintPaper.ink,
  );
  pw.Widget pad(String t, pw.TextStyle st, {bool right = false}) =>
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
        alignment: right ? pw.Alignment.topRight : pw.Alignment.topLeft,
        child: pw.Text(t, style: st),
      );
  final strong = pw.BorderSide(color: PrintPaper.ink, width: .8);
  final thin = pw.BorderSide(color: PrintPaper.line, width: .6);
  return pw.Table(
    border: pw.TableBorder(top: strong, horizontalInside: thin),
    columnWidths: {
      0: const pw.FixedColumnWidth(40),
      1: const pw.FlexColumnWidth(2.6),
      2: const pw.FlexColumnWidth(1.4),
      3: const pw.FlexColumnWidth(2),
      4: const pw.FixedColumnWidth(32),
      if (priced) 5: const pw.FixedColumnWidth(86),
    },
    children: [
      pw.TableRow(
        decoration: pw.BoxDecoration(border: pw.Border(bottom: strong)),
        children: [
          pad('STT', head),
          pad('Tên hàng', head),
          pad('Serial', head),
          pad('Loại', head),
          pad('SL', head, right: true),
          if (priced) pad('Giá vốn', head, right: true),
        ],
      ),
      for (final (i, l) in s.lines.indexed)
        pw.TableRow(
          children: [
            pad('${i + 1}', cell),
            pad(l.name.isEmpty ? '—' : l.name, cell),
            pad(l.serial, cell),
            pad(l.kind, cell),
            pad('${l.qty}', cell, right: true),
            if (priced)
              pad(KhoAdjustSlip.number(l.cost ?? 0), cell, right: true),
          ],
        ),
      pw.TableRow(
        decoration: pw.BoxDecoration(border: pw.Border(bottom: strong)),
        children: [
          pad('Cộng', head),
          pad('', head),
          pad('', head),
          pad('', head),
          pad('${s.totalQty}', head, right: true),
          if (priced) pad(KhoAdjustSlip.number(s.totalCost), head, right: true),
        ],
      ),
    ],
  );
}
