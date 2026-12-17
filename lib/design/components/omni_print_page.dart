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
import 'omni_group.dart';
import 'omni_inputs.dart';
import '../tokens/tokens.dart';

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
    this.top,
    this.extraLabel,
    this.extraIcon,
    this.onExtra,
    this.onShared,
    this.onPrinted,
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

  /// Khối trên bản xem trước (vd phân đoạn chọn loại bản in).
  final Widget? top;

  /// Nút phụ bên trái khay đáy (vd "Chia sẻ Excel"). Có nút này thì nút chính
  /// là "In · PDF" mở hai lựa chọn In / Chia sẻ PDF.
  final String? extraLabel;
  final IconData? extraIcon;
  final Future<void> Function()? onExtra;

  /// Người dùng vừa chia sẻ xong (đóng bảng chia sẻ mà không gửi thì không
  /// gọi) — vd báo giá nháp chuyển sang Đã gửi.
  final VoidCallback? onShared;

  /// Đã gửi lệnh in (đóng hộp in mà không in thì không gọi).
  final VoidCallback? onPrinted;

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

  Future<void> _share() => _run((bytes) async {
    final sent = await Printing.sharePdf(
      bytes: bytes,
      filename: widget.fileName,
    );
    if (sent && mounted) widget.onShared?.call();
  });

  Future<void> _print() => _run((bytes) async {
    final sent = await Printing.layoutPdf(
      name: widget.jobName,
      format: widget.format,
      onLayout: (_) async => bytes,
    );
    if (sent && mounted) widget.onPrinted?.call();
  });

  Future<void> _extra() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onExtra!();
    } catch (e) {
      if (mounted) showOmniToast(context, 'Không mở được: ${_error(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// "In · PDF": hỏi In hay Chia sẻ PDF.
  Future<void> _printOrShare() async {
    final k = widget.keyPrefix;
    final pick = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: OmniSheetHeader(title: widget.title),
        children: [
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: ValueKey('$k-print-go'),
                icon: LucideIcons.printer,
                title: 'In',
                onTap: () => Navigator.of(sheet).pop('print'),
              ),
              OmniGroupRow(
                key: ValueKey('$k-share'),
                icon: LucideIcons.share,
                title: 'Chia sẻ PDF',
                onTap: () => Navigator.of(sheet).pop('share'),
              ),
            ],
          ),
        ],
      ),
    );
    if (!mounted) return;
    switch (pick) {
      case 'print':
        await _print();
      case 'share':
        await _share();
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.keyPrefix;
    final bg = Theme.of(context).scaffoldBackgroundColor;
    final extra = widget.onExtra != null;
    final dock = extra
        ? OmniBottomDock(
            key: ValueKey('$k-dock'),
            action: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    key: ValueKey('$k-extra'),
                    onPressed: _busy ? null : _extra,
                    icon: Icon(widget.extraIcon ?? LucideIcons.share),
                    label: Text(
                      widget.extraLabel ?? '',
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    key: ValueKey('$k-print'),
                    onPressed: _busy ? null : _printOrShare,
                    icon: const Icon(LucideIcons.printer),
                    label: const Text('In · PDF', maxLines: 1, softWrap: false),
                  ),
                ),
              ],
            ),
          )
        : OmniBottomDock(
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
        body: _withTop(
          PdfPreview(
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
      ),
    );
  }

  Widget _withTop(Widget preview) {
    final top = widget.top;
    if (top == null) return preview;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            OmniSpacing.lg,
            OmniSpacing.xs,
            OmniSpacing.lg,
            OmniSpacing.sm,
          ),
          child: top,
        ),
        Expanded(child: preview),
      ],
    );
  }
}
