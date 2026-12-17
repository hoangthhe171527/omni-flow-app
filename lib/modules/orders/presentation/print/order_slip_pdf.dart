import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../../design/print/print_paper.dart';
import '../../../../design/print/print_slip.dart';
import '../../../../design/tokens/omni_print_type.dart';
import '../../domain/order_slip.dart';

/// Dựng PHIẾU ĐƠN HÀNG khổ A5 dọc (treo D #47–#49). Hàm thuần: không gọi
/// plugin in — màn xem trước / chia sẻ / in dùng byte trả về. Logo hỏng (định
/// dạng lạ, byte cụt) không làm hỏng phiếu: dựng lại bằng ô chữ cái.
Future<Uint8List> buildOrderSlipPdf(
  OrderSlip slip, {
  required PrintFonts fonts,
  bool compress = true,
}) => printWithLogoFallback(
  hasLogo: slip.logo != null,
  build: () => _build(slip, fonts, compress),
  withoutLogo: () => _build(slip.withoutLogo(), fonts, compress),
);

Future<Uint8List> _build(OrderSlip slip, PrintFonts fonts, bool compress) {
  final doc = pw.Document(
    compress: compress,
    title: 'Phiếu đơn hàng ${slip.code}',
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
          title: 'PHIẾU ĐƠN HÀNG',
          codeLabel: 'Mã',
          code: slip.code,
          note: 'Ngày ${OrderSlip.dmy(slip.date)} · ${slip.stage}',
        ),
        pw.SizedBox(height: 10),
        printSlipParty([
          ('Khách', slip.customerName),
          if (slip.customerPhone case final phone?) ('SĐT', phone),
        ]),
        pw.SizedBox(height: 10),
        _table(slip),
        pw.SizedBox(height: 8),
        printSlipTotals(
          [
            ('Tổng', OrderSlip.vnd(slip.total)),
            ('Đã thu', OrderSlip.vnd(slip.paid)),
          ],
          ('Còn phải thu', OrderSlip.vnd(slip.remaining)),
        ),
        pw.SizedBox(height: 22),
        _signatures(),
      ],
      footer: printPageNumber,
    ),
  );
  return doc.save();
}

pw.Widget _table(OrderSlip s) {
  final priced = s.priced;
  final head = pw.TextStyle(
    fontSize: OmniPrintType.detail,
    fontWeight: pw.FontWeight.bold,
    color: PrintPaper.muted,
  );
  final cell = pw.TextStyle(
    fontSize: OmniPrintType.cell,
    color: PrintPaper.ink,
  );
  pw.Widget pad(pw.Widget c, {bool right = false}) => pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
    alignment: right ? pw.Alignment.topRight : pw.Alignment.topLeft,
    child: c,
  );
  return pw.Table(
    border: pw.TableBorder(
      horizontalInside: pw.BorderSide(color: PrintPaper.line, width: .6),
      bottom: pw.BorderSide(color: PrintPaper.line, width: .6),
    ),
    columnWidths: {
      0: const pw.FixedColumnWidth(16),
      1: const pw.FlexColumnWidth(),
      2: const pw.FixedColumnWidth(26),
      if (priced) 3: const pw.FixedColumnWidth(70),
    },
    children: [
      pw.TableRow(
        decoration: pw.BoxDecoration(color: PrintPaper.fill),
        children: [
          pad(pw.Text('#', style: head)),
          pad(pw.Text('Hàng', style: head)),
          pad(pw.Text('SL', style: head), right: true),
          if (priced) pad(pw.Text('Thành tiền', style: head), right: true),
        ],
      ),
      for (final (i, l) in s.lines.indexed)
        pw.TableRow(
          children: [
            pad(pw.Text('${i + 1}', style: cell)),
            pad(
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    l.name,
                    style: cell.copyWith(fontWeight: pw.FontWeight.bold),
                  ),
                  if (l.detail case final d? when d.isNotEmpty)
                    pw.Text(
                      d,
                      style: pw.TextStyle(
                        fontSize: OmniPrintType.detail,
                        color: PrintPaper.muted,
                      ),
                    ),
                ],
              ),
            ),
            pad(pw.Text(OrderSlip.qty(l.qty), style: cell), right: true),
            if (priced)
              pad(
                pw.Text(OrderSlip.number(l.amount ?? 0), style: cell),
                right: true,
              ),
          ],
        ),
    ],
  );
}

pw.Widget _signatures() =>
    printSignatures(const ['Người lập', 'Kế toán', 'Khách hàng']);
