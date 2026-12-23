import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/nav/shell_bar_inset.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../../orders/routes.dart';
import '../../tasks/domain/task_permissions.dart';
import '../../tasks/routes.dart';
import '../application/inventory_providers.dart';
import '../application/kho_providers.dart';
import '../application/kho_out_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_models.dart';
import '../domain/kho_report_models.dart';
import '../routes.dart';
import 'create_order/open_create_order.dart';
import 'kho_adjust_new_page.dart';
import 'kho_unit_edit_page.dart';
import 'kho_unit_photos_page.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_invoice_sheet.dart';
import 'widgets/kho_ui.dart';
import 'widgets/kho_note_sheet.dart';
import 'widgets/kho_unit_sheets.dart';

/// Chi tiết cây Kho mới — màn đẩy `/kho/units/:unitId` (KHO-2, artifact
/// `kho.src.html` kho-unit cột Đề xuất; web `unit-page.tsx`): giá lẻ là số
/// chính, giá sỉ + giá vốn đủ (chạm mở sheet Giá vốn đủ, chỉ `kho.cost`);
/// Giữ cho đơn; Thông tin; dòng Tân trang ›, Hóa đơn VAT, Lịch sử › (thẻ
/// kho đủ). Khay đáy: cây còn bán → "Thêm vào đơn"; cây đang giữ → "Gỡ
/// khỏi đơn" + "Mở đơn". "⋯" (≤ 7 mục, theo quyền API): Sửa thông tin · Ảnh
/// đàn · Chuyển kho · Dành bán lẻ · Lập phiếu điều chỉnh · Tạo việc (· Khách
/// báo lỗi với cây đàn điện đã giao). Xoá cây ở cuối Sửa thông tin.
class KhoUnitPage extends ConsumerWidget {
  const KhoUnitPage({
    super.key,
    required this.unitId,
    this.readOnlySales = false,
  });
  final String unitId;

  /// Mở từ Bán hàng › Tồn kho (Artifact L6775-6789 `kcro`): chỉ xem để bán,
  /// ẩn menu sửa/điều chỉnh và giá vốn, giữ nút Thêm vào đơn.
  final bool readOnlySales;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final res = ref.watch(khoUnitProvider(unitId));
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final d = res.valueOrNull;
    final u = d?.unit;
    final access = ref.watch(accessProvider);
    // Bán / gỡ khỏi đơn: `orders.write` + `inventory.reserve` (API Đơn hàng).
    final canSell = ref.watch(inventoryPermsProvider).sell;
    final sellable = u != null && u.sellable && canSell;
    final heldOrder = u != null && u.sale == KhoSale.reserved
        ? u.orderId
        : null;
    // Khách báo lỗi (Đợt 3b DD-07, artifact `artifact-app-3ab`): người quản
    // lý kế hoạch, cây đàn điện đã giao đã có việc Đàn điện được duyệt.
    final canDefect =
        u != null &&
        u.sale == KhoSale.delivered &&
        (d?.tasks.any((t) => t.electricDone) ?? false) &&
        access.can(TaskPermissions.manageAllProjects);
    final more = d == null || readOnlySales
        ? null
        : _UnitMore(
            context,
            ref,
            d,
            meta,
            canDefect: canDefect,
            canTask: access.can(TaskPermissions.write),
          );

