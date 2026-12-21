import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_envelope.dart';
import '../../../core/network/paged_list.dart';
import '../../../security/session/session_controller.dart';
import '../../inventory/inventory.dart';
import '../data/warranty_api.dart';
import '../domain/warranty.dart';
import '../domain/warranty_permissions.dart';

export '../data/warranty_api.dart' show WarrantyApi, warrantyApiProvider;

final warrantyAccessProvider = Provider<WarrantyAccess>(
  (ref) => WarrantyAccess.of(ref.watch(accessProvider)),
);

/// Tăng sau mỗi lượt ghi yêu cầu: danh sách, số đếm và chi tiết đọc lại.
final warrantyRevisionProvider = StateProvider<int>((ref) => 0);

void _watch(Ref ref) {
  ref.watch(warrantyRevisionProvider);
  ref.watch(inventoryRevisionProvider);
}

void refreshWarranty(WidgetRef ref) =>
    ref.read(warrantyRevisionProvider.notifier).state++;

final warrantySummaryProvider = FutureProvider.autoDispose<WarrantySummary>((
  ref,
) {
  _watch(ref);
  return ref.watch(warrantyApiProvider).summary();
});

typedef UnitsQuery = ({UnitTab tab, String q, String? customerId});

/// Cây đã giao của một khách (Hồ sơ khách › Đàn đã mua).
UnitsQuery unitsOfCustomer(String customerId) =>
    (tab: UnitTab.all, q: '', customerId: customerId);

class WarrantyUnitsController
    extends PagedListController<WarrantyUnit, UnitsQuery> {
  @override
  void watchChanges() => _watch(ref);

  @override
  Future<Paged<WarrantyUnit>> fetch(int page) => ref
      .read(warrantyApiProvider)
      .units(
        tab: arg.tab,
        search: arg.q,
        customerId: arg.customerId,
        page: page,
        perPage: PagedListController.pageSize,
      );

  @override
  String idOf(WarrantyUnit row) => row.id;
}

final warrantyUnitsProvider = AsyncNotifierProvider.autoDispose
    .family<WarrantyUnitsController, PagedListState<WarrantyUnit>, UnitsQuery>(
      WarrantyUnitsController.new,
    );

typedef ClaimsQuery = ({ClaimTab tab, String q, String? assigneeId});

class WarrantyClaimsController
    extends PagedListController<WarrantyClaim, ClaimsQuery> {
  @override
  void watchChanges() => _watch(ref);

  @override
  Future<Paged<WarrantyClaim>> fetch(int page) => ref
      .read(warrantyApiProvider)
      .claims(
        tab: arg.tab,
        search: arg.q,
        assigneeId: arg.assigneeId,
        page: page,
        perPage: PagedListController.pageSize,
      );

  @override
  String idOf(WarrantyClaim row) => row.id;
}

final warrantyClaimsProvider = AsyncNotifierProvider.autoDispose
    .family<
      WarrantyClaimsController,
      PagedListState<WarrantyClaim>,
      ClaimsQuery
    >(WarrantyClaimsController.new);

final warrantyClaimProvider = FutureProvider.autoDispose
    .family<WarrantyClaimDetail, String>((ref, id) {
      _watch(ref);
      return ref.watch(warrantyApiProvider).claim(id);
    });

/// Mọi yêu cầu của một cây, mới nhất trước.
final unitClaimsProvider = FutureProvider.autoDispose
    .family<List<WarrantyClaim>, String>((ref, unitId) async {
      _watch(ref);
      return (await ref
              .watch(warrantyApiProvider)
              .claims(unitId: unitId, perPage: 100))
          .items;
    });

/// Yêu cầu chưa đóng của một đơn; rỗng khi không có `warranty.read`.
final orderOpenClaimsProvider = FutureProvider.autoDispose
    .family<List<WarrantyClaim>, String>((ref, orderId) async {
      if (!ref.watch(warrantyAccessProvider).read) return const [];
      _watch(ref);
      final page = await ref
          .watch(warrantyApiProvider)
          .claims(orderId: orderId, perPage: 100);
      return [
        for (final c in page.items)
          if (c.status.open) c,
      ];
    });

final techniciansProvider = FutureProvider.autoDispose<List<Technician>>((ref) {
  _watch(ref);
  return ref.watch(warrantyApiProvider).technicians();
});

/// Lựa chọn phiếu bảo hành gọn cho module khác (vd xuất vật tư xưởng).
typedef WarrantyClaimOption = ({String id, String label});

/// Các yêu cầu bảo hành đang mở; rỗng khi thiếu `warranty.read`.
final openWarrantyClaimOptionsProvider =
    FutureProvider.autoDispose<List<WarrantyClaimOption>>((ref) async {
      if (!ref.watch(warrantyAccessProvider).read) return const [];
      _watch(ref);
      final page = await ref
          .watch(warrantyApiProvider)
          .claims(tab: ClaimTab.all, perPage: 100);
      return [
        for (final c in page.items)
          if (c.status.open)
            (
              id: c.id,
              label: [c.code, c.unitLabel, ?c.customerName].join(' · '),
            ),
      ];
    });

Future<WarrantyClaimDetail> openClaim(
  WidgetRef ref, {
  required String unitId,
  required String description,
  List<KhoFile> files = const [],
  int? charge,
  String? outOfScopeReason,
}) => _write(
  ref,
  (api) => api.open(
    unitId: unitId,
    description: description,
    files: files,
    charge: charge,
    outOfScopeReason: outOfScopeReason,
  ),
);

Future<WarrantyClaimDetail> runClaim(
  WidgetRef ref,
  WarrantyClaim claim,
  String action,
  Map<String, Object?> body,
) => _write(ref, (api) => api.run(claim, action, body));

/// Lỗi cũng đọc lại: thường là yêu cầu vừa đổi ở máy khác. Tấm có thể đã đóng
/// khi máy chủ trả lời nên lấy notifier trước.
Future<T> _write<T>(
  WidgetRef ref,
  Future<T> Function(WarrantyApi api) send,
) async {
  final revision = ref.read(warrantyRevisionProvider.notifier);
  try {
    return await send(ref.read(warrantyApiProvider));
  } finally {
    revision.state++;
  }
}
