import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../security/session/session_controller.dart';
import '../../tasks/application/tasks_providers.dart';
import '../../tasks/tasks.dart' show TasksApi, tasksApiProvider;
import '../data/work_services_api.dart';
import '../domain/ep_refurb.dart' show vnToday;
import '../domain/loose_tasks.dart';
import '../domain/work_deliveries.dart';
import '../domain/work_services.dart';
import 'plans_providers.dart';

/// Hôm nay theo giờ VN (`YYYY-MM-DD`). Test ghi đè để cố định ngày.
final workTodayProvider = Provider<String>((_) => vnToday());

// ---------------------------------------------------------------- Việc lẻ

/// Id kế hoạch hệ thống Việc lẻ (`GET /tasks/loose/project`).
final loosePlanIdProvider = FutureProvider.autoDispose<String>(
  (ref) => ref.watch(workServicesApiProvider).loosePlanId(),
);

/// Bốn ô đầu màn Việc lẻ; làm mới theo realtime của việc.
final looseSummaryProvider = FutureProvider.autoDispose<LooseSummary>((ref) {
  ref.watch(taskRealtimeSignalProvider);
  return ref.watch(workServicesApiProvider).looseSummary();
});

// ---------------------------------------------------------- Phiếu dịch vụ

typedef ServiceQuery = ({ServiceTab tab, String q, int page});

/// Một trang phiếu (50). Màn ghép trang 1..n khi bấm "Xem thêm".
final servicePageProvider = FutureProvider.autoDispose
    .family<ServicePage, ServiceQuery>(
      (ref, key) => ref
          .watch(workServicesApiProvider)
          .services(tab: key.tab, q: key.q, page: key.page),
    );

/// Trang đầu tab Đang mở: người làm + quyền cho form phiếu (đã có sẵn khi
/// mở từ danh sách).
const serviceMetaQuery = (tab: ServiceTab.open, q: '', page: 1);

/// Một phiếu (chi tiết, kèm vật tư khi có `kho.cost`).
final serviceTicketProvider = FutureProvider.autoDispose
    .family<ServiceTicket, String>(
      (ref, id) => ref.watch(workServicesApiProvider).service(id),
    );

/// Tài khoản nhận tiền cho "Thu tiền".
final workMoneyAccountsProvider =
    FutureProvider.autoDispose<List<WorkMoneyAccount>>(
      (ref) => ref.watch(workServicesApiProvider).moneyAccounts(),
    );

/// Tháng đã khoá sổ (`/kho/meta`, cần `kho.read`). Không quyền / lỗi → null:
/// API vẫn chặn và trả câu dưới đúng ô.
final workLockedThroughProvider = FutureProvider.autoDispose<String?>((
  ref,
) async {
  if (!ref.watch(sessionProvider).policy.can('kho.read')) return null;
  try {
    return await ref.watch(workServicesApiProvider).lockedThrough();
  } on Object {
    return null;
  }
});

// ------------------------------------------------- Giao hàng và lắp đặt

typedef DeliveryQuery = ({DeliveryTab tab, int page});

final deliveryPageProvider = FutureProvider.autoDispose
    .family<DeliveryPage, DeliveryQuery>(
      (ref, key) => ref
          .watch(workServicesApiProvider)
          .deliveries(tab: key.tab, page: key.page),
    );

/// Một đơn trên bảng giao (màn Chuyến xe): tìm trong các trang đã tải của cả
/// hai tab; không thấy → null.
DeliveryRow? findDeliveryRow(WidgetRef ref, String orderId) {
  for (final tab in DeliveryTab.values) {
    for (var page = 1; page <= 20; page++) {
      final v = ref.read(deliveryPageProvider((tab: tab, page: page)));
      final data = v.valueOrNull;
      if (data == null) break;
      for (final r in data.rows) {
        if (r.orderId == orderId) return r;
      }
      if (!data.hasMore) break;
    }
  }
  return null;
}

// ------------------------------------------------------------- Ghi

/// Các lượt GHI của ba màn. Màn không gọi thẳng `workServicesApiProvider`
/// (`core_layer_test`): mỗi lượt ghi ở đây kèm làm mới danh sách, nên màn đóng
/// giữa chừng vẫn làm mới được.
class WorkServicesActions {
  const WorkServicesActions(this._ref, this._api, this._tasks);

  final Ref _ref;
  final WorkServicesApi _api;
  final TasksApi _tasks;

  void _refreshServices([String? id]) {
    _ref.invalidate(servicePageProvider);
    if (id != null) _ref.invalidate(serviceTicketProvider(id));
  }

  Future<ServiceTicket> createService(Map<String, Object?> body) async {
    final t = await _api.createService(body);
    _refreshServices();
    return t;
  }

  Future<ServiceTicket> updateService(
    String id,
    Map<String, Object?> body,
  ) async {
    final t = await _api.updateService(id, body);
    _refreshServices(id);
    return t;
  }

  Future<ServiceTicket> collect(
    String id, {
    required String accountId,
    required String date,
  }) async {
    final t = await _api.collect(id, accountId: accountId, date: date);
    _refreshServices(id);
    return t;
  }

  Future<void> deleteService(String id) async {
    await _api.deleteService(id);
    _ref.invalidate(servicePageProvider);
  }

  Future<void> saveDelivery(String orderId, Map<String, Object?> body) async {
    await _api.saveDelivery(orderId, body);
    _ref.invalidate(deliveryPageProvider);
  }

  Future<List<String>> saveCarriers(List<String> carriers) async {
    final saved = await _api.saveCarriers(carriers);
    _ref.invalidate(deliveryPageProvider);
    return saved;
  }

  /// Tạo việc lẻ (web `LooseTaskDialog.submit`): `POST /tasks`, rồi gắn cây
  /// (`PUT /subject`) và điểm riêng (`PUT /points`, chỉ khi khác mặc định) —
  /// hai đường ghi riêng của API. Bước sau lỗi thì việc vẫn còn: trả tên phần
  /// chưa lưu được ("cây đàn", "điểm KPI").
  Future<({String id, List<String> failed})> createLooseTask({
    required Map<String, Object?> body,
    String? unitId,
    int? points,
  }) async {
    final id = await _api.createLooseTask(body);
    final failed = <String>[];
    if (unitId != null && id.isNotEmpty) {
      try {
        await _tasks.setSubject(id, unitId);
      } on Object {
        failed.add('${Vocab.unit} đàn');
      }
    }
    if (points != null && id.isNotEmpty) {
      try {
        await _tasks.setPoints(id, points);
      } on Object {
        failed.add('điểm KPI');
      }
    }
    final plan = body['project_id'];
    if (plan is String && plan.isNotEmpty) {
      _ref.invalidate(planTasksProvider(plan));
    }
    _ref.invalidate(looseSummaryProvider);
    return (id: id, failed: failed);
  }
}

final workServicesActionsProvider = Provider<WorkServicesActions>(
  (ref) => WorkServicesActions(
    ref,
    ref.watch(workServicesApiProvider),
    ref.watch(tasksApiProvider),
  ),
);