    final router = GoRouter.maybeOf(context);
    final OmniBottomDock? dock;
    if (heldOrder != null) {
      final code = ref.watch(khoHoldOrderProvider(heldOrder)).valueOrNull?.code;
      dock = OmniBottomDock(
        key: const ValueKey('kho-unit-dock'),
        action: Row(
          children: [
            if (canSell) ...[
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey('kho-unit-remove'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: OmniColors.dangerTextOf(context),
                  ),
                  onPressed: () => showKhoRemoveFromOrderSheet(
                    context,
                    unit: u!,
                    orderId: heldOrder,
                    orderCode: code,
                  ),
                  child: const Text('Gỡ khỏi đơn', maxLines: 1),
                ),
              ),
              const SizedBox(width: OmniSpacing.sm),
            ],
            Expanded(
              child: FilledButton(
                key: const ValueKey('kho-unit-open-order'),
                onPressed: router == null
                    ? null
                    : () => router.pushNamed(
                        OrdersRoutes.detail,
                        pathParameters: {'orderId': heldOrder},
                      ),
                child: const Text('Mở đơn', maxLines: 1),
              ),
            ),
          ],
        ),
      );
    } else if (sellable) {
      dock = OmniBottomDock(
        key: const ValueKey('kho-unit-dock'),
        action: FilledButton(
          key: const ValueKey('kho-unit-sell'),
          onPressed: () => openCreateOrderWithUnits(context, ref, [u]),
          child: const Text('Thêm vào đơn', maxLines: 1),
        ),
      );
    } else {
      dock = null;
    }

    // Header sạch (duyệt 09/12/2026): ⋮ ở thẻ đầu (thẻ giá).
    final Widget? moreBtn = more != null
        ? Builder(
            builder: (btn) => IconButton(
              key: const ValueKey('kho-unit-more'),
              tooltip: 'Thêm',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              onPressed: () => more.open(btn),
              icon: OmniMoreIcon(
                vertical: true,
                size: OmniIconSize.md,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          )
        : null;

    final List<Widget> body = switch (res) {
      AsyncValue(:final error?) when d == null => [
        OmniErrorView(
          error: error,
          onRetry: () => ref.invalidate(khoUnitProvider(unitId)),
        ),
      ],
      _ when d == null => [const InvSkeleton(count: 4, height: 64)],
      _ => _content(context, ref, d, meta, moreBtn),
    };

    return Scaffold(
      appBar: OmniAppBar(
        title: u?.name ?? Vocab.unitNounCap,
        subtitle: u == null
            ? null
            : [?meta.kindName(u.kindId), u.sale.label].join(' · '),
        fallbackBack: () =>
            GoRouter.maybeOf(context)?.goNamed(InventoryRoutes.khoStock),
      ),
      body: OmniDockLayer(
        dock: dock,
        body: RefreshIndicator(
          onRefresh: () => ref.refresh(khoUnitProvider(unitId).future),
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              dock == null
                  ? ShellBarInset.coveredBottom(context) + 24
                  : OmniDockLayer.listBottom(context),
            ),
            children: [
              for (var i = 0; i < body.length; i++) ...[
                if (i > 0) const SizedBox(height: OmniGroupSection.gap),
                body[i],
              ],
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _content(
    BuildContext context,
    WidgetRef ref,
    KhoUnitDetail d,
    KhoMeta meta,
    Widget? moreBtn,
  ) {
    final u = d.unit;
    final perms = ref.watch(khoPermsProvider);
    final showCost = !readOnlySales && perms.cost && u.cost != null;
    // Mỗi thuộc tính công ty cho hiện ở Chi tiết là một dòng, nhãn theo khai
    // báo của loại hàng — loại mới không phải sửa màn này.
    final attrs = khoAttrsAt(
      meta.attrsOf(u.kindId, KhoAttrOn.unit),
      KhoAttrPlace.detail,
    );
    final received = InventoryFormat.dmy(u.receivedAt);
    final router = GoRouter.maybeOf(context);
    final fullCost = u.costFull?.full ?? u.cost;

    Future<void> openCost() async {
      final edit = await showKhoUnitCostSheet(
        context,
        d,
        canEdit: perms.adjust,
      );
      if (edit && context.mounted) {
        await _openEdit(context, ref, d);
      }
    }

    return [
      OmniTotalCard(
        key: const ValueKey('kho-unit-hero'),
        more: moreBtn,
        label: 'Giá lẻ',
        trailingLabel: u.floor == null ? null : 'sàn ${KhoUi.vnd(u.floor)}',
        amount: KhoUi.vnd(u.rt),
        stats: [
          OmniTotalStat(value: KhoUi.vnd(u.ws), label: 'Giá sỉ'),
          if (showCost)
            OmniTotalStat(
              key: const ValueKey('kho-unit-cost'),
              value: '${KhoUi.vnd(fullCost)} ›',
              label: !u.costFinal
                  ? 'Giá vốn tạm tính'
                  : u.costFull != null
                  ? 'Giá vốn đủ'
                  : 'Giá vốn',
              active: true,
              onTap: openCost,
            ),
        ],
      ),
      if (u.transitDocId != null)
        const OmniBanner(
          key: ValueKey('kho-unit-transit-band'),
          tone: OmniBannerTone.warning,
          title: 'Đang chuyển kho',
          message: 'Chưa tới kho đến, chưa bán được.',
        ),
      if (u.priceDocId != null)
        const OmniBanner(
          key: ValueKey('kho-unit-price-band'),
          tone: OmniBannerTone.warning,
          title: 'Chờ giá nhập',
          message: 'Kế toán chưa điền giá nhập, chưa bán được.',
        ),
      if (u.faultNote case final f?)
        OmniBanner(
          key: const ValueKey('kho-unit-fault-band'),
          tone: OmniBannerTone.danger,
          title: 'Đang lỗi',
          message: f,
          actionLabel:
              !readOnlySales &&
                  perms.adjust &&
                  u.sale != KhoSale.delivered &&
                  u.sale != KhoSale.writtenOff
              ? 'Đã sửa xong'
              : null,
          onAction: () async {
            try {
              await ref.read(khoUnitActionsProvider).setFault(u.id, null);
              if (context.mounted) {
                InvUi.toast(
                  context,
                  'Đã bỏ lỗi của ${u.name}'
                  '${u.serial.isEmpty ? '' : ' ${u.serial}'}.',
                );
              }
            } catch (e) {
              if (context.mounted) InvUi.toast(context, InvUi.error(e));
            }
          },
        ),
      ?_holdSection(context, ref, u),
      OmniGroupSection(
        title: 'Thông tin',
        dividerIndent: 14,
        children: [
          OmniGroupRow(
            title: 'Serial',
            value: u.serial.isEmpty ? 'Chưa có serial' : u.serial,
            chevron: false,
          ),
          for (final d in attrs)
            if (khoAttrValueText(d, u.attr(d.key)) case final v
                when v.isNotEmpty)
              OmniGroupRow(
                key: ValueKey('kho-unit-attr-${d.key}'),
                title: d.label,
                value: v,
                chevron: false,
              ),
          if (u.lotText != null)
            OmniGroupRow(
              key: const ValueKey('kho-unit-lot'),
              title: 'Lô',
              value: u.lotText,
              // Cây nhập theo lô: mở chi tiết lô Kho mới (câu 25).
              onTap: u.lotId == null || router == null
                  ? null
                  : () => router.pushNamed(
                      InventoryRoutes.khoLot,
                      pathParameters: {'lotId': u.lotId!},
                    ),
            ),
          OmniGroupRow(
            key: const ValueKey('kho-unit-received'),
            title: 'Nhập kho',
            chevron: false,
            // Cùng cỡ chữ giá trị của dòng; Flexible: không tràn ở 390.
            trailing: Flexible(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: received),
                    if (u.days != null) ...[
                      const TextSpan(text: ' · '),
                      TextSpan(
                        text: '${u.days} ngày',
                        style: u.aged
                            ? TextStyle(
                                color: OmniColors.warningTextOf(context),
                                fontWeight: FontWeight.w600,
                              )
                            : null,
                      ),
                    ],
                  ],
                ),
                textAlign: TextAlign.end,
                style: OmniType.bodySm.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontFeatures: OmniType.tabular,
                ),
              ),
            ),
          ),
          if (u.returned)
            OmniGroupRow(
              title: 'Khách trả',
              value: InventoryFormat.dmy(u.returnedAt),
              chevron: false,
            ),
          if (meta.warehouseName(u.warehouseId) case final wh?)
            OmniGroupRow(title: 'Kho', value: wh, chevron: false),
          if (d.supplierName case final s? when s.isNotEmpty)
            OmniGroupRow(title: 'Nhà cung cấp', value: s, chevron: false),
          if (u.retailOnly)
            const OmniGroupRow(
              title: 'Kênh bán',
              value: 'Chỉ bán lẻ',
              chevron: false,
            ),
          if (u.note case final n? when n.trim().isNotEmpty)
            OmniGroupRow(title: 'Ghi chú', subtitle: n, chevron: false),
        ],
      ),
      _linksSection(context, ref, d, meta),
    ];
  }

  /// "Giữ cho đơn" (cây đang giữ) / "Đơn hàng" (cây đã giao): mã đơn, khách;
  /// chạm mở đơn.
  Widget? _holdSection(BuildContext context, WidgetRef ref, KhoUnit u) {
    final orderId = u.orderId;
    if (orderId == null ||
        (u.sale != KhoSale.reserved && u.sale != KhoSale.delivered)) {
      return null;
    }
    final router = GoRouter.maybeOf(context);
    final o = ref.watch(khoHoldOrderProvider(orderId)).valueOrNull;
    final code = o?.code ?? '';
    final line = u.sale == KhoSale.reserved && ref.watch(khoPermsProvider).write
        ? ref
              .watch(khoUnitOrderLineProvider((orderId: orderId, unitId: u.id)))
              .valueOrNull
        : null;
    return OmniGroupSection(
      title: u.sale == KhoSale.reserved ? 'Giữ cho đơn' : 'Đơn hàng',
      dividerIndent: 14,
      children: [
        OmniGroupRow(
          key: const ValueKey('kho-unit-order'),
          icon: LucideIcons.receipt,
          title: code.isEmpty ? 'Đang giữ theo đơn' : code,
          subtitle: o?.customerName,
          onTap: router == null
              ? null
              : () => router.pushNamed(
                  OrdersRoutes.detail,
                  pathParameters: {'orderId': orderId},
                ),
        ),
        // Nguyên kiện (Tạo đơn 9): cây đang giữ cho đơn còn mở, quyền sửa
        // Kho.
        if (line != null && line.open && line.lineId.isNotEmpty)
          _IntactRow(orderId: orderId, line: line),
      ],
    );
  }

  /// Dòng Tân trang ›, Mở lại tân trang, Hóa đơn VAT, Lịch sử ›.
  Widget _linksSection(
    BuildContext context,
    WidgetRef ref,
    KhoUnitDetail d,
    KhoMeta meta,
  ) {
    final u = d.unit;
    final access = ref.watch(accessProvider);
    final router = GoRouter.maybeOf(context);
    final canTask = access.can(TaskPermissions.read);
    final canManage = access.can(TaskPermissions.manageAllProjects);
    final electric = u.isElectric(meta.kindName(u.kindId));
    final ep = electric ? d.epTask : null;
    final task = ep ?? d.mainTask;
    // Đưa vào tân trang đàn điện (web `UnitRefurb`): cây trong kho, chưa có
    // việc Đàn điện, người quản lý kế hoạch.
    final canPut = electric && ep == null && u.inStock && canManage;
    final canReopen = ep != null && ep.electricDone && canManage && u.inStock;
    final state = task?.state ?? KhoWork.none;
    final sub = task == null
        ? null
        : [
            ?task.projectName,
            if (task.dueDate != null && task.state != KhoWork.done)
              'hạn ${KhoUi.dayMonth(task.dueDate)}',
          ].join(' · ');
    final card = ref.watch(khoUnitCardProvider(u.id)).valueOrNull;
    final history = card?.rows.length ?? d.ledger.length;
    final inv = u.invoice;
    final canInvoice =
        ref.watch(khoOutPermsProvider).invoiceEdit &&
        (u.inStock || u.sale == KhoSale.delivered);

    void openTask(String id) =>
        router?.pushNamed(TaskRoutes.detail, pathParameters: {'id': id});

    return OmniGroupSection(
      key: const ValueKey('kho-unit-links'),
      dividerIndent: 14,
      children: [
        OmniGroupRow(
          key: const ValueKey('kho-unit-refurb'),
          title: Vocab.refurbCap,
          subtitle: sub == null || sub.isEmpty ? null : sub,
          trailing: OmniStatusLabel(
            label: canPut ? 'Chưa tạo' : state.label,
            tone: KhoUi.workTone(state),
          ),
          chevron: canPut || (task != null && canTask),
          onTap: canPut
              ? () => showKhoRefurbSheet(context, u)
              : task != null && canTask && task.taskId.isNotEmpty
              ? () => openTask(task.taskId)
              : null,
        ),
        if (canReopen)
          OmniGroupRow(
            key: const ValueKey('kho-unit-reopen'),
            icon: LucideIcons.rotateCcw,
            title: 'Mở lại ${Vocab.refurb}',
            accent: true,
            chevron: false,
            onTap: () => showKhoReopenSheet(context, ref, u, ep.taskId),
          ),
        // KHO-6: chạm mở sheet "Tình trạng xuất hóa đơn" (artifact kho-vat)
        // khi ghi được hóa đơn (`kho.cost` + `kho.write` | `finance.expenses`,
        // capability `kho.invoices`) và cây còn trong kho / đã giao.
        OmniGroupRow(
          key: const ValueKey('kho-unit-invoice'),
          title: 'Hóa đơn VAT',
          value: [
            inv.label,
            if (inv.status != 'none' && inv.no != null) 'Số ${inv.no}',
          ].join(' · '),
          chevron: canInvoice,
          onTap: canInvoice
              ? () => showKhoInvoiceSheet(
                  context,
                  KhoInvoiceTarget(
                    unitId: u.id,
                    caption: [
                      u.name,
                      if (u.serial.isNotEmpty) u.serial,
                    ].join(' · '),
                    invoice: inv,
                    rate: inv.rate,
                    lotRate: d.lot?.rate,
                    hasJpy: u.invoiceYen != null || u.yen != null,
                    fxCurrency: u.fxCurrency,
                  ),
                )
              : null,
        ),
        OmniGroupRow(
          key: const ValueKey('kho-unit-history'),
          title: 'Lịch sử',
          value: '$history',
          onTap: () {
            if (router != null) {
              router.pushNamed(
                InventoryRoutes.khoUnitCard,
                pathParameters: {'unitId': u.id},
              );
            } else {
              Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => KhoUnitCardPage(unitId: u.id),
                ),
              );
            }
          },
        ),
      ],
    );
  }
}

