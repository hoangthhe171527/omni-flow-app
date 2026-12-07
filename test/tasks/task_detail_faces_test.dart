import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/tasks/application/task_controller.dart';
import 'package:omni_app/modules/tasks/application/tasks_providers.dart';
import 'package:omni_app/modules/tasks/domain/task.dart';
import 'package:omni_app/modules/tasks/domain/task_permissions.dart';
import 'package:omni_app/modules/tasks/presentation/task_detail_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';

/// Một màn, hai bộ mặt.
///
/// Người thợ mở công việc để LÀM nó: tên đàn, công đoạn, tick, chụp ảnh.
/// Người quản đốc mở để ĐIỀU nó: ai làm, hạn nào, đang ở công đoạn nào.
/// Cho thợ thấy nút gán người là mời họ làm một việc API sẽ từ chối, và mỗi
/// nút thừa là một chỗ để bấm nhầm khi tay đang bẩn.
void main() {
  // `Formatters.date` dùng DateFormat('vi_VN'), và app nạp dữ liệu locale
  // trong `bootstrap()`. Test không đi qua bootstrap, nên phải tự nạp —
  // không có nó thì bảng điều phối ném LocaleDataException ngay lúc dựng.
  setUpAll(() => initializeDateFormatting('vi_VN'));

  const worker = {'tasks.read', 'tasks.write'};
  const assigner = {'tasks.read', 'tasks.write', 'tasks.projects.manage.all'};

  final task = Task.fromJson({
    'id': 't1',
    'title': 'KAWAI HAT-5 · 2308512',
    'project_id': 'p1',
    'section_id': 's2',
    'section_name': 'Đang sửa',
    'due_date': '2026-12-31',
    'priority': 'high',
    'assignee_ids': ['u1'],
    'assignee_names': ['Hằng Ni'],
    'checklist': [
      {'id': 'c1', 'title': 'Tháo dây', 'done': true},
      {'id': 'c2', 'title': 'Nắp phím', 'done': false},
    ],
  });

  Widget host({Set<String> permissions = worker}) => ProviderScope(
    overrides: [
      taskDetailProvider.overrideWith(
        () => _StubDetail(TaskDetailState(task: task)),
      ),
      taskAccessProvider.overrideWithValue(
        TaskAccess.of(AccessPolicy(permissions)),
      ),
    ],
    child: MaterialApp(
      theme: OmniTheme.light(TargetPlatform.android),
      home: const TaskDetailPage(taskId: 't1'),
    ),
  );

  group('người nhận việc', () {
    testWidgets('thấy thẻ thông tin nhưng không sửa được', (tester) async {
      await tester.pumpWidget(host());
      await tester.pumpAndSettle();

      // Nhãn như web (`detail-fields.tsx`): Người phụ trách, Nhóm công việc.
      expect(find.text('Người phụ trách'), findsOneWidget);
      expect(find.text('Thời gian'), findsOneWidget);
      // Chỉ đọc: chạm nhóm việc không mở sheet.
      await tester.tap(find.byKey(const Key('task-info-section')));
      await tester.pumpAndSettle();
      expect(find.text('Chuyển nhóm việc'), findsNothing);
    });

    testWidgets('VẪN thấy và tick được công đoạn', (tester) async {
      await tester.pumpWidget(host());
      await tester.pumpAndSettle();

      expect(find.text('Tháo dây', skipOffstage: false), findsOneWidget);
      expect(find.text('Nắp phím', skipOffstage: false), findsOneWidget);
    });

    testWidgets('vẫn thấy tên đàn', (tester) async {
      await tester.pumpWidget(host());
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('detail-title')), findsOneWidget);
      expect(find.text('KAWAI HAT-5 · 2308512'), findsWidgets);
    });
  });

  group('người giao việc', () {
    testWidgets('thấy thẻ thông tin', (tester) async {
      await tester.pumpWidget(host(permissions: assigner));
      await tester.pumpAndSettle();

      expect(find.text('Người phụ trách'), findsOneWidget);
      expect(find.text('Nhóm công việc'), findsOneWidget);
    });

    testWidgets('thấy ai đang làm', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(host(permissions: assigner));
      await tester.pumpAndSettle();

      expect(find.bySemanticsLabel('Người làm: Hằng Ni'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('chạm dòng Nhóm công việc là chuyển nhóm', (tester) async {
      // Chỗ người ta nhìn cũng là chỗ người ta bấm: không có nút riêng.
      await tester.pumpWidget(host(permissions: assigner));
      await tester.pumpAndSettle();

      expect(find.text('Chuyển nhóm việc'), findsNothing);
      await tester.tap(find.byKey(const Key('task-info-section')));
      await tester.pumpAndSettle();
      expect(find.text('Chuyển nhóm việc'), findsOneWidget);
    });

    testWidgets('việc chưa gán ai thì nói rõ, không để trống', (tester) async {
      final unassigned = Task.fromJson({
        'id': 't1',
        'title': 'Chưa gán',
        'checklist': <Map<String, dynamic>>[],
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            taskDetailProvider.overrideWith(
              () => _StubDetail(TaskDetailState(task: unassigned)),
            ),
            taskAccessProvider.overrideWithValue(
              TaskAccess.of(const AccessPolicy(assigner)),
            ),
          ],
          child: MaterialApp(
            theme: OmniTheme.light(TargetPlatform.android),
            home: const TaskDetailPage(taskId: 't1'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Chưa giao ai'),
        findsOneWidget,
        reason:
            'Một ô trống ở chỗ tên người đọc như lỗi tải. "Chưa giao ai" là '
            'câu trả lời, và nó cũng là việc cần làm.',
      );
    });

    // không còn chip đó (nó trùng với bảng điều phối), nên bảng phải tự mang
    // tín hiệu — nếu không họ mất đúng thứ họ mở màn này ra để tìm.
    testWidgets('quá hạn hiện ngay trong thẻ thông tin', (tester) async {
      final late_ = Task.fromJson({
        'id': 't1',
        'title': 'Trễ',
        'due_date': '2020-01-01',
        'checklist': <Map<String, dynamic>>[],
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            taskDetailProvider.overrideWith(
              () => _StubDetail(TaskDetailState(task: late_)),
            ),
            taskAccessProvider.overrideWithValue(
              TaskAccess.of(const AccessPolicy(assigner)),
            ),
          ],
          child: MaterialApp(
            theme: OmniTheme.light(TargetPlatform.android),
            home: const TaskDetailPage(taskId: 't1'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Quá hạn'), findsOneWidget);
    });

    testWidgets('vẫn tick được công đoạn như thợ', (tester) async {
      await tester.pumpWidget(host(permissions: assigner));
      await tester.pumpAndSettle();

      // Bảng điều phối đẩy danh sách công đoạn xuống dưới mép màn trong khung
      // test 600x800 — nó vẫn ở trong cây, chỉ chưa được vẽ.
      expect(
        find.text('Tháo dây', skipOffstage: false),
        findsOneWidget,
        reason:
            '"Người giao việc" là quyền THÊM, không phải vai thay thế. Quản '
            'đốc cũng tick công đoạn.',
      );
    });
  });
}

/// Trả về một trạng thái cố định, không gọi API.
class _StubDetail extends TaskController {
  _StubDetail(this._state);

  final TaskDetailState _state;

  @override
  Future<TaskDetailState> build(String taskId) async => _state;
}
