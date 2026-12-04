import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../tokens/omni_print_type.dart';

/// Mẩu dùng chung của mọi phiếu in PDF (đơn hàng, phiếu điều chỉnh kho…):
/// phông, màu giấy, ô logo, hàng chữ ký, số trang. Nội dung từng phiếu nằm ở
/// module của nó; ở đây chỉ là "giấy và mực".

/// Phông của phiếu: Be Vietnam Pro đóng gói sẵn trong app (đủ dấu tiếng Việt,
/// không tải lúc chạy — xưởng hay mất sóng).
class PrintFonts {
  const PrintFonts({required this.base, required this.bold});

  final pw.Font base;
  final pw.Font bold;

  static PrintFonts? _cache;

  static Future<PrintFonts> load() async {
    if (_cache case final c?) return c;
    final (regular, semi) = await (
      rootBundle.load('assets/fonts/BeVietnamPro-Regular.ttf'),
      rootBundle.load('assets/fonts/BeVietnamPro-SemiBold.ttf'),
    ).wait;
    return _cache = PrintFonts(
      base: pw.Font.ttf(regular),
      bold: pw.Font.ttf(semi),
    );
  }

  pw.ThemeData get theme => pw.ThemeData.withFont(base: base, bold: bold);
}

/// Màu giấy: phiếu in luôn nền trắng chữ đen ở cả Sáng / Tối (artifact
/// `--paper-*`), không theo theme của app.
abstract final class PrintPaper {
  static final ink = PdfColor.fromHex('#111827');
  static final muted = PdfColor.fromHex('#4B5563');
  static final line = PdfColor.fromHex('#D1D5DB');
  static final fill = PdfColor.fromHex('#F3F4F6');
  static final brand = PdfColor.fromHex('#1D5FD1');
}

/// Logo công ty (cao 28 pt, rộng tới 64 pt — logo ngang không bị bóp); chưa
/// có hoặc không đọc được ảnh thì ô chữ cái màu thương hiệu.
pw.Widget printLogo(Uint8List? logo, String initial) {
  if (logo case final bytes?) {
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
      color: PrintPaper.brand,
      borderRadius: pw.BorderRadius.circular(5),
    ),
    child: pw.Text(
      initial,
      style: pw.TextStyle(
        color: PdfColors.white,
        fontWeight: pw.FontWeight.bold,
        fontSize: OmniPrintType.heading,
      ),
    ),
  );
}

/// Chữ cái đầu tên công ty cho ô logo khi chưa có logo.
String printInitial(String company) {
  final t = company.trim();
  return t.isEmpty ? 'V' : t.substring(0, 1).toUpperCase();
}

/// Hàng chữ ký chia đều: tên người ký đậm, dòng "(ký, ghi rõ họ tên)", chừa
/// [space] pt để ký.
pw.Widget printSignatures(
  List<String> who, {
  String hint = '(ký, ghi rõ họ tên)',
  double nameSize = OmniPrintType.cell,
  double hintSize = OmniPrintType.note,
  double space = 44,
}) {
  pw.Widget one(String name) => pw.Expanded(
    child: pw.Column(
      children: [
        pw.Text(
          name,
          style: pw.TextStyle(
            fontSize: nameSize,
            fontWeight: pw.FontWeight.bold,
            color: PrintPaper.ink,
          ),
        ),
        pw.SizedBox(height: 2),
        pw.Text(
          hint,
          style: pw.TextStyle(fontSize: hintSize, color: PrintPaper.muted),
        ),
        pw.SizedBox(height: space),
      ],
    ),
  );
  return pw.Row(children: [for (final w in who) one(w)]);
}

/// Chân trang: "Trang n/N" khi phiếu dài hơn một trang.
pw.Widget printPageNumber(pw.Context ctx, {double size = OmniPrintType.note}) =>
    ctx.pagesCount < 2
    ? pw.SizedBox()
    : pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          'Trang ${ctx.pageNumber}/${ctx.pagesCount}',
          style: pw.TextStyle(fontSize: size, color: PrintPaper.muted),
        ),
      );

/// Dựng phiếu có logo; ảnh hỏng (định dạng lạ, byte cụt) không làm hỏng
/// phiếu — dựng lại bằng [withoutLogo] (ô chữ cái).
Future<Uint8List> printWithLogoFallback({
  required bool hasLogo,
  required Future<Uint8List> Function() build,
  required Future<Uint8List> Function() withoutLogo,
}) async {
  if (!hasLogo) return build();
  try {
    return await build();
  } catch (_) {
    return withoutLogo();
  }
}