/// Mở Sửa thông tin; xoá xong thì về Tồn kho.
Future<void> _openEdit(
  BuildContext context,
  WidgetRef ref,
  KhoUnitDetail d,
) async {
  final u = d.unit;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final router = GoRouter.maybeOf(context);
  final r = await openKhoUnitEdit(
    context,
    u,
    deletable: ref.read(khoPermsProvider).adjust && d.deletable,
  );
  switch (r) {
    case KhoUnitEditResult.saved:
      showOmniToast(null, 'Đã lưu ${u.name}.', messenger: messenger);
    case KhoUnitEditResult.deleted:
      showOmniToast(
        null,
        'Đã xoá ${Vocab.unit} ${khoUnitLabel(u)}.',
        messenger: messenger,
      );
      router?.goNamed(InventoryRoutes.khoStock);
    case null:
      break;
  }
}

/// Menu "⋯" của chi tiết cây (artifact kho-unit-more): ≤ 7 mục, mục ẩn theo
/// quyền API; Hóa đơn VAT, Tân trang, Lịch sử là dòng trên trang.
class _UnitMore {
  _UnitMore(
    this.context,
    this.ref,
    this.d,
    this.meta, {
    this.canDefect = false,
    this.canTask = false,
  });

  final BuildContext context;
  final WidgetRef ref;
  final KhoUnitDetail d;
  final KhoMeta meta;

