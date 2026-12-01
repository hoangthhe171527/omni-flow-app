import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/nav/shell_bar_inset.dart';
import '../../../core/nav/shell_tab_routes.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/inventory_providers.dart';
import '../application/kho_moi_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/inventory_models.dart';
import '../routes.dart';
import 'kho_out_page.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/unit_sheet.dart';

/// Hàng đã giao (Kho chuẩn hóa Đợt C, theo web `delivered-page`): cây đã giao
/// cho khách — khách, phiếu xuất, ngày giao, giá bán, hóa đơn. Chạm mở cây:
/// xem phiếu, "Mở việc bảo hành", "Nhập lại kho". API thiếu
/// `inventory.returns` → không có gì.
class DeliveredPage extends ConsumerStatefulWidget {
  const DeliveredPage({super.key});

  @override
  ConsumerState<DeliveredPage> createState() => _DeliveredPageState();
}

class _DeliveredPageState extends ConsumerState<DeliveredPage> {
  String _q = '';

  /// Trang đã hiện gần nhất — giữ trong lúc tải thêm / tìm (không nháy).
  StockState? _last;

  @override
  Widget build(BuildContext context) {
    // Công ty bật Kho mới: Hàng đã giao đọc phiếu xuất XK `/kho/docs` (web
    // `/kho/out`) thay `/inventory/units?place=delivered`.
    if (ref.watch(khoMoiOnProvider)) return const KhoOutPage();
    final perms = ref.watch(inventoryPermsProvider);
    final subPage = !ShellTabRoutes.reachable(
      context,
      InventoryRoutes.delivered,
    );
    void back() => GoRouter.maybeOf(context)?.go(InventoryRoutes.stockPath);
    if (!perms.delivered) {
      return Scaffold(
        appBar: OmniAppBar(
          title: 'Hàng đã giao',
          showAccount: !subPage,
          fallbackBack: subPage ? back : null,
        ),
        body: const OmniEmptyState(
          icon: LucideIcons.lock,
          title: 'Chưa có hàng đã giao',
        ),
      );
    }
    final res = ref.watch(deliveredProvider(_q));
    // Đang tải trang lớn hơn: giữ danh sách cũ, không nháy khung chờ.
    if (res.hasValue) _last = res.value;
    final page = res.valueOrNull ?? (res.hasError ? null : _last);
    final bottom = ShellBarInset.coveredBottom(context);

    // Mỗi phần tử là một SLIVER. Danh sách cây đã giao dài thêm sau mỗi lần
    // "Xem thêm" — nhóm lười chỉ dựng dòng trong tầm nhìn (rà soát kiến trúc
    // 27/11/2026).
    final list = <Widget>[
      ...switch (res) {
        AsyncValue(:final error?) when page == null => [
          SliverToBoxAdapter(
            child: OmniErrorView(
              error: InvUi.error(error),
              onRetry: () => ref.invalidate(deliveredProvider(_q)),
            ),
          ),
        ],
        _ when page == null => [
          const SliverToBoxAdapter(child: InvSkeleton(count: 5, height: 64)),
        ],
        _ when page.items.isEmpty => [
          const SliverToBoxAdapter(
            child: OmniGroupSection(
              children: [OmniGroupRow(title: 'Không có cây khớp')],
            ),
          ),
        ],
        _ => [
          SliverToBoxAdapter(
            child: OmniGroupSection(
              children: [
                OmniGroupRow(
                  key: const ValueKey('inv-delivered-count'),
                  title: '${InventoryFormat.number(page.total)} cây',
                ),
              ],
            ),
          ),
          const SliverToBoxAdapter(
            child: SizedBox(height: OmniGroupSection.gap),
          ),
          OmniSliverGroup(
            key: const ValueKey('inv-delivered-list'),
            itemCount: page.items.length + (page.hasMore ? 1 : 0),
            itemBuilder: (context, i) {
              if (i == page.items.length) {
                return OmniGroupRow(
                  key: const ValueKey('inv-delivered-more'),
                  title: page.loadingMore ? 'Đang tải...' : 'Xem thêm',
                  accent: true,
                  chevron: false,
                  onTap: page.loadingMore
                      ? null
                      : () =>
                            ref.read(deliveredProvider(_q).notifier).loadMore(),
                );
              }
              final u = page.items[i];
              return DeliveredUnitRow(
                key: ValueKey('inv-delivered-${u.id}'),
                unit: u,
                showInvoice: perms.invoices,
                onTap: () => openUnitSheet(context, unit: u, onChanged: (_) {}),
              );
            },
          ),
        ],
      },
    ];

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: OmniAppBar(
        title: 'Hàng đã giao',
        showAccount: !subPage,
        fallbackBack: subPage ? back : null,
        bottom: OmniSearchBottom(
          fieldKey: const ValueKey('inv-delivered-search'),
          hint: 'Serial, model',
          onChanged: (v) => setState(() {
            _q = v;
          }),
        ),
      ),
      body: OmniTopBarOverlap.wrap(
        child: Builder(
          builder: (context) {
            final topInset = OmniTopBarOverlap.of(context);
            return RefreshIndicator(
              edgeOffset: topInset,
              onRefresh: () async {
                ref.invalidate(deliveredProvider(_q));
                await ref
                    .read(deliveredProvider(_q).future)
                    .catchError((_) => const StockState(items: [], total: 0));
              },
              child: CustomScrollView(
                key: const ValueKey('inv-delivered-scroll'),
                physics: const AlwaysScrollableScrollPhysics(),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      topInset + 4,
                      16,
                      bottom + 24,
                    ),
                    sliver: SliverMainAxisGroup(slivers: list),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Một cây đã giao: "Hãng Model serial", dòng phụ khách · phiếu · ngày giao;
/// bên phải giá bán + hóa đơn.
class DeliveredUnitRow extends StatelessWidget {
  const DeliveredUnitRow({
    super.key,
    required this.unit,
    required this.onTap,
    this.showInvoice = false,
  });

  final InventoryUnit unit;
  final VoidCallback onTap;
  final bool showInvoice;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final u = unit;
    final meta = [
      u.customerName ?? 'Khách',
      if (u.slipNo != null) u.slipNo!,
      if (u.deliveredAt != null) InventoryFormat.dmy(u.deliveredAt),
    ].join(' · ');
    final inv = showInvoice ? u.invoice : null;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: u.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (u.serial != null)
                              TextSpan(text: '  ${u.serial}'),
                          ],
                        ),
                        style: OmniType.body.copyWith(color: scheme.onSurface),
                      ),
                      Text(meta, style: invMuted(context)),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                InvValue(
                  u.soldPrice == null ? '—' : InvUi.vnd(u.soldPrice),
                  sub: inv?.status.label,
                  // Trạng thái hoá đơn = nhãn bo 6 (spec §3.4).
                  subTone: switch (inv?.status) {
                    null => null,
                    InvoiceStatus.pending => OmniTone.warning,
                    InvoiceStatus.issued => OmniTone.success,
                    InvoiceStatus.notRequired => OmniTone.neutral,
                  },
                ),
                const SizedBox(width: 6),
                Icon(
                  LucideIcons.chevronRight,
                  size: 18,
                  color: OmniTaskTones.of(context).chevron,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
