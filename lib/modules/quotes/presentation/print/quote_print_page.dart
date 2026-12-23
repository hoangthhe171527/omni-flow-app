import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../../core/domain/item_specs.dart';
import '../../../../core/print/company_brand.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../../design/print/print_paper.dart';
import '../../../../design/print/print_slip.dart';
import '../../../../design/tokens/omni_print_type.dart';
import '../../domain/quote.dart';
import '../widgets/quote_ui.dart';

/// Bản in báo giá gửi khách (khổ A5, cùng khuôn phiếu đơn hàng). [onShared]
/// gọi sau khi chia sẻ xong.
Future<void> openQuotePrint(
  BuildContext context,
  Quote quote, {
  required String company,
  String? phone,
  String? address,
  String? taxCode,
  VoidCallback? onShared,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => Consumer(
      builder: (context, ref, _) => OmniPrintPage(
        keyPrefix: 'quote-print',
        title: 'Báo giá',
        subtitle: '${quote.no} · A5',
        fileName: '${quote.no.replaceAll(RegExp('[^A-Za-z0-9_-]+'), '_')}.pdf',
        jobName: 'Báo giá ${quote.no}',
        format: PdfPageFormat.a5,
        onShared: onShared,
        build: () async {
          final (brand, fonts) = await (
            readCompanyBrand(ref),
            PrintFonts.load(),
          ).wait;
          return buildQuotePdf(
            quote,
            brand: brand,
            company: company,
            phone: phone,
            address: address,
            taxCode: taxCode,
            fonts: fonts,
          );
        },
      ),
    ),
  ),
);

/// Dựng bản in. Hàm thuần; logo hỏng thì dựng lại bằng ô chữ cái.
Future<Uint8List> buildQuotePdf(
  Quote quote, {
  required CompanyBrand brand,
  required String company,
  required PrintFonts fonts,
  String? phone,
  String? address,
  String? taxCode,
  bool compress = true,
}) {
  Future<Uint8List> build(Uint8List? logo) {
    final name = brand.profile?.name ?? company.trim();
    final shown = name.isEmpty ? 'Viomni' : name;
    final doc = pw.Document(
      compress: compress,
      title: 'Báo giá ${quote.no}',
      author: shown,
      theme: fonts.theme,
    );
    final until = quote.validUntil;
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
            company: shown,
            companyLine: brand.profile?.slipLine,
            logo: logo,
            initial: shown.substring(0, 1).toUpperCase(),
            title: 'BÁO GIÁ',
            codeLabel: 'Số',
            code: quote.no,
            note: 'Ngày ${Formatters.date(quote.createdAt)}',
          ),
          pw.SizedBox(height: 10),
          printSlipParty([
            ('Khách', quote.customerName.isEmpty ? '—' : quote.customerName),
            if (phone != null && phone.isNotEmpty) ('SĐT', phone),
            if (address != null && address.isNotEmpty) ('Địa chỉ', address),
            if (taxCode != null && taxCode.isNotEmpty) ('Mã số thuế', taxCode),
          ]),
          pw.SizedBox(height: 10),
          if (quote.lines.isEmpty)
            pw.Text(quote.title ?? '')
          else
            _table(quote.lines),
          pw.SizedBox(height: 8),
          printSlipTotals(
            [
              if (quote.vatAmount > 0) ...[
                ('Tiền hàng', QuoteUi.vnd(quote.goods)),
                ('VAT', QuoteUi.vnd(quote.vatAmount)),
              ],
            ],
            ('Tổng thanh toán', QuoteUi.vnd(quote.total)),
          ),
          if (quote.note case final note? when note.isNotEmpty) ...[
            pw.SizedBox(height: 10),
            pw.Text(
              note,
              style: const pw.TextStyle(fontSize: OmniPrintType.cell),
            ),
          ],
          if (until != null) ...[
            pw.SizedBox(height: 10),
            pw.Text(
              'Báo giá có giá trị đến ${Formatters.date(until)}.',
              style: pw.TextStyle(
                fontSize: OmniPrintType.cell,
                color: PrintPaper.muted,
              ),
            ),
          ],
        ],
        footer: printPageNumber,
      ),
    );
    return doc.save();
  }

  return printWithLogoFallback(
    hasLogo: brand.logo != null,
    build: () => build(brand.logo),
    withoutLogo: () => build(null),
  );
}

pw.Widget _table(List<QuoteLine> lines) {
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
    columnWidths: const {
      0: pw.FlexColumnWidth(),
      1: pw.FixedColumnWidth(26),
      2: pw.FixedColumnWidth(62),
      3: pw.FixedColumnWidth(66),
    },
    children: [
      pw.TableRow(
        decoration: pw.BoxDecoration(color: PrintPaper.fill),
        children: [
          pad(pw.Text('Hàng', style: head)),
          pad(pw.Text('SL', style: head), right: true),
          pad(pw.Text('Đơn giá', style: head), right: true),
          pad(pw.Text('Thành tiền', style: head), right: true),
        ],
      ),
      for (final l in lines)
        pw.TableRow(
          children: [
            pad(
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    itemPrintName(l.name, l.specs),
                    style: cell.copyWith(fontWeight: pw.FontWeight.bold),
                  ),
                  if (l.serial case final s?)
                    pw.Text(
                      'Serial $s',
                      style: pw.TextStyle(
                        fontSize: OmniPrintType.detail,
                        color: PrintPaper.muted,
                      ),
                    ),
                ],
              ),
            ),
            pad(pw.Text('${l.qty}', style: cell), right: true),
            pad(
              pw.Text(Formatters.number(l.unitPrice), style: cell),
              right: true,
            ),
            pad(pw.Text(Formatters.number(l.amount), style: cell), right: true),
          ],
        ),
    ],
  );
}
