import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/module/nav_destination.dart';
import 'package:omni_app/modules/plans/plans_module.dart';
import 'package:omni_app/modules/plans/routes.dart';
import 'package:omni_app/modules/tasks/routes.dart';
import 'package:omni_app/modules/tasks/tasks_module.dart';

/// Tab Việc viết lại không được làm rơi đường vào nào: bảng kế hoạch, Dòng
/// việc, tab gốc, và các màn của module Việc (Việc của tôi, tìm, việc theo
/// người, deep link `/tasks/:id`).
void main() {
  test('plans: /teams, /timeline, /plans/:id vẫn khai báo đúng tên', () {
    final routes = {
      for (final r in const PlansModule().routes()) r.name: r.path,
    };
    expect(routes[PlanRoutes.teams], '/teams');
    expect(routes[PlanRoutes.timeline], '/timeline');
    expect(routes[PlanRoutes.archived], '/plans/archived');
    expect(routes[PlanRoutes.board], '/plans/:id');
    expect(routes[PlanRoutes.electric], '/work/electric');
  });

  test('Đàn điện (VIEC-3): Tạo việc + chi tiết là màn con, giữ tab', () {
    final electric = const PlansModule().routes().singleWhere(
      (r) => r.name == PlanRoutes.electric,
    );
    final children = {for (final c in electric.children) c.name: c};
    expect(children[PlanRoutes.electricDetail]!.path, ':id');
    expect(children[PlanRoutes.electricCreate]!.path, 'tao-viec');
    // `tao-viec` đứng trước `:id` (go_router khớp theo thứ tự).
    expect(electric.children.first.name, PlanRoutes.electricCreate);
    expect(children.values.any((c) => c.rootNavigator), isFalse);
  });

  test('navEntries có mục Việc đã lưu trữ trong nhóm Vận hành', () {
    final entries = const PlansModule().navEntries();
    final archived = entries
        .where((e) => e.routeName == PlanRoutes.archived)
        .toList();
    expect(archived, hasLength(1));
    expect(archived.single.area, NavArea.work);
    expect(archived.single.label, 'Việc đã lưu trữ');
  });

  test('tasks: Việc của tôi, tìm, theo người, chi tiết vẫn khai báo', () {
    final routes = {
      for (final r in const TasksModule().routes()) r.name: r.path,
    };
    expect(routes[TaskRoutes.list], '/tasks');
    expect(routes[TaskRoutes.search], '/tasks/search');
    expect(routes[TaskRoutes.workload], '/tasks/by/:userId');
    expect(routes[TaskRoutes.detail], '/tasks/:id');
  });

  test('tab Việc vẫn trỏ về /teams', () {
    final entries = const PlansModule().navEntries();
    expect(entries.where((e) => e.label == 'Việc').map((e) => e.routeName), [
      PlanRoutes.teams,
    ]);
  });
}
