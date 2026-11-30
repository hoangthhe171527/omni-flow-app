import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/demo/demo_backend.dart';
import 'package:omni_app/modules/kpi/domain/kpi_format.dart';
import 'package:omni_app/modules/kpi/presentation/kpi_my_page.dart';

import 'kpi_harness.dart';

/// Màn "KPI của tôi" (artifact K0 màn 1 + các trạng thái) trên máy chủ demo.
void main() {
  setUpAll(kpiInit);

  testWidgets('đủ khối: vòng 97%, thưởng tạm tính, mục tiêu, hạng ẩn danh', (
    t,
  ) async {
    phone(t);
    await t.pumpWidget(kpiApp(home: const KpiMyPage()));
    await settle(t);

    expect(t.takeException(), isNull);
    expect(find.text('Tạm tính'), findsWidgets);
    expect(find.text(KpiFormat.monthLabel(thisMonth)), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Hoàn thành 97%')), findsOneWidget);
    final hero = t.widget<Text>(find.byKey(const ValueKey('kpi-hero-amount')));
    expect(hero.textSpan!.toPlainText(), '6.500.000đ');
    expect(find.text('Mốc 95%'), findsOneWidget);
    expect(find.text('Thêm 3% lên mốc 100%'), findsOneWidget);
    expect(find.text('8.000.000đ'), findsOneWidget);
    expect(rich('Doanh thu'), findsWidgets);
    expect(find.text('109%'), findsOneWidget);
    expect(find.text('412.500.000đ'), findsOneWidget);
    expect(find.text('/ 450.000.000đ'), findsOneWidget);

    // Hạng từ `/kpi/my` → `rank` (API #161): bảng ẩn danh, "Bạn" nổi bật.
    await t.scrollUntilVisible(find.text('Hạng 2/4'), 200);
    expect(find.text('Bạn'), findsOneWidget);
    expect(find.text('Thành viên'), findsNWidgets(3));
    expect(find.byKey(const ValueKey('kpi-rank-me')), findsOneWidget);
    // Ẩn tên người khác (quyết định K0 §8).
    expect(find.text('Trần Minh Anh'), findsNothing);

    // Đội thứ hai (`teams`) chưa giao chỉ tiêu: một dòng "Chưa giao".
    await t.scrollUntilVisible(find.text('Đội Chăm sóc khách'), 200);
    expect(
      find.byKey(const ValueKey('kpi-team-noplan-team-cskh')),
      findsOneWidget,
    );

    await t.scrollUntilVisible(find.text('Đội đàn điện'), 200);
    expect(
      find.byKey(const ValueKey('kpi-team-team-dan-dien')),
      findsOneWidget,
    );
  });

  testWidgets('chạm mục tiêu mở Bằng chứng của đúng chỉ số', (t) async {
    phone(t);
    await t.pumpWidget(kpiApp(initial: '/kpi'));
    await settle(t);

    await t.tap(find.text('109%'));
    await settle(t);

    expect(t.takeException(), isNull);
    expect(find.text('Lợi nhuận'), findsWidgets);
    expect(find.text('Đã tính · 2 dòng'), findsOneWidget);
  });

  testWidgets('chạm đội ở "Đội bạn quản lý" mở Trưởng đội', (t) async {
    phone(t);
    await t.pumpWidget(kpiApp(initial: '/kpi'));
    await settle(t);

    await t.scrollUntilVisible(find.text('Đội đàn điện'), 200);
    await t.ensureVisible(find.text('Đội đàn điện'));
    await settle(t, frames: 3);
    await t.tap(find.text('Đội đàn điện'));
    await settle(t);

    expect(t.takeException(), isNull);
    expect(rich('43 / 50 cây'), findsOneWidget);
  });

  testWidgets('kỳ đã chốt: "Đã chốt dd/mm", thưởng đã chốt, không mốc kế', (
    t,
  ) async {
    phone(t);
    await t.pumpWidget(kpiApp(home: KpiMyPage(initialPeriod: prevMonth)));
    await settle(t);

    expect(t.takeException(), isNull);
    // Ngày chốt từ `closed_at` (demo chốt ngày 1 tháng này).
    final day = KpiFormat.dayMonth(DateTime.parse('$thisMonth-01T01:00:00Z'));
    expect(find.text('Đã chốt $day'), findsOneWidget);
    expect(find.text('Thưởng đã chốt'), findsOneWidget);
    final hero = t.widget<Text>(find.byKey(const ValueKey('kpi-hero-amount')));
    expect(hero.textSpan!.toPlainText(), '5.000.000đ');
    expect(find.textContaining('Thêm '), findsNothing);
  });

  testWidgets('chưa có chỉ tiêu: một câu + xem tháng trước', (t) async {
    phone(t);
    final old = KpiFormat.shift(thisMonth, -3);
    await t.pumpWidget(kpiApp(home: KpiMyPage(initialPeriod: old)));
    await settle(t);

    expect(find.text('Chưa giao'), findsOneWidget);
    expect(find.textContaining('chưa có chỉ tiêu'), findsOneWidget);
    final prev = KpiFormat.shift(old, -1);
    await t.tap(find.text('Xem ${KpiFormat.monthWord(prev)}'));
    await settle(t);
    expect(find.text(KpiFormat.monthLabel(prev)), findsOneWidget);
  });

  testWidgets('lỗi mạng: "Không tải được KPI" + Thử lại', (t) async {
    phone(t);
    await t.pumpWidget(
      kpiApp(
        home: const KpiMyPage(),
        routes: kpiRoutes(fail: {'/kpi/my': status(500)}),
      ),
    );
    await settle(t);

    expect(find.text('Không tải được KPI'), findsOneWidget);
    expect(find.text('Thử lại'), findsOneWidget);
  });

  testWidgets('403 → không quyền (không nút thử lại)', (t) async {
    phone(t);
    await t.pumpWidget(
      kpiApp(
        home: const KpiMyPage(),
        routes: kpiRoutes(fail: {'/kpi/my': status(403)}),
      ),
    );
    await settle(t);

    expect(find.text('Bạn chưa có quyền xem KPI'), findsOneWidget);
    expect(find.text('Thử lại'), findsNothing);
  });

  testWidgets('cờ kpi tắt → không quyền, không gọi mạng', (t) async {
    phone(t);
    await t.pumpWidget(kpiApp(home: const KpiMyPage(), kpiOn: false));
    await settle(t);

    expect(find.byKey(const ValueKey('kpi-denied')), findsOneWidget);
  });

  testWidgets('nhân viên (chỉ kpi.self): không "Đội bạn quản lý", có hạng', (
    t,
  ) async {
    phone(t);
    await t.pumpWidget(
      kpiApp(home: const KpiMyPage(), perms: const {'kpi.self'}),
    );
    await settle(t);

    await t.scrollUntilVisible(find.text('Hạng 2/4'), 200);
    // Hạng đến từ `/kpi/my` (không cần kpi.read), vẫn ẩn danh.
    expect(find.text('Bạn'), findsOneWidget);
    expect(find.text('Trần Minh Anh'), findsNothing);

    await t.drag(find.byType(ListView), const Offset(0, -2000));
    await settle(t, frames: 3);
    expect(find.byKey(const ValueKey('kpi-team-team-dan-dien')), findsNothing);
    expect(find.text('Đội đàn điện'), findsNothing);
  });

  const goal = [
    {
      'metric': 'sales.revenue',
      'target': 100,
      'weight': 100,
      'value': 80,
      'pct': 80,
    },
  ];

  /// `/kpi/my` dựng tay: một chỉ tiêu cá nhân + một chỉ tiêu đội với [rank].
  DemoRoutes myWith(Object? rank) => kpiRoutes(
    fail: {
      '/kpi/my': ok({
        'period': thisMonth,
        'teams': [
          {'id': 't1', 'name': 'Đội Kho'},
        ],
        'items': [
          {
            'plan_id': 'p-me',
            'subject': {'type': 'person', 'id': 'me', 'name': 'Tôi'},
            'closed': false,
            'closed_at': null,
            'goals': goal,
            'score': 80,
            'rank': null,
            'reward': {'enabled': false},
            'pool': 0,
            'mine': null,
          },
          {
            'plan_id': 'p-t1',
            'subject': {'type': 'team', 'id': 't1', 'name': 'Đội Kho'},
            'closed': false,
            'closed_at': null,
            'goals': goal,
            'score': 70,
            'rank': rank,
            'reward': {'enabled': false},
            'pool': 0,
            'mine': null,
          },
        ],
      }),
    },
  );

  testWidgets('rank null (chỉ số đo theo đội) → không có khối hạng', (t) async {
    phone(t);
    await t.pumpWidget(kpiApp(home: const KpiMyPage(), routes: myWith(null)));
    await settle(t);
    await t.drag(find.byType(ListView), const Offset(0, -2000));
    await settle(t, frames: 3);

    expect(t.takeException(), isNull);
    expect(find.byKey(const ValueKey('kpi-team-section-p-t1')), findsOneWidget);
    expect(find.byKey(const ValueKey('kpi-rank-board')), findsNothing);
    expect(find.textContaining('Hạng '), findsNothing);
    // Đội có chỉ tiêu thì không lặp dòng "Chưa giao".
    expect(find.byKey(const ValueKey('kpi-team-noplan-t1')), findsNothing);
  });

  testWidgets('chỉ tiêu bật rank_names: hiện tên, bằng điểm cùng hạng', (
    t,
  ) async {
    phone(t);
    await t.pumpWidget(
      kpiApp(
        home: const KpiMyPage(),
        routes: myWith({
          'position': 1,
          'size': 3,
          'board': [
            {'position': 1, 'score': 90, 'me': false, 'name': 'Trần Minh Anh'},
            {'position': 1, 'score': 90, 'me': true, 'name': 'Tôi'},
            {'position': 3, 'score': 40, 'me': false, 'name': 'Lê Văn C'},
          ],
        }),
      ),
    );
    await settle(t);
    await t.drag(find.byType(ListView), const Offset(0, -2000));
    await settle(t, frames: 3);

    expect(t.takeException(), isNull);
    expect(find.text('Hạng 1/3'), findsOneWidget);
    expect(find.text('Trần Minh Anh'), findsOneWidget);
    expect(find.text('Bạn'), findsOneWidget);
    expect(find.text('Tôi'), findsNothing);
    expect(find.text('Lê Văn C'), findsOneWidget);
    // Bằng điểm cùng hạng: hai hàng hạng 1, hàng sau là hạng 3 (không 2).
    final positions = t
        .widgetList<Semantics>(find.byType(Semantics))
        .map((s) => s.properties.label ?? '')
        .where((l) => l.startsWith('Hạng '))
        .map((l) => l.split(',').first)
        .toList();
    expect(positions, ['Hạng 1', 'Hạng 1', 'Hạng 3']);
  });

  for (final dark in [true, false]) {
    testWidgets('chữ 1.3× ở 390 không tràn (${dark ? 'tối' : 'sáng'})', (
      t,
    ) async {
      phone(t);
      await t.pumpWidget(
        kpiApp(home: const KpiMyPage(), dark: dark, textScale: 1.3),
      );
      await settle(t);
      expect(t.takeException(), isNull);
      await t.drag(find.byType(ListView), const Offset(0, -2000));
      await settle(t, frames: 3);
      expect(t.takeException(), isNull);
    });
  }
}
