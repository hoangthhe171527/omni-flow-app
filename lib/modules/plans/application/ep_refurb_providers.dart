import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/storage/preferences_store.dart';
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

/// Danh sách cây đã lưu trữ (`GET /tasks/ep?scope=archived`).
final epArchivedListProvider = FutureProvider.autoDispose<EpList>((ref) {
  ref.watch(planRealtimeSignalProvider);
  return ref.watch(epRefurbApiProvider).listArchived();
});

/// Cây đàn điện trong kho cho "Tạo việc", theo chữ tìm.
final epCandidatesProvider = FutureProvider.autoDispose
    .family<List<EpCandidate>, String>(
      (ref, q) => ref.watch(epRefurbApiProvider).candidates(q),
    );

/// Lịch sử `ep_*` của một cây (chi tiết). Lỗi tải thì khối lịch sử ẩn.
final epHistoryProvider = FutureProvider.autoDispose
    .family<List<EpHistoryEntry>, String>((ref, taskId) {
      ref.watch(planRealtimeSignalProvider);
      return ref.watch(epRefurbApiProvider).history(taskId);
    });

/// "Hiện trên dòng" của danh sách Đàn điện (Lô, Thợ đánh dấu) — lưu tại máy
/// như "Cột hiển thị" của web. Không có kho tại máy (test) thì giữ trong RAM.
class EpRowShowNotifier extends Notifier<EpRowShow> {
  static const _lotKey = 'ep.row.lot';
  static const _markByKey = 'ep.row.markBy';

  @override
  EpRowShow build() {
    final p = _prefs();
    if (p == null) return EpRowShow.standard;
    return EpRowShow(
      lot: p.getBool(_lotKey) ?? EpRowShow.standard.lot,
      markBy: p.getBool(_markByKey) ?? EpRowShow.standard.markBy,
    );
  }

  SharedPreferences? _prefs() {
    try {
      return ref.read(sharedPreferencesProvider);
    } on Object {
      return null;
    }
  }

  void set(EpRowShow next) {
    state = next;
    final p = _prefs();
    if (p == null) return;
    p
      ..setBool(_lotKey, next.lot)
      ..setBool(_markByKey, next.markBy);
  }
}

final epRowShowProvider = NotifierProvider<EpRowShowNotifier, EpRowShow>(
  EpRowShowNotifier.new,
);

