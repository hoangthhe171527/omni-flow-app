import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/module/nav_destination.dart';
import 'package:omni_app/modules/plans/plans_module.dart';
import 'package:omni_app/modules/plans/routes.dart';
import 'package:omni_app/modules/tasks/routes.dart';
import 'package:omni_app/modules/tasks/tasks_module.dart';

/// Bỏ mục Dự án (15/12/2026) không được làm rơi đường vào nào còn dùng: bảng
/// kế hoạch, ba bảng hệ thống, và các màn của module Việc (Việc của tôi, tìm,
/// việc theo người, deep link `/tasks/:id`).
void main() {
  test('plans: /plans/:id, ba bảng vẫn khai báo; /teams, /timeline đã gỡ', () {
    final routes = {
      for (final r in const PlansModule().routes()) r.name: r.path,
    };
    expect(routes.values, isNot(contains('/teams')));
    expect(routes.values, isNot(contains('/timeline')));
    expect(routes.values, isNot(contains('/plans/:id/fields')));
    expect(routes[PlanRoutes.acoustic], '/work/acoustic');
    expect(routes[PlanRoutes.loose], '/work/loose');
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

  test('tab thứ tư Việc lẻ trỏ về /work/loose, không còn Dòng việc', () {
    final entries = const PlansModule().navEntries();
    expect(
      entries
          .where((e) => e.weight == NavWeight.primary)
          .map((e) => e.routeName),
      [PlanRoutes.loose],
    );
    expect(entries.map((e) => e.label), isNot(contains('Dòng việc')));
  });
}
