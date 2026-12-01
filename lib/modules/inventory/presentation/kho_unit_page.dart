import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/nav/shell_bar_inset.dart';
import '../../../design/components/components.dart';
import '../../../security/session/session_controller.dart';
import '../../orders/routes.dart';
import '../../tasks/domain/task_permissions.dart';
import '../../tasks/routes.dart';
import '../application/inventory_providers.dart';
import '../application/kho_moi_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_moi_adapters.dart';
import '../routes.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_moi_ui.dart';
import 'widgets/sell_sheet.dart';

/// Chi tiết cây Kho mới — màn đẩy `/kho/units/:unitId` (artifact `kho.html` ›
/// App › Chi tiết cây): giá lẻ là số chính, giá sỉ + giá vốn ("tạm tính" khi
/// lô chưa chốt); Thông tin; Tân trang đọc từ Công việc; Thẻ kho từ sổ chuyển
/// động; "Bán / Đặt trước" ghim đáy.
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

    final dock = sellable
        ? OmniBottomDock(
            key: const ValueKey('kho-unit-dock'),
            action: OmniTintedButtons(
              child: FilledButton(
                key: const ValueKey('kho-unit-sell'),
                onPressed: () => openSellSheet(
                  context,
                  khoMoi: true,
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
            GoRouter.maybeOf(context)?.goNamed(InventoryRoutes.stock),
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
          if (u.orderId case final orderId?)
            OmniGroupRow(
              key: const ValueKey('kho-unit-order'),
              title: 'Đơn đang giữ',
              value: 'Mở đơn',
              onTap: router == null
                  ? null
                  : () => router.pushNamed(
                      OrdersRoutes.detail,
                      pathParameters: {'orderId': orderId},
                    ),
            ),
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
                subtitle: t.projectName == null ? null : Text(t.projectName!),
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
      if (d.ledger.isNotEmpty)
        OmniGroupSection(
          title: 'Thẻ kho',
          dividerIndent: 16,
          children: [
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
          ],
        ),
    ];
  }
}
