import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../../design/tokens/omni_print_type.dart';
import '../../domain/order_slip.dart';

/// Phông của phiếu: Be Vietnam Pro đóng gói sẵn trong app (đủ dấu tiếng Việt,
/// không tải lúc chạy — xưởng hay mất sóng).
class OrderSlipFonts {
  const OrderSlipFonts({required this.base, required this.bold});

  final pw.Font base;
  final pw.Font bold;

  static OrderSlipFonts? _cache;

  static Future<OrderSlipFonts> load() async {
    if (_cache case final c?) return c;
    final (regular, semi) = await (
      rootBundle.load('assets/fonts/BeVietnamPro-Regular.ttf'),
      rootBundle.load('assets/fonts/BeVietnamPro-SemiBold.ttf'),
    ).wait;
    return _cache = OrderSlipFonts(
      base: pw.Font.ttf(regular),
      bold: pw.Font.ttf(semi),
    );
  }
}

/// Màu giấy: phiếu in luôn nền trắng chữ đen ở cả Sáng / Tối (artifact
/// `--paper-*`), không theo theme của app.
abstract final class _Paper {
  static final ink = PdfColor.fromHex('#111827');
  static final muted = PdfColor.fromHex('#4B5563');
  static final line = PdfColor.fromHex('#D1D5DB');
  static final fill = PdfColor.fromHex('#F3F4F6');
  static final brand = PdfColor.fromHex('#1D5FD1');
}

/// Dựng PHIẾU ĐƠN HÀNG khổ A5 dọc (treo D #47–#49). Hàm thuần: không gọi
/// plugin in — màn xem trước / chia sẻ / in dùng byte trả về. Logo hỏng (định
/// dạng lạ, byte cụt) không làm hỏng phiếu: dựng lại bằng ô chữ cái.
Future<Uint8List> buildOrderSlipPdf(
  OrderSlip slip, {
  required OrderSlipFonts fonts,
  bool compress = true,
}) async {
  if (slip.logo == null) return _build(slip, fonts, compress);
  try {
    return await _build(slip, fonts, compress);
  } catch (_) {
    return _build(slip.withoutLogo(), fonts, compress);
  }
}

Future<Uint8List> _build(OrderSlip slip, OrderSlipFonts fonts, bool compress) {
  final doc = pw.Document(
    compress: compress,
    title: 'Phiếu đơn hàng ${slip.code}',
    author: slip.company,
    theme: pw.ThemeData.withFont(base: fonts.base, bold: fonts.bold),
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
        _header(slip),
        pw.SizedBox(height: 10),
        _customer(slip),
        pw.SizedBox(height: 10),
        _table(slip),
        pw.SizedBox(height: 8),
        _totals(slip),
        pw.SizedBox(height: 22),
        _signatures(),
      ],
      footer: (ctx) => ctx.pagesCount < 2
          ? pw.SizedBox()
          : pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.Text(
                'Trang ${ctx.pageNumber}/${ctx.pagesCount}',
                style: pw.TextStyle(
                  fontSize: OmniPrintType.note,
                  color: _Paper.muted,
                ),
              ),
            ),
    ),
  );
  return doc.save();
}

pw.Widget _header(OrderSlip s) => pw.Container(
  padding: const pw.EdgeInsets.only(bottom: 8),
  decoration: pw.BoxDecoration(
    border: pw.Border(bottom: pw.BorderSide(color: _Paper.ink, width: 1)),
  ),
  child: pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Expanded(
        child: pw.Row(
          children: [
            _logo(s),
            pw.SizedBox(width: 7),
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    s.company.toUpperCase(),
                    style: pw.TextStyle(
                      fontWeight: pw.FontWeight.bold,
                      fontSize: OmniPrintType.company,
                      color: _Paper.ink,
                    ),
                  ),
                  if (s.companyLine case final line?) ...[
                    pw.SizedBox(height: 1.5),
                    pw.Text(
                      line,
                      style: pw.TextStyle(
                        fontSize: OmniPrintType.note,
                        color: _Paper.muted,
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
            'PHIẾU ĐƠN HÀNG',
            style: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              fontSize: OmniPrintType.title,
              color: _Paper.ink,
            ),
          ),
          pw.SizedBox(height: 2),
          pw.RichText(
            text: pw.TextSpan(
              style: pw.TextStyle(
                fontSize: OmniPrintType.label,
                color: _Paper.muted,
              ),
              children: [
                const pw.TextSpan(text: 'Mã '),
                pw.TextSpan(
                  text: s.code,
                  style: pw.TextStyle(
                    fontWeight: pw.FontWeight.bold,
                    color: _Paper.ink,
                  ),
                ),
              ],
            ),
          ),
          pw.Text(
            'Ngày ${OrderSlip.dmy(s.date)} · ${s.stage}',
            style: pw.TextStyle(
              fontSize: OmniPrintType.label,
              color: _Paper.muted,
            ),
          ),
        ],
      ),
    ],
  ),
);