  KhoUnit get u => d.unit;

  bool get _inStock =>
      u.warehouseId != null &&
      u.sale != KhoSale.delivered &&
      u.sale != KhoSale.writtenOff;

  bool get canTransfer =>
      _inStock && meta.canWrite && meta.warehouses.length > 1;

  /// Báo lỗi / Đã sửa xong (Bản Chính W4-c): cây còn trong kho, `kho.adjust`.
  bool get canFault => _inStock && meta.canAdjust;

  /// Cây đang giữ cho đơn không xuất điều chỉnh được (gỡ khỏi đơn trước).
  bool get canAdjust =>
      _inStock && meta.canAdjust && u.sale == KhoSale.available;

  /// Sửa thông tin (treo D #50): quyền điều chỉnh kho, mọi trạng thái cây
  /// (cây đã giao khoá hãng / model / serial trong form).
  bool get canEdit => meta.canAdjust;

  /// Dành bán lẻ một cây (`POST /kho/units-retail`, `kho.write`): cây trong
  /// kho chưa giữ cho đơn (API bỏ qua cây đang giữ).
  bool get canRetail =>
      _inStock && meta.canWrite && u.sale == KhoSale.available;

  /// "Khách báo lỗi" (cây đàn điện đã giao, quản lý kế hoạch).
  final bool canDefect;

