import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/fx_money.dart';
import '../../../core/files/file_io.dart';
import '../../../core/sheet/sheet_file.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../inventory/domain/kho_lot_models.dart';
import '../../inventory/domain/kho_moi_models.dart';
import '../../inventory/inventory.dart' show showInvOptions, showMoneyKeypad;
import '../application/nk_actions.dart';
import '../application/nk_providers.dart';
import '../domain/nk_format.dart';
import '../domain/nk_lot_form.dart';
import '../domain/nk_lot_grid.dart';
import 'lot_ops_sheets.dart';
import 'lot_paste_page.dart';
import 'widgets/nk_fields.dart';

/// Hàng của lô (artifact nk-lot-items · nk-lot-item-edit · nk-lot-src ·
/// nk-lot-paste, duyệt 07/12/2026; web `lot-items-grid.tsx`): lưới 12 cột của
/// web thành thẻ — "Hàng cũ · theo từng cây" (serial, ¥, giá lẻ; chạm sửa
/// một cây) + "Hàng mới đi chung lô". Tìm, "Tìm serial trùng", "Điền theo
/// danh mục" (`GET /kho/catalog`), "Sắp xếp", "Tải tệp mẫu"; "Thêm từ Excel"
/// (dán văn bản tách tab hoặc chọn tệp .xlsx/.csv/.tsv/.txt — .xls cũ báo lưu
/// lại .xlsx) → màn xem trước → gộp như web. Đổi thứ tự trong thẻ sửa cây
/// (Vị trí ↑ ↓). Lô đã về kho: chỉ xem.
///
/// Hai cách mở: route (`lotId`, "Lưu lô hàng" gửi `PUT /kho/lots/{id}` với
/// `items` + `news`) và nháp của form lô ([NkLotItemsPage.draft], "Xong" trả
/// bản nháp về form).
/// Nút viền ở khay đáy: đệm ngang 12 để chữ nút một dòng trên khổ 390.
final ButtonStyle _dockButton = OutlinedButton.styleFrom(
  padding: const EdgeInsets.symmetric(horizontal: OmniSpacing.md),
);

class NkLotItemsPage extends ConsumerStatefulWidget {
  const NkLotItemsPage({super.key, required String this.lotId})
    : draft = null,
      code = null,
      taken = const {};

  const NkLotItemsPage.draft({
    super.key,
    required NkLotDraft this.draft,
    required String this.code,
    this.taken = const {},
  }) : lotId = null;

  final String? lotId;
  final NkLotDraft? draft;
  final String? code;

  /// Serial máy chủ báo trùng ở lần lưu trước (khoá [nkSerialKey]).
  final Set<String> taken;

  @override
  ConsumerState<NkLotItemsPage> createState() => _NkLotItemsPageState();
}

class _NkLotItemsPageState extends ConsumerState<NkLotItemsPage> {
  bool _ready = false;
  KhoLot? _lot;
  late NkLotDraft _d;
  late List<NkItemRow> _origItems;
  late List<NkNewsRow> _origNews;
  String _q = '';
  bool _dupOnly = false;
  late Set<String> _taken = widget.taken;
  bool _busy = false;
  bool _done = false;
  String? _formError;

  bool get _isDraft => widget.draft != null;

  bool get _dirty =>
      _ready &&
      (!listEquals(_d.items, _origItems) || !listEquals(_d.news, _origNews));

  void _init(NkLotDraft d, [KhoLot? lot]) {
    _ready = true;
    _lot = lot;
    _d = d;
    _origItems = d.items;
    _origNews = d.news;
  }

  void _setItems(List<NkItemRow> items) =>
      setState(() => _d = _d.copyWith(items: items));
  void _setNews(List<NkNewsRow> news) =>
      setState(() => _d = _d.copyWith(news: news));

  // ---------------- sửa một dòng ----------------

  Future<void> _editItem(int n, NkKinds kinds, bool cost) async {
    // Cây khách đã đặt trước (lô đã lưu): thẻ có dòng "Đặt trước" mở hộp Sửa
    // đặt trước (artifact nk-pre-edit) — giá bán, ghi chú, bỏ đặt trước.
    final row = _d.items[n];
    final perms = ref.read(nkPermsProvider);
    final pre = !_isDraft && row.hasPre && row.iid != null
        ? _lot?.items.where((i) => i.iid == row.iid && i.hasPre).firstOrNull
        : null;
    var wantPre = false;
    final res = await showOmniSheet<_RowEdit<NkItemRow>>(
      context: context,
      expand: true,
      builder: (_) => _ItemSheet(
        row: row,
        index: n,
        count: _d.items.length,
        currency: _d.fxCurrency,
        dupOf: nkDuplicateOf(_d.items, n),
        taken: _taken.contains(nkSerialKey(row.serial)),
        kinds: kinds,
        cost: cost,
        onPre: pre != null && (perms.preEdit || perms.lotWrite)
            ? () => wantPre = true
            : null,
      ),
    );
    if (wantPre && pre != null && mounted) {
      await _editPre(pre);
      return;
    }
    if (res == null || !mounted) return;
    final items = [..._d.items];
    if (res.delete) {
      if (items[n].hasPre) {
        showOmniToast(
          context,
          '${Vocab.unitCap} này khách đã đặt trước: bỏ đặt trước ở trang lô rồi mới xoá.',
        );
        return;
      }
      items.removeAt(n);
      _setItems(items);
      return;
    }
    items[n] = res.row;
    final to = res.moveTo;
    _setItems(to == null ? items : nkMoveRowTo(items, n, to));
  }

  /// Hộp Sửa đặt trước; bỏ đặt trước xong thì dòng hết nhãn "Đặt trước" (cả
  /// bản gốc — không tính là sửa chưa lưu).
  Future<void> _editPre(KhoLotItem item) async {
    final lot = _lot;
    if (lot == null) return;
    final released = await showNkPreEditSheet(context, lot: lot, item: item);
    if (released != true || !mounted) return;
    NkItemRow clear(NkItemRow r) =>
        r.iid == item.iid ? r.copyWith(hasPre: false) : r;
    setState(() {
      _d = _d.copyWith(items: [for (final r in _d.items) clear(r)]);
      _origItems = [for (final r in _origItems) clear(r)];
    });
  }

