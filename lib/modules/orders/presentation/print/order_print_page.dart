import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';

import '../../../../core/print/company_brand.dart';
import '../../../../design/components/components.dart';
import '../../../../design/print/print_paper.dart';
import '../../../../security/session/session_controller.dart';
import '../../../customers/customers.dart';
import '../../application/orders_providers.dart';
import '../../domain/order_doc.dart';
import '../../domain/order_prints.dart';
import '../../domain/order_units.dart';
import 'order_doc_pdf.dart';

/// Mở màn xem trước một chứng từ của đơn; [batchNo] = phiếu xuất kho của một
/// đợt.
Future<void> openOrderPrint(
  BuildContext context, {
  required String orderId,
  required OrderUnits order,
  required OrderDocType type,
  int? batchNo,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => OrderPrintPage(
      orderId: orderId,
      order: order,
      type: type,
      batchNo: batchNo,
    ),
  ),
);

/// In / chia sẻ một chứng từ (Bản Chính đợt 3): xem trước tờ A5 trên nền giấy
/// trắng bằng [OmniPrintPage] dùng chung. Chỉ lượt In được đếm; đếm hỏng
/// không chặn việc in.
class OrderPrintPage extends ConsumerWidget {
  const OrderPrintPage({
    super.key,
    required this.orderId,
    required this.order,
    required this.type,
    this.batchNo,
  });

  final String orderId;
  final OrderUnits order;
  final OrderDocType type;
  final int? batchNo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = OrderDoc.of(
      order,
      type,
      company: ref.read(sessionProvider).tenant?.name ?? '',
      batchNo: batchNo,
    );
    final code = doc.code;
    return OmniPrintPage(
      keyPrefix: 'order-print',
      title: type.label,
      subtitle: '$code · A5',
      fileName:
          '${'${type.label}-$code'.replaceAll(RegExp(r'[^\p{L}\p{N}_-]+', unicode: true), '_')}.pdf',
      jobName: '${type.label} $code',
      format: PdfPageFormat.a5,
      onPrinted: () => countOrderPrint(ref, orderId, type),
      build: () async {
        final (brand, fonts, customer) = await (
          readCompanyBrand(ref),
          PrintFonts.load(),
          type == OrderDocType.warranty
              ? Future<OrderDocCustomer?>.value()
              : _customer(ref, order.customerId),
        ).wait;
        return buildOrderDocPdf(
          OrderDoc.of(
            order,
            type,
            company: doc.company,
            customer: customer,
            batchNo: batchNo,
          ).branded(brand),
          fonts: fonts,
        );
      },
    );
  }

  /// Địa chỉ, mã số thuế của khách; người in không đọc được khách (hoặc mạng
  /// chậm) thì phiếu bỏ hai dòng đó.
  static Future<OrderDocCustomer?> _customer(WidgetRef ref, String? id) async {
    if (id == null) return null;
    final keep = ref.listenManual(customerProvider(id), (_, _) {});
    try {
      final c = await ref
          .read(customerProvider(id).future)
          .timeout(companyBrandWait);
      String? text(String s) => s.trim().isEmpty ? null : s.trim();
      return (address: text(c.address), taxCode: text(c.taxCode));
    } catch (_) {
      return null;
    } finally {
      keep.close();
    }
  }
}
