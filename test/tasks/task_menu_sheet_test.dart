import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/tasks/application/task_controller.dart';
import 'package:omni_app/modules/tasks/application/tasks_providers.dart';
import 'package:omni_app/modules/tasks/data/tasks_api.dart';
import 'package:omni_app/modules/tasks/domain/task.dart';
import 'package:omni_app/modules/tasks/domain/task_permissions.dart';
import 'package:omni_app/modules/tasks/presentation/task_detail_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';

/// Menu ⋯ việc (artifact viec-the-menu, VIEC-2): sheet theo quyền — quản lý
/// có Nhân bản, Ghim, Liên kết | Khoá, Lưu trữ | Xoá; thợ chỉ Liên kết.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  const worker = {'tasks.read', 'tasks.write', 'system_options.read'};
  const assigner = {
    'tasks.read',
    'tasks.write',
    'tasks.projects.manage.all',
    'system_options.read',
  };

  late List<(String, Object?)> recorded;
  late List<Object?> clipboard;
  var clipboardFails = false;

  Widget host({Set<String> perms = assigner, bool archived = false}) {
    recorded = [];
    final task = Task.fromJson({
      'id': 't1',
      'title': 'YAMAHA U3E',
      'project_id': 'A',
      'section_id': 'a1',
      'archived': archived,
      'checklist': <Map<String, dynamic>>[],
      // 09:12 giờ VN ngày 01/12.
      'created_at': '2026-12-01T02:12:00Z',
      'due_date': '2026-12-06',
    });

    return ProviderScope(
      overrides: [
        taskDetailProvider.overrideWith(
          () => _Detail(TaskDetailState(task: task), recorded),
        ),
        tasksApiProvider.overrideWithValue(_PlansApi()),
        planCustomFieldsProvider.overrideWith((ref, id) async => const []),
        taskLabelsProvider.overrideWith((ref) async => const []),
        taskAccessProvider.overrideWithValue(
          TaskAccess.of(AccessPolicy(perms)),
        ),
      ],
      child: MaterialApp(
        theme: OmniTheme.light(TargetPlatform.android),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const TaskDetailPage(taskId: 't1'),
                  ),
                ),
                child: const Text('Mở việc'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> open(WidgetTester t, Widget app) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    clipboard = [];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          if (clipboardFails) throw PlatformException(code: 'denied');
          clipboard.add((call.arguments as Map)['text']);
        }
        return null;
      },
    );
    await t.pumpWidget(app);
    await t.tap(find.text('Mở việc'));
    await t.pumpAndSettle();
  }

  Future<void> openMenu(WidgetTester t) async {
    await t.tap(find.byTooltip('Tuỳ chọn công việc'));
    await t.pumpAndSettle();
  }

  testWidgets('(i) quản lý: Nhân bản · Liên kết | Lưu trữ | Xoá (cuối, đỏ)', (
    t,
  ) async {
    await open(t, host());
    await openMenu(t);
    // Tiêu đề sheet là tên việc + "Tạo lúc … · Hạn …".
    expect(find.text('YAMAHA U3E'), findsWidgets);
    expect(find.text('Tạo lúc 01/12 09:12 · Hạn 06/12'), findsOneWidget);
    for (final label in ['Nhân bản', 'Sao chép liên kết', 'Lưu trữ', 'Xoá']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    // Đã chuyển sang chỗ khác (artifact viec-the-menu, kiểm định B4).
    for (final label in [
      'Nhãn màu',
      'Đổi tên việc',
      'Chuyển sang nhóm / kế hoạch khác',
      'Người theo dõi',
      'Nhắc việc',
    ]) {
      expect(find.text(label), findsNothing, reason: label);
    }
    // Ba nhóm; Xoá ở nhóm cuối.
    expect(
      find.descendant(
        of: find.byKey(const Key('detail-menu-group-2')),
        matching: find.text('Xoá'),
      ),
      findsOneWidget,
    );
    expect(
      t
          .getSize(
            find
                .ancestor(
                  of: find.text('Lưu trữ'),
                  matching: find.byType(InkWell),
                )
                .first,
          )
          .height,
      greaterThanOrEqualTo(48),
    );
  });

  testWidgets('(i) thợ: chỉ có Sao chép liên kết', (t) async {
    await open(t, host(perms: worker));
    await openMenu(t);
    expect(find.text('Sao chép liên kết'), findsOneWidget);
    for (final label in ['Nhân bản', 'Lưu trữ', 'Xoá', 'Khoá việc']) {
      expect(find.text(label), findsNothing, reason: label);
    }
  });

  testWidgets('Nhân bản khi API không có tasks.copy: tạo "(bản sao)"', (
    t,
  ) async {
    await open(t, host());
    await openMenu(t);
    await t.tap(find.text('Nhân bản'));
    await t.pumpAndSettle();
    expect(recorded.last, ('duplicate', 't1'));
    expect(find.text('Đã nhân bản công việc.'), findsOneWidget);
  });

  testWidgets('thợ: "Sao chép liên kết" chép link web my-work, báo đã chép', (
    t,
  ) async {
    await open(t, host(perms: worker));
    await openMenu(t);
    await t.tap(find.text('Sao chép liên kết'));
    await t.pumpAndSettle();
    expect(clipboard, [
      'https://omni.app.sunriseieco.vn/projects/my-work?task=t1',
    ]);
    expect(find.text('Đã sao chép liên kết.'), findsOneWidget);
    expect(recorded, isEmpty);
  });

  testWidgets('chép liên kết lỗi: báo không chép được', (t) async {
    clipboardFails = true;
    addTearDown(() => clipboardFails = false);
    await open(t, host());
    await openMenu(t);
    await t.tap(find.text('Sao chép liên kết'));
    await t.pumpAndSettle();
    expect(clipboard, isEmpty);
    expect(find.text('Không sao chép được liên kết.'), findsOneWidget);
  });

  testWidgets('(k) Lưu trữ gửi archived:true rồi rời màn', (t) async {
    await open(t, host());
    await openMenu(t);
    await t.tap(find.text('Lưu trữ'));
    await t.pumpAndSettle();
    expect(recorded.last, ('archived', true));
    expect(find.byType(TaskDetailPage), findsNothing);
    expect(find.text('Đã lưu trữ.'), findsOneWidget);
  });

  testWidgets('việc đã lưu trữ: "Bỏ lưu trữ" gửi false, ở lại màn', (t) async {
    await open(t, host(archived: true));
    await openMenu(t);
    expect(find.text('Lưu trữ'), findsNothing);
    await t.tap(find.text('Bỏ lưu trữ'));
    await t.pumpAndSettle();
    expect(recorded.last, ('archived', false));
    expect(find.byType(TaskDetailPage), findsOneWidget);
  });
}

class _PlansApi implements TasksApi {
  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Detail extends TaskController {
  _Detail(this._state, this._saved);

  final TaskDetailState _state;
  final List<(String, Object?)> _saved;

  @override
  Future<TaskDetailState> build(String taskId) async => _state;

  @override
  Future<Task?> duplicate() async {
    _saved.add(('duplicate', arg));
    return Task.fromJson({'id': 't2', 'title': 'YAMAHA U3E (bản sao)'});
  }

  @override
  Future<void> setArchived(bool archived) async {
    _saved.add(('archived', archived));
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData(
      current.copyWith(
        task: Task.fromJson({
          'id': current.task.id,
          'title': current.task.title,
          'project_id': current.task.projectId,
          'archived': archived,
        }),
      ),
    );
  }
}
