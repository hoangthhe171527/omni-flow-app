import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../../design/print/print_paper.dart';
import '../../../../design/print/print_slip.dart';
import '../../../../design/tokens/omni_print_type.dart';
import '../../domain/order_doc.dart';

/// Dựng một chứng từ khổ A5 dọc. Hàm thuần: không gọi plugin in — màn xem
/// trước / chia sẻ / in dùng byte trả về. Logo hỏng (định dạng lạ, byte cụt)
/// không làm hỏng phiếu: dựng lại bằng ô chữ cái.
Future<Uint8List> buildOrderDocPdf(
  OrderDoc slip, {
  required PrintFonts fonts,
  bool compress = true,
}) => printWithLogoFallback(
  hasLogo: slip.logo != null,
  build: () => _build(slip, fonts, compress),
  withoutLogo: () => _build(slip.withoutLogo(), fonts, compress),
);

Future<Uint8List> _build(OrderDoc slip, PrintFonts fonts, bool compress) {
  final title = slip.type.label;
  final doc = pw.Document(
    compress: compress,
    title: '$title ${slip.code}',
    author: slip.company,
    theme: fonts.theme,
  );
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a5.copyWith(
        marginLeft: 12 * PdfPageFormat.mm,
        marginRight: 12 * PdfPageFormat.mm,
        marginTop: 12 * PdfPageFormat.mm,
        marginBottom: 12 * PdfPageFormat.mm,
      ),
      build: (_) => [
        printSlipHeader(
          company: slip.company,
          companyLine: slip.companyLine,
          logo: slip.logo,
          initial: slip.initial,
          title: title.toUpperCase(),
          codeLabel: 'Số',
          code: slip.code,
          note: slip.sub,
        ),
        pw.SizedBox(height: 10),
        printSlipParty(slip.party),
        pw.SizedBox(height: 10),
        _table(slip),
        if (slip.last case final last?) ...[
          pw.SizedBox(height: 8),
          printSlipTotals(slip.totals, last),
        ],
        if (slip.note case final note?) ...[
          pw.SizedBox(height: 8),
          pw.Text('Ghi chú: $note', style: _cell),
        ],
        pw.SizedBox(height: 22),
        printSignatures(slip.signatures),
      ],
      footer: printPageNumber,
    ),
  );
  return doc.save();
}

final _cell = pw.TextStyle(fontSize: OmniPrintType.cell, color: PrintPaper.ink);

pw.Widget _table(OrderDoc s) {
  final head = pw.TextStyle(
    fontSize: OmniPrintType.detail,
    fontWeight: pw.FontWeight.bold,
    color: PrintPaper.muted,
  );
  pw.Widget pad(String text, pw.TextStyle style, {bool right = false}) =>
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        alignment: right ? pw.Alignment.topRight : pw.Alignment.topLeft,
        child: pw.Text(text, style: style),
      );
  if (s.rows.isEmpty) return pad(s.empty, _cell);
  return pw.Table(
    border: pw.TableBorder(
      horizontalInside: pw.BorderSide(color: PrintPaper.line, width: .6),
      bottom: pw.BorderSide(color: PrintPaper.line, width: .6),
    ),
    columnWidths: {
      for (final (i, c) in s.columns.indexed)
        i: switch (c.width) {
          final w? => pw.FixedColumnWidth(w),
          _ => const pw.FlexColumnWidth(),
        },
    },
    children: [
      pw.TableRow(
        decoration: pw.BoxDecoration(color: PrintPaper.fill),
        children: [
          for (final c in s.columns) pad(c.label, head, right: c.right),
        ],
      ),
      for (final row in s.rows)
        pw.TableRow(
          children: [
            for (final (i, text) in row.indexed)
              pad(
                text,
                i == 0 ? _cell.copyWith(fontWeight: pw.FontWeight.bold) : _cell,
                right: s.columns[i].right,
              ),
          ],
        ),
    ],
  );
}
