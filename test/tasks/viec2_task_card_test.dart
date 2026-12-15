import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/module/workshop_points.dart';
import 'package:omni_app/core/network/api_envelope.dart';
import 'package:omni_app/core/storage/preferences_store.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/inventory/routes.dart';
import 'package:omni_app/modules/tasks/application/tasks_providers.dart';
import 'package:omni_app/modules/tasks/data/tasks_api.dart';
import 'package:omni_app/modules/tasks/domain/reminder_presets.dart';
import 'package:omni_app/modules/tasks/domain/task.dart';
import 'package:omni_app/modules/tasks/domain/task_permissions.dart';
import 'package:omni_app/modules/tasks/domain/task_points.dart';
import 'package:omni_app/modules/tasks/domain/task_project.dart';
import 'package:omni_app/modules/tasks/domain/task_status_labels.dart';
import 'package:omni_app/modules/tasks/domain/task_unit_option.dart';
import 'package:omni_app/modules/tasks/presentation/task_detail_page.dart';
import 'package:omni_app/modules/tasks/presentation/widgets/task_detail/task_menu_sheet.dart';
import 'package:omni_app/modules/team/team.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/api_capabilities.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// VIEC-2 — thẻ việc (artifact viec-the, viec-the-menu, viec-the-them,
/// viec-lap-lai, viec-phu-thuoc, viec-nhac, viec-diem, viec-gan-cay):
/// logic khớp API, controller THẬT, chỉ TasksApi là giả.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  group('miền', () {
    test('mở lại việc gửi todo như web, không doing', () {
      expect(kReopenStatus, 'todo');
    });

    test('Task đọc points / recurrence / depends_on / việc lẻ', () {
      final t = Task.fromJson({
        'id': 't1',
        'points': 4,
        'recurrence': {'freq': 'weekly', 'interval': 2, 'until': '2026-12-31'},
        'depends_on': ['t2'],
        'loose_kind': 'warranty',
        'cost': 850000,
        'completed_at': '2026-12-06T03:00:00Z',
      });
      expect(t.points, 4);
      expect(t.hasPoints, isTrue);
      expect(t.recurrence?.summary, 'Mỗi 2 tuần, đến 31/12/2026');
      expect(t.recurrence?.toJson(), {
        'freq': 'weekly',
        'interval': 2,
        'until': '2026-12-31',
      });
      expect(t.dependsOn, ['t2']);
      expect(t.looseKind, 'warranty');
      expect(t.cost, 850000);
      expect(t.completedAt, isNotNull);
      // copyWith giữ đủ các trường mới.
      final c = t.copyWith();
      expect(c.points, 4);
      expect(c.recurrence?.freq, 'weekly');
      expect(c.dependsOn, ['t2']);
      expect(c.cost, 850000);

      final old = Task.fromJson({'id': 't1'});
      expect(old.hasPoints, isFalse);
      expect(old.recurrence, isNull);
      // `points: null` = theo mặc định kế hoạch (khoá vẫn có).
      expect(Task.fromJson({'id': 't1', 'points': null}).hasPoints, isTrue);
      // Kiểu lặp lạ = không lặp.
      expect(
        Task.fromJson({
          'id': 't1',
          'recurrence': {'freq': 'yearly'},
        }).recurrence,
        isNull,
      );
    });

    test('điểm hiệu lực và chia điểm như API', () {
      const project = TaskProject(ownerId: 'u0', defaultPoints: 3);
      expect(effectiveTaskPoints(Task.fromJson({'id': 't'}), project), 3);
      expect(
        effectiveTaskPoints(Task.fromJson({'id': 't', 'points': 5}), project),
        5,
      );
      expect(sharePoints(5, 2), 2.5);
      expect(formatPoints(sharePoints(5, 2)), '2,5');
      expect(sharePoints(4, 0), 0);
    });

    test('kế hoạch chưa có chủ KHÔNG cho thợ quản lý (API '
        'roleFromAttributes)', () {
      expect(const TaskProject().canManage('u9', manageAll: false), isFalse);
      expect(const TaskProject().canManage('u9', manageAll: true), isTrue);
      expect(
        const TaskProject(
          ownerId: 'u0',
          memberRoles: {'u9': 'manager'},
        ).canManage('u9', manageAll: false),
        isTrue,
      );
    });

    test('kế hoạch đọc statuses, default_points, nhóm tính KPI, kind', () {
      final p = TaskProject.fromJson({
        'owner_id': 'u0',
        'default_points': 3,
        'kind': 'loose_tasks',
        'statuses': [
          {'id': 'waiting', 'name': 'Chờ khách', 'order': 2},
          {'id': 'todo', 'name': 'Cần làm', 'order': 0},
        ],
        'sections': [
          {'id': 's1', 'name': 'Tháo máy'},
          {'id': 's2', 'name': 'Lên dây, kiểm tra', 'counts_for_kpi': true},
        ],
      });
      expect(p.defaultPoints, 3);
      expect(p.isLoose, isTrue);
      expect(p.statuses.map((s) => s.id), ['todo', 'waiting']);
      expect(p.kpiSectionNames, ['Lên dây, kiểm tra']);
    });

    test('route mở cây trùng InventoryRoutes.khoUnit', () {
      expect(kTaskKhoUnitRoute, InventoryRoutes.khoUnit);
    });

    group('mốc nhắc nhanh theo giờ VN (web reminder-presets.ts)', () {
      // 08/12/2026 là thứ Ba.
      test('10:00 thứ Ba: Sau 1 giờ · Chiều nay · Sáng mai · Đầu tuần sau', () {
        final now = DateTime.utc(2026, 12, 8, 3); // 10:00 VN
        final p = reminderPresets(now);
        expect(p.map((x) => x.label), [
          'Sau 1 giờ',
          'Chiều nay',
          'Sáng mai',
          'Đầu tuần sau',
        ]);
        expect(p[0].at, DateTime.utc(2026, 12, 8, 4));
        expect(p[1].at, DateTime.utc(2026, 12, 8, 10)); // 17:00 VN
        expect(p[2].at, DateTime.utc(2026, 12, 9, 1)); // 08:00 VN
        expect(p[3].at, DateTime.utc(2026, 12, 14, 1)); // thứ Hai 08:00 VN
      });

      test('18:00: Chiều nay thành Chiều mai, đứng sau Sáng mai', () {
        final now = DateTime.utc(2026, 12, 8, 11); // 18:00 VN
        expect(reminderPresets(now).map((x) => x.key), [
          'inHour',
          'tomorrowMorning',
          'tomorrowAfternoon',
          'nextWeek',
        ]);
      });

      test('Chủ nhật: bỏ Sáng mai (trùng Đầu tuần sau)', () {
        final now = DateTime.utc(2026, 12, 13, 3); // CN 10:00 VN
        final keys = reminderPresets(now).map((x) => x.key).toList();
        expect(keys, isNot(contains('tomorrowMorning')));
        expect(keys.first, 'inHour');
        expect(keys, contains('nextWeek'));
      });

      test('hợp lệ: sau bây giờ và trong 366 ngày', () {
        final now = DateTime.utc(2026, 12, 8, 3);
        expect(
          isValidReminderTime(now.add(const Duration(hours: 1)), now),
          isTrue,
        );
        expect(isValidReminderTime(now, now), isFalse);
        expect(
          isValidReminderTime(now.add(const Duration(days: 367)), now),
          isFalse,
        );
        // 08:00 ngày lịch VN → 01:00 UTC, không theo múi máy.
        expect(
          vnDateTime(DateTime(2026, 12, 10), 8, 0),
          DateTime.utc(2026, 12, 10, 1),
        );
      });
    });

    test('menu ⋯: quản lý ≤ 7 mục, Xoá cuối; thợ chỉ Liên kết; việc khoá '
        'chỉ còn Nhân bản, Liên kết, Mở khoá', () {
      List<TaskMenuAction> flat(List<List<TaskMenuAction>> g) => [
        for (final x in g) ...x,
      ];
      final manager = flat(
        taskMenuGroups(
          canManage: true,
          archived: false,
          canPin: true,
          canLock: true,
          canResolveIssue: true,
        ),
      );
      expect(manager, [
        TaskMenuAction.resolveIssue,
        TaskMenuAction.copy,
        TaskMenuAction.pin,
        TaskMenuAction.copyLink,
        TaskMenuAction.lock,
        TaskMenuAction.archive,
        TaskMenuAction.delete,
      ]);
      expect(manager.length, lessThanOrEqualTo(7));
      expect(
        flat(taskMenuGroups(canManage: false, archived: false, canPin: true)),
        [TaskMenuAction.copyLink],
      );
      expect(
        flat(
          taskMenuGroups(
            canManage: true,
            archived: false,
            canPin: true,
            canLock: true,
            locked: true,
          ),
        ),
        [TaskMenuAction.copy, TaskMenuAction.copyLink, TaskMenuAction.unlock],
      );
    });

    test('cây tìm được: nhãn, đang ở xưởng', () {
      final u = TaskUnitOption.fromJson({
        'id': 'k1',
        'brand': 'YAMAHA',
        'model': 'U1H',
        'serial': '4410047',
        'lot_text': 'NK43827',
        'work': {'state': 'doing'},
      });
      expect(u.label, 'YAMAHA U1H · 4410047');
      expect(u.busy, isTrue);
      expect(
        TaskUnitOption.fromJson({
          'id': 'k2',
          'brand': 'KAWAI',
          'model': 'BL-31',
        }).label,
        'KAWAI BL-31 · chưa có serial',
      );
    });
  });

  group('màn thẻ việc (controller thật)', () {
    const me = 'u9';
    const manager = {
      'tasks.read',
      'tasks.write',
      'tasks.projects.manage.all',
      'kho.read',
    };
    const worker = {'tasks.read', 'tasks.write'};
    late _Api api;

    Map<String, dynamic> json({
      String status = 'doing',
      List<String> assignees = const ['u1', 'u2'],
      Object? points = 4,
      Map<String, dynamic>? subject,
      List<String> dependsOn = const [],
      Map<String, dynamic>? recurrence,
    }) => {
      'id': 't1',
      'title': 'KAWAI KU-2 · 1873320',
      'status': status,
      'project_id': 'p1',
      'project_name': 'Đàn cơ',
      'section_id': 's1',
      'section_name': 'Tháo máy',
      'plan_sections': [
        {'id': 's1', 'name': 'Tháo máy'},
        {'id': 's2', 'name': 'Vệ sinh'},
      ],
      'assignee_ids': assignees,
      'assignee_names': [for (final _ in assignees) 'Thợ'],
      'created_by': 'u0',
      'checklist': <Map<String, dynamic>>[],
      'points': points,
      'subject': ?subject,
      'depends_on': dependsOn,
      'recurrence': ?recurrence,
    };

    Future<void> pump(
      WidgetTester t,
      Map<String, dynamic> data, {
      Set<String> perms = manager,
      TaskProject project = const TaskProject(
        ownerId: 'u0',
        defaultPoints: 3,
        kpiSectionNames: ['Lên dây, kiểm tra'],
      ),
      List<Override> extra = const [],
    }) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => null,
      );
      api = _Api(data, project);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            taskRealtimeSignalProvider.overrideWith(_Silent.new),
            tasksApiProvider.overrideWithValue(api),
            planCustomFieldsProvider.overrideWith((ref, id) async => const []),
            taskLabelsProvider.overrideWith((ref) async => const []),
            teamDirectoryProvider.overrideWith((ref) async => const []),
            accessProvider.overrideWithValue(AccessPolicy(perms)),
            taskAccessProvider.overrideWithValue(
              TaskAccess.of(AccessPolicy(perms)),
            ),
            ...extra,
            sessionProvider.overrideWithValue(
              const Session(
                status: SessionStatus.authenticated,
                user: SessionUser(
                  id: me,
                  fullName: 'Thợ Hùng',
                  email: 'h@t.vn',
                ),
                apiCapabilities: {
                  ApiCapability.taskPoints,
                  ApiCapability.taskPin,
                  ApiCapability.taskLock,
                },
              ),
            ),
          ],
          child: MaterialApp(
            theme: OmniTheme.light(TargetPlatform.android),
            home: const TaskDetailPage(taskId: 't1'),
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    Future<void> more(WidgetTester t) async {
      await t.tap(find.byKey(const Key('task-info-more')));
      await t.pumpAndSettle();
    }

    testWidgets('mở lại việc đã xong (ô tích tiêu đề): PATCH status todo', (
      t,
    ) async {
      await pump(t, json(status: 'done'));
      await t.tap(find.bySemanticsLabel('Bỏ đánh dấu xong'));
      await t.pumpAndSettle();
      expect(api.calls.last, ('status', 'todo'));
      expect(find.text('Đã mở lại công việc.'), findsOneWidget);
    });

    testWidgets('Điểm KPI: "4 điểm" → sheet, + rồi Lưu 5 điểm → PUT points 5; '
        'nói rõ chia điểm', (t) async {
      await pump(t, json());
      final row = find.byKey(const Key('task-info-points'));
      expect(
        find.descendant(of: row, matching: find.text('4 điểm')),
        findsOneWidget,
      );
      await t.tap(row);
      await t.pumpAndSettle();
      expect(find.text('Mặc định kế hoạch: 3 điểm'), findsOneWidget);
      await t.tap(find.byTooltip('Thêm 1 điểm'));
      await t.pump();
      expect(
        find.textContaining('2 người làm: mỗi người 2,5 điểm.'),
        findsOneWidget,
      );
      expect(find.textContaining('“Lên dây, kiểm tra”'), findsOneWidget);
      await t.tap(find.text('Lưu 5 điểm'));
      await t.pumpAndSettle();
      expect(api.calls.last, ('points', 5));
      expect(
        find.descendant(of: row, matching: find.text('5 điểm')),
        findsOneWidget,
      );
    });

    testWidgets('Điểm KPI: "Về mặc định" gửi null; 422 hiện dưới số, sheet ở '
        'lại', (t) async {
      await pump(t, json());
      await t.tap(find.byKey(const Key('task-info-points')));
      await t.pumpAndSettle();
      api.pointsError = const ValidationException(
        'Dữ liệu không hợp lệ.',
        errors: {
          'points': ['Điểm phải là số nguyên từ 0 đến 100.000.'],
        },
      );
      await t.tap(find.byKey(const Key('points-reset')));
      await t.pump();
      await t.tap(find.byKey(const Key('points-save')));
      await t.pumpAndSettle();
      expect(api.calls.last, ('points', null));
      expect(find.byKey(const Key('points-error')), findsOneWidget);
      expect(
        find.text('Điểm phải là số nguyên từ 0 đến 100.000.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('points-save')), findsOneWidget);
    });

    // Artifact Dt3vr79U9HmHjf2wyY7GZf (duyệt 15/12/2026): việc Đàn cơ.
    testWidgets('việc Đàn cơ: điểm "theo loại", Giao bởi, Ưu tiên lên thẻ; '
        'Thông tin thêm bỏ ô không dùng', (t) async {
      final port = _Points();
      await pump(
        t,
        json(),
        project: const TaskProject(ownerId: 'u0', kind: 'ap_refurb'),
        extra: [workshopPointsProvider.overrideWithValue(port)],
      );
      final row = find.byKey(const Key('task-info-points'));
      expect(
        find.descendant(of: row, matching: find.text('20 điểm')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text('theo loại Upright')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('task-given-by')), findsOneWidget);
      expect(find.byKey(const Key('task-info-priority')), findsOneWidget);
      expect(find.byKey(const Key('task-info-section')), findsNothing);

      await t.tap(row);
      await t.pumpAndSettle();
      expect(find.text('Theo loại Upright: 20 điểm'), findsOneWidget);
      expect(find.textContaining('chia đều'), findsNothing);
      await t.tap(find.byTooltip('Thêm 1 điểm'));
      await t.pump();
      await t.tap(find.text('Lưu 21 điểm'));
      await t.pumpAndSettle();
      expect(api.calls.last, ('points', 21));
      expect(port.refreshed, 1);

      await more(t);
      expect(find.byKey(const Key('more-status')), findsOneWidget);
      for (final k in [
        'more-priority',
        'more-repeat',
        'more-depends',
        'more-labels',
        'more-customer',
        'more-like',
      ]) {
        expect(find.byKey(Key(k)), findsNothing, reason: k);
      }
    });

    testWidgets('việc Đàn cơ: cây 0 điểm hiện đỏ; thợ không mở sheet', (
      t,
    ) async {
      await pump(
        t,
        json(),
        perms: worker,
        project: const TaskProject(ownerId: 'u0', kind: 'ap_refurb'),
        extra: [
          workshopPointsProvider.overrideWithValue(
            _Points(value: 0, note: null, canEdit: false),
          ),
        ],
      );
      final row = find.byKey(const Key('task-info-points'));
      final zero = t.widget<Text>(
        find.descendant(of: row, matching: find.text('0 điểm')),
      );
      expect(zero.style?.color, Theme.of(t.element(row)).colorScheme.error);
      expect(
        find.descendant(of: row, matching: find.text('chưa có điểm')),
        findsOneWidget,
      );
      await t.tap(row);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('points-save')), findsNothing);
    });

    testWidgets('thợ: điểm chỉ xem, không mở sheet; không "Gắn cây"', (
      t,
    ) async {
      await pump(t, json(), perms: worker);
      await t.tap(find.byKey(const Key('task-info-points')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('points-save')), findsNothing);
      expect(find.byKey(const Key('task-info-unit')), findsNothing);
    });

    testWidgets('Gắn cây: tìm ≥ 2 ký tự, cây đang ở xưởng mờ, chạm cây → PUT '
        'subject', (t) async {
      await pump(t, json());
      await t.tap(find.byKey(const Key('task-info-unit')));
      await t.pumpAndSettle();
      expect(
        find.text('Gõ ít nhất 2 ký tự để tìm cây đang trong kho.'),
        findsOneWidget,
      );
      await t.enterText(find.byKey(const Key('unit-link-q')), 'U1');
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(api.calls, contains(('units', 'U1')));
      expect(find.text('Đang ở xưởng'), findsOneWidget);
      // Cây đang có việc tân trang: chạm không gửi gì.
      await t.tap(find.text('YAMAHA U1H · 4410047'));
      await t.pumpAndSettle();
      expect(api.calls.where((c) => c.$1 == 'subject'), isEmpty);
      await t.tap(find.text('YAMAHA U1H · 3301174'));
      await t.pumpAndSettle();
      expect(api.calls.last, ('subject', 'k1'));
      expect(find.byKey(const Key('unit-link-q')), findsNothing);
    });

    testWidgets('Gắn cây: 422 unit_id hiện dưới ô tìm, sheet ở lại', (t) async {
      await pump(t, json());
      api.subjectError = const ValidationException(
        'Dữ liệu không hợp lệ.',
        errors: {
          'unit_id': ['Cây này đang có việc tân trang chưa xong.'],
        },
      );
      await t.tap(find.byKey(const Key('task-info-unit')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('unit-link-q')), 'U1');
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      await t.tap(find.text('YAMAHA U1H · 3301174'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('unit-link-error')), findsOneWidget);
      expect(
        find.text('Cây này đang có việc tân trang chưa xong.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('unit-link-q')), findsOneWidget);
    });

    testWidgets('đã gắn cây: "Gỡ cây" gửi unit_id null', (t) async {
      await pump(
        t,
        json(subject: {'type': 'unit', 'id': 'k9', 'role': 'refurbish'}),
      );
      await t.tap(find.byKey(const Key('task-info-unit')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('unit-link-remove')));
      await t.pumpAndSettle();
      expect(api.calls.last, ('subject', null));
    });

    testWidgets('Lặp lại: Hằng tuần, mỗi 2 tuần → PUT recurrence', (t) async {
      await pump(t, json());
      await more(t);
      expect(
        find.descendant(
          of: find.byKey(const Key('more-repeat')),
          matching: find.text('Không lặp'),
        ),
        findsOneWidget,
      );
      await t.tap(find.byKey(const Key('more-repeat')));
      await t.pumpAndSettle();
      await t.tap(find.text('Tuần'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Thêm 1 tuần'));
      await t.pump();
      await t.tap(find.byKey(const Key('repeat-save')));
      await t.pumpAndSettle();
      expect(api.calls.last.$1, 'recurrence');
      expect(api.calls.last.$2, {'freq': 'weekly', 'interval': 2});
      expect(find.text('Mỗi 2 tuần'), findsOneWidget);
    });

    testWidgets('Lặp lại: sửa trên app giữ thứ đã chọn trên web và bỏ lần lỡ '
        '(Bán hàng Đợt 3 — trước đây bị xoá lặng)', (t) async {
      await pump(
        t,
        json(
          recurrence: {
            'freq': 'weekly',
            'interval': 1,
            'weekdays': [4, 1],
            'catch_up': false,
          },
        ),
      );
      await more(t);
      expect(find.text('Thứ 2, Thứ 5 hằng tuần'), findsOneWidget);
      await t.tap(find.byKey(const Key('more-repeat')));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Thêm 1 tuần'));
      await t.pump();
      await t.tap(find.byKey(const Key('repeat-save')));
      await t.pumpAndSettle();
      expect(api.calls.last.$2, {
        'freq': 'weekly',
        'interval': 2,
        'weekdays': [1, 4],
        'catch_up': false,
      });
    });

    testWidgets('Lặp lại: chọn thứ T2 + T6 → PUT weekdays', (t) async {
      await pump(t, json());
      await more(t);
      await t.tap(find.byKey(const Key('more-repeat')));
      await t.pumpAndSettle();
      await t.tap(find.text('Tuần'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('day-5')));
      await t.tap(find.byKey(const ValueKey('day-1')));
      await t.pump();
      await t.tap(find.byKey(const Key('repeat-save')));
      await t.pumpAndSettle();
      expect(api.calls.last.$2, {
        'freq': 'weekly',
        'interval': 1,
        'weekdays': [1, 5],
      });
      expect(find.text('Thứ 2, Thứ 6 hằng tuần'), findsOneWidget);
    });

    testWidgets('Phụ thuộc: tích việc chưa xong → "Lưu · chờ 1 việc" → PUT '
        'depends_on', (t) async {
      await pump(t, json());
      await more(t);
      await t.tap(find.byKey(const Key('more-depends')));
      await t.pumpAndSettle();
      expect(find.text('Không chờ việc nào'), findsOneWidget);
      await t.tap(find.text('Đặt nỉ búa Đức'));
      await t.pump();
      expect(find.text('Đang chờ 1 việc chưa xong'), findsOneWidget);
      await t.tap(find.text('Lưu · chờ 1 việc'));
      await t.pumpAndSettle();
      expect(api.calls.last.$1, 'depends');
      expect(api.calls.last.$2, ['t2']);
      expect(find.text('Chờ 1 việc'), findsOneWidget);
    });

    testWidgets('Trạng thái: người được giao đổi giữa các trạng thái chưa xong '
        '(không có Hoàn thành) → PATCH status', (t) async {
      await pump(
        t,
        json(assignees: const [me]),
        perms: worker,
        project: const TaskProject(ownerId: 'u0', memberIds: [me]),
      );
      await more(t);
      await t.tap(find.byKey(const Key('more-status')));
      await t.pumpAndSettle();
      expect(find.text('Chờ phản hồi'), findsOneWidget);
      expect(find.text('Hoàn thành'), findsNothing);
      await t.tap(find.text('Chờ phản hồi'));
      await t.pumpAndSettle();
      expect(api.calls.last, ('status', 'waiting'));
    });

    testWidgets('Trạng thái: thợ không được giao thì không đổi được', (
      t,
    ) async {
      await pump(t, json(assignees: const ['u1']), perms: worker);
      await more(t);
      await t.tap(find.byKey(const Key('more-status')));
      await t.pumpAndSettle();
      expect(find.text('Chờ phản hồi'), findsNothing);
    });

    testWidgets('"Chuyển sang Vệ sinh" một chạm → PUT section_id', (t) async {
      await pump(t, json());
      expect(find.text('Chuyển sang Vệ sinh'), findsOneWidget);
      await t.tap(find.byKey(const Key('task-next-section')));
      await t.pumpAndSettle();
      expect(api.calls.last, ('section', 's2'));
    });

    testWidgets('theme tối dựng được màn Thông tin thêm', (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      api = _Api(json(), const TaskProject(ownerId: 'u0'));
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            taskRealtimeSignalProvider.overrideWith(_Silent.new),
            tasksApiProvider.overrideWithValue(api),
            planCustomFieldsProvider.overrideWith((ref, id) async => const []),
            taskLabelsProvider.overrideWith((ref) async => const []),
            taskAccessProvider.overrideWithValue(
              TaskAccess.of(const AccessPolicy(manager)),
            ),
          ],
          child: MaterialApp(
            theme: OmniTheme.dark(TargetPlatform.android),
            home: const TaskMoreInfoPage(taskId: 't1'),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text('Trạng thái'), findsOneWidget);
      expect(find.text('Lặp lại'), findsOneWidget);
    });
  });
}

class _Api implements TasksApi {
  _Api(this._json, this._project);

  Map<String, dynamic> _json;
  final TaskProject _project;
  final calls = <(String, Object?)>[];
  AppException? pointsError;
  AppException? subjectError;

  Task _with(Map<String, dynamic> patch) {
    _json = {..._json, ...patch};
    return Task.fromJson(_json);
  }

  @override
  Future<Task> get(String id) async => Task.fromJson(_json);

  @override
  Future<TaskProject> project(String projectId) async => _project;

  @override
  Future<Task> setStatus(String taskId, String status) async {
    calls.add(('status', status));
    return _with({'status': status});
  }

  @override
  Future<Task> setPoints(String taskId, int? points) async {
    calls.add(('points', points));
    if (pointsError case final e?) throw e;
    return _with({'points': points});
  }

  @override
  Future<List<TaskUnitOption>> searchUnits(String q, {int limit = 8}) async {
    calls.add(('units', q));
    return [
      TaskUnitOption.fromJson({
        'id': 'k1',
        'brand': 'YAMAHA',
        'model': 'U1H',
        'serial': '3301174',
        'lot_text': 'NK43827',
      }),
      TaskUnitOption.fromJson({
        'id': 'k2',
        'brand': 'YAMAHA',
        'model': 'U1H',
        'serial': '4410047',
        'work': {'state': 'doing'},
      }),
    ];
  }

  @override
  Future<Task> setSubject(String taskId, String? unitId) async {
    calls.add(('subject', unitId));
    if (subjectError case final e?) throw e;
    return _with({
      'subject': unitId == null
          ? null
          : {'type': 'unit', 'id': unitId, 'role': 'refurbish'},
    });
  }

  @override
  Future<Task> setRecurrence(String taskId, TaskRecurrence? recurrence) async {
    calls.add(('recurrence', recurrence?.toJson()));
    return _with({'recurrence': recurrence?.toJson()});
  }

  @override
  Future<Paged<Task>> list({
    required String projectId,
    String? search,
    TaskArchiveScope archived = TaskArchiveScope.active,
    int page = 1,
    int perPage = 100,
  }) async => Paged(
    items: [
      Task.fromJson({'id': 't1', 'title': 'KAWAI KU-2 · 1873320'}),
      Task.fromJson({'id': 't2', 'title': 'Đặt nỉ búa Đức', 'status': 'doing'}),
      Task.fromJson({
        'id': 't3',
        'title': 'Chụp ảnh tình trạng',
        'status': 'done',
      }),
    ],
    pagination: const ApiPagination.empty(),
  );

  @override
  Future<Task> setDependsOn(String taskId, List<String> ids) async {
    calls.add(('depends', ids));
    return _with({'depends_on': ids});
  }

  @override
  Future<Task> moveToSection(String taskId, String? sectionId) async {
    calls.add(('section', sectionId));
    return _with({'section_id': sectionId});
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Silent extends TaskRealtimeSignal {
  @override
  int build() => 0;
}

/// Điểm cây giả của bảng Đàn cơ (cổng [WorkshopPointsPort]).
class _Points implements WorkshopPointsPort {
  _Points({
    this.value = 20,
    this.note = 'theo loại Upright',
    this.canEdit = true,
  });

  final int value;
  final String? note;
  final bool canEdit;
  var refreshed = 0;

  @override
  WorkshopPoints? watch(WidgetRef ref, String taskId) => WorkshopPoints(
    value: value,
    own: false,
    preset: value,
    presetLabel: 'Theo loại Upright',
    note: note,
    canEdit: canEdit,
  );

  @override
  void refresh(WidgetRef ref) => refreshed++;
}
