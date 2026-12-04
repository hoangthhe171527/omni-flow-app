import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/nav/shell_bar_inset.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../../orders/routes.dart';
import '../../tasks/domain/task_permissions.dart';
import '../../tasks/routes.dart';
import '../application/inventory_providers.dart';
import '../application/kho_moi_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/inventory_models.dart' show MoneyAccount;
import '../domain/kho_moi_adapters.dart';
import '../domain/kho_report_models.dart';
import '../routes.dart';
import 'kho_unit_edit_page.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_liquidate_sheet.dart';
import 'widgets/kho_moi_ui.dart';
import 'widgets/kho_note_sheet.dart';
import 'widgets/money_keypad_sheet.dart';
import 'widgets/sell_sheet.dart';

/// Chi tiết cây Kho mới — màn đẩy `/kho/units/:unitId` (artifact `kho.html` ›
/// App › Chi tiết cây): giá lẻ là số chính, giá sỉ + giá vốn ("tạm tính" khi
/// lô chưa chốt); Thông tin; Tân trang đọc từ Công việc; Thẻ kho từ sổ chuyển
/// động; "Bán / Đặt trước" ghim đáy. "…": Sửa thông tin (`kho.adjust`, mọi
/// trạng thái cây — treo D #50) · Chuyển kho (`kho.write`, công ty nhiều
/// kho) · Điều chỉnh (`kho.adjust`, cây còn bán) — treo C.
class KhoUnitPage extends ConsumerWidget {
  const KhoUnitPage({super.key, required this.unitId});
  final String unitId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final res = ref.watch(khoUnitProvider(unitId));
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final d = res.valueOrNull;
    final u = d?.unit;
    final canSell = ref.watch(inventoryPermsProvider).sell;
    final sellable = u != null && u.sale == KhoSale.available && canSell;
    // Khách báo lỗi (Đợt 3b DD-07, artifact `artifact-app-3ab`): người quản
    // lý kế hoạch, cây đàn điện đã giao đã có việc Đàn điện được duyệt.
    final canDefect =
        u != null &&
        u.sale == KhoSale.delivered &&
        (d?.tasks.any((t) => t.electricDone) ?? false) &&
        ref.watch(accessProvider).can(TaskPermissions.manageAllProjects);
    final more = u == null
        ? null
        : _UnitMore(
            context,
            ref,
            u,
            meta,
            canDefect: canDefect,
            // Xoá cây (KH-21, như web): quyền điều chỉnh kho + cây nhập lẻ còn
            // bán chưa qua phiếu nào khác.
            canDelete: meta.canAdjust && (d?.deletable ?? false),
          );