  Future<void> _editNews(int n, NkKinds kinds, bool cost) async {
    final res = await showOmniSheet<_RowEdit<NkNewsRow>>(
      context: context,
      expand: true,
      builder: (_) => _NewsSheet(
        row: _d.news[n],
        isNew: false,
        kinds: kinds,
        cost: cost,
        currency: _d.fxCurrency,
      ),
    );
    if (res == null || !mounted) return;
    final news = [..._d.news];
    if (res.delete) {
      news.removeAt(n);
    } else {
      news[n] = res.row;
    }
    _setNews(news);
  }

  Future<void> _addRow(NkKinds kinds, bool cost) async {
    final kind = await showInvOptions<String>(
      context: context,
      title: 'Thêm dòng',
      options: [
        ('unit', 'Hàng cũ · theo từng ${Vocab.unit}'),
        ('qty', 'Hàng mới · theo số lượng'),
      ],
    );
    if (kind == null || !mounted) return;
    if (kind.value == 'unit') {
      final res = await showOmniSheet<_RowEdit<NkItemRow>>(
        context: context,
        expand: true,
        builder: (_) => _ItemSheet(
          row: nkBlankItem(kinds.unitDefault),
          index: _d.items.length,
          count: _d.items.length + 1,
          currency: _d.fxCurrency,
          kinds: kinds,
          cost: cost,
          isNew: true,
        ),
      );
      if (res == null || res.delete || !mounted) return;
      if (res.row.model.trim().isEmpty && !res.row.filled) return;
      _setItems([..._d.items, res.row]);
    } else {
      final res = await showOmniSheet<_RowEdit<NkNewsRow>>(
        context: context,
        expand: true,
        builder: (_) => _NewsSheet(
          row: NkNewsRow(kindId: kinds.qtyDefault),
          isNew: true,
          kinds: kinds,
          cost: cost,
          currency: _d.fxCurrency,
        ),
      );
      if (res == null || res.delete || !mounted) return;
      if (res.row.model.trim().isEmpty) return;
      _setNews([..._d.news, res.row]);
    }
  }

  // ---------------- Excel ----------------

