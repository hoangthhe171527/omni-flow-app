import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/kho_docs.dart';
import 'inventory_providers.dart';
import 'kho_providers.dart';

export '../domain/kho_docs.dart';

/// Trang Phiếu kho (Bản Chính 6E): bảng mọi phiếu trừ kiểm kê, một trang 20
/// phiếu. Ghi phiếu ở nơi khác tăng [inventoryRevisionProvider] → đọc lại.
final khoDocListProvider = FutureProvider.autoDispose
    .family<({List<KhoDocRow> items, int total}), (KhoDocsQuery, int)>((
      ref,
      arg,
    ) async {
      watchInventoryUnits(ref);
      if (!ref.watch(khoPermsProvider).read) {
        return (items: const <KhoDocRow>[], total: 0);
      }
      final (query, page) = arg;
      return ref.watch(khoApiProvider).docList(query, page: page);
    });

/// Khối "Cần xử lý" (`todo=1`): chờ nhận, chờ duyệt, chờ giá, có yêu cầu huỷ.
final khoDocTodoProvider =
    FutureProvider.autoDispose<({List<KhoDocRow> items, int total})>((
      ref,
    ) async {
      watchInventoryUnits(ref);
      if (!ref.watch(khoPermsProvider).read) {
        return (items: const <KhoDocRow>[], total: 0);
      }
      return ref
          .watch(khoApiProvider)
          .docList(const KhoDocsQuery(), todo: true, perPage: 50);
    });

/// Thao tác lập phiếu Ký gửi (KG) và Trả hàng NCC (RTV).
class KhoVendorActions {
  KhoVendorActions(this._ref);
  final Ref _ref;

  Future<KhoDocRow> _bump(Future<KhoDocRow> f) async {
    final doc = await f;
    _ref.read(inventoryRevisionProvider.notifier).state++;
    return doc;
  }

  Future<KhoDocRow> sendConsignment(Map<String, Object?> body) =>
      _bump(_ref.read(khoApiProvider).sendConsignment(body));

  Future<KhoDocRow> returnConsignment(Map<String, Object?> body) =>
      _bump(_ref.read(khoApiProvider).returnConsignment(body));

  Future<KhoDocRow> createVendorReturn(Map<String, Object?> body) =>
      _bump(_ref.read(khoApiProvider).createVendorReturn(body));
}

final khoVendorActionsProvider = Provider<KhoVendorActions>(
  KhoVendorActions.new,
);
