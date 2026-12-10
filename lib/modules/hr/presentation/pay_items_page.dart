import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../design/components/components.dart';
import '../application/pay_items_providers.dart';
import '../domain/hr_format.dart';
import '../domain/pay_items.dart';
import '../routes.dart';

/// Nhân sự › Phụ cấp & khoản lương (artifact tách hoa hồng/KPI/phụ cấp, duyệt
/// 10/12/2026 — màn `pc`; web `items-section.tsx`): Khoản cộng · Khoản trừ,
/// mỗi dòng có mức và "Giao cho"; mức riêng trong hồ sơ lương (trách nhiệm,
/// xăng xe); lối sang nơi cài hoa hồng, thưởng KPI. Nút Thêm khoản ghim đáy.
class PayItemsPage extends ConsumerWidget {
  const PayItemsPage({super.key, this.onOpenSales, this.onOpenWork});

  static const title = 'Phụ cấp & khoản lương';

  /// Tên route của module khác, chép chuỗi vì Nhân sự không được import
  /// `kpi` / `plans` (hai module đó đã import Nhân sự — `module_cycle_test`).
  /// `pay_items_routes_test` ghim hai tên này khớp `KpiRoutes` / `PlansRoutes`.
  static const salesRoute = 'kpi.salesTargets';
  static const workRoute = 'plans.workSettings';

  /// Lối sang Bán hàng › Chỉ tiêu & hoa hồng / Công việc › KPI đội thợ. Do
  /// lớp app nối (module Nhân sự không biết route của module khác); `null`
  /// = ẩn dòng.
  final VoidCallback? onOpenSales;
  final VoidCallback? onOpenWork;

  void _open(BuildContext context, [String? id]) =>
      context.pushNamed(HrRoutes.payItem, queryParameters: {'id': ?id});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(payItemsAccessProvider)) {
      return const Scaffold(
        appBar: OmniAppBar(title: title),
        body: OmniEmptyState(
          key: ValueKey('pi-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền cài khoản lương',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    final items = ref.watch(payItemsProvider);
    final people = ref.watch(payPeopleProvider).valueOrNull ?? const [];
    final units = ref.watch(payUnitsProvider).valueOrNull ?? const [];
    final unitNames = {for (final u in units) u.id: u.name};
    final personNames = {for (final p in people) p.membershipId: p.name};

    OmniGroupRow row(PayItem it) => OmniGroupRow(
      key: ValueKey('pi-${it.id}'),
      title: it.name,
      subtitle: [
        if (!it.enabled) 'Đang tắt',
        assignSummary(it, unitNames: unitNames, personNames: personNames),
      ].where((s) => s.isNotEmpty).join(' · '),
      value: valueText(it.calc, it.value),
      onTap: () => _open(context, it.id),
    );

    final profile = [
      for (final (label, pick) in [
        ('Trách nhiệm', (PayPerson p) => p.responsibility),
        ('Xăng xe', (PayPerson p) => p.fuel),
      ])
        if (people.where((p) => pick(p) > 0).toList() case final list
            when list.isNotEmpty)
          OmniGroupRow(
            key: ValueKey('pi-profile-$label'),
            title: label,
            subtitle: [
              for (final p in list.take(4))
                '${p.name} ${HrFormat.money(pick(p))}',
              if (list.length > 4) '+${list.length - 4} người',
            ].join(' · '),
            value: 'mức riêng',
            chevron: false,
          ),
    ];

    Future<void> refresh() async => ref
      ..invalidate(payItemsProvider)
      ..invalidate(payPeopleProvider)
      ..invalidate(payUnitsProvider);

    return Scaffold(
      appBar: const OmniAppBar(title: title),
      body: OmniDockLayer(
        dock: OmniBottomDock(
          action: FilledButton(
            key: const ValueKey('pi-add'),
            onPressed: () => _open(context),
            child: const Text('Thêm khoản', maxLines: 1),
          ),
        ),
        body: RefreshIndicator.adaptive(
          onRefresh: refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              OmniDockLayer.listBottom(context),
            ),
            children: [
              OmniAsyncView<List<PayItem>>(
                value: items,
                loading: const OmniSkeletonList(
                  count: 6,
                  height: 56,
                  inline: true,
                ),
                onRetry: refresh,
                isEmpty: (l) => l.isEmpty,
                empty: const OmniEmptyState(
                  key: ValueKey('pi-empty'),
                  icon: LucideIcons.wallet,
                  tone: OmniEmptyTone.neutral,
                  compact: true,
                  title: 'Chưa có khoản lương nào',
                ),
                data: (list) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    OmniGroupSection(
                      key: const ValueKey('pi-plus'),
                      title: 'Khoản cộng',
                      dividerIndent: 14,
                      children: [
                        for (final it in list)
                          if (!it.isDeduction) row(it),
                        ...profile,
                      ],
                    ),
                    const SizedBox(height: OmniGroupSection.gap),
                    OmniGroupSection(
                      key: const ValueKey('pi-minus'),
                      title: 'Khoản trừ',
                      dividerIndent: 14,
                      children: [
                        for (final it in list)
                          if (it.isDeduction) row(it),
                      ],
                    ),
                  ],
                ),
              ),
              if (onOpenSales != null || onOpenWork != null) ...[
                const SizedBox(height: OmniGroupSection.gap),
                OmniGroupSection(
                  key: const ValueKey('pi-from'),
                  title: 'Lấy từ ứng dụng khác',
                  dividerIndent: 14,
                  children: [
                    if (onOpenSales case final go?)
                      OmniGroupRow(
                        key: const ValueKey('pi-from-sales'),
                        title: 'Hoa hồng',
                        value: 'Bán hàng',
                        onTap: go,
                      ),
                    if (onOpenWork case final go?)
                      OmniGroupRow(
                        key: const ValueKey('pi-from-work'),
                        title: 'Thưởng KPI',
                        value: 'Công việc',
                        onTap: go,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
