import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/nav/shell_bar_inset.dart';
import '../../../../design/components/components.dart';
import '../../../../security/session/sales_policy.dart';
import '../../../../security/session/session_controller.dart';
import '../../../customers/customers.dart';
import '../../../orders/routes.dart';
import '../../../quotes/routes.dart';
import '../../application/inventory_providers.dart';
import '../../application/order_draft_sync.dart';
import '../../domain/inventory_format.dart';
import '../../domain/sell_money.dart';
import '../widgets/extra_line_sheet.dart';
import '../widgets/inventory_ui.dart';
import '../widgets/kho_ui.dart';
import '../widgets/sell_paste_sheet.dart';
import 'draft_line_sheet.dart';
import 'draft_terms.dart';
import 'draft_ui.dart';
import 'pick_presale_sheet.dart';
import 'pick_stock_sheet.dart';
import 'place_sheet.dart';
import 'swap_unit_sheet.dart';

/// Tạo đơn (Bản Chính đợt 4, artifact app `bh/tao-don` đã duyệt): đơn đang soạn
/// nằm ở máy chủ, web và app dùng chung, chưa giữ hàng. Hàng có sẵn và từng lô
/// tự tách thành đơn riêng khi tạo.
class CreateOrderPage extends ConsumerStatefulWidget {
  const CreateOrderPage({super.key, this.customerId, this.opportunityId});

  /// Mở từ hồ sơ khách hoặc cơ hội: chọn sẵn khách.
  final String? customerId;
  final String? opportunityId;

  @override
  ConsumerState<CreateOrderPage> createState() => _CreateOrderPageState();
}

class _CreateOrderPageState extends ConsumerState<CreateOrderPage> {
  late final AppLifecycleListener _life;
  bool _busy = false;
  bool _placedOpen = false;

