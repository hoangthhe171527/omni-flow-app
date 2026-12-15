import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/demo/demo_backend.dart';
import 'package:omni_app/modules/kpi/presentation/workshop_kpi_section.dart';
import 'package:omni_app/modules/kpi/presentation/workshop_plan_page.dart';

import 'kpi_harness.dart';

/// Sửa đủ luật KPI đội thợ trên app (artifact duyệt 10/12/2026) chạy trên máy
/// chủ demo KPI: màn chính, ba màn con, ngày công lưu ngay, một nút Lưu gửi
/// nguyên cấu hình — mở lại (phiên mới, cùng máy chủ) đọc đúng bản đã lưu.

DemoRoutes _routes() {
  final r = kpiRoutes();
  r.get(
    '/projects',
    (_) => ok([
      {
        'id': 'p1',
        'name': 'Xưởng đàn điện',
        'kind': 'ep_refurb',
        'status': 'active',
        'team_id': 'team-dan-dien',
        'sections': [
          {'id': 'p1-s1', 'name': 'Chờ làm', 'order': 0},
          {'id': 'p1-s2', 'name': 'Đang làm', 'order': 1},
          {'id': 'p1-s3', 'name': 'Đã duyệt', 'order': 2, 'approval': true},
        ],
      },
      {
        'id': 'p2',
        'name': 'Kho cũ',
        'status': 'archived',
        'sections': const [],
      },
    ]),
  );
  return r;
}

String get _planId => 'kpi-dan-dien-$thisMonth';

/// Màn mở từ một trang trống (như từ Công việc › Cài đặt): Lưu đóng màn.
Widget _app(DemoRoutes routes, Widget page) => kpiApp(
  routes: routes,
  dark: false,
  home: Builder(
    builder: (context) => Scaffold(
      body: Center(
        child: TextButton(
          key: const ValueKey('open'),
          onPressed: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => page)),
          child: const Text('Mở'),
        ),
      ),
    ),
  ),
);

Future<void> _open(WidgetTester t, DemoRoutes routes, Widget page) async {
  phone(t);
  // Phiên mới: bỏ cây cũ (kể cả màn đã đẩy) trước khi dựng lại.
  await t.pumpWidget(const SizedBox());
  await t.pumpWidget(_app(routes, page));
  await t.tap(find.byKey(const ValueKey('open')));
  await settle(t, frames: 20);
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pump();
  await t.tap(f);
  await settle(t);
}

Future<void> _back(WidgetTester t) async {
  t.state<NavigatorState>(find.byType(Navigator).last).pop();
  await settle(t);
}

Future<void> _type(WidgetTester t, String digits, {int clear = 0}) async {
  for (var i = 0; i < clear; i++) {
    await t.tap(find.byKey(const ValueKey('inv-key-del')));
  }
  for (final d in digits.split('')) {
    await t.tap(find.byKey(ValueKey('inv-key-$d')));
  }
  await t.pump();
  await t.tap(find.byKey(const ValueKey('inv-keypad-done')));
  await settle(t);
}

Finder _switchIn(String key) => find.descendant(
  of: find.byKey(ValueKey(key)),
  matching: find.byType(Switch),
);

/// Số tiền (dạng `1.234.000đ`) đầu tiên trong khối [key].
String _money(WidgetTester t, String key) => t
    .widgetList<Text>(
      find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.byType(Text),
      ),
    )
    .map((w) => w.data ?? '')
    .firstWhere((s) => RegExp(r'^[\d.]+\s?đ$').hasMatch(s));