    final dock = sellable
        ? OmniBottomDock(
            key: const ValueKey('kho-unit-dock'),
            action: OmniTintedButtons(
              child: FilledButton(
                key: const ValueKey('kho-unit-sell'),
                onPressed: () => openSellSheet(
                  context,
                  units: [
                    khoUnitAsInventory(u, kindName: meta.kindName(u.kindId)),
                  ],
                ),
                child: const Text('Bán / Đặt trước'),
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
      _ => _content(context, ref, d, meta),
    };

    return Scaffold(
      appBar: OmniAppBar(
        title: u?.name ?? 'Cây đàn',
        subtitle: u == null
            ? null
            : [?meta.kindName(u.kindId), u.sale.label].join(' · '),
        fallbackBack: () =>
            GoRouter.maybeOf(context)?.goNamed(InventoryRoutes.khoStock),
        actions: [
          if (more != null && more.any)
            Builder(
              builder: (btn) => IconButton(
                key: const ValueKey('kho-unit-more'),
                tooltip: 'Thêm',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 44,
                  height: 44,
                ),
                onPressed: () => more.open(btn),
                icon: Icon(
                  LucideIcons.ellipsis,
                  size: OmniIconSize.md,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
        ],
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
  ) {
    final u = d.unit;
    final cost = ref.watch(khoMoiPermsProvider).cost ? u.cost : null;
    final router = GoRouter.maybeOf(context);
    final canTask = ref.watch(accessProvider).can(TaskPermissions.read);
    void openTask(String id) =>
        router?.pushNamed(TaskRoutes.detail, pathParameters: {'id': id});
    final looks = [
      ?u.color,
      ?u.size,
      if (u.pedal != null) '${u.pedal} pedal',
    ].join(' · ');
    final received = InventoryFormat.dmy(u.receivedAt);

    return [
      OmniTotalCard(
        key: const ValueKey('kho-unit-hero'),
        label: 'Giá lẻ',
        trailingLabel: u.floor == null ? null : 'sàn ${KhoUi.vnd(u.floor)}',
        amount: KhoUi.vnd(u.rt),
        stats: [
          OmniTotalStat(value: KhoUi.vnd(u.ws), label: 'Giá sỉ'),
          if (cost != null)
            OmniTotalStat(
              value: KhoUi.vnd(cost),
              label: u.costFinal ? 'Giá vốn' : 'Giá vốn tạm tính',
            ),
        ],
      ),
      OmniGroupSection(
        title: 'Thông tin',
        dividerIndent: 14,
        children: [
          OmniGroupRow(
            title: 'Serial',
            value: u.serial.isEmpty ? 'Chưa có serial' : u.serial,
            chevron: false,
          ),
          if (looks.isNotEmpty)
            OmniGroupRow(
              title: 'Màu · cao · pedal',
              value: looks,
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
            title: 'Nhập kho',
            value: u.days == null ? received : '$received · ${u.days} ngày',
            chevron: false,
          ),
          if (u.returned)
            OmniGroupRow(
              title: 'Khách trả',
              value: InventoryFormat.dmy(u.returnedAt),
              chevron: false,
            ),
          if (meta.warehouseName(u.warehouseId) case final wh?)
            OmniGroupRow(title: 'Kho', value: wh, chevron: false),
          // Đơn đang giữ: dòng "Giữ cho DH-…" đầu Thẻ kho (artifact `a-card`).
        ],
      ),
      OmniGroupSection(
        title: 'Tân trang',
        dividerIndent: 16,
        trailingTitle: canTask && d.tasks.isNotEmpty
            ? TextButton(
                key: const ValueKey('kho-unit-open-task'),
                onPressed: () => openTask(d.tasks.first.taskId),
                child: const Text('Mở việc'),
              )
            : null,
        children: [
          if (d.tasks.isEmpty)
            OmniGroupRow(title: KhoWork.none.label, chevron: false)
          else
            for (final t in d.tasks)
              OmniMoneyRow(
                key: ValueKey('kho-unit-task-${t.taskId}'),
                title: t.title,
                // "Đội đàn cơ · hạn 05/12" (artifact Kho › App › Chi tiết cây).
                subtitle: switch ([
                  ?t.projectName,
                  if (t.dueDate != null && t.state != KhoWork.done)
                    'hạn ${KhoUi.dayMonth(t.dueDate)}',
                ].join(' · ')) {
                  '' => null,
                  final s => Text(s),
                },
                status: OmniStatusLabel(
                  label: t.state.label,
                  tone: KhoUi.workTone(t.state),
                ),
                onTap: canTask && t.taskId.isNotEmpty
                    ? () => openTask(t.taskId)
                    : null,
              ),
        ],
      ),
      ?_stockCard(context, ref, d, meta),
    ];
  }

  /// Thẻ kho (Đợt 5, câu 34 + 40, artifact `a-card`): dòng giữ hàng "Giữ cho
  /// DH-…" đầu thẻ, rồi các dòng sổ mới nhất trước, tên dòng nói việc gì
  /// ("Nhận lô EP 63", "Chuyển sang Showroom"). Đọc `/kho/reports/card`;
  /// đang tải hoặc API cũ thì vẽ sổ kèm chi tiết cây như trước.
  Widget? _stockCard(
    BuildContext context,
    WidgetRef ref,
    KhoUnitDetail d,
    KhoMeta meta,
  ) {
    final u = d.unit;
    final router = GoRouter.maybeOf(context);
    final cost = ref.watch(khoMoiPermsProvider).cost;
    final card = ref.watch(khoUnitCardProvider(u.id)).valueOrNull;
    final rows = card?.rows.reversed.toList();
    final Widget? hold = switch (u.orderId) {
      final orderId? => _holdRow(ref, orderId, router),
      null => null,
    };
    final List<Widget> lines = rows != null
        ? [
            for (final r in rows.take(_cardPreview))
              KhoCardLine(row: r, meta: meta, cost: cost),
          ]
        : [
            for (final r in d.ledger.reversed)
              OmniMoneyRow(
                key: ValueKey('kho-unit-ledger-${r.id}'),
                title: r.reversal
                    ? 'Huỷ ${meta.docTypes[r.docType] ?? r.docType}'
                    : meta.docTypes[r.docType] ?? r.docType,
                // Dòng chỉ đổi giá trị (chốt giá vốn) không ghi số lượng.
                amount: r.delta == 0
                    ? null
                    : (r.delta > 0 ? '+${r.delta}' : '${r.delta}'),
                subtitle: Text(
                  [
                    InventoryFormat.dmy(r.date),
                    r.docCode,
                    ?meta.warehouseName(r.warehouseId),
                  ].join(' · '),
                ),
              ),
          ];
    if (hold == null && lines.isEmpty) return null;
    return OmniGroupSection(
      key: const ValueKey('kho-unit-card'),
      title: 'Thẻ kho',
      dividerIndent: 16,
      trailingTitle: rows != null && rows.length > _cardPreview
          ? TextButton(
              key: const ValueKey('kho-unit-card-all'),
              onPressed: () => router?.pushNamed(
                InventoryRoutes.khoUnitCard,
                pathParameters: {'unitId': u.id},
              ),
              child: const Text('Xem đủ'),
            )
          : null,
      children: [?hold, ...lines],
    );
  }

  /// Số dòng sổ hiện trong chi tiết cây; nhiều hơn thì "Xem đủ".
  static const _cardPreview = 5;

  Widget _holdRow(WidgetRef ref, String orderId, GoRouter? router) {
    final o = ref.watch(khoHoldOrderProvider(orderId)).valueOrNull;
    final code = o?.code ?? '';
    return OmniGroupRow(
      key: const ValueKey('kho-unit-order'),
      title: code.isEmpty ? 'Giữ cho đơn' : 'Giữ cho $code',
      subtitle: o?.customerName,
      value: 'Mở đơn',
      onTap: router == null
          ? null
          : () => router.pushNamed(
              OrdersRoutes.detail,
              pathParameters: {'orderId': orderId},
            ),
    );
  }
}

/// Menu "…" của chi tiết cây (artifact Kho › App › Chi tiết cây): Chuyển kho
/// và Điều chỉnh — chọn trong danh sách, xác nhận, rồi ghi; lỗi hiện câu
/// của server. Chỉ cây đang trong kho (chưa giao / xuất huỷ).
class _UnitMore {
  _UnitMore(
    this.context,
    this.ref,
    this.u,
    this.meta, {
    this.canDefect = false,
    this.canDelete = false,
  });

  final BuildContext context;
  final WidgetRef ref;
  final KhoUnit u;
  final KhoMeta meta;

  /// Chặn bấm hai lần khi đang ghi điều chỉnh.
  bool _busy = false;

  static const _reasons = [
    ('damaged', 'Hỏng'),
    ('lost', 'Mất'),
    ('liquidated', 'Thanh lý'),
    ('internal', 'Dùng nội bộ'),
  ];

  bool get _inStock =>
      u.warehouseId != null &&
      u.sale != KhoSale.delivered &&
      u.sale != KhoSale.writtenOff;

  bool get canTransfer =>
      _inStock && meta.canWrite && meta.warehouses.length > 1;

  /// Cây đang giữ cho đơn không xuất điều chỉnh được (gỡ khỏi đơn trước).
  bool get canAdjust =>
      _inStock && meta.canAdjust && u.sale == KhoSale.available;

  /// Sửa thông tin (treo D #50): quyền điều chỉnh kho, mọi trạng thái cây
  /// (cây đã giao khoá hãng / model / serial trong form).
  bool get canEdit => meta.canAdjust;

  /// "Khách báo lỗi" (cây đàn điện đã giao, quản lý kế hoạch).
  final bool canDefect;

  /// "Xoá cây" (KH-21): xem [KhoUnitDetail.deletable].
  final bool canDelete;

  /// Cây đang gửi lệnh xoá: chặn bấm hai lần (đối tượng này dựng lại mỗi
  /// lần vẽ nên giữ ở mức lớp).
  static final _deleting = <String>{};

  bool get any => canEdit || canTransfer || canAdjust || canDefect || canDelete;

  Future<void> open(BuildContext btn) async {
    final box = btn.findRenderObject() as RenderBox?;
    if (box == null) return;
    final anchor = box.localToGlobal(Offset.zero) & box.size;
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
          if (canTransfer)
            OmniAnchoredMenuItem(
              key: const ValueKey('kho-unit-transfer'),
              icon: LucideIcons.arrowLeftRight,
              label: 'Chuyển kho',
              onTap: () => Navigator.of(menu).pop('transfer'),
            ),
          if (canAdjust)
            OmniAnchoredMenuItem(
              key: const ValueKey('kho-unit-adjust'),
              icon: LucideIcons.slidersHorizontal,
              label: 'Điều chỉnh',
              onTap: () => Navigator.of(menu).pop('adjust'),
            ),
          if (canDefect)
            OmniAnchoredMenuItem(
              key: const ValueKey('kho-unit-defect'),
              icon: LucideIcons.messageSquareWarning,
              label: 'Khách báo lỗi',
              onTap: () => Navigator.of(menu).pop('defect'),
            ),
          if (canDelete)
            OmniAnchoredMenuItem(
              key: const ValueKey('kho-unit-delete'),
              icon: LucideIcons.trash2,
              label: 'Xoá cây',
              destructive: true,
              divider: true,
              onTap: () => Navigator.of(menu).pop('delete'),
            ),
        ],
      ),
    );
    if (!context.mounted) return;
    switch (pick) {
      case 'edit':
        if (await openKhoUnitEdit(context, u) && context.mounted) {
          InvUi.toast(context, 'Đã lưu ${u.name}.');
        }
      case 'transfer':
        await _transfer();
      case 'adjust':
        await _adjust();
      case 'defect':
        await _defect();
      case 'delete':
        await _delete();
    }
  }

  /// Xoá cây (KH-21, web `EditUnitDialog`): hỏi lại, xoá rồi về Tồn kho.
  /// 422 (cây đã có sổ chuyển động) / 403 hiện câu của server, ở lại màn.
  Future<void> _delete() async {
    if (_deleting.contains(u.id)) return;
    final label = u.serial.isEmpty ? u.name : '${u.name} ${u.serial}';
    final ok = await showOmniConfirm(
      context: context,
      title: 'Xoá cây $label?',
      message:
          'Cây bị xoá khỏi tồn kho cùng phiếu nhập lẻ, không khôi phục được.',
      confirmLabel: 'Xoá cây',
      destructive: true,
    );
    if (!ok || !context.mounted || !_deleting.add(u.id)) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final router = GoRouter.maybeOf(context);
    try {
      await deleteKhoUnit(ref, u.id);
      showOmniToast(null, 'Đã xoá cây $label.', messenger: messenger);
      router?.goNamed(InventoryRoutes.khoStock);
    } catch (e) {
      if (context.mounted) InvUi.toast(context, InvUi.error(e));
    } finally {
      _deleting.remove(u.id);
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
      message: 'Tính 1 cây không đạt cho đội đàn điện tháng $month.',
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
        'Đã ghi lỗi khách báo vào KPI đội đàn điện tháng $month.',
      );
    }
  }

  Future<void> _liquidate() async {
    if (_busy) return;
    _busy = true;
    try {
      final status = await showKhoLiquidateSheet(
        context,
        unit: u,
        propose: meta.adjustNeedsApproval,
      );
      if (status == null) return;
      bumpInventory(ref);
      if (context.mounted) {
        InvUi.toast(
          context,
          status == 'pending'
              ? 'Đã gửi đề xuất thanh lý ${u.name} · chờ duyệt.'
              : 'Đã thanh lý ${u.name}.',
        );
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> _adjust() async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Điều chỉnh · lý do',
      options: _reasons,
    );
    final reason = r?.value;
    if (reason == null || !context.mounted) return;
    final label = _reasons.firstWhere((x) => x.$1 == reason).$2;
    // Đợt 4 (KH-33, duyệt 04/12/2026 artifact app-0412 › Thanh lý): thanh lý
    // là một sheet đủ tiền, tài khoản, ngày phiếu, người mua, tệp.
    if (reason == 'liquidated' && ref.read(khoDot4Provider)) {
      await _liquidate();
      return;
    }
    int? amount;
    MoneyAccount? account;
    if (reason == 'liquidated') {
      amount = await showMoneyKeypad(
        context: context,
        title: 'Tiền thanh lý',
        subtitle: u.name,
      );
      if (amount == null || !context.mounted) return;
      // Sổ quỹ (quyết định 8, như web adjust-page): thu về > 0 thì chọn tài
      // khoản nhận; một tài khoản → chọn sẵn; không đọc được danh sách → ghi
      // không kèm tài khoản (API nhận thiếu).
      if (amount > 0) {
        final accounts = await khoMoneyAccounts(ref);
        if (!context.mounted) return;
        if (accounts.length == 1) {
          account = accounts.single;
        } else if (accounts.length > 1) {
          final r = await showInvOptions<String>(
            context: context,
            title: 'Tài khoản nhận',
            options: [for (final a in accounts) (a.id, a.name)],
          );
          if (r?.value == null || !context.mounted) return;
          account = accounts.firstWhere((a) => a.id == r!.value);
        }
      }
    }
    // Kho Đợt 3a KH-16 (thiết kế D:1711–1712): người không có quyền duyệt
    // lập phiếu thì phiếu Chờ duyệt, chưa đổi tồn — hỏi và báo theo đó.
    final propose = meta.adjustNeedsApproval;
    final ok = await showOmniConfirm(
      context: context,
      title: propose
          ? 'Đề xuất xuất ${u.name} khỏi kho?'
          : 'Xuất ${u.name} khỏi kho?',
      message: [
        'Lý do: $label'
            '${amount != null && amount > 0 ? ' · thu ${KhoUi.vnd(amount)}' : ''}'
            '${account != null ? ' vào ${account.name}' : ''}.',
        propose
            ? 'Phiếu chờ quản trị duyệt; cây vẫn còn bán tới khi duyệt.'
            : 'Cây thành Đã xuất huỷ; huỷ phiếu làm trên web.',
      ].join(' '),
      confirmLabel: propose ? 'Gửi đề xuất' : 'Điều chỉnh',
      destructive: !propose,
    );
    if (!ok || !context.mounted) return;
    if (_busy) return;
    _busy = true;
    try {
      final status = await adjustKhoUnits(
        ref,
        [u.id],
        reason,
        amount: amount,
        accountId: account?.id,
      );
      bumpInventory(ref);
      if (context.mounted) {
        InvUi.toast(
          context,
          status == 'pending'
              ? 'Đã gửi đề xuất điều chỉnh ${u.name} · chờ duyệt.'
              : 'Đã điều chỉnh ${u.name} · $label.',
        );
      }
    } catch (e) {
      if (context.mounted) InvUi.toast(context, InvUi.error(e));
    } finally {
      _busy = false;
    }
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
    final cost = ref.watch(khoMoiPermsProvider).cost;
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
