import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';

import '../../../../core/print/company_brand.dart';
import '../../../../design/components/components.dart';
import '../../../../design/print/print_paper.dart';
import '../../domain/order_slip.dart';
import 'order_slip_pdf.dart';

/// Mở màn xem trước phiếu (đẩy từ "…" › In / chia sẻ).
Future<void> openOrderPrint(BuildContext context, OrderSlip slip) =>
    Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => OrderPrintPage(slip: slip)));

/// In / chia sẻ đơn (treo D #47–#48, artifact › App › In / chia sẻ): xem
/// trước phiếu A5 trên nền giấy trắng (cả Sáng / Tối) bằng [OmniPrintPage]
/// dùng chung. Đầu phiếu: logo + địa chỉ · SĐT công ty (#49) — chưa có / API
/// cũ thì tên công ty + ô chữ cái.
class OrderPrintPage extends ConsumerWidget {
  const OrderPrintPage({super.key, required this.slip});

  final OrderSlip slip;

  @override
  Widget build(BuildContext context, WidgetRef ref) => OmniPrintPage(
    keyPrefix: 'order-print',
    title: 'Phiếu đơn hàng',
    subtitle: '${slip.code} · A5',
    fileName: slip.fileName,
    jobName: 'Phiếu đơn hàng ${slip.code}',
    format: PdfPageFormat.a5,
    build: () async {
      final (brand, fonts) = await (
        readCompanyBrand(ref),
        PrintFonts.load(),
      ).wait;
      return buildOrderSlipPdf(slip.branded(brand), fonts: fonts);
    },
  );
}
