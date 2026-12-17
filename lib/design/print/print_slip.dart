import 'dart:typed_data';

import 'package:pdf/widgets.dart' as pw;

import '../tokens/omni_print_type.dart';
import 'print_paper.dart';

/// Đầu phiếu khổ A5: logo + tên công ty bên trái, tên phiếu + số + ngày bên phải.
pw.Widget printSlipHeader({
  required String company,
  required String initial,
  required String title,
  required String codeLabel,
  required String code,
  String? note,
  String? companyLine,
  Uint8List? logo,
}) => pw.Container(
  padding: const pw.EdgeInsets.only(bottom: 8),
  decoration: pw.BoxDecoration(
    border: pw.Border(bottom: pw.BorderSide(color: PrintPaper.ink, width: 1)),
  ),
  child: pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Expanded(
        child: pw.Row(
          children: [
            printLogo(logo, initial),
            pw.SizedBox(width: 7),
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    company.toUpperCase(),
                    style: pw.TextStyle(
                      fontWeight: pw.FontWeight.bold,
                      fontSize: OmniPrintType.company,
                      color: PrintPaper.ink,
                    ),
                  ),
                  if (companyLine case final line?) ...[
                    pw.SizedBox(height: 1.5),
                    pw.Text(
                      line,
                      style: pw.TextStyle(
                        fontSize: OmniPrintType.note,
                        color: PrintPaper.muted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      pw.SizedBox(width: 10),
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.end,
        children: [
          pw.Text(
            title,
            style: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              fontSize: OmniPrintType.title,
              color: PrintPaper.ink,
            ),
          ),
          pw.SizedBox(height: 2),
          pw.RichText(
            text: pw.TextSpan(
              style: pw.TextStyle(
                fontSize: OmniPrintType.label,
                color: PrintPaper.muted,
              ),
              children: [
                pw.TextSpan(text: '$codeLabel '),
                pw.TextSpan(
                  text: code,
                  style: pw.TextStyle(
                    fontWeight: pw.FontWeight.bold,
                    color: PrintPaper.ink,
                  ),
                ),
              ],
            ),
          ),
          if (note != null && note.isNotEmpty)
            pw.Text(
              note,
              style: pw.TextStyle(
                fontSize: OmniPrintType.label,
                color: PrintPaper.muted,
              ),
            ),
        ],
      ),
    ],
  ),
);

/// Các dòng "Khách", "SĐT"… dưới đầu phiếu.
pw.Widget printSlipParty(List<(String, String)> rows) {
  pw.Widget label(String t) => pw.Padding(
    padding: const pw.EdgeInsets.only(right: 8, bottom: 3),
    child: pw.Text(
      t,
      style: pw.TextStyle(
        fontSize: OmniPrintType.label,
        color: PrintPaper.muted,
      ),
    ),
  );
  pw.Widget value(String t) => pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 3),
    child: pw.Text(
      t,
      style: pw.TextStyle(
        fontSize: OmniPrintType.value,
        fontWeight: pw.FontWeight.bold,
        color: PrintPaper.ink,
      ),
    ),
  );
  return pw.Table(
    columnWidths: const {0: pw.IntrinsicColumnWidth(), 1: pw.FlexColumnWidth()},
    children: [
      for (final (k, v) in rows) pw.TableRow(children: [label(k), value(v)]),
    ],
  );
}

/// Khối tổng căn phải; [last] là số cần đọc nhất.
pw.Widget printSlipTotals(List<(String, String)> rows, (String, String) last) {
  pw.TableRow row(String k, String v, {bool big = false}) => pw.TableRow(
    children: [
      pw.Padding(
        padding: const pw.EdgeInsets.only(right: 12, top: 2, bottom: 2),
        child: pw.Text(
          k,
          style: pw.TextStyle(
            fontSize: big ? OmniPrintType.value : OmniPrintType.cell,
            color: big ? PrintPaper.ink : PrintPaper.muted,
            fontWeight: big ? pw.FontWeight.bold : null,
          ),
        ),
      ),
      pw.Padding(
        padding: const pw.EdgeInsets.only(top: 2, bottom: 2),
        child: pw.Text(
          v,
          textAlign: pw.TextAlign.right,
          style: pw.TextStyle(
            fontSize: big ? OmniPrintType.total : OmniPrintType.cell,
            fontWeight: pw.FontWeight.bold,
            color: PrintPaper.ink,
          ),
        ),
      ),
    ],
  );
  return pw.Align(
    alignment: pw.Alignment.centerRight,
    child: pw.Table(
      defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
      columnWidths: const {
        0: pw.IntrinsicColumnWidth(),
        1: pw.IntrinsicColumnWidth(),
      },
      children: [
        for (final (k, v) in rows) row(k, v),
        row(last.$1, last.$2, big: true),
      ],
    ),
  );
}