void main() {
  setUpAll(kpiInit);

  testWidgets('màn chính: tăng đều / nhảy bậc, ba dòng mở màn con', (t) async {
    await _open(t, _routes(), WorkshopPlanPage(planId: _planId));
    expect(find.text('Đội đàn điện'), findsOneWidget);
    expect(rich('Nhảy bậc'), findsNWidgets(3));
    expect(rich('Hệ số × ngày công · 4 người'), findsOneWidget);
    expect(rich('3 loại đang bật · trừ tối đa 30%'), findsOneWidget);
    expect(rich('Theo KPI đội cũ'), findsOneWidget);
    expect(find.text('Sửa trên web'), findsNothing);
  });

  testWidgets('chia trong nhóm: tổng khớp quỹ; ngày công cần lý do, lưu ngay', (
    t,
  ) async {
    final routes = _routes();
    await _open(t, routes, WorkshopPlanPage(planId: _planId));
    await _tap(t, find.byKey(const ValueKey('wp-split-row')));
    expect(find.byKey(const ValueKey('ws-p-m-nam')), findsOneWidget);
    expect(rich('Hệ số 1,2 · 26/26 công'), findsOneWidget);
    expect(rich('24/26 công'), findsOneWidget);
    expect(_money(t, 'ws-total'), _money(t, 'ws-pool'));

    // Huỷ ở bước lý do → không ghi gì.
    await _tap(t, find.byKey(const ValueKey('ws-p-m-bao')));
    await _tap(t, find.byKey(const ValueKey('ws-days')));
    await _type(t, '255', clear: 3);
    expect(find.text('Lý do sửa ngày công'), findsOneWidget);
    await _tap(t, find.text('Huỷ').last);
    expect(find.text('Đã lưu ngày công.'), findsNothing);

    // Có lý do → lưu ngay, màn hiện số mới từ máy chủ.
    await _tap(t, find.byKey(const ValueKey('ws-days')));
    await _type(t, '255', clear: 3);
    await t.enterText(
      find.byKey(const ValueKey('ws-days-reason')),
      'Nghỉ nửa ngày',
    );
    await _tap(t, find.text('Lưu').last);
    await settle(t, frames: 20);
    expect(find.text('Đã lưu ngày công.'), findsOneWidget);
    expect(rich('25,5 công'), findsOneWidget);

    // Phiên mới, cùng máy chủ: đọc lại đúng số đã lưu.
    await _open(t, routes, WorkshopPlanPage(planId: _planId));
    await _tap(t, find.byKey(const ValueKey('wp-split-row')));
    expect(rich('25,5/26 công'), findsOneWidget);
  });

  testWidgets('cột đếm thiếu kế hoạch → không lưu, báo ngay', (t) async {
    await _open(t, _routes(), WorkshopPlanPage(planId: _planId));
    await _tap(t, find.byKey(const ValueKey('wp-count-row')));
    await _tap(t, _switchIn('wc-own'));
    expect(find.byKey(const ValueKey('wc-problem')), findsOneWidget);
    await _back(t);
    await _tap(t, find.byKey(const ValueKey('wp-save')));
    expect(find.byKey(const ValueKey('wp-error')), findsOneWidget);
    expect(rich('Chọn cả kế hoạch và cột đếm.'), findsOneWidget);
    expect(find.text('Đếm lại cả tháng?'), findsNothing);
  });

  testWidgets('đổi cách chia, lỗi, cột đếm → hỏi đếm lại → mở lại đọc đúng', (
    t,
  ) async {
    final routes = _routes();
    await _open(t, routes, WorkshopPlanPage(planId: _planId));

    await _tap(t, find.byKey(const ValueKey('wp-split-row')));
    await _tap(
      t,
      find.descendant(
        of: find.byKey(const ValueKey('wp-split')),
        matching: find.text('% cố định'),
      ),
    );
    expect(find.byKey(const ValueKey('ws-pct')), findsOneWidget);
    await _back(t);

    await _tap(t, find.byKey(const ValueKey('wp-penalty-row')));
    await _tap(t, _switchIn('wl-qc_error'));
    await _type(t, '50000');
    expect(rich('50.000đ mỗi lần ghi'), findsOneWidget);
    await _back(t);

    await _tap(t, find.byKey(const ValueKey('wp-count-row')));
    await _tap(t, _switchIn('wc-own'));
    await _tap(t, find.byKey(const ValueKey('wc-add')));
    // Kế hoạch đã lưu trữ không có để chọn.
    expect(find.byKey(const ValueKey('wc-pick-p2')), findsNothing);
    await _tap(t, find.byKey(const ValueKey('wc-pick-p1')));
    expect(find.byKey(const ValueKey('wc-problem')), findsNothing);
    await _back(t);

    await _tap(t, find.byKey(const ValueKey('wp-save')));
    expect(find.text('Đếm lại cả tháng?'), findsOneWidget);
    await _tap(t, find.text('Lưu và đếm lại'));
    await settle(t, frames: 20);
    expect(find.byKey(const ValueKey('wp-error')), findsNothing);
    expect(find.byKey(const ValueKey('open')), findsOneWidget);

    await _open(t, routes, WorkshopPlanPage(planId: _planId));
    expect(rich('% cố định × ngày công · 4 người'), findsOneWidget);
    expect(rich('4 loại đang bật'), findsOneWidget);
    expect(rich('1 cột · 1 kế hoạch'), findsOneWidget);
    await _tap(t, find.byKey(const ValueKey('wp-count-row')));
    expect(find.byKey(const ValueKey('wc-project-p1')), findsOneWidget);
  });

  testWidgets('mẫu đội thợ: liệt kê dưới khối KPI đội thợ, sửa và lưu', (
    t,
  ) async {
    final routes = _routes();
    phone(t);
    await t.pumpWidget(
      kpiApp(
        routes: routes,
        home: const Scaffold(
          body: SingleChildScrollView(child: WorkshopKpiSection()),
        ),
      ),
    );
    await settle(t, frames: 20);
    expect(find.byKey(const ValueKey('wk-tpl-tpl-dan-dien')), findsOneWidget);
    // Mẫu hoa hồng của Bán hàng không lẫn vào.
    expect(find.byKey(const ValueKey('wk-tpl-tpl-hh-ban-hang')), findsNothing);

    await _open(t, routes, const WorkshopPlanPage(templateId: 'tpl-dan-dien'));
    expect(find.text('Chỉ tiêu mỗi tháng'.toUpperCase()), findsOneWidget);
    expect(find.byKey(const ValueKey('wp-split-row')), findsNothing);
    await _tap(t, find.byKey(const ValueKey('wp-tier-add')));
    await _type(t, '30');
    await _type(t, '3500000');
    await _tap(t, find.byKey(const ValueKey('wp-tier-0')));
    await _tap(t, _switchIn('wt-ramp'));
    await _tap(t, find.byKey(const ValueKey('wt-done')));
    expect(rich('Tăng đều từ 0'), findsOneWidget);
    await _tap(t, find.byKey(const ValueKey('wp-save')));
    await settle(t, frames: 20);
    expect(find.byKey(const ValueKey('wp-error')), findsNothing);

    await _open(t, routes, const WorkshopPlanPage(templateId: 'tpl-dan-dien'));
    expect(rich('Mức 1: đạt 30'), findsOneWidget);
    expect(rich('Tăng đều từ 0'), findsOneWidget);
  });
}