/// Các lượt GHI của màn Đàn điện.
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
    ..invalidate(epListProvider(true))
    ..invalidate(epArchivedListProvider)
    ..invalidate(epHistoryProvider);

  /// Ghi chú tự lưu khi thợ đang gõ: không làm mới bảng.
  Future<void> saveNote(String taskId, String note) =>
      _api.update(taskId, note: note);

  /// Thợ đánh dấu tình trạng (hoặc quản lý đổi thay thợ).
  Future<void> mark(String taskId, EpMark mark) async {
    await _api.update(taskId, mark: mark);
    _refreshLists();
  }

  /// Báo Lỗi / Không thấy kèm lý do (ghi chú) trong CÙNG một lượt: API lưu
  /// ghi chú trước khi đánh dấu nên thông báo cho admin mang đúng lý do.
  Future<void> markWithNote(String taskId, EpMark mark, String note) async {
    await _api.update(taskId, mark: mark, note: note);
    _refreshLists();
  }

  /// Quản lý đổi yêu cầu của cây.
  Future<void> setRequest(String taskId, EpRequest request) async {
    await _api.update(taskId, request: request);
    _refreshLists();
  }

  /// Đổi yêu cầu nhiều cây (web `bulkRequest`: mỗi cây một lượt PATCH).
  Future<void> setRequests(List<String> taskIds, EpRequest request) async {
    try {
      await Future.wait([
        for (final id in taskIds) _api.update(id, request: request),
      ]);
    } finally {
      _refreshLists();
    }
  }

  /// Hẹn giao (hạn của việc).
  Future<void> setDue(String taskId, String? dueDate) async {
    await _api.setDue(taskId, dueDate);
    _refreshLists();
  }

  /// Ảnh hoàn thành (tệp đính vào việc).
  Future<void> addPhoto(String taskId, String filePath) async {
    await _api.addPhoto(taskId, filePath);
    _refreshLists();
  }

  /// Quản lý duyệt cây đã xong / xác nhận cờ Lỗi, Không thấy.
  Future<EpConfirmResult> confirm(List<String> taskIds) async {
    final res = await _api.confirm(taskIds);
    _refreshLists();
    return res;
  }

  /// Quản lý mở lại cây đã duyệt (lý do trống = không gửi).
  Future<void> reopen(String taskId, String reason) async {
    await _api.reopen(taskId, reason);
    _refreshLists();
  }

  /// Khách báo lỗi do tân trang → trừ KPI đội tháng này; làm mới cả dải KPI.
  Future<void> defect(String taskId, String note) async {
    await _api.defect(taskId, note);
    _refreshLists();
  }

  /// Đưa một cây lên đầu (trước cây chưa duyệt đầu tiên).
  Future<void> toTop(String taskId, double? firstPosition) async {
    await _api.move(taskId, positionBetween(null, firstPosition));
    _refreshLists();
  }

  /// Ưu tiên cả đơn (DD-18, web `orderToTop`): xếp cả nhóm lên trước cây đầu
  /// tiên ngoài nhóm, giữ thứ tự trong nhóm.
  Future<void> groupToTop(List<String> group, double? firstOutside) async {
    final start = (firstOutside ?? 0) - 1000 * (group.length + 1);
    try {
      await Future.wait([
        for (var i = 0; i < group.length; i++)
          _api.move(group[i], start + 1000 * i),
      ]);
    } finally {
      _refreshLists();
    }
  }

  /// Lưu trữ / Bỏ lưu trữ một cây (cùng endpoint với Đàn cơ / Web).
  Future<void> setArchived(String taskId, bool archived) async {
    await _api.setArchived(taskId, archived);
    _refreshLists();
  }

  /// Bỏ khỏi danh sách (xoá việc); [restore] để hoàn tác.
  Future<void> remove(String taskId) async {
    await _api.remove(taskId);
    _refreshLists();
  }

  Future<void> restore(String taskId) async {
    await _api.restore(taskId);
    _refreshLists();
  }

  /// Tạo việc cho các cây (yêu cầu từng cây); có [dueDate] thì đặt hạn cho
  /// mọi việc vừa tạo (web `EpCreateDialog.submit`).
  Future<EpCreateResult> create(
    Map<String, EpRequest> units,
    EpRequest defaultRequest, {
    String? dueDate,
  }) async {
    try {
      final res = await _api.fromUnits(units, defaultRequest);
      if (dueDate != null) {
        await Future.wait([
          for (final id in res.taskIds)
            if (id.isNotEmpty) _api.setDue(id, dueDate),
        ]);
      }
      return res;
    } finally {
      _refreshLists();
      _ref.invalidate(epCandidatesProvider);
    }
  }

  /// Tạo việc Tân trang đàn điện thủ công (không cần chọn sẵn cây trong Kho).
  Future<String> createManual({
    required String title,
    String? serial,
    String? color,
    required EpRequest request,
    String? customerId,
    String? dueDate,
    String? note,
  }) async {
    try {
      return await _api.createManual(
        title: title,
        serial: serial,
        color: color,
        request: request,
        customerId: customerId,
        dueDate: dueDate,
        note: note,
      );
    } finally {
      _refreshLists();
      _ref.invalidate(epCandidatesProvider);
    }
  }
}

final epRefurbActionsProvider = Provider<EpRefurbActions>(
  (ref) => EpRefurbActions(ref, ref.watch(epRefurbApiProvider)),
);
