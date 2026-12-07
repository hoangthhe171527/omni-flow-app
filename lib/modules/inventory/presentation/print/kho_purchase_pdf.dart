import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../../design/print/print_paper.dart';
import '../../../../design/tokens/omni_print_type.dart';
import '../../domain/inventory_format.dart';
import '../../domain/kho_inbound.dart';

/// Bên mua (công ty) in trên giấy.
typedef KhoPaperBuyer = ({String name, String address, String phone});

/// Dựng "GIẤY MUA BÁN, GIAO NHẬN HÀNG HOÁ" khổ A4 của phiếu thu mua (web
/// `PurchasePaperDialog`, K-26): quốc hiệu, tiêu đề + ngày + số, Bên bán
/// (khách), Bên mua (công ty), bảng STT · Tên hàng · Serial · Giá mua + Cộng,
/// ba điều khoản, ô ký hai bên. Hàm thuần — màn xem trước / in / chia sẻ dùng
/// byte trả về.
Future<Uint8List> buildKhoPurchasePaperPdf(
  KhoPurchase p, {
  required KhoPaperBuyer buyer,
  required PrintFonts fonts,
  bool compress = true,
}) {
  final doc = pw.Document(
    compress: compress,
    title: 'Giấy mua bán ${p.code}',
    author: buyer.name,
    theme: fonts.theme,
  );
  final ymd = p.date.length >= 10 ? p.date : '0000-00-00';
  final total =
      p.totals?.total ?? p.lines.fold<int>(0, (a, l) => a + (l.price ?? 0));
  final seller = p.seller ?? const KhoSeller();
  final body = pw.TextStyle(
    fontSize: OmniPrintType.a4Body,
    color: PrintPaper.ink,
  );
  final muted = pw.TextStyle(
    fontSize: OmniPrintType.a4Body,
    color: PrintPaper.muted,
  );
  final bold = body.copyWith(fontWeight: pw.FontWeight.bold);

  pw.Widget party(String head, List<(String, String)> rows) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Text(head, style: bold),
      pw.Table(
        columnWidths: const {
          0: pw.FixedColumnWidth(98),
          1: pw.FlexColumnWidth(),
        },
        children: [
          for (final (k, v) in rows)
            pw.TableRow(
              children: [
                pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(vertical: 2),
                  child: pw.Text(k, style: muted),
                ),
                pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(vertical: 2),
                  child: pw.Text(
                    v.trim().isEmpty ? '………………………………' : v,
                    style: body,
                  ),
                ),
              ],
            ),
        ],
      ),
    ],
  );

  pw.Widget pad(String t, pw.TextStyle st, {bool right = false}) =>
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
        alignment: right ? pw.Alignment.topRight : pw.Alignment.topLeft,
        child: pw.Text(t, style: st),
      );
  final strong = pw.BorderSide(color: PrintPaper.ink, width: .8);
  final thin = pw.BorderSide(color: PrintPaper.line, width: .6);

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
          child: pw.Column(
            children: [
              pw.Text('CỘNG HOÀ XÃ HỘI CHỦ NGHĨA VIỆT NAM', style: bold),
              pw.Text('Độc lập – Tự do – Hạnh phúc', style: bold),
              pw.SizedBox(height: 18),
              pw.Text(
                'GIẤY MUA BÁN, GIAO NHẬN HÀNG HOÁ',
                style: pw.TextStyle(
                  fontSize: OmniPrintType.a4Title,
                  fontWeight: pw.FontWeight.bold,
                  color: PrintPaper.ink,
                ),
              ),
              pw.SizedBox(height: 3),
              pw.Text(
                'Ngày ${ymd.substring(8, 10)} tháng ${ymd.substring(5, 7)} '
                'năm ${ymd.substring(0, 4)} · Số: ${p.code}',
                style: muted,
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 12),
        party('Bên bán', [
          ('Họ tên / Đơn vị', seller.name),
          ('Điện thoại', seller.phone),
          ('CCCD', seller.idLine),
          ('Địa chỉ', seller.addr),
        ]),
        pw.SizedBox(height: 10),
        party('Bên mua', [
          ('Họ tên / Đơn vị', buyer.name),
          ('Địa chỉ', buyer.address),
          ('Điện thoại', buyer.phone),
        ]),
        pw.SizedBox(height: 10),
        pw.Text(
          'Hai bên thống nhất mua bán và giao nhận hàng hoá sau:',
          style: body,
        ),
        pw.SizedBox(height: 6),
        pw.Table(
          border: pw.TableBorder(
            top: strong,
            horizontalInside: thin,
            bottom: strong,
          ),
          columnWidths: const {
            0: pw.FixedColumnWidth(36),
            1: pw.FlexColumnWidth(2.6),
            2: pw.FlexColumnWidth(1.4),
            3: pw.FixedColumnWidth(96),
          },
          children: [
            pw.TableRow(
              decoration: pw.BoxDecoration(border: pw.Border(bottom: strong)),
              children: [
                pad('STT', bold),
                pad('Tên hàng', bold),
                pad('Serial', bold),
                pad('Giá mua (đ)', bold, right: true),
              ],
            ),
            for (final (i, l) in p.lines.indexed)
              pw.TableRow(
                children: [
                  pad('${i + 1}', body),
                  pad(l.name, body),
                  pad(l.serial, body),
                  pad(InventoryFormat.number(l.price ?? 0), body, right: true),
                ],
              ),
            pw.TableRow(
              children: [
                pad('Cộng', bold),
                pad('', body),
                pad('', body),
                pad(InventoryFormat.number(total), bold, right: true),
              ],
            ),
          ],
        ),
        pw.SizedBox(height: 12),
        for (final (i, term) in [
          'Bên bán cam kết hàng hoá trên thuộc quyền sở hữu hợp pháp của mình, '
              'không tranh chấp, không cầm cố.',
          'Bên mua thanh toán cho bên bán tổng số tiền '
              '${InventoryFormat.number(total)} đ theo thoả thuận của hai bên.',
          'Bên mua đã nhận đủ hàng đúng tình trạng như trên. Giấy lập thành '
              'hai bản, mỗi bên giữ một bản.',
        ].indexed)
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 3),
            child: pw.Text('${i + 1}. $term', style: body),
          ),
        pw.SizedBox(height: 22),
        printSignatures(
          const ['Bên bán', 'Bên mua'],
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
