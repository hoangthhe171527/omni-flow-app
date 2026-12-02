import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/nav/shell_bar_inset.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/kho_moi_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_moi_adapters.dart';
import '../domain/kho_report_models.dart';
import '../routes.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_moi_ui.dart';

/// Tồn lâu — màn đẩy (artifact Đợt 5 › App › `a-aged`, duyệt 02/12/2026, câu
/// 33 + 40): khối "Vốn nằm quá ngưỡng" (thiếu `kho.cost`: số cây) + thanh tuổi
/// tồn 4 mốc, rồi cây quá ngưỡng gom theo loại ("quá N ngày" = ngưỡng của
/// loại). Cây khách trả tính từ ngày trả. Mở từ ô Tồn lâu của Tồn kho hoặc
/// Kho › Thêm › Báo cáo. Đọc `GET /kho/reports/aged`.
class KhoAgedPage extends ConsumerWidget {
  const KhoAgedPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(khoMoiPermsProvider);
    final appBar = OmniAppBar(
      title: 'Tồn lâu',
      fallbackBack: () =>
          GoRouter.maybeOf(context)?.goNamed(InventoryRoutes.khoStock),
    );
    if (!perms.read) {
      return Scaffold(
        appBar: appBar,
        body: const OmniEmptyState(
          icon: LucideIcons.lock,
          title: 'Chưa có quyền xem Kho',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    final res = ref.watch(khoAgedProvider);
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final data = res.valueOrNull;

    final List<Widget> slivers = switch (res) {
      AsyncValue(:final error?) when data == null => [
        SliverToBoxAdapter(
          child: OmniErrorView(
            error: error,
            onRetry: () => ref.invalidate(khoAgedProvider),
          ),
        ),
      ],
      _ when data == null => [
        const SliverToBoxAdapter(child: InvSkeleton(count: 4, height: 64)),
      ],
      _ when data.units.isEmpty => [
        const SliverToBoxAdapter(
          child: OmniEmptyState(
            key: ValueKey('kho-aged-empty'),
            icon: LucideIcons.check,
            title: 'Không có cây tồn lâu',
            message: 'Mọi cây còn trong ngưỡng của loại.',
          ),
        ),
      ],
      _ => _content(context, data, meta, perms.cost),
    };

    return Scaffold(
      appBar: appBar,
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(khoAgedProvider.future),
        child: CustomScrollView(
          key: const ValueKey('kho-aged-scroll'),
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

  List<Widget> _content(
    BuildContext context,
    KhoAged a,
    KhoMeta meta,
    bool cost,
  ) {
    // Gom theo loại, theo thứ tự loại của `/kho/meta`; loại lạ cuối cùng.
    final order = {for (final (i, k) in meta.kinds.indexed) k.id: i};
    final groups = <String, List<KhoAgedUnit>>{};
    for (final u in a.units) {
      (groups[u.unit.kindId] ??= []).add(u);
    }
    final keys = groups.keys.toList()
      ..sort((x, y) => (order[x] ?? 999).compareTo(order[y] ?? 999));
    final value = cost ? a.over.value : null;

    return [
      SliverToBoxAdapter(
        child: OmniTotalCard(
          key: const ValueKey('kho-aged-hero'),
          label: value != null ? 'Vốn nằm quá ngưỡng' : 'Cây quá ngưỡng',
          trailingLabel: value != null ? KhoUi.units(a.over.qty) : null,
          amount: value != null ? KhoUi.vnd(value) : KhoUi.units(a.over.qty),
          child: KhoAgeBar(bars: a.bars),
        ),
      ),
      for (final key in keys) ...[
        const SliverToBoxAdapter(child: SizedBox(height: OmniGroupSection.gap)),
        OmniSliverGroup(
          key: ValueKey('kho-aged-group-$key'),
          title: [
            meta.kindName(key) ?? 'Khác',
            if (a.thresholdOf(key) case final t?) 'quá $t ngày',
          ].join(' · '),
          dividerIndent: 16,
          itemCount: groups[key]!.length,
          itemBuilder: (context, i) {
            final u = groups[key]![i].unit;
            return OmniMoneyRow(
              key: ValueKey('kho-aged-unit-${u.id}'),
              title: u.name,
              // Có kho.cost: giá vốn (khớp tổng "Vốn nằm quá ngưỡng"); thiếu quyền: giá lẻ.
              amount: KhoUi.vnd(cost ? u.cost : u.rt),
              subtitle: _subtitle(context, u),
              status: OmniStatusLabel(
                label: u.work.label,
                tone: KhoUi.workTone(u.work),
              ),
              onTap: () => GoRouter.maybeOf(context)?.pushNamed(
                InventoryRoutes.khoUnit,
                pathParameters: {'unitId': u.id},
              ),
            );
          },
        ),
      ],
      if (a.unitsTotal > a.units.length)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              '${InventoryFormat.number(a.units.length)}/'
              '${InventoryFormat.number(a.unitsTotal)} cây',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
    ];
  }

  /// `serial · lô · N ngày` (khách trả: `khách trả dd/mm · N ngày`); số ngày
  /// màu cảnh báo, trên 180 ngày màu đỏ (artifact `.w` / `.bad`).
  Widget _subtitle(BuildContext context, KhoUnit u) {
    final head = [
      if (u.serial.isEmpty) 'Chưa có serial' else u.serial,
      if (u.returned)
        'khách trả ${KhoUi.dayMonth(u.returnedAt)}'
      else if (u.lotText != null)
        u.lotText!,
      '',
    ].join(' · ');
    final days = u.days ?? 0;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: head),
          TextSpan(
            text: '$days ngày',
            style: TextStyle(
              color: days > 180
                  ? OmniColors.dangerTextOf(context)
                  : OmniColors.warningTextOf(context),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
      style: TextStyle(fontFeatures: OmniType.tabular),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// Thanh tuổi tồn 4 mốc + chú thích (artifact `.agebar` / `.agelg`): xanh
/// nhạt → xanh → vàng → đỏ theo tuổi; dấu ≥ 3:1 nhờ token `*-mark`.
class KhoAgeBar extends StatelessWidget {
  const KhoAgeBar({super.key, required this.bars});

  /// Số cây 0–30 · 31–90 · 91–180 · trên 180.
  final List<int> bars;

  static const _labels = ['0–30', '31–90', '91–180', 'trên 180'];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = [
      scheme.primary.withValues(alpha: .35),
      scheme.primary.withValues(alpha: .7),
      OmniColors.warningMarkOf(context),
      OmniColors.dangerTextOf(context),
    ];
    final total = bars.fold<int>(0, (a, b) => a + b);
    return Semantics(
      label: [
        'Tuổi tồn $total cây',
        for (final (i, n) in bars.indexed) '${_labels[i]} ngày: $n',
      ].join(', '),
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 8,
              child: total == 0
                  ? ColoredBox(color: OmniColors.trackOf(context))
                  // Kéo giãn: ô màu không con chỉ có kích thước khi bị ép.
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, n) in bars.indexed)
                          if (n > 0)
                            Expanded(
                              flex: n,
                              child: ColoredBox(color: colors[i]),
                            ),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              for (final (i, n) in bars.indexed)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors[i],
                        borderRadius: BorderRadius.circular(2),
                      ),
                      child: const SizedBox(width: 8, height: 8),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${_labels[i]} · ${InventoryFormat.number(n)}',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.4,
                        color: scheme.onSurfaceVariant,
                        fontFeatures: OmniType.tabular,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}
