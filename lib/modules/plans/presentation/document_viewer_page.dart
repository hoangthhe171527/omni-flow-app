import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:printing/printing.dart';

import '../../../core/sheet/sheet_file.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/work_documents_providers.dart';
import '../domain/work_documents.dart';
import 'widgets/document_sheets.dart';

/// Dựng ảnh từng trang PDF (byte PNG). Test ghi đè — `Printing.raster` cần
/// kênh nền tảng.
typedef PdfPageRenderer = Stream<Uint8List> Function(Uint8List pdf);

final pdfPageRendererProvider = Provider<PdfPageRenderer>(
  (_) =>
      (pdf) => Printing.raster(pdf, dpi: 110).asyncMap((p) => p.toPng()),
);

/// Số dòng tối đa của bản xem bảng tính (web `slice(0, 500)`).
const _sheetRows = 500;

/// "Xem trực tiếp" một tài liệu (artifact viec-tl-xem; web `AttachmentsPanel`
/// hộp xem trước): ảnh (chụm phóng to), PDF (từng trang, "Trang 1 / 3"),
/// bảng tính (tab đầu, 500 dòng), chữ thuần; loại khác "không xem trước
/// được" + Tải về. Khay: Tải về (+ Chia sẻ với PDF). ⋯ = menu tệp.
class DocumentViewerPage extends ConsumerWidget {
  const DocumentViewerPage({
    super.key,
    required this.docId,
    required this.category,
  });

  final String docId;
  final String category;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final docsAsync = ref.watch(businessDocsProvider(category));
    final docs = docsAsync.valueOrNull;
    final doc = docs?.where((d) => d.id == docId).firstOrNull;
    if (doc == null) {
      return Scaffold(
        appBar: const OmniAppBar(title: 'Xem tệp'),
        body: switch (docsAsync) {
          AsyncError(:final error) => OmniErrorView(
            error: error,
            onRetry: () => ref.invalidate(businessDocsProvider(category)),
          ),
          _ when docs == null => const Padding(
            padding: EdgeInsets.all(OmniSpacing.lg),
            child: OmniSkeletonList(inline: true, height: 56),
          ),
          _ => const OmniEmptyState(
            key: ValueKey('doc-view-missing'),
            icon: LucideIcons.fileX,
            tone: OmniEmptyTone.neutral,
            title: 'Không tìm thấy tệp',
            message: 'Tệp có thể đã bị xoá.',
          ),
        },
      );
    }
    return _Viewer(doc: doc);
  }
}

class _Viewer extends ConsumerStatefulWidget {
  const _Viewer({required this.doc});

  final BusinessDoc doc;

  @override
  ConsumerState<_Viewer> createState() => _ViewerState();
}

