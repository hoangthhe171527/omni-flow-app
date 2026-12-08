import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/error/app_exception.dart';
import '../../../core/files/file_io.dart';
import '../../../core/nav/shell_bar_inset.dart';
import '../../../core/nav/shell_tab_routes.dart';
import '../../../core/search/omni_fold.dart';
import '../../../core/sheet/sheet_file.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/fx_money.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../import/routes.dart';
import '../application/kho_moi_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_lot_models.dart';
import '../domain/kho_lots_view.dart';
import '../domain/kho_suppliers.dart';
import '../routes.dart';
import 'supplier_form_page.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_moi_ui.dart';

/// Mở lô từ hồ sơ NCC: Kho mở lô Kho, Nhập khẩu mở Chi tiết lô NK ngay dưới
/// tab Nhà cung cấp.
typedef KhoSupplierOpenLot = void Function(BuildContext context, KhoLot lot);

/// Mở màn con theo ĐƯỜNG DẪN TƯƠNG ĐỐI với màn đang đứng: màn NCC nằm dưới
/// Kho (`/kho/suppliers`), Nhập khẩu (`/import/suppliers`) và bản sao tab
/// (`/a/…`) — đẩy tương đối thì thanh tab giữ đúng mục.
Future<T?> _pushSub<T extends Object?>(
  BuildContext context,
  String sub, {
  Map<String, String> query = const {},
}) {
  final base = GoRouterState.of(context).matchedLocation;
  final path = base.endsWith('/') ? '$base$sub' : '$base/$sub';
  final uri = Uri(path: path, queryParameters: query.isEmpty ? null : query);
  return GoRouter.of(context).push<T>(uri.toString());
}

/// Về màn cha (mở thẳng bằng liên kết, không có màn trước).
void _goParent(BuildContext context) {
  final router = GoRouter.maybeOf(context);
  if (router == null) return;
  final loc = GoRouterState.of(context).matchedLocation;
  final cut = loc.lastIndexOf('/');
  if (cut > 0) router.go(loc.substring(0, cut));
}

/// Nhà cung cấp (artifact nk-suppliers, duyệt 07/12/2026) — một màn cho cả
/// Kho và Nhập khẩu như web `suppliers-page.tsx`: ô tìm (mã, tên), thẻ tổng
/// (Còn phải trả · trả trước, số cây theo các lô, lô đang về, số NCC — tính
/// từ lô như web `statOf`; tiền chỉ khi `kho.cost`), phân đoạn Đang / Ngừng
/// giao dịch, ⇩ Xuất Excel "nha-cung-cap", nút + Thêm nhà cung cấp
/// (`kho.write`). Chạm NCC mở hồ sơ ngay dưới màn này (giữ tab).
class SuppliersPage extends ConsumerStatefulWidget {
  const SuppliersPage({
    super.key,
    this.tabRoute = InventoryRoutes.khoSuppliers,
    this.fallbackPath = InventoryRoutes.khoLotsPath,
  });

  /// Tên route của màn ở thanh tab / "Thêm" của ứng dụng đang mở.
  final String tabRoute;

  /// Màn về khi mở thẳng (không phải tab) mà không có màn trước.
  final String fallbackPath;

  @override
  ConsumerState<SuppliersPage> createState() => _SuppliersPageState();
}

class _SuppliersPageState extends ConsumerState<SuppliersPage> {
  String _q = '';
  bool _offTab = false;
  bool _saving = false;

  Future<void> _create() async {
    final saved = await openKhoSupplierForm(context);
    if (saved == null || !mounted) return;
    if (saved.newLot) {
      await _pushSub<void>(context, saved.supplier.id, query: {'newLot': '1'});
    }
  }

