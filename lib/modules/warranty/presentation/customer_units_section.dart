import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/module/customer_units_section.dart';
import '../../../design/components/components.dart';
import '../../inventory/inventory.dart';
import '../application/warranty_providers.dart';
import 'widgets/unit_sheet.dart';
import 'widgets/warranty_ui.dart';

/// Phần "Đàn đã mua" của hồ sơ khách, cắm vào `customerUnitsSectionProvider`
/// ở `bootstrap.dart`.
final warrantyCustomerUnits = CustomerUnitsSection(
  label: () => '${Vocab.goodsCap} đã mua',
  visible: (ref) => ref.watch(warrantyAccessProvider).read,
  count: (ref, id) =>
      ref.watch(warrantyUnitsProvider(unitsOfCustomer(id))).valueOrNull?.total,
  body: (id) => _CustomerUnits(customerId: id),
  invalidate: (container, id) =>
      container.invalidate(warrantyUnitsProvider(unitsOfCustomer(id))),
);

class _CustomerUnits extends ConsumerWidget {
  const _CustomerUnits({required this.customerId});

  final String customerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = warrantyUnitsProvider(unitsOfCustomer(customerId));
    final res = ref.watch(provider);
    final data = res.valueOrNull;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: data == null
          ? res.hasError
                ? OmniErrorView(
                    error: InvUi.error(res.error!),
                    onRetry: () => ref.invalidate(provider),
                  )
                : const InvSkeleton(count: 2, height: 72)
          : data.rows.isEmpty
          ? OmniEmptyState(
              compact: true,
              title: 'Chưa có ${Vocab.goods} đã giao',
            )
          : OmniGroupSection(
              key: const ValueKey('customer-units'),
              title: '${data.total} ${Vocab.unit} đã giao',
              dividerIndent: 14,
              children: [
                for (final u in data.rows)
                  WarrantyUnitRow(
                    key: ValueKey('customer-unit-${u.id}'),
                    unit: u,
                    showCustomer: false,
                    onTap: () => showWarrantyUnitSheet(context, u),
                  ),
                if (data.hasMore)
                  OmniGroupRow.add(
                    key: const ValueKey('customer-units-more'),
                    title: data.loadingMore ? 'Đang tải…' : 'Xem thêm',
                    onTap: () => ref.read(provider.notifier).loadMore(),
                  ),
              ],
            ),
    );
  }
}
