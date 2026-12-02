import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../../../../design/components/components.dart';
import '../../../inventory/inventory.dart';
import '../../domain/order_slip.dart';
import 'order_slip_pdf.dart';

/// Mở màn xem trước phiếu (đẩy từ "…" › In / chia sẻ).
Future<void> openOrderPrint(BuildContext context, OrderSlip slip) =>
    Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => OrderPrintPage(slip: slip)));

/// In / chia sẻ đơn (treo D #47–#48, artifact › App › In / chia sẻ): xem
/// trước phiếu A5 trên nền giấy trắng (cả Sáng / Tối); khay đáy hai nút ngang
/// cỡ — "Chia sẻ PDF" (khay chia sẻ của máy: Zalo, Messenger…) và "In"
/// (AirPrint / dịch vụ in Android).
class OrderPrintPage extends StatefulWidget {
  const OrderPrintPage({super.key, required this.slip});

  final OrderSlip slip;

  @override
  State<OrderPrintPage> createState() => _OrderPrintPageState();
}

class _OrderPrintPageState extends State<OrderPrintPage> {
  late final Future<Uint8List> _pdf = _build();
  bool _busy = false;

  Future<Uint8List> _build() async =>
      buildOrderSlipPdf(widget.slip, fonts: await OrderSlipFonts.load());

  Future<void> _run(Future<void> Function(Uint8List bytes) action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action(await _pdf);
    } catch (e) {
      if (mounted) InvUi.toast(context, 'Không mở được: ${InvUi.error(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share() => _run(
    (bytes) => Printing.sharePdf(bytes: bytes, filename: widget.slip.fileName),
  );

  Future<void> _print() => _run(
    (bytes) => Printing.layoutPdf(
      name: 'Phiếu đơn hàng ${widget.slip.code}',
      format: PdfPageFormat.a5,
      onLayout: (_) async => bytes,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    final dock = OmniBottomDock(
      key: const ValueKey('order-print-dock'),
      action: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              key: const ValueKey('order-print-share'),
              onPressed: _busy ? null : _share,
              icon: const Icon(LucideIcons.share),
              label: const Text('Chia sẻ PDF'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton.icon(
              key: const ValueKey('order-print-print'),
              onPressed: _busy ? null : _print,
              icon: const Icon(LucideIcons.printer),
              label: const Text('In'),
            ),
          ),
        ],
      ),
    );
    return Scaffold(
      appBar: OmniAppBar(
        title: 'Phiếu đơn hàng',
        subtitle: '${widget.slip.code} · A5',
        showAccount: false,
      ),
      body: OmniDockLayer(
        dock: dock,
        body: PdfPreview(
          key: const ValueKey('order-print-preview'),
          build: (_) => _pdf,
          initialPageFormat: PdfPageFormat.a5,
          useActions: false,
          allowPrinting: false,
          allowSharing: false,
          canChangePageFormat: false,
          canChangeOrientation: false,
          canDebug: false,
          maxPageWidth: 560,
          pdfFileName: widget.slip.fileName,
          scrollViewDecoration: BoxDecoration(color: bg),
          pdfPreviewPageDecoration: BoxDecoration(
            // Giấy trắng ở cả Sáng / Tối: phiếu là bản in.
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: .2),
                blurRadius: 12,
                offset: Offset(0, 4),
              ),
            ],
          ),
          previewPageMargin: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 8,
          ),
          // Trang cuối cuộn lên khỏi khay đáy.
          padding: EdgeInsets.only(bottom: OmniDockLayer.listBottom(context)),
          onError: (_, e) => OmniErrorView(error: InvUi.error(e)),
        ),
      ),
    );
  }
}
