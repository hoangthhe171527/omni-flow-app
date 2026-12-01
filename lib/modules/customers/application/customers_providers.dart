import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/realtime/realtime_client.dart';

import '../../../core/network/active_tenant.dart';
import '../../../core/network/api_envelope.dart';
import '../../../security/permissions/access_scope.dart';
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

enum CustomerQuickFilter {
  all,
  mine,
  vip,
  fresh,
  inactive;

  String get label => switch (this) {
    CustomerQuickFilter.all => 'Tất cả',
    CustomerQuickFilter.mine => 'Của tôi',
    CustomerQuickFilter.vip => 'VIP',
    CustomerQuickFilter.fresh => 'Mới',
    CustomerQuickFilter.inactive => 'Ngưng hoạt động',
  };
}

class CustomerFilter {
  const CustomerFilter({
    this.quick = CustomerQuickFilter.all,
    this.search = '',
  });

  final CustomerQuickFilter quick;
  final String search;

  CustomerFilter copyWith({CustomerQuickFilter? quick, String? search}) =>
      CustomerFilter(quick: quick ?? this.quick, search: search ?? this.search);

  /// Số bộ lọc đang bật trên nút lọc: viên lọc nhanh khác mặc định của phạm vi
  /// (`own` mặc định "Của tôi", còn lại "Tất cả") tính 1.
  int activeCountFor(AccessScope scope) {
    final base = scope == AccessScope.own
        ? CustomerQuickFilter.mine
        : CustomerQuickFilter.all;
    return quick == base ? 0 : 1;
  }

  Map<String, dynamic> toQuery({String? currentUserId}) => {
    if (search.isNotEmpty) 'search': search,
    ...switch (quick) {
      CustomerQuickFilter.all => const {},
      CustomerQuickFilter.mine => {'assigned_sales_rep_id': currentUserId},
      CustomerQuickFilter.vip => const {'customer_status': 'WARM'},
      // Khách tạo trong tháng (giờ VN) — API Đợt 7 A1; `sort=-created_at` cũ
      // không có trong whitelist sort nên pill ra như "Tất cả" (CRM-X4).
      CustomerQuickFilter.fresh => const {'tab': 'new_month'},
      // Khớp nhãn `CustomerStatus.parse`: cả ba mã đều hiện "Ngưng hoạt
      // động". API A1 nhận nhiều giá trị cách bằng dấu phẩy (CRM-X5).
      CustomerQuickFilter.inactive => const {
        'customer_status': 'INACTIVE,AT_RISK,LOST',
      },
    },
  };

  @override
  bool operator ==(Object other) =>
      other is CustomerFilter && other.quick == quick && other.search == search;

  @override
  int get hashCode => Object.hash(quick, search);
}

class CustomerFilterController extends Notifier<CustomerFilter> {
  @override
  CustomerFilter build() {
    // A rep who can only see their own records starts on "Của tôi" — the "Tất
    // cả" pill would silently return the same list and read as broken.
    final scope = ref.watch(customerAccessProvider).readScope;
    return CustomerFilter(
      quick: scope == AccessScope.own
          ? CustomerQuickFilter.mine
          : CustomerQuickFilter.all,
    );
  }

  void setQuick(CustomerQuickFilter quick) =>
      state = state.copyWith(quick: quick);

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
    final userId = ref.watch(sessionProvider).user?.id;
    final page = await ref
        .watch(customersApiProvider)
        .list(query: filter.toQuery(currentUserId: userId));
    if (gen != _generation) {
      return state.valueOrNull ?? const CustomerListState();
    }
    return CustomerListState(items: page.items, pagination: page.pagination);
  }

  Future<void> refresh() async {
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
    final userId = ref.read(sessionProvider).user?.id;
    try {
      final next = await ref
          .read(customersApiProvider)
          .list(
            query: filter.toQuery(currentUserId: userId),
            page: current.pagination.nextPage,
          );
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
