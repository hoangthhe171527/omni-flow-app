import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/demo/demo_backend.dart';
import 'package:omni_app/demo/demo_seed.dart';
import 'package:omni_app/modules/kpi/application/kpi_settings.dart';
import 'package:omni_app/modules/kpi/domain/kpi_format.dart';
import 'package:omni_app/modules/kpi/presentation/sales_assign_page.dart';
import 'package:omni_app/modules/kpi/presentation/sales_commission_pages.dart';
import 'package:omni_app/modules/kpi/presentation/sales_targets_page.dart';
import 'package:omni_app/modules/kpi/presentation/workshop_kpi_section.dart';
import 'package:omni_app/modules/kpi/routes.dart';
import 'package:omni_app/modules/plans/presentation/work_settings_page.dart';
import 'package:omni_app/modules/team/team.dart';

import 'kpi_harness.dart';

/// Cài đặt KPI của từng ứng dụng (tách hoa hồng/KPI/phụ cấp 10/12/2026) chạy
/// trên máy chủ demo KPI: Bán hàng › Chỉ tiêu & hoa hồng, Công việc › KPI đội
/// thợ, và một vòng sửa nhóm → lưu → bảng đọc lại.
final _team = teamMembersProvider.overrideWith(
  (_) async => [
    for (final p in demoPeople)
      TeamMember(membershipId: p.membershipId, userId: p.id, name: p.name),
  ],
);

Finder _scroll(Type page) => find
    .descendant(
      of: find
          .descendant(of: find.byType(page), matching: find.byType(ListView))
          .first,
      matching: find.byType(Scrollable),
    )
    .first;

/// Về trang trước (màn con đẩy bằng Navigator, nút ‹ của OmniAppBar).
Future<void> _back(WidgetTester t, Type page) async {
  Navigator.of(t.element(find.byType(page))).pop();
  await settle(t);
}

/// Công ty có lợi nhuận (`crm.kpi_profit`).
final _profit = kpiProfitProvider.overrideWithValue(true);

