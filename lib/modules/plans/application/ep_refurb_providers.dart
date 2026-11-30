import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/ep_refurb_api.dart';
import '../domain/ep_refurb.dart';
import 'plans_providers.dart';

/// Bảng tân trang đàn điện. `done=false` → việc đang mở (theo thứ tự ưu tiên);
/// `done=true` → việc duyệt trong tháng. Tự làm mới theo realtime của việc.
final epListProvider = FutureProvider.autoDispose.family<EpList, bool>((
  ref,
  done,
) {
  ref.watch(planRealtimeSignalProvider);
  return ref.watch(epRefurbApiProvider).list(done: done);
});

/// Dải KPI đội đàn điện; lỗi mạng thì màn giữ số đã duyệt của danh sách.
final epKpiProvider = FutureProvider.autoDispose<EpKpi>((ref) {
  ref.watch(planRealtimeSignalProvider);
  return ref.watch(epRefurbApiProvider).kpi();
});

/// Các lượt GHI của màn chi tiết tân trang đàn điện.
///
/// Màn hình không gọi thẳng `epRefurbApiProvider` (xem `core_layer_test`): mỗi
/// lượt ghi ở đây kèm việc làm mới bảng (và KPI khi ghi lỗi khách báo), nên
/// màn đóng giữa chừng vẫn làm mới được.
class EpRefurbActions {
  const EpRefurbActions(this._ref, this._api);

  final Ref _ref;
  final EpRefurbApi _api;

  void _refreshLists() => _ref
    ..invalidate(epListProvider(false))
    ..invalidate(epListProvider(true));

  /// Ghi chú tự lưu khi thợ đang gõ: không làm mới bảng.
  Future<void> saveNote(String taskId, String note) =>
      _api.update(taskId, note: note);

  /// Thợ đánh dấu tình trạng.
  Future<void> mark(String taskId, EpMark mark) async {
    await _api.update(taskId, mark: mark);
    _refreshLists();
  }

  /// Quản lý đổi yêu cầu của cây.
  Future<void> setRequest(String taskId, EpRequest request) async {
    await _api.update(taskId, request: request);
    _refreshLists();
  }

  /// Ảnh hoàn thành (tệp đính vào việc).
  Future<void> addPhoto(String taskId, String filePath) async {
    await _api.addPhoto(taskId, filePath);
    _refreshLists();
  }

  /// Quản lý duyệt; trả số cây duyệt được và lý do cây bị bỏ qua.
  Future<({int confirmed, List<String> skippedReasons})> confirm(
    List<String> taskIds,
  ) async {
    final res = await _api.confirm(taskIds);
    _refreshLists();
    return res;
  }

  /// Quản lý mở lại cây đã duyệt.
  Future<void> reopen(String taskId, String reason) async {
    await _api.reopen(taskId, reason);
    _refreshLists();
  }

  /// Khách báo lỗi do tân trang → trừ KPI đội tháng này; làm mới cả dải KPI.
  Future<void> defect(String taskId, String note) async {
    await _api.defect(taskId, note);
    _refreshLists();
    _ref.invalidate(epKpiProvider);
  }
}

final epRefurbActionsProvider = Provider<EpRefurbActions>(
  (ref) => EpRefurbActions(ref, ref.watch(epRefurbApiProvider)),
);