  Future<void> _source(NkKinds kinds) async {
    final pick = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: OmniSheetHeader(
          title: 'Thêm từ Excel',
          subtitle: 'Hàng của lô ${widget.code ?? _lot?.code ?? ''}',
        ),
        children: [
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('nk-src-paste'),
                icon: LucideIcons.clipboardPaste,
                title: 'Dán từ Excel',
                subtitle: 'Từ bảng tính',
                onTap: () => Navigator.of(sheet).pop('paste'),
              ),
              OmniGroupRow(
                key: const ValueKey('nk-src-file'),
                icon: LucideIcons.fileSpreadsheet,
                title: 'Chọn tệp',
                subtitle: '.xlsx · .xls · .csv',
                onTap: () => Navigator.of(sheet).pop('file'),
              ),
            ],
          ),
          const SizedBox(height: OmniGroupSection.sheetGap),
          OmniGroupSection(
            footer:
                'Cột Model bắt buộc. Có dòng tiêu đề thì đọc theo cột; dán '
                'không tiêu đề thì chọn cột đầu.',
            children: [
              OmniGroupRow(
                title: 'Cột đọc được',
                subtitle: [
                  for (final c in nkLotImportColumns)
                    c.required
                        ? '${c.label} *'
                        : nkFxColLabel(c.key, c.label, _d.fxCurrency),
                ].join(' · '),
                chevron: false,
              ),
              OmniGroupRow(
                key: const ValueKey('nk-src-template'),
                title: 'Tệp mẫu',
                trailing: Text(
                  'Tải về',
                  style: OmniType.body.copyWith(
                    color: Theme.of(sheet).colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                chevron: false,
                onTap: () => Navigator.of(sheet).pop('template'),
              ),
            ],
          ),
        ],
      ),
    );
    if (!mounted) return;
    switch (pick) {
      case 'paste':
        await _paste(kinds);
      case 'file':
        await _pickFile(kinds);
      case 'template':
        await _template();
    }
  }

  Future<void> _paste(NkKinds kinds) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = data?.text ?? '';
    if (!mounted) return;
    if (raw.trim().isEmpty || !nkLooksTabular(raw)) {
      showOmniToast(
        context,
        'Chưa có bảng trong bộ nhớ tạm. Chép các ô trong Excel rồi bấm Dán.',
      );
      return;
    }
    final table = nkParseClipboard(raw);
    if (nkTableHasHeader(table)) {
      final imp = nkRowsFromSheet(
        table,
        kinds.unit,
        kinds.qty,
        kinds.unitDefault,
        fxExponent: _d.fxExponent,
      );
      if (imp == null) {
        showOmniToast(
          context,
          'Dữ liệu dán cần có dòng tiêu đề với cột Model (và Serial hoặc '
          'Số lượng).',
        );
        return;
      }
      await _preview('Dán từ bảng tính', imp);
      return;
    }
    // Không tiêu đề: dán theo ô từ cột người dùng chọn, thêm cuối lưới.
    final col = await showInvOptions<NkGridCol>(
      context: context,
      title: 'Cột đầu tiên của vùng dán',
      options: [
        for (final c in NkGridCol.values) (c, c.labelFor(_d.fxCurrency)),
      ],
      selected: NkGridCol.kind,
    );
    if (col?.value == null || !mounted) return;
    final base = [
      for (final i in _d.items)
        if (i.model.trim().isNotEmpty || i.iid != null) i,
    ];
    final r = nkPasteCells(
      base,
      table,
      base.length,
      col!.value!.index,
      kinds.unit,
      kinds.unitDefault,
      fxExponent: _d.fxExponent,
    );
    final merge = (
      items: r.items,
      news: _d.news,
      added: r.added,
      updated: 0,
      newsAdded: 0,
      newsUpdated: 0,
    );
    final ok = await showNkPastePreview(
      context,
      source: 'Dán từ bảng tính',
      before: _d.items,
      merge: merge,
      currency: _d.fxCurrency,
      noSerial: r.items
          .skip(base.length)
          .where((i) => (i.serial ?? '').isEmpty)
          .length,
      taken: _taken,
    );
    if (ok && mounted) {
      _setItems(r.items);
      showOmniToast(
        context,
        'Đã dán ${r.pasted} dòng, thêm ${r.added} dòng mới.',
      );
    }
  }

  Future<void> _preview(String source, NkImported imp) async {
    final m = nkMergeImported(_d.items, _d.news, imp);
    final ok = await showNkPastePreview(
      context,
      source: source,
      before: _d.items,
      merge: m,
      noSerial: imp.noSerial,
      taken: _taken,
      currency: _d.fxCurrency,
    );
    if (!ok || !mounted) return;
    setState(() => _d = _d.copyWith(items: m.items, news: m.news));
    final news = m.newsAdded + m.newsUpdated > 0
        ? ' · hàng mới ${m.newsAdded} model thêm, ${m.newsUpdated} cập nhật'
        : '';
    final noSerial = imp.noSerial > 0
        ? ' · trong đó ${imp.noSerial} ${Vocab.unit} không có serial, ô serial để trống'
        : '';
    showOmniToast(
      context,
      'Đã đọc: ${m.added} ${Vocab.unit} mới, ${m.updated} ${Vocab.unit} cập nhật$news$noSerial. '
      'Bấm “Lưu lô hàng” để ghi nhận.',
    );
  }

  Future<void> _pickFile(NkKinds kinds) async {
    try {
      final f = await ref.read(bytesFilePickerProvider)(
        extensions: sheetFileExtensions,
      );
      if (f == null || !mounted) return;
      final imp = nkRowsFromFile(
        f.name,
        f.bytes,
        kinds.unit,
        kinds.qty,
        kinds.unitDefault,
        fxExponent: _d.fxExponent,
      );
      if (imp == null) {
        showOmniToast(
          context,
          'Không tìm thấy dòng tiêu đề có cột Model trong file.',
        );
        return;
      }
      await _preview(f.name, imp);
    } on SheetLegacyXlsException {
      if (!mounted) return;
      await showNkNotice(
        context,
        title: 'Lưu lại dạng .xlsx',
        message:
            'Tệp .xls đời cũ chưa đọc được trên điện thoại. Mở tệp bằng Excel, '
            'lưu lại dạng .xlsx (Excel Workbook) rồi chọn lại.',
      );
    } on FileAccessError catch (e) {
      if (mounted) showOmniToast(context, e.message);
    } on Object {
      if (mounted) {
        showOmniToast(
          context,
          'Không đọc được tệp này. Dùng .xlsx, .xls, .csv hoặc .txt.',
        );
      }
    }
  }

  Future<void> _template() async {
    try {
      final ok = await ref.read(bytesFileSaverProvider)(
        fileName: nkLotTemplateFile,
        bytes: buildXlsxTable(
          nkLotTemplateSheet,
          nkTemplateTable(currency: _d.fxCurrency),
        ),
      );
      if (ok && mounted) showOmniToast(context, 'Đã lưu $nkLotTemplateFile');
    } on FileAccessError catch (e) {
      if (mounted) showOmniToast(context, e.message);
    }
  }

  // ---------------- ⋯ ----------------

  Future<void> _more(NkKinds kinds) async {
    final dups = nkDuplicateSerialRows(_d.items, _taken).length;
    final pick = await showInvOptions<String>(
      context: context,
      title: 'Hàng của lô',
      options: [
        ('catalog', 'Điền theo danh mục'),
        ('dups', dups > 0 ? 'Tìm serial trùng ($dups)' : 'Tìm serial trùng'),
        ('sort', 'Sắp xếp'),
        ('excel', 'Thêm từ Excel'),
        ('template', 'Tải tệp mẫu'),
      ],
    );
    if (!mounted) return;
    switch (pick?.value) {
      case 'catalog':
        await _fillCatalog(kinds);
      case 'dups':
        setState(() => _dupOnly = dups > 0 && !_dupOnly);
        if (dups == 0) showOmniToast(context, 'Không có serial trùng.');
      case 'sort':
        await _sort(kinds);
      case 'excel':
        await _source(kinds);
      case 'template':
        await _template();
    }
  }

  Future<void> _fillCatalog(NkKinds kinds) async {
    try {
      final catalog = await ref.read(nkActionsProvider).catalog();
      if (!mounted) return;
      final r = nkFillFromCatalog(_d.items, catalog, kinds.unit);
      if (r.filled > 0) {
        _setItems(r.items);
        showOmniToast(context, 'Đã điền ${r.filled} dòng theo danh mục.');
      } else {
        showOmniToast(
          context,
          r.matched > 0
              ? 'Các dòng khớp danh mục đã đủ thông tin.'
              : 'Không dòng nào khớp danh mục (hãng + model).',
        );
      }
    } on Object {
      if (mounted) showOmniToast(context, 'Không đọc được danh mục hàng.');
    }
  }

  Future<void> _sort(NkKinds kinds) async {
    final col = await showInvOptions<NkGridCol>(
      context: context,
      title: 'Sắp xếp theo cột',
      options: [
        for (final c in NkGridCol.values) (c, c.labelFor(_d.fxCurrency)),
      ],
    );
    if (col?.value == null || !mounted) return;
    final c = col!.value!;
    final dir = await showInvOptions<int>(
      context: context,
      title: c.labelFor(_d.fxCurrency),
      options: c.numeric
          ? const [
              (1, 'Sắp xếp A–Z (nhỏ đến lớn)'),
              (-1, 'Sắp xếp Z–A (lớn đến nhỏ)'),
            ]
          : const [(1, 'Sắp xếp A–Z'), (-1, 'Sắp xếp Z–A')],
    );
    if (dir?.value == null || !mounted) return;
    final label = {
      for (final k in [...kinds.unit]) k.id: k.label,
    };
    _setItems(nkSortItemsBy(_d.items, c, dir!.value!, (id) => label[id] ?? ''));
    showOmniToast(context, 'Đã sắp xếp. Thứ tự này được giữ khi lưu lô.');
  }

  // ---------------- lưu ----------------

  Future<void> _save(NkKinds kinds) async {
    final err = nkValidateLot(_d, withItems: true);
    if (err != null) {
      setState(() => _formError = err);
      return;
    }
    if (_isDraft) {
      setState(() => _done = true);
      Navigator.of(context).pop(_d);
      return;
    }
    setState(() {
      _busy = true;
      _formError = null;
    });
    try {
      final saved = await ref
          .read(nkActionsProvider)
          .updateLot(
            widget.lotId!,
            nkItemsBody(
              _d,
              unitKind: kinds.unitDefault,
              qtyKind: kinds.qtyDefault,
            ),
          );
      if (!mounted) return;
      setState(() => _done = true);
      showOmniToast(context, 'Đã lưu lô ${saved.code}');
      Navigator.of(context).pop(saved);
    } on Object catch (e) {
      if (!mounted) return;
      final errs = nkFieldErrors(e);
      final taken = nkServerDupKeys(_d, errs);
      setState(() {
        _busy = false;
        if (taken.isNotEmpty) _taken = {..._taken, ...taken};
        _formError = errs.isEmpty
            ? nkErrorText(e)
            : (errs['items'] ?? errs['news'] ?? errs.values.first);
      });
    }
  }

  Future<void> _leave() async {
    if (_isDraft) {
      setState(() => _done = true);
      Navigator.of(context).pop(_d);
      return;
    }
    final ok = await showOmniConfirm(
      context: context,
      title: 'Rời trang?',
      message: 'Các thay đổi chưa lưu sẽ mất.',
      confirmLabel: 'Rời trang',
      destructive: true,
    );
    if (ok && mounted) {
      setState(() => _done = true);
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(nkPermsProvider);
    final kinds = nkKindsOf(
      ref.watch(nkKhoMetaProvider).valueOrNull ?? const KhoMeta(),
    );
    if (!_ready) {
      if (widget.draft case final d?) {
        _init(d);
      } else {
        final async = ref.watch(nkKhoLotProvider(widget.lotId!));
        final lot = async.valueOrNull;
        if (lot == null) {
          return Scaffold(
            appBar: const OmniAppBar(title: 'Hàng của lô'),
            body: async.hasError
                ? OmniEmptyState(
                    icon: LucideIcons.circleAlert,
                    tone: OmniEmptyTone.neutral,
                    title: 'Không tải được hàng của lô',
                    message: 'Máy chủ đang bận hoặc mất kết nối.',
                    actionLabel: 'Thử lại',
                    onAction: () =>
                        ref.invalidate(nkKhoLotProvider(widget.lotId!)),
                  )
                : const OmniSkeletonList(count: 8, height: 64),
          );
        }
        _init(NkLotDraft.of(lot), lot);
      }
    }
    final code = widget.code ?? _lot?.code ?? '';
    final readonly = (_lot?.arrived ?? false) || !perms.editItems;
    final subtitle = [
      if (code.isNotEmpty) code,
      '${_d.keptItems.length} ${Vocab.unit}',
      if (_d.keptNews.isNotEmpty) '${_d.keptNews.length} hàng mới',
    ].join(' · ');
    return PopScope(
      canPop: _done || (!_isDraft && (!_dirty || _busy)),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: OmniAppBar(
          title: 'Hàng của lô',
          subtitle: subtitle,
          actions: [
            if (!readonly)
              IconButton(
                key: const ValueKey('nk-items-more'),
                tooltip: 'Thêm thao tác',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 44,
                  height: 44,
                ),
                onPressed: _busy ? null : () => _more(kinds),
                icon: Icon(
                  LucideIcons.ellipsis,
                  size: OmniIconSize.md,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
          ],
          bottom: OmniSearchBottom(
            fieldKey: const ValueKey('nk-items-search'),
            hint: 'Model, serial, hãng, màu',
            onChanged: (v) => setState(() => _q = v),
          ),
        ),
        body: _body(context, kinds, perms, readonly),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    NkKinds kinds,
    NkPerms perms,
    bool readonly,
  ) {
    final items = _d.items;
    final dups = nkDuplicateSerialRows(items, _taken);
    var shown = nkFilterRows(items, _q);
    if (_dupOnly) {
      shown = [
        for (final n in shown)
          if (dups.contains(n)) n,
      ];
    }
    final kindName = {
      for (final k in [...kinds.unit, ...kinds.qty]) k.id: k.label,
    };
    final cost = perms.cost;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final dock = readonly
        ? null
        : OmniBottomDock(
            key: const ValueKey('nk-items-dock'),
            extra: [
              Row(
                children: [
                  // 3 : 2 — "Thêm từ Excel" dài hơn, chia đều thì xuống 2 dòng.
                  Expanded(
                    flex: 3,
                    child: OutlinedButton.icon(
                      key: const ValueKey('nk-items-excel'),
                      style: _dockButton,
                      onPressed: _busy ? null : () => _source(kinds),
                      icon: const Icon(LucideIcons.fileSpreadsheet),
                      label: const Text(
                        'Thêm từ Excel',
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                  ),
                  const SizedBox(width: OmniSpacing.sm),
                  Expanded(
                    flex: 2,
                    child: OutlinedButton.icon(
                      key: const ValueKey('nk-items-add'),
                      style: _dockButton,
                      onPressed: _busy ? null : () => _addRow(kinds, cost),
                      icon: const Icon(LucideIcons.plus),
                      label: const Text(
                        'Thêm dòng',
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            action: FilledButton(
              key: const ValueKey('nk-items-save'),
              onPressed: _busy || (!_isDraft && !_dirty)
                  ? null
                  : () => _save(kinds),
              child: Text(
                _busy
                    ? 'Đang lưu…'
                    : _isDraft
                    ? 'Xong'
                    : 'Lưu lô hàng',
              ),
            ),
          );
    return OmniDockLayer(
      dock: dock,
      body: ListView(
        key: const ValueKey('nk-items-list'),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          dock == null
              ? OmniFabLayer.listBottom(context, hasFab: false)
              : OmniDockLayer.listBottom(context, rows: 2),
        ),
        children: [
          if (_formError case final e?) ...[
            OmniBanner(
              key: const ValueKey('nk-items-error'),
              tone: OmniBannerTone.danger,
              title: 'Chưa lưu được',
              message: e,
            ),
            const SizedBox(height: OmniSpacing.md),
          ],
          if (readonly) ...[
            OmniBanner(
              key: const ValueKey('nk-items-readonly'),
              tone: OmniBannerTone.info,
              icon: LucideIcons.lock,
              message: (_lot?.arrived ?? false)
                  ? 'Lô đã về kho: không sửa danh sách hàng được nữa.'
                  : 'Cần quyền “Lập phiếu nhập kho” và “Xem giá Yên, giá vốn” '
                        'để sửa danh sách hàng.',
            ),
            const SizedBox(height: OmniSpacing.md),
          ],
          if (dups.isNotEmpty) ...[
            OmniBanner(
              key: const ValueKey('nk-items-dups'),
              tone: OmniBannerTone.danger,
              icon: LucideIcons.triangleAlert,
              message: '${dups.length} dòng serial trùng',
              actionLabel: _dupOnly ? 'Hiện tất cả' : 'Xem',
              onAction: () => setState(() => _dupOnly = !_dupOnly),
            ),
            const SizedBox(height: OmniSpacing.md),
          ],
          OmniGroupSection(
            key: const ValueKey('nk-items-units'),
            title: 'Hàng cũ · theo từng ${Vocab.unit}',
            dividerIndent: 16,
            trailingTitle: Text(
              '${_d.keptItems.length} ${Vocab.unit}',
              style: OmniType.caption.copyWith(
                color: muted,
                fontFeatures: OmniType.tabular,
              ),
            ),
            children: [
              for (final n in shown)
                _ItemRowTile(
                  key: ValueKey('nk-item-$n'),
                  row: items[n],
                  dupOf: dups.contains(n) ? nkDuplicateOf(items, n) : null,
                  dup: dups.contains(n),
                  cost: cost,
                  currency: _d.fxCurrency,
                  onTap: readonly || _busy
                      ? null
                      : () => _editItem(n, kinds, cost),
                ),
              if (shown.isEmpty)
                OmniGroupRow(
                  title: items.isEmpty
                      ? 'Lô chưa có danh sách ${Vocab.unit}'
                      : 'Không có ${Vocab.unit} khớp',
                  subtitle: items.isEmpty && !readonly
                      ? 'Thêm từ Excel hoặc Thêm dòng.'
                      : null,
                  chevron: false,
                ),
            ],
          ),
          if (_q.trim().isNotEmpty || _dupOnly)
            Padding(
              padding: const EdgeInsets.only(top: OmniSpacing.xs),
              child: Text(
                'Đang hiện ${shown.length} trên ${items.length} ${Vocab.unit} · các ${Vocab.unit} '
                'đang ẩn vẫn được lưu',
                style: OmniType.caption.copyWith(color: muted),
              ),
            ),
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupSection(
            key: const ValueKey('nk-items-news'),
            title: 'Hàng mới đi chung lô',
            dividerIndent: 16,
            trailingTitle: Text(
              '${_d.keptNews.length} model',
              style: OmniType.caption.copyWith(
                color: muted,
                fontFeatures: OmniType.tabular,
              ),
            ),
            children: [
              for (var n = 0; n < _d.news.length; n++)
                OmniMoneyRow(
                  key: ValueKey('nk-news-$n'),
                  title: _d.news[n].name.isEmpty
                      ? '(Chưa có model)'
                      : _d.news[n].name,
                  amount: '× ${NkFormat.number(_d.news[n].qty)}',
                  subtitle: Text(
                    [
                      kindName[_d.news[n].kindId] ?? '',
                      if (cost && _d.news[n].yen != null)
                        '${NkFormat.fx(_d.news[n].yen!, _d.fxCurrency)} / chiếc',
                      if (_d.news[n].rt != null)
                        'lẻ ${NkFormat.vnd(_d.news[n].rt!)}',
                    ].where((s) => s.isNotEmpty).join(' · '),
                    maxLines: 2,
                  ),
                  subtitleMaxLines: 2,
                  onTap: readonly || _busy
                      ? null
                      : () => _editNews(n, kinds, cost),
                ),
              if (_d.news.isEmpty)
                const OmniGroupRow(title: 'Chưa có hàng mới', chevron: false),
            ],
          ),
        ],
      ),
    );
  }
}

/// Một cây trong danh sách: tên, ¥, "serial · màu · lẻ …"; serial trùng đỏ
/// "trùng dòng N"; nhãn Trùng serial / Đặt trước / Bán lẻ / Thiếu Model.
class _ItemRowTile extends StatelessWidget {
  const _ItemRowTile({
    super.key,
    required this.row,
    required this.dup,
    required this.cost,
    this.dupOf,
    this.onTap,
    this.currency = 'JPY',
  });

  final NkItemRow row;
  final bool dup;
  final int? dupOf;
  final bool cost;
  final VoidCallback? onTap;

  /// Ngoại tệ của lô (đa ngành Đợt 4; JPY như cũ).
  final String currency;

  @override
  Widget build(BuildContext context) {
    final noModel = row.model.trim().isEmpty;
    final sub = dup
        ? [
            row.serial ?? '',
            dupOf == null ? 'đã có trong tồn kho' : 'trùng dòng ${dupOf! + 1}',
          ].join(' · ')
        : [
            row.serial ?? 'Chưa có serial',
            ?row.color,
            if (row.rt != null) 'lẻ ${NkFormat.vnd(row.rt!)}',
          ].join(' · ');
    return OmniMoneyRow(
      title: noModel ? '(Chưa có model)' : row.name,
      amount: cost && row.yen != null ? NkFormat.fx(row.yen!, currency) : null,
      subtitle: Text(
        sub,
        maxLines: 2,
        style: dup ? TextStyle(color: OmniColors.dangerTextOf(context)) : null,
      ),
      subtitleMaxLines: 2,
      status: dup
          ? const OmniStatusLabel(label: 'Trùng serial', tone: OmniTone.danger)
          : noModel
          ? const OmniStatusLabel(label: 'Thiếu Model', tone: OmniTone.danger)
          : row.hasPre
          ? const OmniStatusLabel(label: 'Đặt trước', tone: OmniTone.info)
          : row.retailOnly
          ? const OmniStatusLabel(label: 'Bán lẻ')
          : null,
      onTap: onTap,
    );
  }
}

/// Kết quả thẻ sửa một dòng: dòng mới, xoá, hoặc vị trí mới.
typedef _RowEdit<T> = ({T row, bool delete, int? moveTo});

/// Sửa một cây tại chỗ (artifact nk-lot-item-edit): 6 ô chính (Loại hàng,
/// Model, Serial, Màu sắc, Giá Yên thực tế, Giá lẻ) + dòng gập "Hãng, size,
/// pedal, invoice, sỉ, bán lẻ"; Vị trí ↑ ↓; Xoá dòng · Xong.
class _ItemSheet extends StatefulWidget {
  const _ItemSheet({
    required this.row,
    required this.index,
    required this.count,
    required this.kinds,
    required this.cost,
    this.dupOf,
    this.taken = false,
    this.isNew = false,
    this.onPre,
    this.currency = 'JPY',
  });

  final NkItemRow row;
  final int index;
  final int count;
  final int? dupOf;
  final bool taken;
  final NkKinds kinds;
  final bool cost;
  final bool isNew;

  /// Cây đặt trước: dòng "Đặt trước · Sửa" đóng thẻ rồi mở hộp Sửa đặt trước.
  final VoidCallback? onPre;

  /// Ngoại tệ của lô (đa ngành Đợt 4; JPY như cũ).
  final String currency;

  @override
  State<_ItemSheet> createState() => _ItemSheetState();
}

class _ItemSheetState extends State<_ItemSheet> {
  late NkItemRow _r = widget.row;
  late int _pos = widget.index;
  bool _more = false;

  Future<String?> _text(String title, String? value, int max) async {
    final v = await showOmniPrompt(
      context: context,
      title: title,
      confirmLabel: 'Xong',
      initialValue: value ?? '',
      maxLength: max,
      optional: true,
      fieldKey: ValueKey('nk-item-input-$title'),
    );
    return v?.trim();
  }

  Future<int?> _money(
    String title,
    int? value,
    String unit, [
    int decimals = 0,
  ]) async {
    final v = await showMoneyKeypad(
      context: context,
      title: title,
      initial: value,
      unit: unit,
      decimals: decimals,
    );
    return v;
  }

  String get _cur => widget.currency;

  void _put(NkItemRow r) => setState(() => _r = r);

  @override
  Widget build(BuildContext context) {
    final kindName = {for (final k in widget.kinds.unit) k.id: k.label};
    final danger = OmniColors.dangerTextOf(context);
    final dupNote = widget.dupOf != null
        ? 'trùng serial dòng ${widget.dupOf! + 1}'
        : widget.taken
        ? 'serial đã có trong tồn kho'
        : null;
    final moreFilled = [
      (_r.brand ?? '').isNotEmpty,
      (_r.size ?? '').isNotEmpty,
      (_r.pedal ?? '').isNotEmpty,
      _r.invoiceYen != null,
      _r.ws != null,
      _r.retailOnly,
    ].where((x) => x).length;
    Widget? add(bool empty) => empty ? const NkAddText() : null;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: widget.isNew
            ? '${Vocab.unitCap} mới'
            : (_r.name.isEmpty ? '(Chưa có model)' : _r.name),
        subtitle: ['Dòng ${widget.index + 1}', ?dupNote].join(' · '),
      ),
      footer: Row(
        children: [
          if (!widget.isNew) ...[
            Expanded(
              child: OutlinedButton(
                key: const ValueKey('nk-item-delete'),
                style: OutlinedButton.styleFrom(foregroundColor: danger),
                onPressed: () => Navigator.of(context).pop<_RowEdit<NkItemRow>>(
                  (row: _r, delete: true, moveTo: null),
                ),
                child: const Text('Xoá dòng'),
              ),
            ),
            const SizedBox(width: OmniSpacing.sm),
          ],
          Expanded(
            child: FilledButton(
              key: const ValueKey('nk-item-done'),
              onPressed: () => Navigator.of(context).pop<_RowEdit<NkItemRow>>((
                row: _r,
                delete: false,
                moveTo: _pos == widget.index ? null : _pos,
              )),
              child: const Text('Xong'),
            ),
          ),
        ],
      ),
      children: [
        if (widget.onPre case final onPre?) ...[
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('nk-item-pre'),
                title: 'Đặt trước',
                subtitle: 'Giá bán, ghi chú, bỏ đặt trước',
                trailing: const OmniStatusLabel(
                  label: 'Đặt trước',
                  tone: OmniTone.info,
                ),
                onTap: () {
                  onPre();
                  Navigator.of(context).pop();
                },
              ),
            ],
          ),
          const SizedBox(height: OmniGroupSection.sheetGap),
        ],
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('nk-item-kind'),
              title: 'Loại hàng',
              value: kindName[_r.kindId] ?? 'Chưa chọn',
              onTap: () async {
                final v = await showInvOptions<String>(
                  context: context,
                  title: 'Loại hàng',
                  options: [for (final k in widget.kinds.unit) (k.id, k.label)],
                  selected: _r.kindId,
                );
                if (v?.value != null) _put(_r.copyWith(kindId: v!.value));
              },
            ),
            OmniGroupRow(
              key: const ValueKey('nk-item-model'),
              title: 'Model',
              value: _r.model.isEmpty ? null : _r.model,
              trailing: add(_r.model.isEmpty),
              error: _r.model.trim().isEmpty && _r.filled
                  ? 'Mỗi ${Vocab.unit} cần có Model'
                  : null,
              onTap: () async {
                final v = await _text('Model', _r.model, 120);
                if (v != null) _put(_r.copyWith(model: v));
              },
            ),
            OmniGroupRow(
              key: const ValueKey('nk-item-serial'),
              title: 'Serial',
              value: _r.serial,
              trailing: add((_r.serial ?? '').isEmpty),
              error: dupNote == null || _r.serial != widget.row.serial
                  ? null
                  : 'Trùng serial',
              onTap: () async {
                final v = await _text('Serial', _r.serial, 60);
                if (v != null) {
                  _put(_r.copyWith(serial: () => v.isEmpty ? null : v));
                }
              },
            ),
            OmniGroupRow(
              key: const ValueKey('nk-item-color'),
              title: 'Màu sắc',
              value: _r.color,
              trailing: add((_r.color ?? '').isEmpty),
              onTap: () async {
                final v = await _text('Màu sắc', _r.color, 60);
                if (v != null) {
                  _put(_r.copyWith(color: () => v.isEmpty ? null : v));
                }
              },
            ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.sheetGap),
        OmniGroupSection(
          children: [
            if (widget.cost)
              OmniGroupRow(
                key: const ValueKey('nk-item-yen'),
                title: NkGridCol.yen.labelFor(_cur),
                value: _r.yen == null ? null : NkFormat.fx(_r.yen!, _cur),
                trailing: add(_r.yen == null),
                onTap: () async {
                  final v = await _money(
                    NkGridCol.yen.labelFor(_cur),
                    _r.yen,
                    NkFormat.fxUnit(_cur),
                    FxMoney.exponent(_cur),
                  );
                  if (v != null) _put(_r.copyWith(yen: () => v > 0 ? v : null));
                },
              ),
            OmniGroupRow(
              key: const ValueKey('nk-item-rt'),
              title: 'Giá lẻ',
              value: _r.rt == null ? null : NkFormat.vnd(_r.rt!),
              trailing: add(_r.rt == null),
              onTap: () async {
                final v = await _money('Giá lẻ (đ)', _r.rt, 'đ');
                if (v != null) _put(_r.copyWith(rt: () => v > 0 ? v : null));
              },
            ),
            if (!_more)
              OmniGroupRow(
                key: const ValueKey('nk-item-more'),
                title: 'Hãng, size, pedal, invoice, sỉ, bán lẻ',
                value: '$moreFilled/6',
                onTap: () => setState(() => _more = true),
              )
            else ...[
              for (final (key, title, value, max) in [
                ('brand', 'Hãng', _r.brand, 60),
                ('size', 'Size', _r.size, 20),
                ('pedal', 'Pedal', _r.pedal, 10),
              ])
                OmniGroupRow(
                  key: ValueKey('nk-item-$key'),
                  title: title,
                  value: value,
                  trailing: add((value ?? '').isEmpty),
                  onTap: () async {
                    final v = await _text(title, value, max);
                    if (v == null) return;
                    String? f() => v.isEmpty ? null : v;
                    _put(switch (key) {
                      'brand' => _r.copyWith(brand: f),
                      'size' => _r.copyWith(size: f),
                      _ => _r.copyWith(pedal: f),
                    });
                  },
                ),
              if (widget.cost)
                OmniGroupRow(
                  key: const ValueKey('nk-item-invoice'),
                  title: NkGridCol.invoiceYen.labelFor(_cur),
                  value: _r.invoiceYen == null
                      ? null
                      : NkFormat.fx(_r.invoiceYen!, _cur),
                  trailing: add(_r.invoiceYen == null),
                  onTap: () async {
                    final v = await _money(
                      NkGridCol.invoiceYen.labelFor(_cur),
                      _r.invoiceYen,
                      NkFormat.fxUnit(_cur),
                      FxMoney.exponent(_cur),
                    );
                    if (v != null) {
                      _put(_r.copyWith(invoiceYen: () => v > 0 ? v : null));
                    }
                  },
                ),
              OmniGroupRow(
                key: const ValueKey('nk-item-ws'),
                title: 'Giá sỉ',
                value: _r.ws == null ? null : NkFormat.vnd(_r.ws!),
                trailing: add(_r.ws == null),
                onTap: () async {
                  final v = await _money('Giá sỉ (đ)', _r.ws, 'đ');
                  if (v != null) _put(_r.copyWith(ws: () => v > 0 ? v : null));
                },
              ),
              OmniGroupRow(
                key: const ValueKey('nk-item-retail'),
                title: 'Dành bán lẻ',
                chevron: false,
                trailing: Switch.adaptive(
                  value: _r.retailOnly,
                  onChanged: (v) => _put(_r.copyWith(retailOnly: v)),
                ),
              ),
            ],
          ],
        ),
        if (!widget.isNew && widget.count > 1) ...[
          const SizedBox(height: OmniGroupSection.sheetGap),
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('nk-item-pos'),
                title: 'Vị trí trong lô',
                value: '${_pos + 1}/${widget.count}',
                chevron: false,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      key: const ValueKey('nk-item-up'),
                      tooltip: 'Đưa dòng ${_pos + 1} lên',
                      onPressed: _pos <= 0
                          ? null
                          : () => setState(() => _pos--),
                      icon: const Icon(LucideIcons.arrowUp),
                    ),
                    IconButton(
                      key: const ValueKey('nk-item-down'),
                      tooltip: 'Đưa dòng ${_pos + 1} xuống',
                      onPressed: _pos >= widget.count - 1
                          ? null
                          : () => setState(() => _pos++),
                      icon: const Icon(LucideIcons.arrowDown),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Sửa một dòng hàng mới: loại (theo số lượng), hãng, model, màu, số lượng,
/// giá ¥ / chiếc, giá sỉ, giá lẻ.
class _NewsSheet extends StatefulWidget {
  const _NewsSheet({
    required this.row,
    required this.isNew,
    required this.kinds,
    required this.cost,
    this.currency = 'JPY',
  });

  final NkNewsRow row;
  final bool isNew;
  final NkKinds kinds;
  final bool cost;

  /// Ngoại tệ của lô (đa ngành Đợt 4; JPY như cũ).
  final String currency;

  @override
  State<_NewsSheet> createState() => _NewsSheetState();
}

class _NewsSheetState extends State<_NewsSheet> {
  late NkNewsRow _r = widget.row;

  void _put(NkNewsRow r) => setState(() => _r = r);

  Future<String?> _text(String title, String? value, int max) async {
    final v = await showOmniPrompt(
      context: context,
      title: title,
      confirmLabel: 'Xong',
      initialValue: value ?? '',
      maxLength: max,
      optional: true,
      fieldKey: ValueKey('nk-news-input-$title'),
    );
    return v?.trim();
  }

  @override
  Widget build(BuildContext context) {
    final kindName = {for (final k in widget.kinds.qty) k.id: k.label};
    Widget? add(bool empty) => empty ? const NkAddText() : null;
    Future<int?> money(String t, int? v, String unit, [int decimals = 0]) =>
        showMoneyKeypad(
          context: context,
          title: t,
          initial: v,
          unit: unit,
          decimals: decimals,
        );
    final cur = widget.currency;
    final yenTitle = FxMoney.isLegacy(cur)
        ? 'Giá Yên / chiếc'
        : 'Giá $cur / chiếc';
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: widget.isNew
            ? 'Hàng mới'
            : (_r.name.isEmpty ? '(Chưa có model)' : _r.name),
        subtitle: 'Hàng mới đi chung lô · theo số lượng',
      ),
      footer: Row(
        children: [
          if (!widget.isNew) ...[
            Expanded(
              child: OutlinedButton(
                key: const ValueKey('nk-news-delete'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: OmniColors.dangerTextOf(context),
                ),
                onPressed: () => Navigator.of(context).pop<_RowEdit<NkNewsRow>>(
                  (row: _r, delete: true, moveTo: null),
                ),
                child: const Text('Xoá dòng'),
              ),
            ),
            const SizedBox(width: OmniSpacing.sm),
          ],
          Expanded(
            child: FilledButton(
              key: const ValueKey('nk-news-done'),
              onPressed: () => Navigator.of(context).pop<_RowEdit<NkNewsRow>>((
                row: _r,
                delete: false,
                moveTo: null,
              )),
              child: const Text('Xong'),
            ),
          ),
        ],
      ),
      children: [
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('nk-news-kind'),
              title: 'Loại hàng',
              value: kindName[_r.kindId] ?? 'Chưa chọn',
              onTap: () async {
                final v = await showInvOptions<String>(
                  context: context,
                  title: 'Loại hàng',
                  options: [for (final k in widget.kinds.qty) (k.id, k.label)],
                  selected: _r.kindId,
                );
                if (v?.value != null) _put(_r.copyWith(kindId: v!.value));
              },
            ),
            for (final (key, title, value, max) in [
              ('brand', 'Hãng', _r.brand, 60),
              ('model', 'Model / tên hàng', _r.model, 120),
              ('color', 'Màu sắc', _r.color, 60),
            ])
              OmniGroupRow(
                key: ValueKey('nk-news-$key'),
                title: title,
                value: (value ?? '').isEmpty ? null : value,
                trailing: add((value ?? '').isEmpty),
                onTap: () async {
                  final v = await _text(title, value, max);
                  if (v == null) return;
                  String? f() => v.isEmpty ? null : v;
                  _put(switch (key) {
                    'brand' => _r.copyWith(brand: f),
                    'model' => _r.copyWith(model: v),
                    _ => _r.copyWith(color: f),
                  });
                },
              ),
            OmniGroupRow(
              key: const ValueKey('nk-news-qty'),
              title: 'Số lượng',
              value: '${NkFormat.number(_r.qty)} chiếc',
              error: _r.qty < 1 ? 'Số lượng ít nhất 1' : null,
              onTap: () async {
                final v = await money('Số lượng', _r.qty, ' chiếc');
                if (v != null) _put(_r.copyWith(qty: v));
              },
            ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.sheetGap),
        OmniGroupSection(
          children: [
            if (widget.cost)
              OmniGroupRow(
                key: const ValueKey('nk-news-yen'),
                title: yenTitle,
                value: _r.yen == null ? null : NkFormat.fx(_r.yen!, cur),
                trailing: add(_r.yen == null),
                onTap: () async {
                  final v = await money(
                    yenTitle,
                    _r.yen,
                    NkFormat.fxUnit(cur),
                    FxMoney.exponent(cur),
                  );
                  if (v != null) _put(_r.copyWith(yen: () => v > 0 ? v : null));
                },
              ),
            OmniGroupRow(
              key: const ValueKey('nk-news-ws'),
              title: 'Giá sỉ',
              value: _r.ws == null ? null : NkFormat.vnd(_r.ws!),
              trailing: add(_r.ws == null),
              onTap: () async {
                final v = await money('Giá sỉ (đ)', _r.ws, 'đ');
                if (v != null) _put(_r.copyWith(ws: () => v > 0 ? v : null));
              },
            ),
            OmniGroupRow(
              key: const ValueKey('nk-news-rt'),
              title: 'Giá lẻ',
              value: _r.rt == null ? null : NkFormat.vnd(_r.rt!),
              trailing: add(_r.rt == null),
              onTap: () async {
                final v = await money('Giá lẻ (đ)', _r.rt, 'đ');
                if (v != null) _put(_r.copyWith(rt: () => v > 0 ? v : null));
              },
            ),
          ],
        ),
      ],
    );
  }
}
