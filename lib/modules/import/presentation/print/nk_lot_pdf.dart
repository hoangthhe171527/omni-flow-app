import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../../design/print/print_paper.dart';
import '../../../../design/tokens/omni_print_type.dart';
import '../../../inventory/domain/kho_lot_models.dart';
import '../../domain/nk_format.dart';
import '../../domain/nk_lot_ops.dart';

/// Dựng bản in của lô khổ A4 dọc (web `LotPrintDialog`): tiêu đề, dòng "NCC ·
/// invoice · nhận ngày", bảng STT · Loại hàng · Hãng · Model · Serial · Màu
/// sắc (+ Kết quả ở Biên bản kiểm đếm), dòng tổng "Nhận x / y cây · báo thiếu
/// z" và hai chỗ ký "Người kiểm đếm" · "Thủ kho". Hàm thuần.
Future<Uint8List> buildNkLotPdf(
  KhoLot lot,
  NkPrintMode mode, {
  required String Function(String kindId) kindName,
  required PrintFonts fonts,
  bool compress = true,
}) {
  final title = nkPrintTitle(lot, mode);
  final doc = pw.Document(compress: compress, title: title, theme: fonts.theme);
  final table = nkPrintTable(lot, mode, kindName);
  final head = pw.TextStyle(
    fontSize: OmniPrintType.a4Muted,
    fontWeight: pw.FontWeight.bold,
    color: PrintPaper.ink,
  );
  final cell = pw.TextStyle(
    fontSize: OmniPrintType.a4Muted,
    color: PrintPaper.ink,
  );
  pw.Widget pad(Object? t, pw.TextStyle st) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
    child: pw.Text('${t ?? ''}', style: st),
  );
  final strong = pw.BorderSide(color: PrintPaper.ink, width: .8);
  final thin = pw.BorderSide(color: PrintPaper.line, width: .6);
  final count = mode == NkPrintMode.count;
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4.copyWith(
        marginLeft: 16 * PdfPageFormat.mm,
        marginRight: 16 * PdfPageFormat.mm,
        marginTop: 14 * PdfPageFormat.mm,
        marginBottom: 14 * PdfPageFormat.mm,
      ),
      build: (_) => [
        pw.Center(
          child: pw.Text(
            title.toUpperCase(),
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              fontSize: OmniPrintType.a4Title,
              color: PrintPaper.ink,
            ),
          ),
        ),
        pw.SizedBox(height: 3),
        pw.Center(
          child: pw.Text(
            nkPrintMeta(lot, (d) => d == null ? '—' : NkFormat.date(d)),
            style: pw.TextStyle(
              fontSize: OmniPrintType.a4Muted,
              color: PrintPaper.muted,
            ),
          ),
        ),
        pw.SizedBox(height: 12),
        pw.Table(
          border: pw.TableBorder(
            top: strong,
            bottom: strong,
            horizontalInside: thin,
          ),
          columnWidths: {
            0: const pw.FixedColumnWidth(28),
            1: const pw.FlexColumnWidth(1.4),
            2: const pw.FlexColumnWidth(1.1),
            3: const pw.FlexColumnWidth(1.4),
            4: const pw.FlexColumnWidth(1.3),
            5: const pw.FlexColumnWidth(.9),
            if (count) 6: const pw.FlexColumnWidth(2),
          },
          children: [
            for (final (n, row) in table.indexed)
              pw.TableRow(
                decoration: n == 0
                    ? pw.BoxDecoration(border: pw.Border(bottom: strong))
                    : null,
                children: [for (final c in row) pad(c, n == 0 ? head : cell)],
              ),
          ],
        ),
        if (count) ...[
          pw.SizedBox(height: 10),
          pw.Text(nkPrintSum(lot), style: head),
          pw.SizedBox(height: 22),
          printSignatures(
            const ['Người kiểm đếm', 'Thủ kho'],
            hint: '(Ký, ghi rõ họ tên)',
            nameSize: OmniPrintType.a4Body,
            hintSize: OmniPrintType.a4Note,
            space: 68,
          ),
        ],
      ],
      footer: (ctx) => printPageNumber(ctx, size: OmniPrintType.a4Note),
    ),
  );
  return doc.save();
}
