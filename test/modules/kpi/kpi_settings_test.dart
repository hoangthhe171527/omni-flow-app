import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/demo/demo_seed.dart';
import 'package:omni_app/modules/kpi/domain/kpi_format.dart';
import 'package:omni_app/modules/kpi/presentation/sales_targets_page.dart';
import 'package:omni_app/modules/kpi/presentation/workshop_kpi_section.dart';
import 'package:omni_app/modules/kpi/routes.dart';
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

void main() {
  setUpAll(kpiInit);

  testWidgets('Chỉ tiêu & hoa hồng: nhóm theo mẫu, mức riêng, người lẻ', (
    t,
  ) async {
    phone(t);
    await t.pumpWidget(kpiApp(home: const SalesTargetsPage(), dark: false));
    await settle(t);
    // Nhóm hoa hồng (mẫu) và chỉ tiêu cả đội cùng tên đội.
    expect(find.text('Đội Bán hàng'), findsNWidgets(2));
    expect(rich('Nhóm · 3 người'), findsOneWidget);
    expect(rich('3% lợi nhuận'), findsOneWidget);
    expect(find.text('riêng: 4%'), findsOneWidget);
    expect(find.text('theo nhóm'), findsNWidgets(2));
    // Người thứ tư chưa vào nhóm hoa hồng: một dòng lẻ, không hoa hồng.
    expect(rich('Một người'), findsOneWidget);
    expect(rich('Không có hoa hồng'), findsOneWidget);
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
    expect(rich('Hệ số × ngày công'), findsOneWidget);
    expect(find.text('Đội Bán hàng'), findsNothing);
    expect(find.byKey(const ValueKey('wk-assign')), findsOneWidget);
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

  testWidgets('sửa nhóm: bỏ hoa hồng → lưu → bảng đọc lại cả nhóm', (t) async {
    phone(t);
    await t.pumpWidget(
      kpiApp(
        initial: KpiRoutes.salesTargetsPath,
        overrides: [_team],
        dark: false,
      ),
    );
    await settle(t);
    await t.tap(find.byKey(const ValueKey('st-head-g:tpl-hh-ban-hang')));
    await settle(t);
    expect(find.text('Sửa chỉ tiêu & hoa hồng'), findsOneWidget);
    expect(find.text('Đội Bán hàng'), findsOneWidget);
    await t.tap(find.text('Không'));
    await settle(t, frames: 2);
    await t.tap(find.byKey(const ValueKey('sa-save')));
    await settle(t, frames: 20);
    expect(find.byKey(const ValueKey('sa-error')), findsNothing);
    expect(find.text('Sửa chỉ tiêu & hoa hồng'), findsNothing);
    // Mẫu đã tắt thưởng và áp lại cho cả nhóm: mức riêng 4% bị đè.
    expect(rich('Nhóm · 3 người'), findsOneWidget);
    expect(find.text('riêng: 4%'), findsNothing);
    expect(find.text('theo nhóm'), findsNWidgets(3));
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
