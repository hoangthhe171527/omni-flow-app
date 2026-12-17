import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/domain/industry_vocabulary.dart';
import '../../../../design/components/components.dart';
import '../../../../security/session/session_controller.dart';
import '../../../customers/customers.dart';
import '../../../inventory/inventory.dart';
import '../../../orders/routes.dart';
import '../../application/warranty_providers.dart';
import '../../domain/warranty.dart';
import 'create_claim_sheet.dart';
import 'open_claim.dart';
import 'warranty_ui.dart';

/// Một cây đã bán: hạn bảo hành, đơn, khách, các yêu cầu đã có; nút đáy mở
/// yêu cầu đang xử lý hoặc tạo yêu cầu mới.
Future<void> showWarrantyUnitSheet(
  BuildContext context,
  WarrantyUnit unit,
) async {
  final next = await showOmniSheet<VoidCallback>(
    context: context,
    builder: (_) => _UnitSheet(unit: unit, host: context),
  );
  if (context.mounted) next?.call();
}

class _UnitSheet extends ConsumerWidget {
  const _UnitSheet({required this.unit, required this.host});

  final WarrantyUnit unit;

  /// Màn đặt tấm này: việc tiếp theo chạy ở đó sau khi tấm đóng.
  final BuildContext host;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final u = unit;
    final policy = ref.watch(accessProvider);
    final claims = ref.watch(unitClaimsProvider(u.id));
    void leave(VoidCallback next) => Navigator.of(context).pop(next);
    VoidCallback? to(String route, String param, String? id, bool allowed) =>
        id == null || !allowed
        ? null
        : () => leave(
            () => GoRouter.maybeOf(
              host,
            )?.pushNamed(route, pathParameters: {param: id}),
          );
    final open = u.openClaim;
    final phone = u.customerPhone?.trim() ?? '';

    return OmniSheetBody(
      header: OmniSheetHeader(title: u.label),
      footer: open != null
          ? FilledButton(
              key: const ValueKey('warranty-unit-open'),
              onPressed: () => leave(() => openWarrantyClaim(host, open.id)),
              child: Text('Mở ${open.code}'),
            )
          : ref.watch(warrantyAccessProvider).write
          ? FilledButton(
              key: const ValueKey('warranty-unit-create'),
              onPressed: () => leave(() => createClaim(host, unit: u)),
              child: const Text('Tạo yêu cầu'),
            )
          : null,
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupRow(
              title: 'Bảo hành đến',
              value: WarrantyUi.date(u.until),
              trailing: WarrantyUi.state(u.state),
            ),
            if (u.daysLeft != null)
              OmniGroupRow(title: 'Thời hạn', value: u.leftText),
            if (u.serial case final serial?)
              OmniGroupRow(
                key: const ValueKey('warranty-unit-serial'),
                title: 'Số serial',
                value: serial,
                onTap: to(
                  InventoryRoutes.khoUnit,
                  'unitId',
                  u.id,
                  policy.can(InventoryPermissions.read),
                ),
              ),
            OmniGroupRow(
              title: 'Ngày giao',
              value: WarrantyUi.date(u.deliveredOn),
            ),
            if (u.orderCode case final code?)
              OmniGroupRow(
                title: 'Đơn hàng',
                value: code,
                onTap: to(
                  OrdersRoutes.detail,
                  'orderId',
                  u.orderId,
                  policy.can('orders.read'),
                ),
              ),
            if (u.customerName case final name?)
              OmniGroupRow(
                title: 'Khách hàng',
                value: name,
                onTap: to(
                  CustomerRoutes.detail,
                  'id',
                  u.customerId,
                  ref.watch(customerAccessProvider).canRead,
                ),
              ),
            if (phone.isNotEmpty)
              OmniGroupRow(
                title: 'Điện thoại',
                value: phone,
                semanticsLabel: 'Điện thoại $phone, gọi',
                onTap: () => callPhone(context, phone),
              ),
          ],
        ),
        ...switch (claims) {
          AsyncData(:final value) when value.isEmpty => const [],
          AsyncData(:final value) => [
            OmniGroupSection(
              title: 'Yêu cầu',
              dividerIndent: 14,
              children: [
                for (final c in value)
                  OmniMoneyRow(
                    key: ValueKey('warranty-unit-claim-${c.id}'),
                    title: c.code,
                    amount: WarrantyUi.date(c.openedOn),
                    subtitle: Text(c.description),
                    subtitleMaxLines: 3,
                    status: WarrantyUi.claim(c),
                    onTap: () => leave(() => openWarrantyClaim(host, c.id)),
                  ),
              ],
            ),
          ],
          AsyncError(:final error) => [
            OmniErrorView(
              error: InvUi.error(error),
              onRetry: () => ref.invalidate(unitClaimsProvider(u.id)),
            ),
          ],
          _ => const [InvSkeleton(count: 1)],
        },
      ],
    );
  }
}

/// Chọn cây đã bán để bảo hành.
Future<WarrantyUnit?> pickSoldUnit(BuildContext context) =>
    showOmniSheet<WarrantyUnit>(
      context: context,
      builder: (_) => const _SoldUnitPicker(),
    );

class _SoldUnitPicker extends ConsumerStatefulWidget {
  const _SoldUnitPicker();

  @override
  ConsumerState<_SoldUnitPicker> createState() => _SoldUnitPickerState();
}

class _SoldUnitPickerState extends ConsumerState<_SoldUnitPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final provider = warrantyUnitsProvider((
      tab: UnitTab.all,
      q: _q,
      customerId: null,
    ));
    final res = ref.watch(provider);
    final data = res.valueOrNull;
    return OmniSheetBody(
      fill: true,
      header: OmniSheetHeader(title: 'Chọn ${Vocab.unit} đã bán'),
      children: [
        OmniSearchField(
          key: const ValueKey('sold-unit-search'),
          hint: 'Model, số serial, khách',
          onChanged: (v) => setState(() => _q = v.trim()),
        ),
        if (data == null)
          res.hasError
              ? OmniErrorView(
                  error: InvUi.error(res.error!),
                  onRetry: () => ref.invalidate(provider),
                )
              : const InvSkeleton(count: 5, height: 64)
        else if (data.rows.isEmpty)
          OmniEmptyState.filtered(title: 'Không có ${Vocab.unit} nào khớp')
        else
          OmniGroupSection(
            dividerIndent: 14,
            children: [
              for (final u in data.rows)
                WarrantyUnitRow(
                  key: ValueKey('sold-unit-${u.id}'),
                  unit: u,
                  onTap: () => Navigator.of(context).pop(u),
                ),
              if (data.hasMore)
                OmniGroupRow.add(
                  key: const ValueKey('sold-unit-more'),
                  title: data.loadingMore ? 'Đang tải…' : 'Xem thêm',
                  onTap: () => ref.read(provider.notifier).loadMore(),
                ),
            ],
          ),
      ],
    );
  }
}