  Future<void> _export(List<KhoSupplier> rows) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final bytes = buildXlsx('Nhà cung cấp', khoSuppliersExportRows(rows));
      final done = await ref.read(bytesFileSaverProvider)(
        fileName: khoSuppliersExportFile,
        bytes: bytes,
      );
      if (done && mounted) {
        showOmniToast(
          context,
          'Đã lưu $khoSuppliersExportFile · ${rows.length} nhà cung cấp',
        );
      }
    } on FileAccessError catch (e) {
      if (mounted) showOmniToast(context, e.message);
    } on Object {
      if (mounted) showOmniToast(context, 'Không lưu được tệp Excel.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoSupplierPermsProvider);
    final sups = ref.watch(khoSuppliersProvider);
    final lots = ref.watch(khoLotsProvider);
    final subPage = !ShellTabRoutes.reachable(context, widget.tabRoute);
    final q = _q.trim();
    final matched = [
      for (final s in sups.valueOrNull ?? const <KhoSupplier>[])
        if (omniMatches('${s.code} ${s.name}', q)) s,
    ];
    return Scaffold(
      appBar: OmniAppBar(
        title: 'Nhà cung cấp',
        showAccount: !subPage,
        fallbackBack: subPage
            ? () => GoRouter.maybeOf(context)?.go(widget.fallbackPath)
            : null,
        actions: [
          if (perms.read && matched.isNotEmpty)
            IconButton(
              key: const ValueKey('kho-sup-export'),
              tooltip: 'Xuất Excel',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              onPressed: _saving ? null : () => _export(matched),
              icon: Icon(
                LucideIcons.download,
                size: OmniIconSize.md,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
        ],
        bottom: perms.read
            ? OmniSearchBottom(
                fieldKey: const ValueKey('kho-sup-search'),
                hint: 'Tên nhà cung cấp',
                onChanged: (v) => setState(() => _q = v),
              )
            : null,
      ),
      body: OmniFabLayer(
        fab: perms.read && perms.write
            ? OmniLiquidFab(
                key: const ValueKey('kho-sup-new'),
                tooltip: 'Thêm nhà cung cấp',
                onPressed: (_) => _create(),
              )
            : null,
        body: !perms.read
            ? const OmniEmptyState(
                icon: LucideIcons.lock,
                title: 'Chưa có quyền xem nhà cung cấp',
                message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
              )
            : OmniAsyncView<(List<KhoSupplier>, List<KhoLot>)>(
                value: _both(sups, lots),
                onRetry: () => ref
                  ..invalidate(khoSuppliersProvider)
                  ..invalidate(khoLotsProvider),
                loading: const OmniSkeletonList(count: 5, height: 72),
                data: (v) => _list(context, perms, v.$1, matched, v.$2),
              ),
      ),
    );
  }

  static AsyncValue<(A, B)> _both<A, B>(AsyncValue<A> a, AsyncValue<B> b) {
    if (a.hasError) {
      return AsyncError(a.error!, a.stackTrace ?? StackTrace.empty);
    }
    if (b.hasError) {
      return AsyncError(b.error!, b.stackTrace ?? StackTrace.empty);
    }
    if (a.hasValue && b.hasValue) {
      return AsyncData((a.value as A, b.value as B));
    }
    return const AsyncLoading();
  }

  Widget _list(
    BuildContext context,
    KhoSupplierPerms perms,
    List<KhoSupplier> all,
    List<KhoSupplier> matched,
    List<KhoLot> lots,
  ) {
    final bySup = khoLotsBySupplier(lots);
    final offN = matched.where((s) => s.off).length;
    final rows = [
      for (final s in matched)
        if (s.off == _offTab) s,
    ];
    final bottom = perms.write
        ? OmniFabLayer.listBottom(context, hasFab: true)
        : ShellBarInset.coveredBottom(context) + 24;
    return RefreshIndicator(
      onRefresh: () async {
        ref
          ..invalidate(khoLotsProvider)
          ..invalidate(khoSuppliersProvider);
        await ref.read(khoSuppliersProvider.future);
      },
      child: CustomScrollView(
        key: const ValueKey('kho-sup-list'),
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            sliver: SliverList.list(
              children: [
                if (all.isNotEmpty) ...[
                  _hero(perms, KhoSupStat.of(lots), matched.length),
                  const SizedBox(height: OmniGroupSection.gap),
                  OmniSegmented(
                    key: const ValueKey('kho-sup-seg'),
                    labels: const ['Đang giao dịch', 'Ngừng giao dịch'],
                    counts: [matched.length - offN, offN],
                    index: _offTab ? 1 : 0,
                    onChanged: (i) => setState(() => _offTab = i == 1),
                  ),
                  const SizedBox(height: OmniGroupSection.gap),
                ],
              ],
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, bottom),
            sliver: rows.isNotEmpty
                ? OmniSliverGroup(
                    key: const ValueKey('kho-sup-rows'),
                    dividerIndent: 16,
                    itemCount: rows.length,
                    itemBuilder: (context, i) => _SupplierRow(
                      key: ValueKey('kho-sup-${rows[i].id}'),
                      supplier: rows[i],
                      stat: KhoSupStat.of(bySup[rows[i].id] ?? const []),
                      cost: perms.cost,
                      onTap: () => _pushSub<void>(context, rows[i].id),
                    ),
                  )
                : SliverToBoxAdapter(child: _empty(perms, all)),
          ),
        ],
      ),
    );
  }

  Widget _empty(KhoSupplierPerms perms, List<KhoSupplier> all) {
    if (all.isEmpty) {
      return OmniEmptyState(
        compact: true,
        icon: LucideIcons.store,
        title: 'Chưa có nhà cung cấp',
        message: 'Thêm nhà cung cấp để tạo đơn mua và theo dõi công nợ.',
        actionLabel: perms.write ? 'Thêm nhà cung cấp' : null,
        onAction: perms.write ? _create : null,
      );
    }
    if (_q.trim().isNotEmpty) {
      return OmniEmptyState.filtered(
        title: 'Không có nhà cung cấp khớp "${_q.trim()}"',
      );
    }
    return OmniEmptyState(
      compact: true,
      icon: LucideIcons.store,
      title: _offTab
          ? 'Không có nhà cung cấp ngừng giao dịch'
          : 'Không có nhà cung cấp đang giao dịch',
    );
  }

  /// Thẻ tổng (nhãn web `suppliers.kpi.*`).
  Widget _hero(KhoSupplierPerms perms, KhoSupStat all, int count) {
    final stats = [
      OmniTotalStat(
        key: const ValueKey('kho-sup-units'),
        value: KhoUi.units(all.units),
        label: 'Số ${Vocab.unit} theo các lô',
      ),
      OmniTotalStat(
        key: const ValueKey('kho-sup-transit'),
        value: '${InventoryFormat.number(all.transit)} lô',
        label: 'Lô đang về',
      ),
    ];
    if (!perms.cost) {
      return OmniTotalCard(
        key: const ValueKey('kho-sup-total'),
        label: 'Nhà cung cấp',
        amount: InventoryFormat.number(count),
        stats: stats,
      );
    }
    return OmniTotalCard(
      key: const ValueKey('kho-sup-total'),
      label: 'Còn phải trả',
      trailingLabel: all.prepaid > 0
          ? 'Trả trước ${KhoUi.fxTotals(all.prepaidFx)}'
          : null,
      amount: KhoUi.fxTotals(all.dueFx),
      stats: [
        ...stats,
        OmniTotalStat(
          key: const ValueKey('kho-sup-count'),
          value: InventoryFormat.number(count),
          label: 'Nhà cung cấp',
        ),
      ],
    );
  }
}

