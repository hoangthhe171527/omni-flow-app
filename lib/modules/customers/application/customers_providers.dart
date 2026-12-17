import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/realtime/realtime_client.dart';

import '../../../core/network/active_tenant.dart';
import '../../../core/network/api_envelope.dart';
import '../../../security/permissions/resource_access.dart';
import '../../../security/session/session_controller.dart';
import '../data/customers_api.dart';
import '../domain/customer.dart';
import '../domain/customer_activity.dart';
import '../domain/customer_summary.dart';
import '../domain/customer_permissions.dart';

final _customerEntityChannelProvider = Provider<String?>((ref) {
  final tenantId = ref.watch(activeTenantIdProvider);
  return (tenantId == null || tenantId.isEmpty)
      ? null
      : 'tenant.$tenantId.entities';
});

/// Tín hiệu làm mới danh sách / hồ sơ khách khi thiết bị khác thay đổi
/// `customer` hoặc `lead` trên kênh `tenant.{id}.entities`.
final customerRealtimeSignalProvider =
    NotifierProvider<CustomerRealtimeSignal, int>(CustomerRealtimeSignal.new);

class CustomerRealtimeSignal extends Notifier<int> {
  static const _coalesceWindow = Duration(milliseconds: 400);
  Timer? _coalesce;

  @override
  int build() {
    final channel = ref.watch(_customerEntityChannelProvider);
    if (channel != null) {
      final unsubscribe = ref
          .watch(realtimeClientProvider)
          .subscribePrivate(channel, _onEvent);
      ref.onDispose(unsubscribe);
    }
    ref.onDispose(() => _coalesce?.cancel());
    return 0;
  }

  void _onEvent(RealtimeEvent event) {
    if (event.event != 'entity.changed') return;
    if (!const {'customer', 'lead'}.contains(event.data['type'])) return;

    _coalesce?.cancel();
    _coalesce = Timer(_coalesceWindow, () => state = state + 1);
  }

  void bump() {
    _coalesce?.cancel();
    state = state + 1;
  }
}

final customerAccessProvider = Provider<ResourceAccess>((ref) {
  return CustomerPermissions.of(ref.watch(accessProvider));
});

/// Viên lọc của danh sách khách; `wire` là `tab` của `/customers/accounts` và
/// khoá số đếm ở `/customers/accounts/facets`.
enum CustomerQuickFilter {
  all('all', 'Tất cả'),
  dealer('dealer', 'Đại lý'),
  retail('retail', 'Khách lẻ'),
  ctv('ctv', 'GV-CTV'),
  debt('debt', 'Đang nợ'),
  overLimit('over_limit', 'Vượt hạn mức'),
  fresh('new_month', 'Mới');

  const CustomerQuickFilter(this.wire, this.label);
  final String wire;
  final String label;
}

class CustomerFilter {
  const CustomerFilter({
    this.quick = CustomerQuickFilter.all,
    this.tier,
    this.owner,
    this.search = '',
  });

  final CustomerQuickFilter quick;

  /// Mã hạng khách; null = mọi hạng.
  final String? tier;

  /// Người phụ trách đang lọc; null = mọi người.
  final ({String id, String name})? owner;
  final String search;

  CustomerFilter copyWith({
    CustomerQuickFilter? quick,
    String? Function()? tier,
    ({String id, String name})? Function()? owner,
    String? search,
  }) => CustomerFilter(
    quick: quick ?? this.quick,
    tier: tier == null ? this.tier : tier(),
    owner: owner == null ? this.owner : owner(),
    search: search ?? this.search,
  );

  /// Số điều kiện đang bật trong menu lọc (viên lọc tự hiện, không tính).
  int get menuCount => (tier == null ? 0 : 1) + (owner == null ? 0 : 1);

  bool get isFiltered =>
      quick != CustomerQuickFilter.all || menuCount > 0 || search.isNotEmpty;

  /// Điều kiện chung của danh sách và số đếm từng viên.
  Map<String, dynamic> get scopeQuery => {
    if (search.isNotEmpty) 'search': search,
    'tier': ?tier,
    'sale': ?owner?.id,
  };

  Map<String, dynamic> toQuery() => {
    ...scopeQuery,
    if (quick != CustomerQuickFilter.all) 'tab': quick.wire,
    ...switch (quick) {
      // Máy chủ tự xếp nợ giảm dần theo số nợ lúc mở.
      CustomerQuickFilter.debt => const {},
      CustomerQuickFilter.overLimit => const {'sort': 'debt'},
      CustomerQuickFilter.fresh => const {
        'sort': 'created',
        'sort_dir': 'desc',
      },
      _ => const {'sort': 'sales_12m'},
    },
  };

  @override
  bool operator ==(Object other) =>
      other is CustomerFilter &&
      other.quick == quick &&
      other.tier == tier &&
      other.owner == owner &&
      other.search == search;

  @override
  int get hashCode => Object.hash(quick, tier, owner, search);
}

class CustomerFilterController extends Notifier<CustomerFilter> {
  @override
  CustomerFilter build() => const CustomerFilter();

  void setQuick(CustomerQuickFilter quick) =>
      state = state.copyWith(quick: quick);

  void setTier(String? code) => state = state.copyWith(tier: () => code);

  void setOwner(({String id, String name})? owner) =>
      state = state.copyWith(owner: () => owner);