void main() {
  setUpAll(kpiInit);

  testWidgets('Chỉ tiêu & hoa hồng: nhóm theo mẫu, công thức riêng, người lẻ', (
    t,
  ) async {
    phone(t);
    await t.pumpWidget(kpiApp(home: const SalesTargetsPage(), dark: false));
    await settle(t);
    // Nhóm hoa hồng (mẫu) và chỉ tiêu cả đội cùng tên đội.
    expect(find.text('Đội Bán hàng'), findsNWidgets(2));
    expect(rich('Nhóm · 3 người'), findsOneWidget);
    // Công thức đọc từ `commission` (không còn từ `reward`).
    expect(
      rich(
        '% Lợi nhuận lũy tiến 2 mức · thưởng đạt KPI · thưởng dẫn đầu · '
        '10 chỉ tiêu chi tiết',
      ),
      findsOneWidget,
    );
    expect(find.text('riêng: % Lợi nhuận theo mức đạt 1 mức'), findsOneWidget);
    expect(find.text('theo nhóm'), findsNWidgets(2));
    // Người thứ tư chưa vào nhóm hoa hồng: một dòng lẻ, công thức của mình.
    expect(rich('Một người'), findsOneWidget);
    expect(rich('Không có hoa hồng'), findsNothing);
    // Chỉ tiêu cả đội: không chia hoa hồng ở đây.
    expect(rich('Chỉ tiêu nhóm'), findsOneWidget);
    // KPI đội thợ (nguồn tasks) không lẫn vào Bán hàng.
    expect(find.text('Đội đàn điện'), findsNothing);
    expect(find.byKey(const ValueKey('st-assign')), findsOneWidget);
  });

  testWidgets('không có quyền quản lý: xem được, không giao', (t) async {
    phone(t);
    await t.pumpWidget(
      kpiApp(
        home: const SalesTargetsPage(),
        perms: const {'kpi.self', 'kpi.read'},
      ),
    );
    await settle(t);
    expect(
      find.byKey(const ValueKey('st-head-g:tpl-hh-ban-hang')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('st-assign')), findsNothing);
  });

  testWidgets('KPI đội thợ trong Cài đặt công việc: nguồn tasks, cách chia', (
    t,
  ) async {
    phone(t);
    await t.pumpWidget(
      kpiApp(
        home: Scaffold(body: ListView(children: const [WorkshopKpiSection()])),
      ),
    );
    await settle(t);
    expect(find.text('Đội đàn điện'), findsOneWidget);
    // Tổ của bảng Đàn cơ: "còn 6 tới mốc 40" · "34 / 60 điểm" (Đợt C).
    expect(find.text('Tổ đàn cơ'), findsOneWidget);
    expect(rich('còn 6 tới mốc 40'), findsOneWidget);
    expect(rich('34 / 60 điểm'), findsOneWidget);
    expect(find.text('Đội Bán hàng'), findsNothing);
    // Giao / theo tháng ở màn riêng.
    expect(find.byKey(const ValueKey('wk-assign')), findsNothing);
    expect(find.byKey(const ValueKey('wk-months')), findsOneWidget);
  });

  testWidgets('KPI đội thợ theo tháng: nhãn chép tháng trước, Giao đội mới', (
    t,
  ) async {
    phone(t);
    await t.pumpWidget(kpiApp(home: const WorkshopKpiPage()));
    await settle(t);
    expect(rich('Giống tháng'), findsOneWidget);
    expect(rich('Đã sửa cho tháng'), findsOneWidget);
    expect(find.byKey(const ValueKey('wk-assign')), findsOneWidget);
    expect(find.textContaining('Chép tháng'), findsNothing);
  });

  testWidgets('KPI đội thợ theo tháng: tháng chưa giao → dòng trống', (
    t,
  ) async {
    phone(t);
    await t.pumpWidget(
      kpiApp(
        home: const WorkshopKpiPage(),
        routes: kpiRoutes(
          fail: {
            '/kpi/overview': ok({'period': thisMonth, 'rows': const []}),
          },
        ),
      ),
    );
    await settle(t);
    expect(find.byKey(const ValueKey('wk-empty')), findsOneWidget);
    expect(find.textContaining('chưa giao KPI'), findsOneWidget);
  });

  testWidgets('KPI đội thợ theo tháng: tải lỗi → Thử lại', (t) async {
    phone(t);
    await t.pumpWidget(
      kpiApp(
        home: const WorkshopKpiPage(),
        routes: kpiRoutes(fail: {'/kpi/overview': status(500)}),
      ),
    );
    await settle(t);
    expect(find.text('Thử lại'), findsOneWidget);
    expect(find.byKey(const ValueKey('wk-rows')), findsNothing);
  });

  for (final dark in [true, false]) {
    testWidgets('KPI đội thợ theo tháng: chữ 1.3× ở 390 không tràn '
        '(${dark ? 'tối' : 'sáng'})', (t) async {
      phone(t);
      await t.pumpWidget(
        kpiApp(home: const WorkshopKpiPage(), dark: dark, textScale: 1.3),
      );
      await settle(t);
      expect(t.takeException(), isNull);
      expect(find.text('Tổ đàn cơ'), findsOneWidget);
    });
  }

  // Artifact Dt3vr79U9HmHjf2wyY7GZf (15/12/2026): Cài đặt công việc chỉ còn
  // KPI đội thợ — không nhóm Bảng, Nhóm làm việc, Mốc thưởng.
  testWidgets('Cài đặt công việc: chỉ KPI đội thợ; KPI tắt thì báo quyền', (
    t,
  ) async {
    phone(t);
    await t.pumpWidget(kpiApp(home: const WorkSettingsPage()));
    await settle(t);
    expect(find.byKey(const ValueKey('wk-section')), findsOneWidget);
    expect(find.byKey(const ValueKey('ws-teams-note')), findsOneWidget);
    for (final gone in ['Bảng', 'Nhóm làm việc', 'Mốc thưởng']) {
      expect(find.text(gone), findsNothing, reason: gone);
    }

    await t.pumpWidget(kpiApp(home: const WorkSettingsPage(), kpiOn: false));
    await settle(t);
    expect(find.byKey(const ValueKey('ws-denied')), findsOneWidget);
  });

  testWidgets('KPI tắt: khối đội thợ ẩn hẳn', (t) async {
    phone(t);
    await t.pumpWidget(
      kpiApp(
        kpiOn: false,
        home: Scaffold(body: ListView(children: const [WorkshopKpiSection()])),
      ),
    );
    await settle(t);
    expect(find.byKey(const ValueKey('wk-section')), findsNothing);
  });

  testWidgets('sửa nhóm: đổi tỉ lệ mức 1 → lưu → bảng đọc lại cả nhóm', (
    t,
  ) async {
    phone(t);
    await t.pumpWidget(
      kpiApp(
        initial: KpiRoutes.salesTargetsPath,
        overrides: [_team, _profit],
        dark: false,
      ),
    );
    await settle(t);
    await t.tap(find.byKey(const ValueKey('st-head-g:tpl-hh-ban-hang')));
    await settle(t);
    expect(find.text('Sửa chỉ tiêu & hoa hồng'), findsOneWidget);
    expect(find.text('Đội Bán hàng'), findsOneWidget);
    // Bảng KPI chi tiết của mẫu: 10 chỉ tiêu, đủ 100%.
    expect(rich('10 chỉ tiêu'), findsOneWidget);
    expect(find.text('Trọng số 100%'), findsOneWidget);
    // Không còn 3 kiểu cũ và "Mức riêng".
    expect(find.text('Theo mức đạt'), findsNothing);
    expect(find.byKey(const ValueKey('sa-own')), findsNothing);
    // Mở % Lợi nhuận → mức 1 → tỉ lệ 4%.
    await t.scrollUntilVisible(
      find.byKey(const ValueKey('sa-line-sales.profit')),
      200,
      scrollable: _scroll(SalesAssignPage),
    );
    await t.tap(find.byKey(const ValueKey('sa-line-sales.profit')));
    await settle(t);
    expect(find.text('Từ 0đ đến 50.000.000đ'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('cl-tier-0')));
    await settle(t, frames: 20);
    await t.enterText(find.byKey(const ValueKey('ns-field-2')), '4');
    await t.tap(find.byKey(const ValueKey('ns-done')));
    await settle(t);
    expect(find.text('4%'), findsOneWidget);
    await _back(t, SalesLinePage);
    expect(rich('2 mức, 4% – 5%'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('sa-save')));
    await settle(t, frames: 20);
    expect(find.byKey(const ValueKey('sa-error')), findsNothing);
    expect(find.text('Sửa chỉ tiêu & hoa hồng'), findsNothing);
    // Áp lại cả nhóm (đè công thức riêng của người 1): ai cũng theo nhóm.
    expect(rich('Nhóm · 3 người'), findsOneWidget);
    expect(rich('riêng:'), findsNothing);
    expect(find.text('theo nhóm'), findsNWidgets(3));
  });

  testWidgets('Bảng KPI chi tiết: tổng khác 100% thì chặn Lưu', (t) async {
    phone(t);
    await t.pumpWidget(
      kpiApp(
        initial: KpiRoutes.salesTargetsPath,
        overrides: [_team, _profit],
        dark: false,
      ),
    );
    await settle(t);
    await t.tap(find.byKey(const ValueKey('st-head-g:tpl-hh-ban-hang')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('sa-detail')));
    await settle(t);
    expect(find.text('Kết quả kinh doanh'.toUpperCase()), findsOneWidget);
    await t.scrollUntilVisible(
      find.byKey(const ValueKey('kd-row-sales.orders')),
      200,
      scrollable: _scroll(SalesKpiDetailPage),
    );
    await t.tap(find.byKey(const ValueKey('kd-row-sales.orders')));
    await settle(t, frames: 20);
    await t.tap(find.byKey(const ValueKey('ns-on-switch')));
    await settle(t, frames: 4);
    await t.enterText(find.byKey(const ValueKey('ns-field-0')), '20');
    await t.enterText(find.byKey(const ValueKey('ns-field-1')), '10');
    await t.tap(find.byKey(const ValueKey('ns-done')));
    await settle(t);
    await _back(t, SalesKpiDetailPage);
    // Dòng Bảng KPI chi tiết ở trang Giao báo tổng sai.
    expect(find.text('Trọng số 110%'), findsOneWidget);
    expect(find.text('Tổng trọng số phải bằng 100%.'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('sa-save')));
    await settle(t, frames: 4);
    expect(find.byKey(const ValueKey('sa-error')), findsOneWidget);
    expect(rich('(đang 110%)'), findsOneWidget);
  });

  testWidgets('link giao KPI đội thợ thiếu kỳ → tháng hiện tại', (t) async {
    await t.pumpWidget(kpiApp(initial: KpiRoutes.workshopAssignPath));
    await t.pumpAndSettle();
    expect(
      find.text('Giao KPI · ${KpiFormat.monthLabel(thisMonth)}'),
      findsOneWidget,
    );
  });

  testWidgets('link giao chỉ tiêu sai kỳ → tháng hiện tại', (t) async {
    await t.pumpWidget(
      kpiApp(
        initial: '${KpiRoutes.salesAssignPath}?period=2026-13',
        overrides: [_team],
      ),
    );
    await t.pumpAndSettle();
    expect(
      find.text('Giao cho · ${KpiFormat.monthLabel(thisMonth)}'.toUpperCase()),
      findsOneWidget,
    );
  });
}