  OrderDraftController get _draft => ref.read(orderDraftProvider.notifier);

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onResume: () => unawaited(_draft.load()));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.customerId case final id?) {
        final opportunity = widget.opportunityId;
        _draft.apply(
          opportunity == null
              ? DraftOps.customer(id)
              : DraftOps.opportunity(id, opportunity),
        );
      }
      unawaited(_draft.load());
    });
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  // ---------------- việc ----------------

  Future<void> _pickCustomer() async {
    final picked = await showOmniSheet<Customer>(
      context: context,
      expand: true,
      builder: (_) => CustomerPickerSheet(
        title: 'Chọn khách',
        allowCreate: true,
        selectedId: ref.read(orderDraftProvider).fields.customerId,
      ),
    );
    if (picked != null && picked.id.isNotEmpty) {
      _draft.apply(DraftOps.customer(picked.id));
    }
  }

  Future<void> _addStock() async {
    final picks = await showPickStockSheet(
      context,
      buyer: ref.read(draftBuyerProvider),
      taken: ref.read(orderDraftProvider).sources,
    );
    if (picks != null) _draft.add(picks);
  }

  Future<void> _addPresale() async {
    final picks = await showPickPresaleSheet(
      context,
      buyer: ref.read(draftBuyerProvider),
      taken: ref.read(orderDraftProvider).sources,
    );
    if (picks != null) _draft.add(picks);
  }

  Future<void> _addSerials() async {
    final units = await showSellPasteSheet(
      context,
      inCart: {
        for (final l in ref.read(orderDraftProvider).fields.lines) ?l.unitId,
      },
    );
    if (units == null) return;
    final buyer = ref.read(draftBuyerProvider);
    _draft.add([for (final u in units) SellItem.unit(u).pick(buyer)]);
  }

  Future<void> _openLine(DraftRow r) async {
    if (r.info.kind != DraftKind.free) {
      final swap = await showDraftLineSheet(context, r.key);
      if (swap && mounted) await _swap(r);
      return;
    }
    final l = r.line;
    final edited = await showExtraLineSheet(
      context,
      showCost: _seesCost,
      initial: SellExtra(
        name: l.name ?? '',
        qty: l.count,
        unitPrice: l.unitPrice ?? 0,
        unitCost: l.unitCost,
      ),
    );
    if (edited is SellExtraRemoved) {
      _draft.apply(DraftOps.remove({r.key}));
    } else if (edited != null) {
      _draft.apply(
        DraftOps.patch(
          r.key,
          (l) => l.copyWith(
            name: edited.name,
            qty: edited.qty,
            unitPrice: () => edited.unitPrice,
            // Không xem được giá vốn thì giữ số người khác đã nhập.
            unitCost: _seesCost ? () => edited.unitCost : null,
          ),
        ),
      );
    }
  }

  Future<void> _addExtra() async {
    final x = await showExtraLineSheet(context, showCost: _seesCost);
    if (x == null || x is SellExtraRemoved) return;
    _draft.add([
      (
        line: DraftLine.free(
          name: x.name,
          qty: x.qty,
          unitPrice: x.unitPrice,
          unitCost: x.unitCost,
        ),
        hint: DraftLineInfo(label: x.name, price: x.unitPrice),
      ),
    ]);
  }

  bool get _seesCost => ref.read(accessProvider).can('orders.cost');

  Future<void> _swap(DraftRow r) async {
    final next = await showSwapUnitSheet(
      context,
      row: r,
      buyer: ref.read(draftBuyerProvider),
      taken: ref.read(orderDraftProvider).sources,
    );
    if (next == null || !mounted) return;
    _draft.swapUnit(r.key, next);
    InvUi.toast(
      context,
      'Đã đổi sang ${[next.hint.label, ?next.hint.serial].join(' ')}.',
    );
  }

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
    } catch (e) {
      if (mounted) InvUi.toast(context, InvUi.error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _place() async {
    final today = ref.read(inventoryTodayProvider);
    final policy = ref.read(salesPolicyProvider);
    final s = ref.read(orderDraftProvider);
    final hold = holdOf(policy, s.fields, today);
    final block = draftBlock(s, holdMissing: hold.shown && hold.value == null);
    if (block != null) {
      InvUi.toast(context, block);
      if (s.fields.customerId == null) await _pickCustomer();
      return;
    }
    await _run(() async {
      // Sheet xem lại phải là bản máy chủ vừa nhận, kèm đúng ngày giữ đang hiện.
      if (hold.value case final day? when hold.shown) {
        final iso = InventoryFormat.isoDay(day);
        _draft.apply((f) => f.copyWith(holdUntil: () => iso));
      }
      final server = await _draft.flush();
      // Vừa thành đơn ở máy khác: màn đã mở sheet báo.
      if (!mounted || ref.read(orderDraftProvider).placed != null) return;
      final orders = await showPlaceSheet(context, server);
      if (orders == null || orders.isEmpty || !mounted) return;
      final codes = orders.map((o) => o.code).join(' và ');
      InvUi.toast(
        context,
        orders.first.waiting ? 'Đã gửi duyệt $codes.' : 'Đã tạo $codes.',
      );
      _openOrders(orders);
    });
  }

  void _openOrders(List<DraftPlacedOrder> orders) {
    final router = GoRouter.maybeOf(context);
    if (orders.length == 1) {
      router?.pushReplacementNamed(
        OrdersRoutes.detail,
        pathParameters: {'orderId': orders.first.id},
      );
    } else {
      router?.go(OrdersRoutes.listPath);
    }
  }

  Future<void> _saveQuote() => _run(() async {
    final saved = await _draft.saveAsQuote();
    if (!mounted) return;
    InvUi.toast(context, 'Đã lưu ${saved.no}, đơn đang soạn đã trống.');
    GoRouter.maybeOf(context)?.pushReplacementNamed(
      QuotesRoutes.detail,
      pathParameters: {'quoteId': saved.id},
    );
  });

  Future<void> _clear(int count) async {
    final ok = await showOmniConfirm(
      context: context,
      title: 'Xoá đơn đang soạn?',
      message: 'Bỏ $count món và các thông tin đã nhập.',
      confirmLabel: 'Xoá',
      cancelLabel: 'Giữ lại',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _run(() async {
      await _draft.clear();
      if (mounted) InvUi.toast(context, 'Đã xoá đơn đang soạn.');
    });
  }

  /// Giỏ này đã thành đơn ở máy khác.
  Future<void> _placedElsewhere(List<DraftPlacedOrder> orders) async {
    if (_placedOpen) return;
    _placedOpen = true;
    final view = await showPlacedElsewhereSheet(context, orders);
    _placedOpen = false;
    if (!mounted) return;
    _draft.dismiss();
    if (view != null) _openOrders(view);
  }

  // ---------------- vẽ ----------------

  @override
  Widget build(BuildContext context) {
    ref.listen(orderDraftProvider.select((s) => s.placed), (_, placed) {
      if (placed != null) unawaited(_placedElsewhere(placed));
    });
    // Máy chủ không nhận thay đổi: câu của máy chủ. Mất mạng thì hiện trên màn.
    ref.listen(orderDraftProvider.select((s) => s.refused ? s.error : null), (
      _,
      e,
    ) {
      if (e != null) InvUi.toast(context, InvUi.error(e));
    });

    final perms = ref.watch(inventoryPermsProvider);
    final s = ref.watch(orderDraftProvider);
    final Widget body;
    OmniBottomDock? dock;
    if (!perms.sell) {
      body = const OmniEmptyState(
        icon: LucideIcons.lock,
        title: 'Bạn chưa có quyền tạo đơn',
      );
    } else if (s.server == null && s.error != null) {
      body = OmniErrorView(
        error: InvUi.error(s.error!),
        onRetry: () => unawaited(_draft.load()),
      );
    } else {
      if (s.rows.isNotEmpty) dock = _dock(s);
      body = ListView(
        key: const ValueKey('create-order-scroll'),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          dock == null
              ? ShellBarInset.coveredBottom(context) + 24
              : OmniDockLayer.listBottom(context),
        ),
        children: [
          if (s.loading)
            const InvSkeleton(count: 4, height: 64)
          else
            for (final (i, w) in _content(s).indexed) ...[
              if (i > 0) const SizedBox(height: OmniGroupSection.gap),
              w,
            ],
        ],
      );
    }
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: OmniAppBar(
        title: 'Tạo đơn',
        showAccount: false,
        fallbackBack: () =>
            GoRouter.maybeOf(context)?.go(OrdersRoutes.listPath),
      ),
      body: OmniDockLayer(dock: dock, body: body),
    );
  }

  OmniBottomDock _dock(OrderDraftState s) {
    final groups = draftGroups(s.rows, s.server?.groups ?? const []).length;
    final approve = ref.watch(accessProvider).can('orders.approve');
    return OmniBottomDock(
      key: const ValueKey('create-order-dock'),
      title: KhoUi.vnd(s.server?.totals.total ?? 0),
      subtitle: groups > 1 ? '$groups đơn' : DraftUi.count(s.rows.length),
      action: FilledButton(
        key: const ValueKey('create-order-place'),
        onPressed: _busy ? null : _place,
        child: Text(DraftUi.placeLabel(groups, approve: approve), maxLines: 1),
      ),
    );
  }

  List<Widget> _content(OrderDraftState s) {
    final customerId = s.fields.customerId;
    final customer = customerId == null
        ? null
        : ref.watch(customerProvider(customerId)).valueOrNull;
    final groups = draftGroups(s.rows, s.server?.groups ?? const []);
    final warnings = [
      if (s.server case final d? when !s.dirty) ...[
        if (d.overCredit > 0) 'Vượt hạn mức nợ ${KhoUi.vnd(d.overCredit)}.',
        if (d.wrongTier) '${DraftUi.wrongTier(d)}.',
      ],
      if (s.fields.vat != DraftVat.none &&
          customer != null &&
          customer.taxCode.trim().isEmpty)
        'Khách chưa có mã số thuế để xuất hoá đơn.',
    ];
    final canQuote = ref.watch(sellQuoteAllowedProvider);
    return [
      ?_notice(s),
      DraftCustomerSection(
        state: s,
        customer: customer,
        onPick: _pickCustomer,
        onPriceMode: (m) => _draft.apply((f) => f.copyWith(priceMode: () => m)),
      ),
      if (warnings.isNotEmpty)
        OmniBanner(
          key: const ValueKey('create-order-warnings'),
          tone: OmniBannerTone.warning,
          message: warnings.join('\n'),
        ),
      for (final (i, g) in groups.indexed)
        OmniGroupSection(
          key: ValueKey('create-order-group-${g.lot?.id ?? 'stock'}'),
          title: groups.length > 1
              ? 'Đơn ${i + 1} · ${DraftUi.group(g.lot)}'
              : g.lot == null
              ? 'Hàng · ${DraftUi.count(g.rows.length)}'
              : DraftUi.group(g.lot),
          trailingTitle: groups.length > 1 && g.total != null
              ? DraftSum(KhoUi.vnd(g.total), dirty: s.dirty)
              : null,
          dividerIndent: 16,
          children: [
            for (final r in g.rows)
              DraftLineRow(
                key: ValueKey('create-order-line-${r.key}'),
                row: r,
                changed: s.moved?.contains(r.key) ?? false,
                onTap: () => _openLine(r),
                onSwap: r.line.unitId == null ? null : () => _swap(r),
                onRemove: () => _draft.apply(DraftOps.remove({r.key})),
              ),
            if (g.lot?.eta case final eta?)
              OmniGroupRow(
                title: 'Dự kiến về',
                value: InventoryFormat.dmy(eta),
              ),
          ],
        ),
      OmniGroupSection(
        key: const ValueKey('create-order-add'),
        title: s.rows.isEmpty ? 'Hàng' : null,
        children: [
          OmniGroupRow.add(
            key: const ValueKey('create-order-add-stock'),
            title: 'Thêm hàng trong kho',
            onTap: _addStock,
          ),
          OmniGroupRow.add(
            key: const ValueKey('create-order-add-presale'),
            title: 'Đặt trước hàng sắp về',
            icon: LucideIcons.ship,
            onTap: _addPresale,
          ),
          OmniGroupRow.add(
            key: const ValueKey('create-order-add-serials'),
            title: 'Thêm bằng số serial',
            icon: LucideIcons.scanLine,
            onTap: _addSerials,
          ),
          OmniGroupRow.add(
            key: const ValueKey('create-order-add-extra'),
            title: 'Dòng khác',
            icon: LucideIcons.squarePen,
            onTap: _addExtra,
          ),
        ],
      ),
      if (s.rows.isNotEmpty) ...[
        DraftTerms(state: s),
        OmniGroupSection(
          children: [
            if (canQuote && customerId != null && s.rows.any((r) => r.ok))
              OmniGroupRow.add(
                key: const ValueKey('create-order-save-quote'),
                title: 'Lưu thành báo giá',
                icon: LucideIcons.fileText,
                onTap: _busy ? () {} : _saveQuote,
              ),
            OmniGroupRow(
              key: const ValueKey('create-order-clear'),
              icon: LucideIcons.trash2,
              title: 'Xoá đơn đang soạn',
              destructive: true,
              onTap: _busy ? null : () => _clear(s.rows.length),
            ),
          ],
        ),
      ],
    ];
  }

  Widget? _notice(OrderDraftState s) {
    if (s.server?.placing ?? false) {
      return const OmniBanner(message: 'Đơn này đang được tạo ở máy khác.');
    }
    if (s.unsaved) {
      return OmniBanner(
        key: const ValueKey('create-order-unsaved'),
        tone: OmniBannerTone.warning,
        message: 'Mất kết nối, thay đổi chưa lưu.',
        actionLabel: 'Thử lại',
        onAction: () => unawaited(_draft.flush().then((_) {}, onError: (_) {})),
      );
    }
    if (s.moved != null) {
      return OmniBanner(
        key: const ValueKey('create-order-moved'),
        icon: LucideIcons.refreshCw,
        message: 'Đơn đang soạn vừa đổi ở máy khác.',
        onClose: _draft.dismiss,
      );
    }
    return null;
  }
}