  void clearMenu() =>
      state = state.copyWith(tier: () => null, owner: () => null);

  void setSearch(String search) => state = state.copyWith(search: search);
}

final customerFilterProvider =
    NotifierProvider<CustomerFilterController, CustomerFilter>(
      CustomerFilterController.new,
    );

class CustomerListState {
  const CustomerListState({
    this.items = const [],
    this.pagination = const ApiPagination.empty(),
    this.loadingMore = false,
  });

  final List<Customer> items;
  final ApiPagination pagination;
  final bool loadingMore;

  bool get hasMore => pagination.hasMore;
}

class CustomerListController
    extends AutoDisposeAsyncNotifier<CustomerListState> {
  int _generation = 0;
  bool _loadingMore = false;

  @override
  Future<CustomerListState> build() async {
    final gen = ++_generation;
    _loadingMore = false;
    ref.watch(customerRealtimeSignalProvider);
    final filter = ref.watch(customerFilterProvider);
    final page = await ref
        .watch(customersApiProvider)
        .accounts(query: filter.toQuery());
    if (gen != _generation) {
      return state.valueOrNull ?? const CustomerListState();
    }
    return CustomerListState(items: page.items, pagination: page.pagination);
  }

  Future<void> refresh() async {
    ref.invalidate(customerCountsProvider);
    state = await AsyncValue.guard(build);
  }

  Future<void> loadMore() async {
    if (_loadingMore) return;
    final current = state.valueOrNull;
    if (current == null || !current.hasMore || current.loadingMore) return;

    _loadingMore = true;
    final gen = _generation;
    state = AsyncData(
      CustomerListState(
        items: current.items,
        pagination: current.pagination,
        loadingMore: true,
      ),
    );

    final filter = ref.read(customerFilterProvider);
    try {
      final next = await ref
          .read(customersApiProvider)
          .accounts(query: filter.toQuery(), page: current.pagination.nextPage);
      if (gen != _generation) return;
      final seen = {for (final item in current.items) item.id};
      final merged = [
        ...current.items,
        for (final item in next.items)
          if (seen.add(item.id)) item,
      ];
      state = AsyncData(
        CustomerListState(items: merged, pagination: next.pagination),
      );
    } catch (_) {
      if (gen == _generation) {
        state = AsyncData(
          CustomerListState(
            items: current.items,
            pagination: current.pagination,
          ),
        );
      }
    } finally {
      _loadingMore = false;
    }
  }
}

final customerListProvider =
    AutoDisposeAsyncNotifierProvider<CustomerListController, CustomerListState>(
      CustomerListController.new,
    );

/// Số khách của từng viên lọc, theo hạng và người phụ trách đang chọn. Lỗi →
/// trống: viên lọc vẫn dùng được, chỉ không có số.
final customerCountsProvider = FutureProvider.autoDispose<Map<String, int>>((
  ref,
) async {
  ref.watch(customerRealtimeSignalProvider);
  final scope = ref.watch(
    customerFilterProvider.select(
      (f) => CustomerFilter(tier: f.tier, owner: f.owner, search: f.search),
    ),
  );
  try {
    return await ref
        .watch(customersApiProvider)
        .accountCounts(scope.scopeQuery);
  } catch (_) {
    return const {};
  }
});

/// Vừa thêm hoặc sửa khách: tải lại danh sách và số đếm.
void refreshCustomers(void Function(ProviderOrFamily) invalidate) {
  invalidate(customerListProvider);
  invalidate(customerCountsProvider);
}

final customerProvider = FutureProvider.autoDispose.family<Customer, String>((
  ref,
  id,
) {
  ref.watch(customerRealtimeSignalProvider);
  return ref.watch(customersApiProvider).get(id);
});

/// Thẻ tổng hợp của hồ sơ khách. Lỗi (403 ngoài phạm vi, API cũ chưa có
/// endpoint) → `null`: trang vẫn mở, các ô tiền/đơn hiện "—".
final customerSummaryProvider = FutureProvider.autoDispose
    .family<CustomerSummary?, String>((ref, id) async {
      try {
        ref.watch(customerRealtimeSignalProvider);
        return await ref.watch(customersApiProvider).summary(id);
      } catch (_) {
        return null;
      }
    });

/// Người dùng có đọc được nhật ký (`crm.interaction_logs.read`) — không thì
/// đoạn hoạt động bị ẩn thay vì gọi API rồi nhận 403.
final customerActivityAccessProvider = Provider<bool>((ref) {
  return ref.watch(accessProvider).crud('crm.interaction_logs').canRead;
});

final customerActivityProvider = FutureProvider.autoDispose
    .family<List<CustomerActivity>, String>((ref, id) {
      ref.watch(customerRealtimeSignalProvider);
      return ref.watch(customersApiProvider).activities(id);
    });

/// Tìm khách trên máy chủ cho thanh tìm chung của tab Khách (01/12/2026):
/// gọi khi chữ ≥ 2 ký tự và đã ngừng gõ 300 ms; danh sách gốc không đổi.
final customerQuickSearchProvider = FutureProvider.autoDispose
    .family<List<Customer>, String>((ref, search) async {
      final page = await ref
          .watch(customersApiProvider)
          .list(query: {'search': search}, perPage: 20);
      return page.items;
    });
