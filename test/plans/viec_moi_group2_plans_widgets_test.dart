import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/design/theme/omni_theme.dart';

import 'package:omni_app/modules/plans/application/plans_providers.dart';
import 'package:omni_app/modules/plans/data/plans_api.dart';
import 'package:omni_app/modules/plans/domain/plan.dart';
import 'package:omni_app/modules/plans/domain/team.dart';
import 'package:omni_app/modules/plans/presentation/teams_page.dart';
import 'package:omni_app/modules/plans/routes.dart';
import 'package:omni_app/modules/settings/application/appearance_providers.dart';
import 'package:omni_app/modules/tasks/application/tasks_providers.dart';
import 'package:omni_app/modules/tasks/domain/task_permissions.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/api_capabilities.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

import '../support/fixed_background.dart';

/// Nhóm 2 phía kế hoạch (Task 10), cặp đôi "thiếu khoá → không có nút /
/// có khoá → có nút và gửi đúng":
///  * sao Yêu thích trên dòng kế hoạch và mục "Yêu thích" đầu tab Việc.
///  ("Chuyển chủ kế hoạch" rời ⋯ bảng theo artifact viec-bang-menu — VIEC-6
///  đưa vào ⋯ Dự án.)
void main() {
  const worker = {'tasks.read', 'tasks.write'};

  Plan plan(String name, {bool? favorite, int total = 6, int done = 2}) =>
      Plan.fromJson({
        'id': 'id-$name',
        'name': name,
        'stats': {'total': total, 'done': done, 'overdue': 0},
        'is_favorite': ?favorite,
      });

  group('tab Việc — Yêu thích', () {
    late _FavoriteApi api;

    Future<void> pump(
      WidgetTester t,
      List<TeamWithPlans> groups, {
      bool fail = false,
      bool caps = true,
    }) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      api = _FavoriteApi(fail: fail);
      final policy = AccessPolicy(worker);
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const TeamsPage()),
          GoRoute(
            path: '/plans/:id',
            name: PlanRoutes.board,
            builder: (_, _) => const Scaffold(body: Text('trang bang')),
          ),
        ],
      );
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            backgroundProvider.overrideWith(FixedBackground.new),
            plansApiProvider.overrideWithValue(api),
            teamsWithPlansProvider.overrideWith((ref) async => groups),
            taskAccessProvider.overrideWithValue(TaskAccess.of(policy)),
            accessProvider.overrideWithValue(policy),
            sessionProvider.overrideWithValue(
              Session(
                status: SessionStatus.authenticated,
                apiCapabilities: {if (caps) ApiCapability.projectFavorite},
              ),
            ),
          ],
          child: MaterialApp.router(
            theme: OmniTheme.light(TargetPlatform.android),
            routerConfig: router,
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    TeamWithPlans team(List<Plan> plans) => TeamWithPlans(
      team: const Team(id: 't1', name: 'Tổ kỹ thuật'),
      plans: plans,
    );

    Future<void> openTeam(WidgetTester t) async {
      final header = find.ancestor(
        of: find.text('Tổ kỹ thuật'),
        matching: find.byType(InkWell),
      );
      await t.tap(header.first);
      await t.pumpAndSettle();
    }

    Future<void> openFavorites(WidgetTester t) async {
      await t.tap(find.byKey(const Key('favorites-header')));
      await t.pumpAndSettle();
    }

    testWidgets('API cũ (không is_favorite): không sao, không mục Yêu thích', (
      t,
    ) async {
      await pump(t, [
        team([plan('Bảo hành'), plan('Sửa tại nhà')]),
      ], caps: false);
      await openTeam(t);
      expect(find.bySemanticsLabel('Thêm vào yêu thích'), findsNothing);
      expect(find.bySemanticsLabel('Bỏ khỏi yêu thích'), findsNothing);
      expect(find.text('Yêu thích'), findsNothing);
      // Chỉ hai kế hoạch có mũi tên; tab Việc không còn lặp Dòng việc.
      expect(find.byIcon(LucideIcons.chevronRight), findsNWidgets(2));
    });

    testWidgets('API lùi bản: JSON còn is_favorite nhưng phiên không khai '
        'projects.favorite → không sao, không mục Yêu thích', (t) async {
      await pump(t, [
        team([plan('Bảo hành', favorite: true), plan('Sửa', favorite: false)]),
      ], caps: false);
      await openTeam(t);
      expect(find.bySemanticsLabel('Thêm vào yêu thích'), findsNothing);
      expect(find.bySemanticsLabel('Bỏ khỏi yêu thích'), findsNothing);
      expect(find.text('Yêu thích'), findsNothing);
    });

    testWidgets('API mới: sao trên mỗi dòng; mục Yêu thích có số, "Team · N '
        'việc", ›', (t) async {
      await pump(t, [
        team([plan('Bảo hành', favorite: true), plan('Sửa', favorite: false)]),
      ]);
      await openFavorites(t);
      await openTeam(t);
      expect(find.bySemanticsLabel('Bỏ khỏi yêu thích'), findsOneWidget);
      expect(find.bySemanticsLabel('Thêm vào yêu thích'), findsOneWidget);
      expect(find.text('Yêu thích'), findsOneWidget);
      expect(find.text('Tổ kỹ thuật · 4 việc'), findsOneWidget);
      // Sao bật màu `star` 19, sao tắt viền `faint`.
      final on = t.widget<Icon>(find.byIcon(Icons.star_rounded).last);
      expect(on.size, 19);
      expect(on.color, const Color(0xFFC46A00));
      // Sao tắt là Lucide viền (cùng glyph với sao đầu mục Yêu thích) → tìm
      // theo màu `faint` thay vì đòi đúng một icon.
      final off = t
          .widgetList<Icon>(find.byIcon(LucideIcons.star))
          .where((i) => i.color == const Color(0xFF7A8699));
      expect(off, hasLength(1));
      // Vùng chạm 44.
      expect(
        t.getSize(find.byKey(const Key('plan-favorite-id-Sửa'))),
        const Size(44, 44),
      );
    });

    testWidgets('bấm sao: POST favorite, mục Yêu thích hiện ngay; bấm lại '
        'DELETE', (t) async {
      await pump(t, [
        team([plan('Sửa', favorite: false)]),
      ]);
      await openTeam(t);
      expect(find.text('Yêu thích'), findsNothing);
      await t.tap(find.byKey(const Key('plan-favorite-id-Sửa')));
      await t.pumpAndSettle();
      expect(api.calls, [('id-Sửa', true)]);
      expect(find.text('Yêu thích'), findsOneWidget);
      expect(find.bySemanticsLabel('Bỏ khỏi yêu thích'), findsOneWidget);

      await t.tap(find.byKey(const Key('plan-favorite-id-Sửa')));
      await t.pumpAndSettle();
      expect(api.calls.last, ('id-Sửa', false));
      expect(find.text('Yêu thích'), findsNothing);
    });

    testWidgets('bấm sao lần hai khi lượt đầu còn bay: bỏ qua, chỉ MỘT lượt '
        'gửi', (t) async {
      await pump(t, [
        team([plan('Sửa', favorite: false)]),
      ]);
      await openTeam(t);
      api.gate = Completer<void>();
      await t.tap(find.byKey(const Key('plan-favorite-id-Sửa')));
      await t.pump();
      await t.tap(find.byKey(const Key('plan-favorite-id-Sửa')));
      await t.pump();
      api.gate!.complete();
      await t.pumpAndSettle();
      expect(api.calls, [('id-Sửa', true)]);
      expect(find.bySemanticsLabel('Bỏ khỏi yêu thích'), findsOneWidget);
    });

    testWidgets('lỗi: hoàn tác sao và báo', (t) async {
      await pump(t, [
        team([plan('Sửa', favorite: false)]),
      ], fail: true);
      await openTeam(t);
      await t.tap(find.byKey(const Key('plan-favorite-id-Sửa')));
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel('Thêm vào yêu thích'), findsOneWidget);
      expect(find.text('Yêu thích'), findsNothing);
      expect(find.text('Không có quyền.'), findsOneWidget);
    });

    testWidgets('gập mục Yêu thích; tìm cũng lọc mục này', (t) async {
      await pump(t, [
        team([
          plan('Bảo hành', favorite: true),
          plan('Sự kiện', favorite: true),
        ]),
      ]);
      expect(find.byKey(const ValueKey('favorite-id-Bảo hành')), findsNothing);
      await openFavorites(t);
      expect(find.byKey(const ValueKey('favorite-id-Bảo hành')), findsOne);
      await openFavorites(t);
      expect(find.byKey(const ValueKey('favorite-id-Bảo hành')), findsNothing);

      await t.enterText(find.byType(TextField), 'su kien');
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('favorite-id-Sự kiện')), findsOne);
      expect(find.byKey(const ValueKey('favorite-id-Bảo hành')), findsNothing);
    });
  });
}

class _FavoriteApi implements PlansApi {
  _FavoriteApi({this.fail = false});

  final bool fail;
  final calls = <(String, bool)>[];

  /// Giữ lượt ghi lại tới khi test cho về.
  Completer<void>? gate;

  @override
  Future<bool> setFavorite(String planId, bool favorite) async {
    calls.add((planId, favorite));
    await gate?.future;
    if (fail) throw const ForbiddenException('Không có quyền.');
    return favorite;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
