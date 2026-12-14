import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/kpi_api.dart';
import '../domain/board_kpi.dart';
import '../domain/kpi_config.dart';
import '../domain/kpi_format.dart';
import '../domain/kpi_models.dart';
import 'kpi_providers.dart';

/// Kết quả lưu Giao KPI.
enum BoardSaveOutcome {
  saved,

  /// Đội đã có chỉ tiêu tháng với mục tiêu khác — không ghi, mặt Giao KPI báo
  /// và trỏ sang trình sửa KPI.
  otherGoals,
}

/// Lượt đọc / ghi của mặt Giao KPI (màn không gọi thẳng `kpiApiProvider`, xem
/// `core_layer_test`). Lưu xong làm mới thanh KPI của mọi bảng + các màn KPI.
class BoardKpiActions {
  const BoardKpiActions(this._ref, this._api);

  final Ref _ref;
  final KpiApi _api;

  /// Chỉ tiêu đầy đủ để sửa (PUT gửi TRỌN cấu hình).
  Future<KpiPlanConfig> plan(String id) => _api.planConfig(id);

  /// Nháp của tháng trước liền [month] cho bảng [projectId]; null khi tháng
  /// trước chưa giao KPI cho bảng.
  Future<BoardDraft?> previous({
    required String projectId,
    required String month,
    required List<String> boardStageIds,
    required String fallbackStage,
  }) async {
    final prev = await _api.board(projectId, KpiFormat.shift(month, -1));
    final id = prev.planId;
    if (id == null) return null;
    final p = await _api.planConfig(id);
    return BoardDraft.of(
      p.config,
      teamId: p.subject?.id,
      boardStageIds: boardStageIds,
      fallbackStage: fallbackStage,
    );
  }

  /// Lưu một lượt. [base] = chỉ tiêu đang sửa (bảng đã giao). Chưa giao mà
  /// đội đã có chỉ tiêu tháng này (giao ở KPI hoặc cho bảng khác) → sửa chỉ
  /// tiêu đó, thêm bảng này vào; không thì tạo mới.
  Future<(BoardSaveOutcome, KpiPlanConfig?)> save(
    BoardDraft draft, {
    required KpiPlanConfig? base,
    required String projectId,
    required String month,
    required List<String> boardStageIds,
  }) async {
    var target = base;
    if (target == null && _ref.read(kpiAccessProvider).read) {
      KpiOverview? ov;
      try {
        ov = await _api.overview(month);
      } on Object {
        ov = null;
      }
      final row = ov?.rows
          .where(
            (r) => r.subject.type == 'team' && r.subject.id == draft.teamId,
          )
          .firstOrNull;
      if (row != null) target = await _api.planConfig(row.planId);
    }
    if (target != null) {
      if (draft
          .problems(target.config)
          .contains(BoardDraftProblem.otherGoals)) {
        return (BoardSaveOutcome.otherGoals, target);
      }
      await _api.updatePlan(
        target.id,
        draft.configFor(
          target.config,
          projectId: projectId,
          boardStageIds: boardStageIds,
        ),
        target.version,
      );
    } else {
      await _api.createPlan({
        ...draft.configFor(
          null,
          projectId: projectId,
          boardStageIds: boardStageIds,
        ),
        'subject': {'type': 'team', 'id': draft.teamId},
        'period': month,
        'template_id': null,
      });
    }
    _ref
      ..invalidate(boardKpiProvider)
      ..invalidate(kpiPlanProvider)
      ..invalidate(kpiMyProvider)
      ..invalidate(kpiOverviewProvider);
    return (BoardSaveOutcome.saved, target);
  }
}

final boardKpiActionsProvider = Provider<BoardKpiActions>(
  (ref) => BoardKpiActions(ref, ref.watch(kpiApiProvider)),
);

/// Đội có thể nhận KPI (bộ phận đang dùng).
final boardTeamsProvider = FutureProvider.autoDispose<List<KpiUnit>>(
  (ref) => ref.watch(kpiApiProvider).units(),
);