  /// "Tạo việc" (`tasks.write`, web `UnitTaskButton`).
  final bool canTask;

  Future<void> open(BuildContext btn) async {
    final box = btn.findRenderObject() as RenderBox?;
    if (box == null) return;
    final anchor = box.localToGlobal(Offset.zero) & box.size;
    final photos = u.photos.length;
    final pick = await showOmniAnchoredMenu<String>(
      context: context,
      anchor: anchor,
      menuKey: const ValueKey('kho-unit-more-menu'),
      semanticsLabel: 'Thêm',
      builder: (menu) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (canEdit)
            OmniAnchoredMenuItem(
              key: const ValueKey('kho-unit-edit'),
              icon: LucideIcons.pencil,
              label: 'Sửa thông tin',
              onTap: () => Navigator.of(menu).pop('edit'),
            ),
          OmniAnchoredMenuItem(
            key: const ValueKey('kho-unit-photos'),
            icon: LucideIcons.image,
            label: 'Ảnh ${Vocab.goods}',
            trailing: photos == 0 ? null : Text('$photos'),
            onTap: () => Navigator.of(menu).pop('photos'),
          ),
          if (canTransfer)
            OmniAnchoredMenuItem(
              key: const ValueKey('kho-unit-transfer'),
              icon: LucideIcons.arrowLeftRight,
              label: 'Chuyển kho',
              onTap: () => Navigator.of(menu).pop('transfer'),
            ),
          if (canRetail)
            OmniAnchoredMenuItem(
              key: const ValueKey('kho-unit-retail'),
              icon: LucideIcons.badgeCheck,
              label: u.retailOnly ? 'Bỏ dành bán lẻ' : 'Dành bán lẻ',
              onTap: () => Navigator.of(menu).pop('retail'),
            ),
          if (canFault && u.faultNote == null)
            OmniAnchoredMenuItem(
              key: const ValueKey('kho-unit-fault'),
              icon: LucideIcons.triangleAlert,
              label: 'Báo lỗi',
              onTap: () => Navigator.of(menu).pop('fault'),
            ),
          if (canAdjust)
            OmniAnchoredMenuItem(
              key: const ValueKey('kho-unit-adjust'),
              icon: LucideIcons.slidersHorizontal,
              label: 'Lập phiếu điều chỉnh',
              onTap: () => Navigator.of(menu).pop('adjust'),
            ),
          if (canDefect)
            OmniAnchoredMenuItem(
              key: const ValueKey('kho-unit-defect'),
              icon: LucideIcons.messageSquareWarning,
              label: 'Khách báo lỗi',
              onTap: () => Navigator.of(menu).pop('defect'),
            ),
          if (canTask)
            OmniAnchoredMenuItem(
              key: const ValueKey('kho-unit-task'),
              icon: LucideIcons.squareCheck,
              label: 'Tạo việc',
              divider: true,
              onTap: () => Navigator.of(menu).pop('task'),
            ),
        ],
      ),
    );
    if (!context.mounted) return;
    switch (pick) {
      case 'edit':
        await _openEdit(context, ref, d);
      case 'photos':
        await openKhoUnitPhotos(context, u.id);
      case 'transfer':
        await _transfer();
      case 'retail':
        await _retail();
      case 'adjust':
        await _adjust();
      case 'fault':
        await _fault();
      case 'defect':
        await _defect();
      case 'task':
        await showKhoUnitTaskSheet(context, u);
    }
  }

  Future<void> _write(Future<void> Function() call, String done) async {
    try {
      await call();
      bumpInventory(ref);
      if (context.mounted) InvUi.toast(context, done);
    } catch (e) {
      if (context.mounted) InvUi.toast(context, InvUi.error(e));
    }
  }

  /// "Báo lỗi" (Bản Chính W4-c): ghi lỗi gặp phải; cây có lỗi không bán.
  Future<void> _fault() async {
    final done = await showKhoNoteSheet(
      context,
      title: 'Báo lỗi',
      subtitle: [u.name, if (u.serial.isNotEmpty) u.serial].join(' · '),
      hint: 'Ví dụ: kẹt 3 phím bổng',
      confirmLabel: 'Lưu lỗi',
      required: true,
      fieldKey: const ValueKey('kho-unit-fault-note'),
      confirmKey: const ValueKey('kho-unit-fault-save'),
      onSubmit: (note) => ref.read(khoUnitActionsProvider).setFault(u.id, note),
    );
    if (done == true && context.mounted) InvUi.toast(context, 'Đã ghi lỗi.');
  }

  /// Dành bán lẻ / Bỏ (một cây, như chọn nhiều ở Tồn kho).
  Future<void> _retail() async {
    final on = !u.retailOnly;
    try {
      await ref.read(khoUnitActionsProvider).setRetail(u.id, on);
      if (context.mounted) {
        InvUi.toast(
          context,
          on ? 'Đã dành ${u.name} cho bán lẻ.' : 'Đã bỏ dành bán lẻ ${u.name}.',
        );
      }
    } catch (e) {
      if (context.mounted) InvUi.toast(context, InvUi.error(e));
    }
  }

  Future<void> _transfer() async {
    final to = await showInvOptions<String>(
      context: context,
      title: 'Chuyển sang kho',
      options: [
        for (final w in meta.warehouses)
          if (w.id != u.warehouseId) (w.id, w.name),
      ],
    );
    final id = to?.value;
    if (id == null || !context.mounted) return;
    final name = meta.warehouseName(id) ?? 'kho khác';
    final ok = await showOmniConfirm(
      context: context,
      title: 'Chuyển ${u.name} sang $name?',
      message: [
        if (meta.warehouseName(u.warehouseId) case final from?) 'Từ $from.',
        'Ghi phiếu chuyển kho hôm nay.',
      ].join(' '),
      confirmLabel: 'Chuyển kho',
    );
    if (!ok || !context.mounted) return;
    await _write(
      () => transferKhoUnits(ref, [u.id], id),
      'Đã chuyển ${u.name} sang $name.',
    );
  }

  /// Sheet "Khách báo lỗi": phản hồi bắt buộc; ghi `customer_defect` vào KPI
  /// đội đàn điện tháng này (không tạo việc). Lỗi của máy chủ hiện trong
  /// sheet.
  Future<void> _defect() async {
    final month = DateTime.now().month;
    // Đơn đã giao cây (artifact: Đơn · Khách); chưa đọc được thì bỏ khối.
    final order = u.orderId == null
        ? null
        : await ref.read(khoAdjustActionsProvider).orderOf(u.orderId!);
    if (!context.mounted) return;
    final done = await showKhoNoteSheet(
      context,
      title: 'Khách báo lỗi',
      subtitle: [u.name, if (u.serial.isNotEmpty) u.serial].join(' · '),
      info: [
        if (order != null && order.code.isNotEmpty)
          OmniGroupRow(title: 'Đơn', value: order.code, chevron: false),
        if (order?.customerName case final name? when name.isNotEmpty)
          OmniGroupRow(title: 'Khách', value: name, chevron: false),
      ],
      message:
          'Tính 1 ${Vocab.unit} không đạt cho đội ${Vocab.checklistNoun} tháng $month.',
      hint: 'Khách phản hồi gì',
      confirmLabel: 'Ghi lỗi',
      required: true,
      fieldKey: const ValueKey('kho-defect-note'),
      confirmKey: const ValueKey('kho-defect-save'),
      onSubmit: (note) =>
          ref.read(khoAdjustActionsProvider).customerDefect(u.id, note),
    );
    if (done == true && context.mounted) {
      InvUi.toast(
        context,
        'Đã ghi lỗi khách báo vào KPI đội ${Vocab.checklistNoun} tháng $month.',
      );
    }
  }

  /// "Lập phiếu điều chỉnh" (KHO-5): form phiếu điều chỉnh đủ (lý do, ngày,
  /// hàng, thanh lý, tệp) với cây này chọn sẵn.
  Future<void> _adjust() async {
    final doc = await openKhoAdjustNew(
      context,
      units: [(id: u.id, name: u.name, serial: u.serial)],
      warehouseId: u.warehouseId,
    );
    if (doc != null) bumpInventory(ref);
  }
}

