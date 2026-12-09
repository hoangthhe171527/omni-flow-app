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
import '../../inventory/domain/kho_models.dart';
import '../../inventory/inventory.dart' show showInvOptions, showMoneyKeypad;
import '../application/nk_actions.dart';
import '../application/nk_providers.dart';
import '../domain/nk_format.dart';
import '../domain/nk_lot_form.dart';
import '../domain/nk_lot_grid.dart';
import 'lot_ops_sheets.dart';
import 'lot_paste_page.dart';
import 'widgets/nk_fields.dart';

part 'lot_items_sheets.dart';
part 'lot_items_body.dart';
part 'lot_items_actions.dart';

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

  /// Cho extension ở file part gọi setState (thành viên @protected của State).
  void _setState(VoidCallback fn) => setState(fn);
}
