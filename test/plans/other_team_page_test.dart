import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/nav/shell_tab_routes.dart';
import 'package:omni_app/modules/plans/presentation/widgets/other_team_page.dart';

/// Mở bảng của đội khác (duyệt 23/12/2026): báo rõ, chỉ về bảng của mình.
void main() {
  Future<void> pump(WidgetTester tester, bool? hasOwn) => tester.pumpWidget(
    MaterialApp.router(
      routerConfig: GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => OtherTeamPage(
              title: 'Đàn cơ',
              ownRoute: 'plans.electric',
              ownName: 'Đàn điện',
              hasOwn: hasOwn,
            ),
          ),
          GoRoute(
            path: '/a/work/electric',
            name: appTabCloneName('plans.electric'),
            builder: (_, _) => const Text('bảng Đàn điện trong khung'),
          ),
        ],
      ),
    ),
  );

  testWidgets('có bảng của mình: nút mở bảng đó trong khung', (tester) async {
    await pump(tester, true);
    expect(find.text('Bảng của đội khác'), findsOneWidget);
    expect(find.text('Bạn đang ở đội Đàn điện.'), findsOneWidget);
    await tester.tap(find.text('Mở Đàn điện'));
    await tester.pumpAndSettle();
    expect(find.text('bảng Đàn điện trong khung'), findsOneWidget);
  });

  testWidgets('chưa vào đội nào: không mời mở bảng khác', (tester) async {
    await pump(tester, false);
    expect(find.text('Bạn chưa được xếp vào đội này.'), findsOneWidget);
    expect(find.text('Mở Đàn điện'), findsNothing);
  });

  testWidgets('đang hỏi máy chủ: chưa nói gì về đội', (tester) async {
    await pump(tester, null);
    expect(find.text('Bảng của đội khác'), findsOneWidget);
    expect(find.textContaining('Bạn'), findsNothing);
  });

  test('chỉ 403 không kèm quyền còn thiếu mới là bảng đội khác', () {
    expect(isOtherTeamError(const ForbiddenException('x')), isTrue);
    expect(
      isOtherTeamError(
        const ForbiddenException('x', requiredPermissions: ['tasks.read']),
      ),
      isFalse,
    );
    expect(isOtherTeamError(const NotFoundException('x')), isFalse);
  });
}