/// Một NCC trong danh sách: tên, còn phải trả (¥, chỉ khi `kho.cost`); dòng
/// dưới "NCC001 · 12 lô · 296 cây · 2 đang về", NCC chưa có lô ghi loại.
class _SupplierRow extends StatelessWidget {
  const _SupplierRow({
    super.key,
    required this.supplier,
    required this.stat,
    required this.cost,
    required this.onTap,
  });

  final KhoSupplier supplier;
  final KhoSupStat stat;
  final bool cost;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = supplier;
    final st = stat;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    String? amount;
    Color? color;
    if (cost) {
      if (st.lots == 0) {
        amount = '—';
        color = muted;
      } else if (st.due > 0) {
        amount = KhoUi.fxTotals(st.dueFx);
      } else if (st.prepaid > 0) {
        amount = 'Trả trước ${KhoUi.fxTotals(st.prepaidFx)}';
        color = OmniColors.successTextOf(context);
      } else {
        amount = 'Đã trả đủ';
        color = muted;
      }
    }
    final sub = st.lots == 0
        ? [s.code, khoSupplierTypeLine(s)]
        : [
            s.code,
            '${InventoryFormat.number(st.lots)} lô',
            KhoUi.units(st.units),
            if (st.openText.isNotEmpty) st.openText,
            if (cost && st.due > 0 && st.prepaid > 0)
              'trả trước ${KhoUi.fxTotals(st.prepaidFx)}',
          ];
    return OmniMoneyRow(
      title: s.name.trim().isEmpty ? s.code : s.name,
      amount: amount,
      amountColor: color,
      subtitle: Text(
        sub.where((x) => x.isNotEmpty).join(' · '),
        maxLines: 2,
        style: TextStyle(fontFeatures: OmniType.tabular),
      ),
      subtitleMaxLines: 2,
      onTap: onTap,
    );
  }
}