class _ViewerState extends ConsumerState<_Viewer> {
  final _pages = <Uint8List>[];
  StreamSubscription<Uint8List>? _sub;
  Object? _pdfError;
  bool _pdfDone = false;
  int _page = 0;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _sub?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_pages.isEmpty || !_scroll.hasClients) return;
    final pos = _scroll.position;
    final total = pos.maxScrollExtent + pos.viewportDimension;
    if (total <= 0) return;
    final i = ((pos.pixels + pos.viewportDimension / 2) / total * _pages.length)
        .floor()
        .clamp(0, _pages.length - 1);
    if (i != _page) setState(() => _page = i);
  }

  void _renderPdf(Uint8List bytes) {
    if (_sub != null) return;
    _sub = ref
        .read(pdfPageRendererProvider)(bytes)
        .listen(
          (png) {
            if (mounted) setState(() => _pages.add(png));
          },
          onError: (Object e) {
            if (mounted) setState(() => _pdfError = e);
          },
          onDone: () {
            if (mounted) setState(() => _pdfDone = true);
          },
        );
  }

  Future<void> _share(Uint8List bytes) async {
    try {
      await Printing.sharePdf(bytes: bytes, filename: widget.doc.fileName);
    } on Object {
      if (mounted) showOmniToast(context, 'Không chia sẻ được tệp.');
    }
  }

  Widget _unsupported(String text) => OmniEmptyState(
    key: const ValueKey('doc-view-unsupported'),
    icon: LucideIcons.fileQuestion,
    tone: OmniEmptyTone.neutral,
    title: text,
  );

  Widget _content(Uint8List bytes, double bottom) {
    final doc = widget.doc;
    final scheme = Theme.of(context).colorScheme;
    switch (doc.previewKind) {
      case DocPreviewKind.image:
        return InteractiveViewer(
          key: const ValueKey('doc-view-image'),
          maxScale: 5,
          child: Center(
            child: Image.memory(
              bytes,
              semanticLabel: doc.fileName,
              errorBuilder: (_, _, _) =>
                  _unsupported('Không mở được ảnh. Tải về để xem.'),
            ),
          ),
        );
      case DocPreviewKind.pdf:
        _renderPdf(bytes);
        if (_pdfError != null) {
          return _unsupported('Không mở được PDF. Tải về để xem.');
        }
        if (_pages.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(OmniSpacing.lg),
            child: OmniSkeletonList(inline: true, height: 120),
          );
        }
        return ListView.separated(
          key: const ValueKey('doc-view-pdf'),
          controller: _scroll,
          padding: EdgeInsets.fromLTRB(
            OmniSpacing.lg,
            OmniSpacing.md,
            OmniSpacing.lg,
            bottom,
          ),
          itemCount: _pages.length,
          separatorBuilder: (_, _) => const SizedBox(height: OmniSpacing.md),
          itemBuilder: (_, i) =>
              Image.memory(_pages[i], semanticLabel: 'Trang ${i + 1}'),
        );
      case DocPreviewKind.sheet:
        final SheetData sheet;
        try {
          sheet = readSheetFile(doc.fileName, bytes);
        } on SheetLegacyXlsException {
          return _unsupported(
            'Tệp .xls đời cũ không xem trước được. Tải về để xem.',
          );
        } on Object {
          return _unsupported('Không đọc được bảng tính. Tải về để xem.');
        }
        final rows = sheet.rows.take(_sheetRows).toList();
        final cols = rows.fold<int>(0, (m, x) => x.length > m ? x.length : m);
        if (cols == 0) return _unsupported('Bảng tính trống.');
        final style = OmniType.caption.copyWith(color: scheme.onSurface);
        return SingleChildScrollView(
          key: const ValueKey('doc-view-sheet'),
          padding: EdgeInsets.fromLTRB(
            OmniSpacing.lg,
            OmniSpacing.md,
            OmniSpacing.lg,
            bottom,
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Table(
              defaultColumnWidth: const IntrinsicColumnWidth(),
              border: TableBorder.all(color: scheme.outlineVariant),
              children: [
                for (final r in rows)
                  TableRow(
                    children: [
                      for (var c = 0; c < cols; c++)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: OmniSpacing.sm,
                            vertical: OmniSpacing.xs,
                          ),
                          child: Text(
                            c < r.length ? '${r[c] ?? ''}' : '',
                            style: style,
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        );
      case DocPreviewKind.text:
        return SingleChildScrollView(
          key: const ValueKey('doc-view-text'),
          padding: EdgeInsets.fromLTRB(
            OmniSpacing.lg,
            OmniSpacing.md,
            OmniSpacing.lg,
            bottom,
          ),
          child: SelectableText(
            utf8.decode(bytes, allowMalformed: true),
            style: OmniType.bodySm.copyWith(color: scheme.onSurface),
          ),
        );
      case DocPreviewKind.other:
        return _unsupported(
          'Định dạng này không xem trước được. Tải về để xem.',
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final doc = widget.doc;
    final bytesAsync = ref.watch(docBytesProvider(doc.id));
    final bytes = bytesAsync.valueOrNull;
    final isPdf = doc.previewKind == DocPreviewKind.pdf;
    final subtitle = isPdf && _pages.isNotEmpty
        ? 'Trang ${_page + 1} / ${_pages.length}${_pdfDone ? '' : '…'}'
        : doc.meta;
    final bottom = OmniDockLayer.listBottom(context);

    final dock = OmniBottomDock(
      key: const ValueKey('doc-view-dock'),
      action: Row(
        children: [
          Expanded(
            child: isPdf
                ? OutlinedButton(
                    key: const ValueKey('doc-view-save'),
                    onPressed: () => saveDoc(context, ref, doc),
                    child: const Text('Tải về', maxLines: 1),
                  )
                : FilledButton(
                    key: const ValueKey('doc-view-save'),
                    onPressed: () => saveDoc(context, ref, doc),
                    child: const Text('Tải về', maxLines: 1),
                  ),
          ),
          if (isPdf) ...[
            const SizedBox(width: OmniSpacing.sm),
            Expanded(
              child: FilledButton(
                key: const ValueKey('doc-view-share'),
                onPressed: bytes == null ? null : () => _share(bytes),
                child: const Text('Chia sẻ', maxLines: 1),
              ),
            ),
          ],
          // Header sạch (duyệt 09/12/2026): ⋮ ở thanh đáy của trình xem.
          const SizedBox(width: OmniSpacing.xs),
          OmniRowIcon(
            key: const ValueKey('doc-view-more'),
            icon: const OmniMoreIcon(vertical: true),
            tooltip: 'Tuỳ chọn',
            onPressed: () => openDocMenu(context, ref, doc, inViewer: true),
          ),
        ],
      ),
    );

    return Scaffold(
      appBar: OmniAppBar(title: doc.fileName, subtitle: subtitle),
      body: OmniDockLayer(
        dock: dock,
        body: switch (bytesAsync) {
          AsyncError(:final error) when bytes == null => OmniErrorView(
            error: error,
            onRetry: () => ref.invalidate(docBytesProvider(doc.id)),
          ),
          _ when bytes == null => const Padding(
            padding: EdgeInsets.all(OmniSpacing.lg),
            child: OmniSkeletonList(inline: true, height: 120),
          ),
          _ => _content(bytes, bottom),
        },
      ),
    );
  }
}
