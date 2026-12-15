import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../tasks/tasks_domain.dart';
import '../../tasks/tasks.dart';
import '../data/plan_cover_upload.dart';
import '../data/plans_api.dart';
import '../domain/board_unit.dart';
import '../domain/plan.dart';
import 'ap_refurb_providers.dart';
import 'plans_providers.dart';

/// Lượt ghi của bảng kế hoạch (VIEC-1): màn không gọi thẳng `xxxApiProvider`
/// (`test/architecture/core_layer_test.dart`) — mọi lệnh đi qua đây, ghi xong
/// làm mới đúng những gì đã đổi.
///
/// Không lệnh nào ở đây có middleware `idempotency` bên API
/// (`modules/Tasks/Interfaces/routes.php`): không gửi `Idempotency-Key`; màn
/// khoá nút khi đang gửi.
class BoardActions {
  const BoardActions(this._ref);

  final Ref _ref;

  PlansApi get _plans => _ref.read(plansApiProvider);
  TasksApi get _tasks => _ref.read(tasksApiProvider);

  void _tasksChanged(String planId, {bool unit = false}) {
    _ref.invalidate(planTasksProvider(planId));
    _ref.read(taskRealtimeSignalProvider.notifier).bump();
    // Việc gắn cây đổi chỗ: server đổi tình trạng cây, Kho tải lại.
    if (unit) _ref.read(unitWorkRevisionProvider.notifier).state++;
  }

  void _planChanged(String planId) {
    _ref.invalidate(planProvider(planId));
    _ref.invalidate(teamsWithPlansProvider);
  }

  // ── Việc trên bảng ────────────────────────────────────────────────────────

  /// Chuyển cột và / hoặc thứ tự (`PUT /tasks/{id} {section_id, order}`).
  /// 422 Cổng chất lượng / 423 khoá: lời của server đi thẳng ra.
  Future<Task> move(
    Task task, {
    required String sectionId,
    double? order,
  }) async {
    final saved = await _tasks.moveOnBoard(
      task.id,
      sectionId: sectionId,
      order: order,
    );
    if (task.projectId case final p?) {
      _tasksChanged(p, unit: task.subject != null);
    }
    return saved;
  }

  /// Ghim / bỏ ghim lên đầu cột (`POST|DELETE /tasks/{id}/pin`).
  Future<void> setPinned(Task task, bool pinned) async {
    await _tasks.setPinned(task.id, pinned);
    if (task.projectId case final p?) _tasksChanged(p);
  }

  /// Giao lại người phụ trách (Theo người › Giao cho): cả danh sách.
  Future<void> setAssignees(Task task, List<String> userIds) async {
    await _tasks.setAssignees(task.id, userIds);
    if (task.projectId case final p?) _tasksChanged(p);
  }

  /// Ngày bắt đầu + hạn một lượt (Dòng thời gian › Đặt ngày).
  Future<void> setSchedule(Task task, {DateTime? start, DateTime? due}) async {
    await _tasks.setSchedule(task.id, start: start, due: due);
    if (task.projectId case final p?) _tasksChanged(p);
  }

  /// Việc mới (`POST /tasks`) — Thêm việc mới.
  Future<Task> create({
    required String planId,
    required String title,
    String? sectionId,
    double? order,
    List<String> assigneeIds = const [],
    DateTime? dueDate,
  }) async {
    final task = await _tasks.create(
      title: title,
      projectId: planId,
      sectionId: sectionId,
      order: order,
      assigneeIds: assigneeIds,
      dueDate: dueDate,
    );
    _tasksChanged(planId);
    return task;
  }

  /// Mỗi cây một việc (`POST /tasks/from-units`): Thêm cây, Đưa vào xưởng.
  Future<UnitTasksResult> fromUnits({
    required String planId,
    required List<String> unitIds,
    String? sectionId,
  }) async {
    final res = await _plans.tasksFromUnits(
      planId: planId,
      unitIds: unitIds,
      sectionId: sectionId,
    );
    _tasksChanged(planId, unit: true);
    return res;
  }

  /// Khôi phục việc từ thùng rác.
  Future<void> restoreTask(String planId, String taskId) async {
    await _plans.restoreTask(taskId);
    _ref.invalidate(trashedTasksProvider(planId));
    _tasksChanged(planId);
  }

  // ── Kế hoạch ──────────────────────────────────────────────────────────────

  /// Đặt lại cả mảng nhóm việc (API thay cả mảng): giữ id, hai cờ, luật
  /// tiến độ và mọi khoá server ([PlanSection.toJson]).
  Future<Plan> saveSections(String planId, List<PlanSection> sections) async {
    final plan = await _plans.updateSections(planId, [
      for (var i = 0; i < sections.length; i++) sections[i].copyWith(order: i),
    ]);
    _planChanged(planId);
    return plan;
  }

  /// Sửa vài khoá của kế hoạch (điểm mặc định…).
  Future<Plan> patch(String planId, PlanPatch patch) async {
    final plan = await _plans.updatePlan(planId, patch);
    _planChanged(planId);
    return plan;
  }

  /// Nhân bản / Lưu thành mẫu (`POST /projects/{id}/copy`).
  Future<Plan> copy(Plan plan, {required bool asTemplate}) async {
    final copy = await _plans.copyPlan(plan.id, asTemplate: asTemplate);
    _ref.invalidate(teamsWithPlansProvider);
    return copy;
  }

  /// Xoá dự án (vào thùng rác, kèm công việc).
  Future<void> deletePlan(String planId) async {
    await _plans.deletePlan(planId);
    _ref.invalidate(teamsWithPlansProvider);
    _ref.invalidate(trashedPlansProvider);
    _ref.read(taskRealtimeSignalProvider.notifier).bump();
  }

  /// Khôi phục dự án (kèm công việc).
  Future<void> restorePlan(String planId) async {
    await _plans.restorePlan(planId);
    _ref.invalidate(trashedPlansProvider);
    _ref.invalidate(teamsWithPlansProvider);
    _ref.read(taskRealtimeSignalProvider.notifier).bump();
  }

  /// Lưu Cài đặt bảng Đàn cơ một lượt: ảnh nền tải lên trước (nếu có), rồi
  /// `PUT /projects/{id}` gửi kiểu bảng + cả mảng giai đoạn (+ nền). Server
  /// dời việc theo luật mới → tải lại kế hoạch và bảng.
  Future<void> saveApBoard(
    String planId, {
    required BoardMode boardMode,
    required List<PlanSection> sections,
    BoardCover? cover,
    String? imagePath,
  }) async {
    if (imagePath != null) {
      await _ref.read(planCoverApiProvider).upload(planId, imagePath);
    }
    await _plans.updateBoard(
      planId,
      boardMode: boardMode,
      sections: sections,
      cover: cover,
    );
    _planChanged(planId);
    _ref.invalidate(apBoardProvider);
  }

  /// Tìm cây trong Kho (Thêm cây, `GET /kho/units?tab=all`).
  Future<List<BoardUnit>> searchUnits(String q) => _plans.searchUnits(q);
}

final boardActionsProvider = Provider<BoardActions>(BoardActions.new);