/// Logo công ty (cao 28 pt, rộng tới 64 pt — logo ngang không bị bóp); chưa
/// có hoặc không đọc được ảnh thì ô chữ cái màu thương hiệu.
pw.Widget _logo(OrderSlip s) {
  if (s.logo case final bytes?) {
    try {
      return pw.ConstrainedBox(
        constraints: const pw.BoxConstraints(maxWidth: 64, maxHeight: 28),
        child: pw.Image(pw.MemoryImage(bytes), fit: pw.BoxFit.contain),
      );
    } catch (_) {
      // Định dạng lạ (SVG…): rơi về chữ cái.
    }
  }
  return pw.Container(
    width: 24,
    height: 24,
    alignment: pw.Alignment.center,
    decoration: pw.BoxDecoration(
      color: _Paper.brand,
      borderRadius: pw.BorderRadius.circular(5),
    ),
    child: pw.Text(
      s.initial,
      style: pw.TextStyle(
        color: PdfColors.white,
        fontWeight: pw.FontWeight.bold,
        fontSize: OmniPrintType.heading,
      ),
    ),
  );
}

pw.Widget _customer(OrderSlip s) {
  pw.Widget label(String t) => pw.Padding(
    padding: const pw.EdgeInsets.only(right: 8, bottom: 3),
    child: pw.Text(
      t,
      style: pw.TextStyle(fontSize: OmniPrintType.label, color: _Paper.muted),
    ),
  );
  pw.Widget value(String t) => pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 3),
    child: pw.Text(
      t,
      style: pw.TextStyle(
        fontSize: OmniPrintType.value,
        fontWeight: pw.FontWeight.bold,
        color: _Paper.ink,
      ),
    ),
  );
  return pw.Table(
    columnWidths: const {0: pw.IntrinsicColumnWidth(), 1: pw.FlexColumnWidth()},
    children: [
      pw.TableRow(children: [label('Khách'), value(s.customerName)]),
      if (s.customerPhone case final phone?)
        pw.TableRow(children: [label('SĐT'), value(phone)]),
    ],
  );
}

pw.Widget _table(OrderSlip s) {
  final priced = s.priced;
  final head = pw.TextStyle(
    fontSize: OmniPrintType.detail,
    fontWeight: pw.FontWeight.bold,
    color: _Paper.muted,
  );
  final cell = pw.TextStyle(fontSize: OmniPrintType.cell, color: _Paper.ink);
  pw.Widget pad(pw.Widget c, {bool right = false}) => pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
    alignment: right ? pw.Alignment.topRight : pw.Alignment.topLeft,
    child: c,
  );
  return pw.Table(
    border: pw.TableBorder(
      horizontalInside: pw.BorderSide(color: _Paper.line, width: .6),
      bottom: pw.BorderSide(color: _Paper.line, width: .6),
    ),
    columnWidths: {
      0: const pw.FixedColumnWidth(16),
      1: const pw.FlexColumnWidth(),
      2: const pw.FixedColumnWidth(26),
      if (priced) 3: const pw.FixedColumnWidth(70),
    },
    children: [
      pw.TableRow(
        decoration: pw.BoxDecoration(color: _Paper.fill),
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
                        color: _Paper.muted,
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

pw.Widget _totals(OrderSlip s) {
  pw.TableRow row(String k, String v, {bool big = false}) => pw.TableRow(
    children: [
      pw.Padding(
        padding: const pw.EdgeInsets.only(right: 12, top: 2, bottom: 2),
        child: pw.Text(
          k,
          style: pw.TextStyle(
            fontSize: big ? OmniPrintType.value : OmniPrintType.cell,
            color: big ? _Paper.ink : _Paper.muted,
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
            color: _Paper.ink,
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
        row('Tổng', OrderSlip.vnd(s.total)),
        row('Đã thu', OrderSlip.vnd(s.paid)),
        row('Còn phải thu', OrderSlip.vnd(s.remaining), big: true),
      ],
    ),
  );
}

pw.Widget _signatures() {
  pw.Widget one(String who) => pw.Expanded(
    child: pw.Column(
      children: [
        pw.Text(
          who,
          style: pw.TextStyle(
            fontSize: OmniPrintType.cell,
            fontWeight: pw.FontWeight.bold,
            color: _Paper.ink,
          ),
        ),
        pw.SizedBox(height: 2),
        pw.Text(
          '(ký, ghi rõ họ tên)',
          style: pw.TextStyle(
            fontSize: OmniPrintType.note,
            color: _Paper.muted,
          ),
        ),
        pw.SizedBox(height: 44),
      ],
    ),
  );
  return pw.Row(
    children: [one('Người lập'), one('Kế toán'), one('Khách hàng')],
  );
}
