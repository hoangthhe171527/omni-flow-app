import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';

import '../../../../core/print/company_brand.dart';
import '../../../../design/components/components.dart';
import '../../../../design/print/print_paper.dart';
import '../../../../security/session/session_controller.dart';
import '../../application/kho_inbound_providers.dart';
import 'kho_purchase_pdf.dart';

/// Giấy mua bán (artifact kho-purchase-paper; web `PurchasePaperDialog`):
/// xem trước A4, khay đáy Chia sẻ PDF · In. Bên mua lấy thông tin công ty
/// (`/tenant/profile`), thiếu thì tên công ty của phiên.
class KhoPurchasePaperPage extends ConsumerWidget {
  const KhoPurchasePaperPage({super.key, required this.purchaseId});

  final String purchaseId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(khoPurchaseProvider(purchaseId));
    final p = async.valueOrNull;
    if (p == null) {
      return Scaffold(
        appBar: const OmniAppBar(title: 'Giấy mua bán'),
        body: async.hasError
            ? OmniErrorView(
                error: async.error!,
                onRetry: () => ref.invalidate(khoPurchaseProvider(purchaseId)),
              )
            : const OmniSkeletonList(count: 4, height: 64),
      );
    }
    final tenant = ref.read(sessionProvider).tenant?.name ?? '';
    return OmniPrintPage(
      keyPrefix: 'kho-paper',
      title: 'Giấy mua bán',
      subtitle: '${p.code} · khổ A4',
      fileName: 'giay-mua-ban-${p.code}.pdf',
      jobName: 'Giấy mua bán ${p.code}',
      format: PdfPageFormat.a4,
      build: () async {
        final (brand, fonts) = await (
          readCompanyBrand(ref),
          PrintFonts.load(),
        ).wait;
        final pr = brand.profile;
        return buildKhoPurchasePaperPdf(
          p,
          buyer: (
            name: (pr?.name ?? '').trim().isEmpty ? tenant : pr!.name!.trim(),
            address: pr?.address?.trim() ?? '',
            phone: pr?.phone?.trim() ?? '',
          ),
          fonts: fonts,
        );
      },
    );
  }
}
