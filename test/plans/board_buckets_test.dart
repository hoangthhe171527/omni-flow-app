import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/plans/application/plans_providers.dart';
import 'package:omni_app/modules/plans/domain/plan.dart';
import 'package:omni_app/modules/tasks/tasks_domain.dart';

/// Chia việc của một bảng vào cột (`BoardBuckets.build`).
void main() {
  Task task(String id, {String? sectionId}) =>
      Task.fromJson({'id': id, 'title': id, 'section_id': ?sectionId});

  final loaded = (
    tasks: [
      task('t1', sectionId: 's1'),
      task('t2', sectionId: 's1'),
      task('t3', sectionId: 's2'),
      task('t4', sectionId: 's3'),
      task('t5'),
      task('t6', sectionId: 'gone'),
    ],
    truncated: false,
  );

  test('mỗi cột đúng việc của nó; mồ côi rơi vào cột đầu', () {
    final b = BoardBuckets.build(loaded, const [
      PlanSection(id: 's1', name: 'Nhập xưởng'),
      PlanSection(id: 's2', name: 'Đang phục chế'),
      PlanSection(id: 's3', name: 'Chờ QC'),
    ]);

    expect(b.columns.map((c) => c.name), [
      'Nhập xưởng',
      'Đang phục chế',
      'Chờ QC',
    ]);
    // t5 không có nhóm, t6 thuộc nhóm đã xoá: cả hai về cột đầu, không mất.
    expect(b.buckets[0].map((t) => t.id), ['t1', 't2', 't5', 't6']);
    expect([for (var i = 0; i < 3; i++) b.countOf(i)], [4, 1, 1]);
  });

  test('dự án chưa khai nhóm việc: một cột duy nhất chứa tất cả', () {
    final b = BoardBuckets.build(loaded, const []);

    expect(b.columns.single.name, 'Tất cả công việc');
    expect(b.countOf(0), 6);
  });
}
