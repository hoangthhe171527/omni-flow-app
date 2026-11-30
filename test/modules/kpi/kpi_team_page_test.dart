import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/kpi/presentation/kpi_team_page.dart';

import 'kpi_harness.dart';

/// Màn "Trưởng đội" + sheet "Ghi thưởng / phạt" (artifact K0 màn 3, 4).
void main() {
  setUpAll(kpiInit);

  const team = 'team-dan-dien';
  const record = ValueKey('kpi-record');

  testWidgets('đội: thang mốc, quỹ đã trừ phạt, thành viên, phạt tháng', (
    t,
  ) async {
    phone(t);
    await t.pumpWidget(kpiApp(home: const KpiTeamPage(teamId: team)));
    await settle(t);

    expect(t.takeException(), isNull);
    expect(find.text('Đội đàn điện'), findsOneWidget);
    // "4 người" là dòng phụ của thanh trên — chỉ hiện khi màn được đẩy lên.
    expect(rich('43 / 50 cây'), findsOneWidget);
    expect(find.text('Quỹ đội · đã trừ phạt'), findsOneWidget);
    expect(find.text('Thêm 7 cây tới mốc 50'), findsOneWidget);
    expect(rich('+2.100.000'), findsOneWidget);
    expect(find.text('Lê Hoàng Nam'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Khách báo lỗi'), 200);
    expect(rich('−300.000'), findsWidgets);
    // Một nút chính ghim đáy.
    expect(find.byKey(record), findsOneWidget);
  });

  testWidgets('ghi phạt có hiệu lực ngay, Hoàn tác trả lại như cũ', (t) async {
    phone(t);
    await t.pumpWidget(kpiApp(home: const KpiTeamPage(teamId: team)));
    await settle(t);
    expect(rich('5.600.000'), findsWidgets);

    await t.tap(find.byKey(record));
    await settle(t, frames: 6);
    expect(find.text('Ghi thưởng / phạt'), findsWidgets);
    expect(find.text('Theo danh mục · chạm để sửa'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('kpi-kind-rework')));
    await t.pump();
    expect(find.text('Ghi phạt · −200.000đ'), findsOneWidget);
    await t.enterText(
      find.byKey(const ValueKey('kpi-adjust-note')),
      'Làm lại phím',
    );
    await t.tap(find.byKey(const ValueKey('kpi-adjust-submit')));
    await settle(t);

    expect(t.takeException(), isNull);
    expect(find.text('Đã ghi phạt −200.000đ'), findsOneWidget);
    // Quỹ trừ ngay: 5.600.000 − 200.000.
    expect(rich('5.400.000'), findsWidgets);

    await t.tap(find.text('Hoàn tác'));
    await settle(t);
    expect(find.text('Đã hoàn tác'), findsOneWidget);
    expect(rich('5.600.000'), findsWidgets);
    expect(rich('5.400.000'), findsNothing);
  });

  testWidgets('kỳ đã chốt chỉ đọc: nhãn khoá, không nút ghi', (t) async {
    phone(t);
    await t.pumpWidget(
      kpiApp(
        home: KpiTeamPage(teamId: team, initialPeriod: prevMonth),
      ),
    );
    await settle(t);

    expect(find.textContaining('Đã chốt'), findsOneWidget);
    expect(find.byKey(record), findsNothing);
  });

  testWidgets('chỉ kpi.read (không manage): xem được, không nút ghi', (
    t,
  ) async {
    phone(t);
    await t.pumpWidget(
      kpiApp(
        home: const KpiTeamPage(teamId: team),
        perms: const {'kpi.self', 'kpi.read'},
      ),
    );
    await settle(t);

    expect(rich('43 / 50 cây'), findsOneWidget);
    expect(find.byKey(record), findsNothing);
  });

  testWidgets('không kpi.read → không quyền', (t) async {
    phone(t);
    await t.pumpWidget(
      kpiApp(
        home: const KpiTeamPage(teamId: team),
        perms: const {'kpi.self'},
      ),
    );
    await settle(t);

    expect(find.text('Bạn chưa có quyền xem KPI đội'), findsOneWidget);
    expect(find.byKey(record), findsNothing);
  });

  testWidgets('đội chưa có chỉ tiêu tháng đó → trống', (t) async {
    phone(t);
    await t.pumpWidget(kpiApp(home: const KpiTeamPage(teamId: 'doi-khac')));
    await settle(t);

    expect(find.byKey(const ValueKey('kpi-team-empty')), findsOneWidget);
  });

  for (final dark in [true, false]) {
    testWidgets(
      'chữ 1.3× ở 390 không tràn, cả sheet (${dark ? 'tối' : 'sáng'})',
      (t) async {
        phone(t);
        await t.pumpWidget(
          kpiApp(
            home: const KpiTeamPage(teamId: team),
            dark: dark,
            textScale: 1.3,
          ),
        );
        await settle(t);
        expect(t.takeException(), isNull);
        await t.tap(find.byKey(record));
        await settle(t, frames: 6);
        expect(t.takeException(), isNull);
      },
    );
  }
}
