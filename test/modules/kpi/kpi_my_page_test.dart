import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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

    await t.scrollUntilVisible(find.text('Hạng 2/4'), 200);
    expect(find.text('Bạn'), findsOneWidget);
    expect(find.text('Thành viên'), findsNWidgets(3));
    // Ẩn tên người khác (quyết định K0 §8).
    expect(find.text('Trần Minh Anh'), findsNothing);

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
    await t.tap(find.text('Đội đàn điện'));
    await settle(t);

    expect(t.takeException(), isNull);
    expect(rich('43 / 50 cây'), findsOneWidget);
  });

  testWidgets('kỳ đã chốt: "Đã chốt", thưởng đã chốt, không mốc kế', (t) async {
    phone(t);
    await t.pumpWidget(kpiApp(home: KpiMyPage(initialPeriod: prevMonth)));
    await settle(t);

    expect(t.takeException(), isNull);
    expect(find.text('Đã chốt'), findsOneWidget);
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

  testWidgets('nhân viên (chỉ kpi.self): không có "Đội bạn quản lý"', (
    t,
  ) async {
    phone(t);
    await t.pumpWidget(
      kpiApp(home: const KpiMyPage(), perms: const {'kpi.self'}),
    );
    await settle(t);

    await t.drag(find.byType(ListView), const Offset(0, -2000));
    await settle(t, frames: 3);
    expect(find.byKey(const ValueKey('kpi-team-team-dan-dien')), findsNothing);
    expect(find.text('Đội đàn điện'), findsNothing);
    // Không đọc được bảng kỳ → không có hạng (không lộ số người khác).
    expect(find.textContaining('Hạng '), findsNothing);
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