/// Một dòng thẻ kho trên app: tên nói việc gì, số lượng ±, dòng phụ ngày ·
/// mã phiếu · diễn giải (khách / NCC / kho). Chuyển kho (xem mọi kho) là một
/// dòng xám "Chuyển sang `<kho>`", ghi tồn sau phiếu. Chốt giá vốn ghi giá mới
/// và giá trước (chỉ khi có `kho.cost`).
class KhoCardLine extends StatelessWidget {
  const KhoCardLine({
    super.key,
    required this.row,
    required this.meta,
    required this.cost,
  });

  final KhoCardRow row;
  final KhoMeta meta;
  final bool cost;

  @override
  Widget build(BuildContext context) {
    final r = row;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final date = InventoryFormat.dmy(r.date);
    if (r.kind == KhoCardKind.transfer) {
      final to = r.toWarehouseIds.map(meta.warehouseName).nonNulls.firstOrNull;
      final from = r.fromWarehouseIds
          .map(meta.warehouseName)
          .nonNulls
          .firstOrNull;
      return OmniMoneyRow(
        title: to == null ? r.docLabel : 'Chuyển sang $to',
        amount: 'tồn ${r.balanceQty}',
        amountColor: muted,
        subtitle: Text(
          [
            date,
            if (r.docCode.isNotEmpty) r.docCode,
            if (from != null) 'từ $from',
          ].join(' · '),
        ),
      );
    }
    final n = r.note;
    final suffix = switch (r.kind) {
      KhoCardKind.revalue when n.lotCode != null => 'lô ${n.lotCode}',
      KhoCardKind.inbound when n.lotCode != null => n.lotCode,
      _ => n.orderCode,
    };
    final title = [if (r.reversal) 'Huỷ', r.docLabel, ?suffix].join(' ');
    final revalue = r.kind == KhoCardKind.revalue;
    final newCost = cost && revalue ? r.balanceValue : null;
    final before = newCost != null && r.value != null
        ? newCost - r.value!
        : null;
    final who =
        n.customerName ?? n.supplierName ?? meta.warehouseName(r.warehouseId);
    return OmniMoneyRow(
      title: title,
      amount: r.delta != 0
          ? (r.delta > 0 ? '+${r.delta}' : '${r.delta}')
          : (newCost == null ? null : KhoUi.vnd(newCost)),
      amountColor: r.reversal ? muted : null,
      subtitle: Text(
        [
          date,
          if (before != null)
            'trước ${KhoUi.vnd(before)}'
          else if (r.docCode.isNotEmpty)
            r.docCode,
          ?who,
        ].join(' · '),
      ),
    );
  }
}

