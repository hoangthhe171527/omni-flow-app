import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/nav/shell_tab_routes.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/kho_docs_providers.dart';
import '../application/kho_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_models.dart';
import '../routes.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_doc_prices_sheet.dart';
import 'widgets/kho_ui.dart';
import 'widgets/kho_vendor_consignment_sheets.dart';
import 'widgets/kho_void_ui.dart';

/// Sổ (thẻ) giữ việc riêng của từng loại phiếu: nhận hàng chuyển kho, duyệt
/// điều chỉnh, sửa, in, đính kèm.
const _book = <String, String>{
  'LO': InventoryRoutes.khoIn,
  'NK': InventoryRoutes.khoIn,
  'NL': InventoryRoutes.khoIn,
  'TD': InventoryRoutes.khoIn,
  'PM': InventoryRoutes.khoPurchases,
  'CK': InventoryRoutes.khoMoves,
  'DC': InventoryRoutes.khoAdjust,
  'XK': InventoryRoutes.khoOut,
  'TH': InventoryRoutes.khoReturns,
};

OmniTone _tone(KhoDocRow d) => switch (d.status) {
  'posted' => OmniTone.success,
  'rejected' => OmniTone.danger,
  'pending' || 'in_transit' || 'awaiting_price' => OmniTone.warning,
  _ => OmniTone.neutral,
};

/// Mở sổ của loại phiếu: là thẻ của Phiếu kho thì đổi thẻ, không thì đẩy màn.
void _openBook(BuildContext context, KhoDocRow d) {
  final route = _book[d.type];
  if (route == null) return;
  final tabs = ShellTabRoutes.tabsOf(context, InventoryRoutes.khoDocs);
  if (tabs.any((t) => t.routeName == route)) {
    ShellTabRoutes.open(context, route);
  } else {
    context.pushNamed(route);
  }
}

/// Phiếu kho (Bản Chính 6E, artifact A4 `kho/phieu`, web `/kho/docs`): khối
/// "Cần xử lý" ở đầu (chờ nhận, chờ duyệt, chờ giá, có yêu cầu huỷ), rồi mọi
/// phiếu trừ kiểm kê, lọc tìm / trạng thái / kho. Nhập, Mua, Chuyển, Điều
/// chỉnh, Đã giao, Khách trả là thẻ của màn này và giữ việc riêng của chúng.
class KhoDocsPage extends ConsumerStatefulWidget {
  const KhoDocsPage({super.key});

  @override
  ConsumerState<KhoDocsPage> createState() => _KhoDocsPageState();
}

class _KhoDocsPageState extends ConsumerState<KhoDocsPage> {
  String _q = '';
  String? _status;
  int _page = 1;

  KhoDocsQuery get _query => KhoDocsQuery(q: _q, status: _status);

