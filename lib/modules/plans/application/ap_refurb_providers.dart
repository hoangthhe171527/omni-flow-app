import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/client_id.dart';
import '../../tasks/tasks.dart' show tasksApiProvider;
import '../../tasks/tasks_domain.dart';
import '../data/ap_refurb_api.dart';
import '../domain/ap_refurb.dart';
import 'plans_providers.dart';

/// Bảng Đàn cơ theo tiến độ (`GET /tasks/ap`); tự làm mới theo realtime của
/// việc — thợ tick việc con ở máy khác là cây nhảy chặng ở đây.
final apBoardProvider = FutureProvider.autoDispose<ApBoard>((ref) {
  ref.watch(planRealtimeSignalProvider);
  return ref.watch(apRefurbApiProvider).board();
});

/// Thao tác trên bảng Đàn cơ: gọi API rồi làm mới bảng.
class ApRefurbActions {
  ApRefurbActions(this._ref, this._api);

  final Ref _ref;
  final ApRefurbApi _api;

  void _refresh() => _ref.invalidate(apBoardProvider);

  Future<ApConfirmResult> confirm(List<String> ids) async {
    try {
      return await _api.confirm(ids);
    } finally {
      _refresh();
    }
  }

  Future<void> reopen(String id) async {
    try {
      await _api.reopen(id);
    } finally {
      _refresh();
    }
  }

  Future<void> setCustomer(String id, String? customerId) async {
    try {
      await _api.setCustomer(id, customerId);
    } finally {
      _refresh();
    }
  }

  Future<String> create({
    required String title,
    String? customerId,
    int? points,
  }) async {
    try {
      return await _api.create(
        title: title,
        customerId: customerId,
        points: points,
      );
    } finally {
      _refresh();
    }
  }

  /// Một trang cây đã xác nhận cũ hơn 30 ngày (khối "Xem cũ hơn", hỗ trợ `q`).
  Future<({List<ApRow> rows, int total})> older({
    int page = 1,
    String query = '',
  }) => _api.older(page: page, query: query);

  /// Tick / bỏ tick một việc con — API tính lại chặng; trả việc mới.
  Future<Task> setStep(
    String taskId,
    String stepId, {
    required bool done,
  }) async {
    try {
      return await _ref
          .read(tasksApiProvider)
          .setSubtaskDone(
            taskId,
            stepId,
            done: done,
            clientRequestId: newClientId(),
          );
    } finally {
      _refresh();
    }
  }
}

final apRefurbActionsProvider = Provider<ApRefurbActions>(
  (ref) => ApRefurbActions(ref, ref.watch(apRefurbApiProvider)),
);
