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
import '../application/kho_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_lot_models.dart';
import '../domain/kho_lots_view.dart';
import '../domain/kho_suppliers.dart';
import '../routes.dart';
import 'supplier_form_page.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_ui.dart';

part 'supplier_detail_actions.dart';
part 'supplier_detail_page.dart';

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
    this.title = 'Nhà cung cấp',
    this.header,
  });

  /// Tiêu đề thanh trên (mục "Đối tác" của Nhập khẩu đặt tên mục).
  final String title;

  /// Khối đứng yên ngay dưới thanh trên (bộ chọn đoạn của mục chứa màn).
  final Widget? header;

  /// Tên route của màn ở thanh tab / "Thêm" của ứng dụng đang mở.
  final String tabRoute;

  /// Màn về khi mở thẳng (không phải tab) mà không có màn trước.
  final String fallbackPath;

  @override
  ConsumerState<SuppliersPage> createState() => _SuppliersPageState();
}

/// [header] đứng yên trên thân màn.
Widget _withHeader(Widget? header, Widget body) => header == null
    ? body
    : Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: header,
          ),
          Expanded(child: body),
        ],
      );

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
        title: widget.title,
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
      body: _withHeader(
        widget.header,
        OmniFabLayer(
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
