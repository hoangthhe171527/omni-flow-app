import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/kpi_api.dart';
import '../domain/kpi_models.dart';
import 'kpi_providers.dart';

/// Các lượt GHI của KPI (thưởng / phạt của trưởng đội).
///
/// Màn hình không gọi thẳng `kpiApiProvider` (xem `core_layer_test`): mỗi lượt
/// ghi ở đây kèm làm mới mọi nơi đọc số của chỉ tiêu — chi tiết đội, KPI của
/// tôi, bảng kỳ, xếp hạng.
class KpiActions {
  const KpiActions(this._ref, this._api);

  final Ref _ref;
  final KpiApi _api;

  /// Lý do huỷ khi bấm "Hoàn tác" ngay sau khi ghi (API bắt buộc có lý do).
  static const undoReason = 'Hoàn tác ngay sau khi ghi';

  /// Ghi thưởng / phạt — có hiệu lực ngay (quyết định K0 §8). [amount] null
  /// = theo danh mục phạt của chỉ tiêu.
  Future<KpiAdjustResult> addAdjustment(
    String planId, {
    required String kind,
    int? amount,
    String? note,
  }) async {
    final r = await _api.addAdjustment(
      planId,
      kind: kind,
      amount: amount,
      note: note,
    );
    _refresh();
    return r;
  }

  /// "Hoàn tác" trong toast: huỷ đúng lần vừa ghi, ở chỉ tiêu API đã ghi vào
  /// (có thể là kỳ đang mở khi kỳ gốc đã chốt).
  Future<void> undo(KpiAdjustResult r) async {
    await _api.voidAdjustment(r.planId, r.adjustment.id, reason: undoReason);
    _refresh();
  }

  void _refresh() {
    _ref
      ..invalidate(kpiPlanProvider)
      ..invalidate(kpiMyProvider)
      ..invalidate(kpiOverviewProvider)
      ..invalidate(kpiRankProvider);
  }
}

final kpiActionsProvider = Provider<KpiActions>(
  (ref) => KpiActions(ref, ref.watch(kpiApiProvider)),
);
