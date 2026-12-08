import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:omni_app/core/domain/industry_vocabulary.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/plans/application/ep_refurb_providers.dart';
import 'package:omni_app/modules/plans/application/plans_providers.dart';
import 'package:omni_app/modules/plans/application/work_services_providers.dart';
import 'package:omni_app/modules/plans/presentation/acoustic_page.dart';
import 'package:omni_app/modules/plans/presentation/ep_refurb_page.dart';
import 'package:omni_app/modules/plans/presentation/loose_tasks_page.dart';
import 'package:omni_app/modules/plans/presentation/widgets/no_workflow_page.dart';

/// Mở thẳng route Đàn cơ / Đàn điện / Việc lẻ khi gói ngành không có quy
/// trình đó → cùng một màn "Gói ngành không có quy trình này" (như Đàn cơ).
const _title = 'Gói ngành không có quy trình này';

void _useWorkflows(List<Map<String, Object?>> workflows) =>
    Vocab.current = IndustryVocabulary.fromJson({
      'pack': 'chung',
      'catalogs': {'workflows': workflows},
    });

const _loose = {
  'key': 'loose_tasks',
  'flow': 'loose',
  'name': 'Việc lẻ',
  'sections': ['Nội bộ'],
};

const _checklist = {
  'key': 'xu_ly',
  'flow': 'checklist',
  'name': 'Xử lý hàng',
  'sections': ['Đang xử lý', 'Đã duyệt'],
};

Future<void> _pump(
  WidgetTester tester,
  Widget page, {
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    routes: [GoRoute(path: '/', builder: (_, _) => page)],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp.router(
        theme: OmniTheme.light(TargetPlatform.iOS),
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  tearDown(Vocab.reset);

  test('isNoWorkflowError: chỉ 404 có envelope', () {
    expect(isNoWorkflowError(const NotFoundException('x')), isTrue);
    expect(
      isNoWorkflowError(const NotFoundException('x', routeMissing: true)),
      isFalse,
    );
    expect(isNoWorkflowError(Exception('x')), isFalse);
    expect(isNoWorkflowError(null), isFalse);
  });

  group('gói khai workflows nhưng thiếu quy trình: không gọi API', () {
    testWidgets('Đàn điện', (tester) async {
      _useWorkflows(const [_loose]);
      await _pump(tester, const EpRefurbPage());
      expect(find.byKey(const ValueKey('ep-no-workflow')), findsOneWidget);
      expect(find.text(_title), findsOneWidget);
    });

    testWidgets('Việc lẻ', (tester) async {
      _useWorkflows(const [_checklist]);
      await _pump(tester, const LooseTasksPage());
      expect(find.byKey(const ValueKey('loose-no-workflow')), findsOneWidget);
      expect(find.text(_title), findsOneWidget);
    });

    testWidgets('Đàn cơ: tiêu đề trung tính', (tester) async {
      _useWorkflows(const [_checklist, _loose]);
      await _pump(tester, const AcousticBoardPage());
      expect(
        find.byKey(const ValueKey('acoustic-no-workflow')),
        findsOneWidget,
      );
      expect(find.text('Bảng việc'), findsWidgets);
      expect(find.text('Đàn cơ'), findsNothing);
    });
  });

  group('API cũ (piano) trả 404 RFC 9457', () {
    testWidgets('Đàn điện', (tester) async {
      await _pump(
        tester,
        const EpRefurbPage(),
        overrides: [
          epListProvider.overrideWith(
            (ref, done) => Future.error(const NotFoundException('Không có')),
          ),
        ],
      );
      expect(find.byKey(const ValueKey('ep-no-workflow')), findsOneWidget);
      expect(find.text('Đàn điện'), findsWidgets);
    });

    testWidgets('Việc lẻ', (tester) async {
      await _pump(
        tester,
        const LooseTasksPage(),
        overrides: [
          loosePlanIdProvider.overrideWith(
            (ref) => Future.error(const NotFoundException('Không có')),
          ),
        ],
      );
      expect(find.byKey(const ValueKey('loose-no-workflow')), findsOneWidget);
    });

    testWidgets('Đàn cơ giữ chữ cũ', (tester) async {
      await _pump(
        tester,
        const AcousticBoardPage(),
        overrides: [
          acousticPlanIdProvider.overrideWith(
            (ref) => Future.error(const NotFoundException('Không có')),
          ),
        ],
      );
      expect(
        find.byKey(const ValueKey('acoustic-no-workflow')),
        findsOneWidget,
      );
      expect(find.text('Đàn cơ'), findsWidgets);
    });
  });
}
