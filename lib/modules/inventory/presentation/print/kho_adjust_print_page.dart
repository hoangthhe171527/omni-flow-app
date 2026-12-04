import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';

import '../../../../core/print/company_brand.dart';
import '../../../../design/components/components.dart';
import '../../../../design/print/print_paper.dart';
import '../../domain/kho_adjust_slip.dart';
import 'kho_adjust_pdf.dart';

/// Mở màn xem trước phiếu điều chỉnh (nút "In phiếu" ở chi tiết phiếu).
Future<void> openKhoAdjustPrint(BuildContext context, KhoAdjustSlip slip) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => KhoAdjustPrintPage(slip: slip)),
    );

/// In / chia sẻ phiếu điều chỉnh (Đợt 4 KH-33, artifact app-0412 › Phiếu ĐC:
/// "dùng lại màn In / chia sẻ của Đơn hàng"): xem trước A4 trên giấy trắng,
/// khay đáy Chia sẻ PDF · In. Nội dung theo web `AdjustPrintDialog`.
class KhoAdjustPrintPage extends ConsumerWidget {
  const KhoAdjustPrintPage({super.key, required this.slip});

  final KhoAdjustSlip slip;

  @override
  Widget build(BuildContext context, WidgetRef ref) => OmniPrintPage(
    keyPrefix: 'kho-adjust-print',
    title: slip.liquidated ? 'Biên bản thanh lý' : 'Phiếu điều chỉnh',
    subtitle: '${slip.code} · A4',
    fileName: slip.fileName,
    jobName: '${slip.title} ${slip.code}',
    format: PdfPageFormat.a4,
    build: () async {
      final (brand, fonts) = await (
        readCompanyBrand(ref),
        PrintFonts.load(),
      ).wait;
      return buildKhoAdjustPdf(slip.branded(brand), fonts: fonts);
    },
  );
}
