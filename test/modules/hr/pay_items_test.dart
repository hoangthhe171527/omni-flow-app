import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/hr/domain/pay_items.dart';
import 'package:omni_app/modules/hr/presentation/pay_items_page.dart';
import 'package:omni_app/modules/kpi/routes.dart';
import 'package:omni_app/modules/plans/routes.dart';

void main() {
  PayItem item({
    String calc = 'fixed',
    double value = 500000,
    List<String> templates = const [],
    PayAssign assign = const PayAssign(),
    String id = 'i1',
  }) => PayItem(
    id: id,
    code: 'PC1',
    name: 'Xăng xe',
    kind: 'cong',
    calc: calc,
    value: value,
    templates: templates,
    assign: assign,
  );

  test('đọc khoản có assign (bản cấu trúc 2) và API cũ không có assign', () {
    final it = PayItem.fromJson({
      'id': 'a',
      'name': 'Trách nhiệm',
      'kind': 'cong',
      'calc': 'fixed',
      'value': 300000,
      'templates': ['nvsx'],
      'assign': {
        'org_unit_ids': ['u1'],
        'people': [
          {'membership_id': 'm1', 'value': 750000},
          {'membership_id': 'm2', 'value': null},
        ],
      },
    });
    expect(it.assign.unitIds, ['u1']);
    expect(it.assign.people, const [
      AssignPerson('m1', 750000),
      AssignPerson('m2', null),
    ]);
    expect(it.hasTarget, isTrue);
    expect(PayItem.fromJson({'id': 'b'}).assign.isEmpty, isTrue);
  });

  test(
    'thân lưu: đủ khoá, templates theo thứ tự chuẩn, cond_n chỉ khi cần',
    () {
      final body = payItemBody(
        name: ' Xăng ',
        kind: 'cong',
        calc: 'fixed',
        value: 200000,
        cond: 'none',
        condN: 4,
        templates: const ['kt', 'nvsx'],
        enabled: true,
        assign: const PayAssign(people: [AssignPerson('m1', 1)]),
      );
      expect(body['name'], 'Xăng');
      expect(body['templates'], ['nvsx', 'kt']);
      expect(body['cond_n'], 0);
      expect(body['assign'], {
        'org_unit_ids': <String>[],
        'people': [
          {'membership_id': 'm1', 'value': 1.0},
        ],
      });
      expect(
        payItemBody(
          name: 'x',
          kind: 'tru',
          calc: 'per_late',
          value: 50000,
          cond: 'late_max',
          condN: 3,
          templates: const [],
          enabled: true,
          assign: const PayAssign(),
        )['cond_n'],
        3,
      );
    },
  );

  test('mức theo cách tính: tiền đủ số, tỉ lệ giữ số lẻ', () {
    expect(valueText('fixed', 12500000), '12.500.000đ/tháng');
    expect(valueText('pct_base', 2.5), '2,5%');
    expect(valueText('cont', 0), 'theo đơn giá');
  });

  test('đếm người theo bộ phận gồm cả bộ phận con', () {
    const units = [
      PayUnit(id: 'xuong', name: 'Xưởng'),
      PayUnit(id: 'to1', name: 'Tổ 1', parentId: 'xuong'),
    ];
    const people = [
      PayPerson(membershipId: 'a', name: 'A', unitId: 'to1'),
      PayPerson(membershipId: 'b', name: 'B', unitId: 'xuong'),
      PayPerson(membershipId: 'c', name: 'C'),
    ];
    expect(headcountByUnit(['xuong', 'to1'], people, units), {
      'xuong': 2,
      'to1': 1,
    });
  });

  test('tóm tắt Giao cho: bảng lương · nhóm · người (mức riêng)', () {
    final it = item(
      templates: const ['nvsx', 'nvbh'],
      assign: const PayAssign(
        unitIds: ['u1'],
        people: [AssignPerson('m1', 650000)],
      ),
    );
    expect(
      assignSummary(
        it,
        unitNames: const {'u1': 'Ad Canvas'},
        personNames: const {'m1': 'Nguyên'},
      ),
      'Bảng lương: Sản xuất, Bán hàng · Nhóm Ad Canvas · '
      'Nguyên 650.000đ/tháng',
    );
  });

  test('tính thử: khoản đang sửa thay chỗ, khoản mới thêm cuối', () {
    final a = item(id: 'a');
    final b = item(id: 'b');
    final body = {'name': 'Mới', 'value': 1};
    final edit = previewSet(
      [a, b],
      id: 'b',
      code: 'B',
      system: false,
      body: body,
    );
    expect(edit, hasLength(2));
    expect(edit.last['name'], 'Mới');
    expect(edit.last['code'], 'B');
    final add = previewSet([a], id: null, code: '', system: false, body: body);
    expect(add.last['code'], 'new');
    expect(add, hasLength(2));
  });

  // Nhân sự không import `kpi` / `plans` (hai module đó import Nhân sự) nên
  // chép chuỗi tên route — bài này giữ hai chuỗi khớp.
  test('lối sang Bán hàng / Công việc khớp tên route thật', () {
    expect(PayItemsPage.salesRoute, KpiRoutes.salesTargets);
    expect(PayItemsPage.workRoute, PlanRoutes.workSettings);
  });
}