/// Thẻ kho đủ của một cây — màn đẩy từ "Xem đủ" trong chi tiết cây.
class KhoUnitCardPage extends ConsumerWidget {
  const KhoUnitCardPage({super.key, required this.unitId});
  final String unitId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final res = ref.watch(khoUnitCardProvider(unitId));
    final unit = ref.watch(khoUnitProvider(unitId)).valueOrNull?.unit;
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final cost = ref.watch(khoPermsProvider).cost;
    final card = res.valueOrNull;
    final rows = card?.rows.reversed.toList();
    final List<Widget> slivers = switch (res) {
      AsyncValue(:final error?) when card == null => [
        SliverToBoxAdapter(
          child: OmniErrorView(
            error: error,
            onRetry: () => ref.invalidate(khoUnitCardProvider(unitId)),
          ),
        ),
      ],
      _ when rows == null => [
        const SliverToBoxAdapter(child: InvSkeleton(count: 5, height: 64)),
      ],
      _ when rows.isEmpty => [
        const SliverToBoxAdapter(
          child: OmniEmptyState(
            compact: true,
            icon: LucideIcons.fileText,
            title: 'Chưa có dòng nào',
          ),
        ),
      ],
      _ => [
        OmniSliverGroup(
          key: const ValueKey('kho-card-rows'),
          title: 'Tồn ${card!.closingQty}',
          dividerIndent: 16,
          itemCount: rows.length,
          itemBuilder: (context, i) =>
              KhoCardLine(row: rows[i], meta: meta, cost: cost),
        ),
      ],
    };
    return Scaffold(
      appBar: OmniAppBar(
        title: 'Thẻ kho',
        subtitle: unit?.name,
        fallbackBack: () => GoRouter.maybeOf(
          context,
        )?.goNamed(InventoryRoutes.khoUnit, pathParameters: {'unitId': unitId}),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(khoUnitCardProvider(unitId).future),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                16,
                8,
                16,
                ShellBarInset.coveredBottom(context) + 24,
              ),
              sliver: SliverMainAxisGroup(slivers: slivers),
            ),
          ],
        ),
      ),
    );
  }
}

