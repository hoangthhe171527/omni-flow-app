import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/kpi/presentation/kpi_evidence_page.dart';

import 'kpi_harness.dart';

/// Màn "Bằng chứng" (artifact K0 màn 2).
void main() {
  setUpAll(kpiInit);

  String plan() => 'kpi-me-$thisMonth';

  testWidgets('đã tính 14 dòng, còn thiếu, lọc dòng đảo', (t) async {
    phone(t);
    await t.pumpWidget(
      kpiApp(
        home: KpiEvidencePage(planId: plan(), metric: 'sales.revenue'),
      ),
    );
    await settle(t);

    expect(t.takeException(), isNull);
    expect(find.text('Doanh thu'), findsOneWidget);
    expect(find.text('Đã tính · 14 dòng'), findsOneWidget);
    expect(find.text('92%'), findsOneWidget);
    expect(find.text('Còn thiếu'), findsOneWidget);
    expect(rich('37.500.000'), findsOneWidget);
    expect(find.text('DH-1187 · thu đợt 2'), findsOneWidget);

    await t.tap(find.text('Đảo').first);
    await settle(t, frames: 3);
    expect(find.text('DH-1162 · đơn huỷ'), findsOneWidget);
    expect(find.text('DH-1187 · thu đợt 2'), findsNothing);
    expect(rich('−8.900.000'), findsWidgets);
  });

  testWidgets('chỉ kpi.self: mở được bằng chứng của chỉ tiêu của mình', (
    t,
  ) async {
    // API #161: chủ chỉ tiêu đọc `/entries` bằng kpi.self — không còn 403.
    phone(t);
    await t.pumpWidget(
      kpiApp(
        home: KpiEvidencePage(planId: plan(), metric: 'sales.revenue'),
        perms: const {'kpi.self'},
      ),
    );
    await settle(t);

    expect(t.takeException(), isNull);
    expect(find.text('Đã tính · 14 dòng'), findsOneWidget);
    expect(find.byKey(const ValueKey('kpi-denied')), findsNothing);
  });

  testWidgets('403 thật (chỉ tiêu người khác) → không quyền', (t) async {
    phone(t);
    await t.pumpWidget(
      kpiApp(
        home: KpiEvidencePage(planId: plan(), metric: 'sales.revenue'),
        routes: kpiRoutes(fail: {'/kpi/plans/${plan()}/entries': status(403)}),
      ),
    );
    await settle(t);

    expect(find.text('Bạn chưa có quyền xem bằng chứng'), findsOneWidget);
  });

  testWidgets('lỗi tải → Thử lại', (t) async {
    phone(t);
    await t.pumpWidget(
      kpiApp(
        home: KpiEvidencePage(planId: plan(), metric: 'sales.revenue'),
        routes: kpiRoutes(fail: {'/kpi/plans/${plan()}': status(500)}),
      ),
    );
    await settle(t);

    expect(find.text('Không tải được bằng chứng'), findsOneWidget);
    expect(find.text('Thử lại'), findsOneWidget);
  });

  testWidgets('chữ 1.3× ở 390 không tràn', (t) async {
    phone(t);
    await t.pumpWidget(
      kpiApp(
        home: KpiEvidencePage(planId: plan(), metric: 'sales.revenue'),
        textScale: 1.3,
      ),
    );
    await settle(t);
    expect(t.takeException(), isNull);
    await t.drag(find.byType(ListView), const Offset(0, -3000));
    await settle(t, frames: 3);
    expect(t.takeException(), isNull);
  });
}