/// Hồ sơ nhà cung cấp (artifact nk-supplier · nk-supplier-del, duyệt
/// 07/12/2026; web `SupplierCard` + `SupplierLots`): thẻ tổng (còn phải trả,
/// tổng giá nhập, tỉ lệ tạm tính, lô đang về — tiền chỉ khi `kho.cost`),
/// Thông tin (quốc gia · tiền mua, điều kiện giao, liên hệ, điện thoại, FAX,
/// email, địa chỉ, tài khoản nhận tiền, ghi chú), tỉ lệ chốt các lô đã về,
/// các lô (trạng thái, số cây, ¥, cần trả, tỉ lệ; chạm mở lô) + "Tạo đơn mua
/// từ …" (`kho.write`, NCC nhập khẩu đang giao dịch). ⋯: Sửa · Lịch sử (quyền
/// nhật ký) · Ngừng giao dịch (hỏi lại) / Giao dịch lại · Xoá (`kho.settings`,
/// chỉ khi NCC chưa có lô; API vẫn chặn → hộp "Không xoá được" + Ngừng).
class SupplierDetailPage extends ConsumerStatefulWidget {
  const SupplierDetailPage({
    super.key,
    required this.supplierId,
    this.onOpenLot,
    this.startNewLot = false,
  });

  final String supplierId;

  /// Mở lô; null = lô Kho (`kho.lot`).
  final KhoSupplierOpenLot? onOpenLot;

  /// Vừa "Lưu và tạo đơn mua" ở danh sách (`?newLot=1`): mở ngay form lô.
  final bool startNewLot;

  @override
  ConsumerState<SupplierDetailPage> createState() => _SupplierDetailPageState();
}

class _SupplierDetailPageState extends ConsumerState<SupplierDetailPage> {
  bool _busy = false;

  String get _id => widget.supplierId;

