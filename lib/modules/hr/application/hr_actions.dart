import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/hr_api.dart';
import 'hr_providers.dart';

/// Các lượt GHI của Nhân sự (đơn từ, phiếu lương, nhắc chấm công, duyệt OT).
///
/// Màn hình không gọi thẳng `hrApiProvider` (xem `core_layer_test`): mỗi lượt
/// ghi ở đây đi kèm việc làm mới đúng các danh sách bị ảnh hưởng, nên chỗ nào
/// gọi cũng nhận cùng một hành vi, và màn đóng giữa chừng vẫn làm mới được.
class HrActions {
  const HrActions(this._ref, this._api);

  final Ref _ref;
  final HrApi _api;

  /// Gửi đơn từ; làm mới "Đơn của tôi".
  Future<void> submitRequest(Map<String, dynamic> body) async {
    await _api.submitRequest(body);
    _ref.invalidate(hrMyRequestsProvider);
  }

  /// Huỷ đơn của mình; làm mới "Đơn của tôi".
  Future<void> cancelRequest(String id) async {
    await _api.cancelRequest(id);
    _ref.invalidate(hrMyRequestsProvider);
  }

  /// Xác nhận đã xem phiếu lương, hoặc hỏi lại kế toán khi [ok] = false.
  Future<void> ackPayslip(
    String period, {
    required bool ok,
    String? note,
  }) async {
    await _api.ackPayslip(period, ok: ok, note: note);
    _ref
      ..invalidate(hrPayslipProvider(period))
      ..invalidate(hrPayslipsProvider);
  }

  /// Nhắc người chưa chấm công; trả số người đã nhắc (0 = vừa nhắc rồi).
  Future<int> remind() => _api.remind();

  /// Quản đốc duyệt / bỏ qua giờ OT chờ của hôm qua; làm mới bảng xưởng.
  Future<void> decideOtPending(
    String membershipId,
    String date, {
    required bool approve,
  }) async {
    await _api.decideOtPending(membershipId, date, approve: approve);
    _ref.invalidate(hrWorkshopProvider);
  }
}

final hrActionsProvider = Provider<HrActions>(
  (ref) => HrActions(ref, ref.watch(hrApiProvider)),
);