/// Công tắc Nguyên kiện của cây đang giữ cho đơn (`PATCH /orders/{id}/lines
/// /{lineId}/intact`): giao ngay, không vào xưởng.
class _IntactRow extends ConsumerStatefulWidget {
  const _IntactRow({required this.orderId, required this.line});
  final String orderId;
  final ({String lineId, bool intact, bool open}) line;

  @override
  ConsumerState<_IntactRow> createState() => _IntactRowState();
}

class _IntactRowState extends ConsumerState<_IntactRow> {
  bool _busy = false;

  Future<void> _set(String lineId, bool v) async {
    setState(() => _busy = true);
    try {
      await ref
          .read(inventoryApiProvider)
          .setLineIntact(widget.orderId, lineId, v);
      bumpInventory(ref);
      if (mounted) {
        InvUi.toast(context, v ? 'Đã đặt Nguyên kiện.' : 'Đã bỏ Nguyên kiện.');
      }
    } catch (e) {
      if (mounted) InvUi.toast(context, InvUi.error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final line = widget.line;
    return OmniGroupRow(
      key: const ValueKey('kho-unit-intact'),
      title: 'Nguyên kiện',
      subtitle: 'Giao ngay, không vào xưởng',
      chevron: false,
      trailing: Switch.adaptive(
        value: line.intact,
        onChanged: _busy ? null : (v) => _set(line.lineId, v),
      ),
      onTap: _busy ? null : () => _set(line.lineId, !line.intact),
    );
  }
}