  @override
  void initState() {
    super.initState();
    if (widget.startNewLot) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _newLot();
      });
    }
  }

  void _openLot(KhoLot lot) {
    final open = widget.onOpenLot;
    if (open != null) {
      open(context, lot);
    } else {
      context.pushNamed(
        InventoryRoutes.khoLot,
        pathParameters: {'lotId': lot.id},
      );
    }
  }

  /// "Tạo đơn mua từ …": form Lô hàng mới của Nhập khẩu điền sẵn NCC.
  Future<void> _newLot() async {
    final made = await GoRouter.of(context).pushNamed<Object?>(
      ImportRoutes.lotNew,
      queryParameters: {ImportRoutes.lotNewSupplier: _id},
    );
    if (made is KhoLot && mounted) _openLot(made);
  }

  Future<void> _run(Future<void> Function(KhoSupplierActions a) run) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await run(ref.read(khoSupplierActionsProvider));
    } on Object catch (e) {
      if (mounted) showOmniToast(context, InvUi.error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setOff(KhoSupplier s, bool off) => _run((a) async {
    await a.setOff(s.id, off);
    if (mounted) showOmniToast(context, 'Đã lưu');
  });

  Future<void> _stop(KhoSupplier s) async {
    final ok = await showOmniConfirm(
      context: context,
      title: 'Ngừng giao dịch với ${s.name}?',
      message:
          'Ngừng giao dịch thì không tạo đơn mua mới được; lô cũ và công nợ '
          'vẫn giữ nguyên.',
      confirmLabel: 'Ngừng giao dịch',
      destructive: true,
    );
    if (ok && mounted) await _setOff(s, true);
  }

  Future<void> _delete(KhoSupplier s, KhoSupplierPerms perms) async {
    final ok = await showOmniConfirm(
      context: context,
      title: 'Xoá nhà cung cấp ${s.name}?',
      message: 'Nhà cung cấp chưa có lô nào. Xoá rồi không khôi phục được.',
      confirmLabel: 'Xoá',
      destructive: true,
    );
    if (!ok || !mounted || _busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(khoSupplierActionsProvider).delete(s.id);
      if (!mounted) return;
      showOmniToast(context, 'Đã xoá nhà cung cấp');
      if (!await Navigator.of(context).maybePop() && mounted) {
        _goParent(context);
      }
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      final msg = e.firstFor('id');
      if (msg == null) {
        showOmniToast(context, InvUi.error(e));
        return;
      }
      await _blocked(s, perms, msg);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showOmniToast(context, InvUi.error(e));
    }
  }

  /// API chặn xoá (NCC còn lô, `supplier_has_lots`): gợi ý Ngừng giao dịch.
  Future<void> _blocked(
    KhoSupplier s,
    KhoSupplierPerms perms,
    String message,
  ) async {
    final stop = await showOmniGlassDialog<bool>(
      context: context,
      builder: (dialog) => OmniGlassAlert(
        key: const ValueKey('kho-sup-del-blocked'),
        title: 'Không xoá được ${s.name}',
        message: message,
        actions: [
          OmniAlertAction(
            key: const ValueKey('kho-sup-del-ok'),
            label: 'Đã hiểu',
            strong: s.off || !perms.write,
            onPressed: () => Navigator.of(dialog).pop(false),
          ),
          if (!s.off && perms.write)
            OmniAlertAction(
              key: const ValueKey('kho-sup-del-stop'),
              label: 'Ngừng',
              strong: true,
              onPressed: () => Navigator.of(dialog).pop(true),
            ),
        ],
      ),
    );
    if (stop == true && mounted) await _setOff(s, true);
  }

  Future<void> _edit(KhoSupplier s) async {
    await openKhoSupplierForm(context, supplier: s);
  }

  void _history(KhoSupplier s) {
    Navigator.of(context).push<void>(
      omniPageRoute(
        context: context,
        builder: (_) => SupplierHistoryPage(supplier: s),
      ),
    );
  }

  List<(String, IconData, String, bool)> _moreItems(
    KhoSupplier s,
    KhoSupplierPerms perms,
    List<KhoLot>? lots,
  ) => [
    if (perms.write) ('edit', LucideIcons.pencil, 'Sửa', false),
    if (perms.audit) ('history', LucideIcons.history, 'Lịch sử', false),
    if (perms.write)
      s.off
          ? ('resume', LucideIcons.rotateCcw, 'Giao dịch lại', false)
          : ('stop', LucideIcons.ban, 'Ngừng giao dịch', false),
    if (perms.settings && lots != null && lots.isEmpty)
      ('delete', LucideIcons.trash2, 'Xoá nhà cung cấp', true),
  ];

  Future<void> _more(
    KhoSupplier s,
    KhoSupplierPerms perms,
    List<KhoLot>? lots,
  ) async {
    final items = _moreItems(s, perms, lots);
    final pick = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: OmniSheetHeader(title: s.name),
        children: [
          OmniGroupSection(
            children: [
              for (final (key, icon, title, red) in items)
                OmniGroupRow(
                  key: ValueKey('kho-sup-more-$key'),
                  icon: icon,
                  title: title,
                  destructive: red,
                  chevron: !red,
                  onTap: () => Navigator.of(sheet).pop(key),
                ),
            ],
          ),
        ],
      ),
    );
    if (pick == null || !mounted) return;
    switch (pick) {
      case 'edit':
        await _edit(s);
      case 'history':
        _history(s);
      case 'stop':
        await _stop(s);
      case 'resume':
        await _setOff(s, false);
      case 'delete':
        await _delete(s, perms);
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoSupplierPermsProvider);
    final async = ref.watch(khoSupplierProvider(_id));
    final s = async.valueOrNull;
    final lotsAsync = ref.watch(khoSupplierLotsProvider(_id));
    final lots = lotsAsync.valueOrNull;
    final items = s == null || !perms.read
        ? const <(String, IconData, String, bool)>[]
        : _moreItems(s, perms, lots);
    return Scaffold(
      appBar: OmniAppBar(
        title: s == null
            ? 'Nhà cung cấp'
            : (s.name.trim().isEmpty ? s.code : s.name),
        subtitle: s == null
            ? null
            : [
                s.code,
                khoSupplierTypeLine(s),
                if (s.off) 'Ngừng giao dịch',
              ].where((x) => x.isNotEmpty).join(' · '),
        showAccount: false,
        fallbackBack: () => _goParent(context),
        actions: [
          if (s != null && items.isNotEmpty)
            IconButton(
              key: const ValueKey('kho-sup-more'),
              tooltip: 'Thêm thao tác',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              onPressed: _busy ? null : () => _more(s, perms, lots),
              icon: Icon(
                LucideIcons.ellipsis,
                size: OmniIconSize.md,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
        ],
      ),
      body: !perms.read
          ? const OmniEmptyState(
              icon: LucideIcons.lock,
              title: 'Chưa có quyền xem nhà cung cấp',
              message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
            )
          : s == null
          ? OmniAsyncView<KhoSupplier>(
              value: async,
              onRetry: () => ref.invalidate(khoSupplierProvider(_id)),
              loading: const OmniSkeletonList(count: 5, height: 56),
              data: (_) => const SizedBox.shrink(),
            )
          : RefreshIndicator(
              onRefresh: () async {
                ref
                  ..invalidate(khoSupplierLotsProvider(_id))
                  ..invalidate(khoSupplierProvider(_id));
                await ref.read(khoSupplierProvider(_id).future);
              },
              child: ListView(
                key: const ValueKey('kho-sup-detail'),
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  16,
                  4,
                  16,
                  ShellBarInset.coveredBottom(context) + 24,
                ),
                children: _body(context, s, perms, lotsAsync),
              ),
            ),
    );
  }

  List<Widget> _body(
    BuildContext context,
    KhoSupplier s,
    KhoSupplierPerms perms,
    AsyncValue<List<KhoLot>> lotsAsync,
  ) {
    final lots = lotsAsync.valueOrNull ?? const <KhoLot>[];
    final st = KhoSupStat.of(lots);
    final closed = khoClosedRateLots(lots);
    final canLot = perms.write && !s.off && s.type == 'import';
    String? has(String? v) => (v ?? '').trim().isEmpty ? null : v!.trim();
    final info = <Widget>[
      OmniGroupRow(
        key: const ValueKey('kho-sup-country'),
        title: 'Quốc gia · tiền mua',
        value: '${has(s.country) ?? '—'} · ${s.currency}',
        chevron: false,
      ),
      if (!perms.cost && s.rate0 != null)
        OmniGroupRow(
          title: 'Tỉ lệ tạm tính',
          value:
              '${KhoUi.rate(s.rate0)} '
              '${FxMoney.rateUnitD(FxMoney.lotCode(s.currency))}',
          chevron: false,
        ),
      if (has(s.inco0) != null || has(s.iplace0) != null)
        OmniGroupRow(
          key: const ValueKey('kho-sup-inco'),
          title: 'Điều kiện giao',
          value: [?has(s.inco0), ?has(s.iplace0)].join(' · '),
          chevron: false,
        ),
      if (has(s.contact) case final v?)
        OmniGroupRow(title: 'Người liên hệ', value: v, chevron: false),
      if (has(s.phone) case final v?)
        OmniGroupRow(
          key: const ValueKey('kho-sup-phone'),
          title: 'Điện thoại',
          value: v,
          chevron: false,
          onTap: () => _copy(v, 'Đã chép số điện thoại.'),
        ),
      if (has(s.fax) case final v?)
        OmniGroupRow(title: 'FAX', value: v, chevron: false),
      if (has(s.email) case final v?)
        OmniGroupRow(
          title: 'Email',
          value: v,
          chevron: false,
          onTap: () => _copy(v, 'Đã chép email.'),
        ),
      if (has(s.address) case final v?)
        OmniGroupRow(title: 'Địa chỉ', subtitle: v, chevron: false),
      if (s.accounts.isNotEmpty)
        OmniGroupRow(
          key: const ValueKey('kho-sup-accts'),
          title: 'Tài khoản nhận tiền',
          value: '${s.accounts.length} tài khoản',
          onTap: () => _accounts(s),
        ),
      if (has(s.note) case final v?)
        OmniGroupRow(title: 'Ghi chú', subtitle: v, chevron: false),
    ];
    return [
      if (lotsAsync.hasValue)
        _hero(s, st, perms)
      else
        const InvSkeleton(count: 1, height: 120),
      const SizedBox(height: OmniGroupSection.gap),
      OmniGroupSection(
        key: const ValueKey('kho-sup-info'),
        title: 'Thông tin',
        dividerIndent: 14,
        children: info,
      ),
      if (closed.isNotEmpty) ...[
        const SizedBox(height: OmniGroupSection.gap),
        OmniGroupSection(
          key: const ValueKey('kho-sup-rates'),
          title: 'Tỉ lệ chốt các lô đã về',
          dividerIndent: 14,
          footer: 'Dùng để gợi ý tỉ lệ tạm cho lô mới thay vì mặc định 200.',
          children: [
            OmniGroupRow(
              key: const ValueKey('kho-sup-rates-row'),
              title: [
                for (final l in closed.take(3)) KhoUi.rate(l.closedRate),
              ].join(' · '),
              value: '${closed.length} lô',
              onTap: () => _rates(s, closed),
            ),
          ],
        ),
      ],
      const SizedBox(height: OmniGroupSection.gap),
      OmniGroupSection(
        key: const ValueKey('kho-sup-lots'),
        title: 'Các lô · ${InventoryFormat.number(st.lots)}',
        dividerIndent: 16,
        children: [
          if (lotsAsync.hasError)
            OmniGroupRow(
              title: 'Không tải được lô',
              subtitle: 'Chạm để thử lại',
              onTap: () => ref.invalidate(khoSupplierLotsProvider(_id)),
            )
          else if (!lotsAsync.hasValue)
            const OmniGroupRow(title: 'Đang tải…', chevron: false)
          else if (lots.isEmpty)
            const OmniGroupRow(
              title: 'Chưa có lô nào của nhà cung cấp này.',
              chevron: false,
            )
          else
            for (final l in lots)
              _LotRow(
                key: ValueKey('kho-sup-lot-${l.id}'),
                lot: l,
                cost: perms.cost,
                onTap: () => _openLot(l),
              ),
          // Tên NCC dài: dòng riêng (xuống dòng được) thay vì chữ cạnh đầu
          // nhóm.
          if (canLot)
            OmniGroupRow.add(
              key: const ValueKey('kho-sup-new-lot'),
              title: 'Tạo đơn mua từ ${s.name}',
              onTap: () {
                if (!_busy) _newLot();
              },
            ),
        ],
      ),
    ];
  }

  Widget _hero(KhoSupplier s, KhoSupStat st, KhoSupplierPerms perms) {
    final lotsText =
        '${InventoryFormat.number(st.lots)} lô · ${KhoUi.units(st.units)}';
    final transit = OmniTotalStat(
      key: const ValueKey('kho-sup-d-transit'),
      value: '${InventoryFormat.number(st.transit)} lô',
      label: 'Đang về',
    );
    if (!perms.cost) {
      return OmniTotalCard(
        key: const ValueKey('kho-sup-d-total'),
        label: 'Các lô',
        trailingLabel: KhoUi.units(st.units),
        amount: '${InventoryFormat.number(st.lots)} lô',
        stats: [
          transit,
          OmniTotalStat(
            value: '${InventoryFormat.number(st.ordered)} lô',
            label: 'Đã chốt đơn',
          ),
        ],
      );
    }
    final String amount;
    if (st.due > 0) {
      amount = KhoUi.fxTotals(st.dueFx);
    } else if (st.prepaid > 0) {
      amount = 'Trả trước ${KhoUi.fxTotals(st.prepaidFx)}';
    } else {
      amount = st.lots == 0
          ? KhoUi.fx(0, FxMoney.lotCode(s.currency))
          : 'Đã trả đủ';
    }
    return OmniTotalCard(
      key: const ValueKey('kho-sup-d-total'),
      label: 'Còn phải trả',
      trailingLabel: lotsText,
      amount: amount,
      stats: [
        OmniTotalStat(
          key: const ValueKey('kho-sup-d-yen'),
          value: st.lots == 0
              ? KhoUi.fx(st.yen, FxMoney.lotCode(s.currency))
              : KhoUi.fxTotals(st.yenFx),
          label: 'Tổng giá nhập',
        ),
        OmniTotalStat(
          key: const ValueKey('kho-sup-d-rate'),
          value: s.rate0 == null ? '—' : KhoUi.rate(s.rate0),
          label: 'Tỉ lệ tạm tính',
        ),
        transit,
        if (st.due > 0 && st.prepaid > 0)
          OmniTotalStat(
            value: KhoUi.fxTotals(st.prepaidFx),
            label: 'Trả trước',
          ),
      ],
    );
  }

  Future<void> _copy(String text, String done) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) showOmniToast(context, done);
  }

  Future<void> _accounts(KhoSupplier s) => showOmniSheet<void>(
    context: context,
    builder: (sheet) => OmniSheetBody(
      header: const OmniSheetHeader(title: 'Tài khoản nhận tiền'),
      children: [
        OmniGroupSection(
          key: const ValueKey('kho-sup-accts-sheet'),
          dividerIndent: 14,
          children: [
            for (final a in s.accounts)
              OmniGroupRow(
                title: a.no,
                subtitle: [
                  a.kind == 'personal'
                      ? 'Tài khoản cá nhân'
                      : 'Tài khoản công ty',
                  ?a.bank,
                  ?a.owner,
                  if (a.swift case final w? when w.isNotEmpty) 'SWIFT $w',
                ].join(' · '),
                trailing: Text(
                  'Chép',
                  style: OmniType.body.copyWith(
                    color: Theme.of(sheet).colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: () => _copy(a.no, 'Đã chép số tài khoản.'),
              ),
          ],
        ),
      ],
    ),
  );

  Future<void> _rates(KhoSupplier s, List<KhoLot> closed) =>
      showOmniSheet<void>(
        context: context,
        builder: (sheet) => OmniSheetBody(
          header: OmniSheetHeader(
            title: 'Tỉ lệ chốt các lô đã về',
            subtitle: s.name,
          ),
          children: [
            OmniGroupSection(
              dividerIndent: 14,
              children: [
                for (final l in closed)
                  OmniGroupRow(
                    title: l.code,
                    value:
                        '${KhoUi.rate(l.closedRate)} '
                        '${FxMoney.rateUnitD(l.fxCurrency)}',
                    chevron: false,
                  ),
              ],
            ),
          ],
        ),
      );
}

/// Một lô của NCC (web `SupplierLots`): mã, cần trả (¥); dòng dưới "Đang về
/// · 30 cây · 4.800.000 ¥"; nhãn tỉ lệ "210,00 tạm" / "209,80 chốt".
class _LotRow extends StatelessWidget {
  const _LotRow({
    super.key,
    required this.lot,
    required this.cost,
    required this.onTap,
  });

  final KhoLot lot;
  final bool cost;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = lot;
    final due = cost ? l.totals.dueYen ?? 0 : null;
    final rate = cost ? khoLotRate(l) : null;
    final fin = l.closed && l.closedRate != null;
    return OmniMoneyRow(
      title: l.code,
      amount: KhoUi.due(due, l.fxCurrency),
      amountColor: KhoUi.dueColor(context, due),
      subtitle: Text(
        [
          khoLotStatusLabel(l),
          KhoUi.units(l.totals.units),
          if (cost) KhoUi.fx(khoLotYen(l), l.fxCurrency),
        ].join(' · '),
        maxLines: 2,
        style: TextStyle(fontFeatures: OmniType.tabular),
      ),
      subtitleMaxLines: 2,
      status: rate == null
          ? null
          : OmniStatusLabel(
              label: '${KhoUi.rate(rate)} ${fin ? 'chốt' : 'tạm'}',
              tone: fin ? OmniTone.success : OmniTone.neutral,
            ),
      onTap: onTap,
    );
  }
}