  Future<void> _pickFilter() async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Trạng thái',
      allLabel: 'Tất cả trạng thái',
      options: [for (final s in khoDocStatusFilters) (s.value, s.label)],
      selected: _status,
    );
    if (r == null || !mounted) return;
    setState(() {
      _status = r.value;
      _page = 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoPermsProvider);
    if (!perms.read) {
      return const Scaffold(
        appBar: OmniAppBar(title: 'Phiếu kho'),
        body: OmniEmptyState(
          key: ValueKey('kho-docs-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền xem Kho',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final todo = ref.watch(khoDocTodoProvider).valueOrNull;
    final list = ref.watch(khoDocListProvider((_query, _page)));
    final statusLabel = khoDocStatusFilters
        .where((s) => s.value == _status)
        .firstOrNull
        ?.label;

    List<Widget> content(({List<KhoDocRow> items, int total}) d) {
      if (d.items.isEmpty) {
        final filtered = _q.isNotEmpty || _status != null;
        return [
          if (filtered)
            OmniEmptyState.filtered(
              key: const ValueKey('kho-docs-empty'),
              title: 'Không có phiếu nào khớp',
            )
          else
            const OmniEmptyState(
              key: ValueKey('kho-docs-empty'),
              compact: true,
              icon: LucideIcons.files,
              tone: OmniEmptyTone.neutral,
              title: 'Chưa có phiếu kho',
            ),
        ];
      }
      final pages = (d.total / 20).ceil();
      return [
        OmniGroupSection(
          key: const ValueKey('kho-docs-group'),
          dividerIndent: 16,
          children: [
            for (final x in d.items)
              _DocRow(
                key: ValueKey('kho-doc-${x.code}'),
                doc: x,
                meta: meta,
                cost: perms.cost,
                onTap: () => _showDoc(context, x),
              ),
          ],
        ),
        if (pages > 1) ...[
          const SizedBox(height: OmniSpacing.sm),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                key: const ValueKey('kho-docs-prev'),
                tooltip: 'Trang trước',
                onPressed: _page > 1
                    ? () => setState(() => _page = _page - 1)
                    : null,
                icon: const Icon(LucideIcons.chevronLeft),
              ),
              Text(
                'Trang $_page / $pages',
                style: OmniType.caption.copyWith(
                  fontFeatures: OmniType.tabular,
                ),
              ),
              IconButton(
                key: const ValueKey('kho-docs-next'),
                tooltip: 'Trang sau',
                onPressed: _page < pages
                    ? () => setState(() => _page = _page + 1)
                    : null,
                icon: const Icon(LucideIcons.chevronRight),
              ),
            ],
          ),
        ],
      ];
    }

    return Scaffold(
      appBar: OmniAppBar(
        title: 'Phiếu kho',
        tabs: OmniPageTabs.of(context, InventoryRoutes.khoDocs),
        bottom: OmniSearchBottom(
          fieldKey: const ValueKey('kho-docs-search'),
          hint: 'Mã phiếu, serial, ghi chú',
          initialValue: _q,
          onChanged: (v) => setState(() {
            _q = v.trim();
            _page = 1;
          }),
          onFilter: _pickFilter,
          filterKey: const ValueKey('kho-docs-filter'),
          activeFilters: _status == null ? 0 : 1,
        ),
      ),
      body: Stack(
        children: [
          RefreshIndicator(
            onRefresh: () {
              ref.invalidate(khoDocTodoProvider);
              return ref.refresh(khoDocListProvider((_query, _page)).future);
            },
            child: ListView(
              key: const ValueKey('kho-docs-list'),
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(
                OmniSpacing.lg,
                OmniSpacing.sm,
                OmniSpacing.lg,
                OmniFabLayer.listBottom(context, hasFab: perms.write),
              ),
              children: [
                if (todo != null && todo.items.isNotEmpty) ...[
                  OmniGroupSection(
                    key: const ValueKey('kho-docs-todo'),
                    title: 'CẦN XỬ LÝ',
                    trailingTitle: Text(
                      '${InventoryFormat.number(todo.total)} phiếu',
                      style: OmniType.caption.copyWith(
                        fontFeatures: OmniType.tabular,
                      ),
                    ),
                    dividerIndent: 16,
                    children: [
                      for (final x in todo.items)
                        _DocRow(
                          key: ValueKey('kho-todo-${x.code}'),
                          doc: x,
                          meta: meta,
                          cost: false,
                          onTap: () => _todoAction(context, x, perms),
                        ),
                    ],
                  ),
                  const SizedBox(height: OmniGroupSection.gap),
                ],
                const OmniGlossaryLinkRow(
                  key: ValueKey('kho-docs-glossary'),
                  label: 'Giải thích mã phiếu (KG, RTV, NK…)',
                  category: 'phieu_kho',
                ),
                const SizedBox(height: OmniGroupSection.gap),
                if (statusLabel != null)
                  OmniActiveFilterRow(
                    padding: EdgeInsets.zero,
                    filters: [
                      (
                        label: statusLabel,
                        key: const ValueKey('kho-docs-active-status'),
                        onRemove: () => setState(() {
                          _status = null;
                          _page = 1;
                        }),
                      ),
                    ],
                  ),
                ...list.when(
                  skipLoadingOnReload: true,
                  loading: () => const [InvSkeleton(count: 4, height: 64)],
                  error: (e, _) => [
                    OmniErrorView(
                      error: e,
                      onRetry: () =>
                          ref.invalidate(khoDocListProvider((_query, _page))),
                    ),
                  ],
                  data: content,
                ),
              ],
            ),
          ),
          if (perms.write)
            Positioned(
              right: OmniSpacing.lg,
              bottom: OmniSpacing.lg + MediaQuery.paddingOf(context).bottom,
              child: OmniLiquidFab(
                key: const ValueKey('kho-docs-fab'),
                tooltip: 'Lập phiếu ký gửi / trả NCC',
                onPressed: (_) => _openVendorActions(),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _openVendorActions() async {
    final mode = await showOmniSheet<KhoVendorSheetMode>(
      context: context,
      builder: (ctx) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Lập phiếu mới'),
        children: [
          OmniGroupSection(
            dividerIndent: 16,
            children: [
              OmniGroupRow(
                key: const ValueKey('kho-docs-action-kg-send'),
                icon: LucideIcons.arrowUpRight,
                title: 'Xuất ký gửi (KG)',
                onTap: () =>
                    Navigator.of(ctx).pop(KhoVendorSheetMode.sendConsignment),
              ),
              OmniGroupRow(
                key: const ValueKey('kho-docs-action-kg-return'),
                icon: LucideIcons.arrowDownLeft,
                title: 'Nhận lại ký gửi (KG)',
                onTap: () =>
                    Navigator.of(ctx).pop(KhoVendorSheetMode.returnConsignment),
              ),
              OmniGroupRow(
                key: const ValueKey('kho-docs-action-rtv'),
                icon: LucideIcons.undo2,
                title: 'Trả hàng nhà cung cấp (RTV)',
                onTap: () =>
                    Navigator.of(ctx).pop(KhoVendorSheetMode.vendorReturn),
              ),
            ],
          ),
        ],
      ),
    );
    if (mode == null || !mounted) return;
    await showKhoVendorSheet(context, mode: mode);
  }

  /// Dòng Cần xử lý: phiếu chờ giá mở thẳng sheet giá nhập (người có
  /// `kho.cost`); việc khác (nhận hàng, duyệt điều chỉnh, duyệt huỷ) ở chi
  /// tiết phiếu hoặc sổ của loại phiếu.
  Future<void> _todoAction(
    BuildContext context,
    KhoDocRow d,
    KhoPerms perms,
  ) async {
    if (d.awaitingPrice && perms.cost) {
      await showKhoDocPricesSheet(
        context,
        id: d.id,
        code: d.code,
        lines: [
          for (final l in d.lines) (name: l.name, serial: l.serial, qty: 1),
          for (final l in d.qtyLines) (name: l.name, serial: '', qty: l.qty),
        ],
      );
      return;
    }
    await _showDoc(context, d);
  }

  Future<void> _showDoc(BuildContext context, KhoDocRow d) =>
      showOmniSheet<void>(
        context: context,
        // Sheet nằm trên navigator gốc, ngoài khung ứng dụng: lối về sổ dùng
        // ngữ cảnh của màn (thấy được thẻ).
        builder: (_) =>
            _DocSheet(doc: d, onBook: () => _openBook(this.context, d)),
      );
}

/// "Kawai K300 và 1 mặt hàng" · giá trị; "PM-0102 · 18/12 · nhà cung cấp";
/// viên trạng thái.
class _DocRow extends StatelessWidget {
  const _DocRow({
    super.key,
    required this.doc,
    required this.meta,
    required this.cost,
    required this.onTap,
  });

  final KhoDocRow doc;
  final KhoMeta meta;
  final bool cost;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final d = doc;
    final where = d.isTransfer
        ? '${d.fromWarehouseIds.map(meta.warehouseName).nonNulls.join(', ')} → '
              '${meta.warehouseName(d.toWarehouseId) ?? '—'}'
        : d.party;
    return OmniMoneyRow(
      title: d.goodsLabel,
      amount: !cost || d.awaitingPrice || d.value == null
          ? null
          : KhoUi.vnd(d.value),
      struck: d.status == 'cancelled',
      subtitle: Text(
        [
          '${d.code} · ${khoDocTypeLabel(d.type)}',
          KhoUi.dayMonth(d.date),
          if ((where ?? '').trim().isNotEmpty) where!,
        ].join(' · '),
        maxLines: 2,
      ),
      subtitleMaxLines: 2,
      status: d.voidRequest != null
          ? const OmniStatusLabel(
              label: 'Chờ duyệt huỷ',
              tone: OmniTone.warning,
            )
          : d.status == 'posted'
          ? null
          : OmniStatusLabel(label: khoDocStatusLabel(d.status), tone: _tone(d)),
      onTap: onTap,
    );
  }
}

/// Chi tiết phiếu (artifact A4 `kho/phieu-ct`): các món, giá trị (người xem
/// được giá vốn), huỷ / xin huỷ / duyệt huỷ chung, lối về sổ của loại phiếu.
class _DocSheet extends ConsumerWidget {
  const _DocSheet({required this.doc, required this.onBook});

  final KhoDocRow doc;
  final VoidCallback onBook;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = doc;
    final perms = ref.watch(khoPermsProvider);
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final live =
        d.status == 'posted' || d.status == 'in_transit' || d.awaitingPrice;
    final voidable = !const {'LO', 'GV', 'XK', 'SV'}.contains(d.type);
    final book = _book[d.type];
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: '${khoDocTypeLabel(d.type)} ${d.code}',
        subtitle: [
          InventoryFormat.dmy(d.date),
          ?d.byName,
          khoDocStatusLabel(d.status),
        ].join(' · '),
        trailing: OmniTermTip(code: d.type),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupRow(
              title: 'Kho',
              value: d.isTransfer
                  ? '${d.fromWarehouseIds.map(meta.warehouseName).nonNulls.join(', ')} → '
                        '${meta.warehouseName(d.toWarehouseId) ?? '—'}'
                  : meta.warehouseName(d.warehouseId) ?? '—',
              chevron: false,
            ),
            if ((d.party ?? '').isNotEmpty)
              OmniGroupRow(title: 'Đối tác', value: d.party, chevron: false),
            if ((d.note ?? '').isNotEmpty)
              OmniGroupRow(title: 'Ghi chú', value: d.note, chevron: false),
            if (d.voidRequest case final r?)
              OmniGroupRow(
                title: 'Lý do xin huỷ',
                value: r.reason.isEmpty ? '—' : r.reason,
                chevron: false,
              ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.sheetGap),
        OmniGroupSection(
          key: const ValueKey('kho-doc-lines'),
          dividerIndent: 14,
          children: [
            for (var i = 0; i < d.lines.length; i++)
              OmniGroupRow(
                title: d.lines[i].name.isEmpty ? '—' : d.lines[i].name,
                subtitle: d.lines[i].serial.isEmpty ? null : d.lines[i].serial,
                value: perms.cost && d.unitValue(i) != null
                    ? KhoUi.vnd(d.unitValue(i))
                    : null,
                chevron: false,
              ),
            for (final l in d.qtyLines)
              OmniGroupRow(
                title: '${l.name} × ${InventoryFormat.number(l.qty)}',
                value: perms.cost && d.qtyValue(l) != null
                    ? KhoUi.vnd(d.qtyValue(l))
                    : null,
                chevron: false,
              ),
            if (perms.cost && !d.awaitingPrice && d.value != null)
              OmniGroupRow(
                key: const ValueKey('kho-doc-value'),
                title: 'Giá trị',
                value: KhoUi.vnd(d.value),
                chevron: false,
              ),
          ],
        ),
        if (live && voidable) ...[
          const SizedBox(height: OmniGroupSection.sheetGap),
          KhoVoidSection(
            key: const ValueKey('kho-doc-void'),
            id: d.id,
            code: d.code,
            request: d.voidRequest,
            inSheet: true,
            message:
                '${InventoryFormat.number(d.qty)} món sẽ trở về như trước khi '
                'ghi phiếu.',
          ),
        ],
        if (book != null) ...[
          const SizedBox(height: OmniGroupSection.sheetGap),
          OmniGroupSection(
            dividerIndent: 14,
            children: [
              OmniGroupRow(
                key: const ValueKey('kho-doc-book'),
                title: d.status == 'in_transit'
                    ? 'Nhận hàng ở Chuyển kho'
                    : d.status == 'pending'
                    ? 'Xem và duyệt ở Điều chỉnh'
                    : 'Mở sổ ${khoDocTypeLabel(d.type).toLowerCase()}',
                onTap: () {
                  Navigator.of(context).pop();
                  onBook();
                },
              ),
            ],
          ),
        ],
        const SizedBox(height: OmniSpacing.xs),
      ],
    );
  }
}
