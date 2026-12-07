import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:pdf/pdf.dart';

import '../../../core/files/file_io.dart';
import '../../../core/sheet/sheet_file.dart';
import '../../../design/components/components.dart';
import '../../../design/print/print_paper.dart';
import '../../inventory/domain/kho_moi_models.dart';
import '../application/nk_providers.dart';
import '../domain/nk_lot_ops.dart';
import 'print/nk_lot_pdf.dart';

/// Biên bản kiểm đếm / Danh sách gốc của lô đã về kho (artifact nk-print,
/// duyệt 07/12/2026; web `LotPrintDialog`): phân đoạn Kiểm đếm · Danh sách
/// gốc trên bản xem trước A4; khay đáy "Chia sẻ Excel" (bảng như bản in) ·
/// "In · PDF".
class NkLotPrintPage extends ConsumerStatefulWidget {
  const NkLotPrintPage({
    super.key,
    required this.lotId,
    this.mode = NkPrintMode.count,
  });

  final String lotId;
  final NkPrintMode mode;

  @override
  ConsumerState<NkLotPrintPage> createState() => _NkLotPrintPageState();
}

class _NkLotPrintPageState extends ConsumerState<NkLotPrintPage> {
  late NkPrintMode _mode = widget.mode;

  static const _labels = ['Kiểm đếm', 'Danh sách gốc'];

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(nkKhoLotProvider(widget.lotId));
    final lot = async.valueOrNull;
    if (lot == null) {
      return Scaffold(
        appBar: const OmniAppBar(title: 'Biên bản kiểm đếm'),
        body: async.hasError
            ? OmniErrorView(
                error: async.error!,
                onRetry: () => ref.invalidate(nkKhoLotProvider(widget.lotId)),
              )
            : const OmniSkeletonList(count: 4, height: 64),
      );
    }
    final meta = ref.watch(nkKhoMetaProvider).valueOrNull ?? const KhoMeta();
    String kindName(String id) => meta.kindName(id) ?? '';
    final count = _mode == NkPrintMode.count;
    final file = count
        ? 'bien-ban-kiem-dem-${lot.code}'
        : 'danh-sach-goc-${lot.code}';
    return OmniPrintPage(
      // Đổi loại bản in → dựng lại PDF.
      key: ValueKey('nk-print-${_mode.name}'),
      keyPrefix: 'nk-print',
      title: count ? 'Biên bản kiểm đếm' : 'Danh sách gốc',
      subtitle: 'Lô ${lot.code}',
      fileName: '$file.pdf',
      jobName: nkPrintTitle(lot, _mode),
      format: PdfPageFormat.a4,
      top: OmniSegmented(
        key: const ValueKey('nk-print-mode'),
        labels: _labels,
        index: _mode.index,
        onChanged: (i) => setState(() => _mode = NkPrintMode.values[i]),
      ),
      extraLabel: 'Chia sẻ Excel',
      extraIcon: LucideIcons.fileSpreadsheet,
      onExtra: () async {
        try {
          final ok = await ref.read(bytesFileSaverProvider)(
            fileName: '$file.xlsx',
            bytes: buildXlsxTable(
              count ? 'Kiểm đếm' : 'Danh sách gốc',
              nkPrintTable(lot, _mode, kindName),
            ),
          );
          if (ok && context.mounted) {
            showOmniToast(context, 'Đã lưu $file.xlsx');
          }
        } on FileAccessError catch (e) {
          if (context.mounted) showOmniToast(context, e.message);
        }
      },
      build: () async => buildNkLotPdf(
        lot,
        _mode,
        kindName: kindName,
        fonts: await PrintFonts.load(),
      ),
    );
  }
}