/// Lịch sử sửa của NCC (artifact nk-history phần NCC; web `SupplierHistory`):
/// "Sửa `trường`" từ nhật ký hệ thống (`target_type=kho_supplier`), mới nhất
/// trước — chỉ người xem được nhật ký mới có lối vào.
class SupplierHistoryPage extends ConsumerWidget {
  const SupplierHistoryPage({super.key, required this.supplier});

  final KhoSupplier supplier;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rows = ref.watch(khoSupplierAuditProvider(supplier.id));
    final n = rows.valueOrNull?.length;
    return Scaffold(
      appBar: OmniAppBar(
        title: 'Lịch sử',
        showAccount: false,
        subtitle: [
          supplier.name,
          if (n != null && n > 0) '$n thao tác gần nhất',
        ].join(' · '),
      ),
      body: OmniAsyncView<List<KhoAuditEntry>>(
        value: rows,
        onRetry: () => ref.invalidate(khoSupplierAuditProvider(supplier.id)),
        loading: const OmniSkeletonList(count: 6, height: 56),
        data: (list) => list.isEmpty
            ? const OmniEmptyState(
                icon: LucideIcons.history,
                title: 'Chưa có lần sửa nào.',
              )
            : ListView(
                padding: EdgeInsets.fromLTRB(
                  16,
                  4,
                  16,
                  ShellBarInset.coveredBottom(context) + 24,
                ),
                children: [
                  OmniGroupSection(
                    key: const ValueKey('kho-sup-history'),
                    dividerIndent: 14,
                    children: [
                      for (final r in list)
                        OmniGroupRow(
                          key: ValueKey('kho-sup-history-${r.id}'),
                          title: khoSupplierAuditText(
                            r,
                            currency: supplier.currency,
                          ),
                          chevron: false,
                          trailing: Text(
                            _when(r.at),
                            style: OmniType.caption.copyWith(
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                              fontFeatures: OmniType.tabular,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }

  /// `06/12 14:20` giờ Việt Nam.
  static String _when(String iso) {
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    final v = VnTime.of(d);
    String two(int x) => x.toString().padLeft(2, '0');
    return '${two(v.day)}/${two(v.month)} ${two(v.hour)}:${two(v.minute)}';
  }
}
