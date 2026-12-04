import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../../core/error/app_exception.dart';
import 'omni_feedback.dart';
import 'omni_page_layers.dart';
import 'omni_states.dart';
import 'omni_app_bar.dart';

/// Màn In / chia sẻ một phiếu PDF (dùng chung: phiếu đơn hàng A5, phiếu điều
/// chỉnh kho A4): xem trước trên nền giấy trắng (cả Sáng / Tối); khay đáy hai
/// nút ngang cỡ — "Chia sẻ PDF" (khay chia sẻ của máy: Zalo, Messenger…) và
/// "In" (AirPrint / dịch vụ in Android).
///
/// [build] dựng byte PDF đúng MỘT lần khi mở màn (module tự tải đầu phiếu,
/// phông rồi gọi bộ dựng của nó). Khoá widget theo [keyPrefix]:
/// `<prefix>-dock`, `-share`, `-print`, `-preview`.
class OmniPrintPage extends StatefulWidget {
  const OmniPrintPage({
    super.key,
    required this.title,
    required this.subtitle,
    required this.fileName,
    required this.jobName,
    required this.format,
    required this.build,
    required this.keyPrefix,
  });

  /// Tiêu đề thanh trên ("Phiếu đơn hàng").
  final String title;

  /// Dòng phụ ("DH-0241 · A5").
  final String subtitle;

  /// Tên tệp khi chia sẻ (`DH-0241.pdf`).
  final String fileName;

  /// Tên lệnh in hiện ở hộp in của máy.
  final String jobName;
  final PdfPageFormat format;
  final Future<Uint8List> Function() build;
  final String keyPrefix;

  @override
  State<OmniPrintPage> createState() => _OmniPrintPageState();
}

class _OmniPrintPageState extends State<OmniPrintPage> {
  late final Future<Uint8List> _pdf = widget.build();
  bool _busy = false;

  static String _error(Object e) =>
      e is AppException && e.message.trim().isNotEmpty
      ? e.message
      : 'Không lưu được. Thử lại sau.';

  Future<void> _run(Future<void> Function(Uint8List bytes) action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action(await _pdf);
    } catch (e) {
      if (mounted) showOmniToast(context, 'Không mở được: ${_error(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share() => _run(
    (bytes) => Printing.sharePdf(bytes: bytes, filename: widget.fileName),
  );

  Future<void> _print() => _run(
    (bytes) => Printing.layoutPdf(
      name: widget.jobName,
      format: widget.format,
      onLayout: (_) async => bytes,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final k = widget.keyPrefix;
    final bg = Theme.of(context).scaffoldBackgroundColor;
    final dock = OmniBottomDock(
      key: ValueKey('$k-dock'),
      action: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              key: ValueKey('$k-share'),
              onPressed: _busy ? null : _share,
              icon: const Icon(LucideIcons.share),
              label: const Text('Chia sẻ PDF'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton.icon(
              key: ValueKey('$k-print'),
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
        title: widget.title,
        subtitle: widget.subtitle,
        showAccount: false,
      ),
      body: OmniDockLayer(
        dock: dock,
        body: PdfPreview(
          key: ValueKey('$k-preview'),
          build: (_) => _pdf,
          initialPageFormat: widget.format,
          useActions: false,
          allowPrinting: false,
          allowSharing: false,
          canChangePageFormat: false,
          canChangeOrientation: false,
          canDebug: false,
          maxPageWidth: 560,
          pdfFileName: widget.fileName,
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
          onError: (_, e) => OmniErrorView(error: _error(e)),
        ),
      ),
    );
  }
}
