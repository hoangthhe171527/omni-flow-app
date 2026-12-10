import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/hr/application/pay_items_providers.dart';
import 'package:omni_app/modules/hr/domain/pay_items.dart';
import 'package:omni_app/modules/hr/presentation/pay_item_edit_page.dart';
import 'package:omni_app/modules/hr/presentation/pay_items_page.dart';
import 'package:omni_app/modules/settings/application/appearance_providers.dart';

import '../../support/fixed_background.dart';

/// Ghi lại lượt lưu thay cho API.
class _FakeActions implements PayItemsActions {
  final saved = <(String?, Map<String, dynamic>)>[];

  @override
  Future<PayItem> save(String? id, Map<String, dynamic> body) async {
    saved.add((id, body));
    return PayItem.fromJson({...body, 'id': id ?? 'new'});
  }

  @override
  Future<void> delete(String id) async {}

  @override
  Future<({PayPreview now, PayPreview base})> preview(
    List<Map<String, dynamic>> items,
  ) async => (
    now: const PayPreview(period: '2026-12', people: 3, total: 1200000),
    base: const PayPreview(period: '2026-12', people: 3, total: 1000000),
  );
}

final _items = [
  PayItem.fromJson({
    'id': 'i1',
    'code': 'PC1',
    'name': 'Phụ cấp xăng',
    'kind': 'cong',
    'calc': 'fixed',
    'value': 500000,
    'templates': <String>[],
    'assign': {
      'org_unit_ids': ['u1'],
      'people': [
        {'membership_id': 'm1', 'value': 750000},
      ],
    },
  }),
  PayItem.fromJson({
    'id': 'i2',
    'code': 'TR1',
    'name': 'Trừ đi muộn',
    'kind': 'tru',
    'calc': 'per_late',
    'value': 50000,
    'templates': ['nvsx', 'nvbh', 'kt'],
  }),
];

const _people = [
  PayPerson(membershipId: 'm1', name: 'Nguyên', unitId: 'u1', fuel: 400000),
  PayPerson(membershipId: 'm2', name: 'Hà', unitId: 'u1'),
];
const _units = [PayUnit(id: 'u1', name: 'Ad Canvas')];

Future<_FakeActions> _pump(WidgetTester t, Widget home) async {
  t.view.physicalSize = const Size(390, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final actions = _FakeActions();
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        backgroundProvider.overrideWith(FixedBackground.new),
        payItemsAccessProvider.overrideWithValue(true),
        payItemsProvider.overrideWith((_) async => _items),
        payPeopleProvider.overrideWith((_) async => _people),
        payUnitsProvider.overrideWith((_) async => _units),
        payItemsActionsProvider.overrideWithValue(actions),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: OmniTheme.light(),
        home: home,
      ),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
  return actions;
}

void main() {
  testWidgets('danh sách: cộng / trừ, Giao cho, mức riêng trong hồ sơ', (
    t,
  ) async {
    await _pump(t, const PayItemsPage());
    expect(find.text('KHOẢN CỘNG'), findsOneWidget);
    expect(find.text('KHOẢN TRỪ'), findsOneWidget);
    expect(find.text('Nhóm Ad Canvas · Nguyên 750.000đ/tháng'), findsOneWidget);
    expect(find.text('Mọi bảng lương'), findsOneWidget);
    expect(find.textContaining(RegExp(r'Nguyên 400\.000\s*đ')), findsOneWidget);
    expect(find.byKey(const ValueKey('pi-from')), findsNothing);
  });

  testWidgets('sửa khoản: lưu gửi nguyên assign đang có', (t) async {
    final actions = await _pump(t, const PayItemEditPage(itemId: 'i1'));
    expect(find.byKey(const ValueKey('pie-own-m1')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('pie-save')));
    await t.pump();
    expect(actions.saved, hasLength(1));
    final (id, body) = actions.saved.single;
    expect(id, 'i1');
    expect(body['assign'], {
      'org_unit_ids': ['u1'],
      'people': [
        {'membership_id': 'm1', 'value': 750000.0},
      ],
    });
    expect(body['templates'], isEmpty);
  });

  testWidgets('khoản mới chưa giao cho ai: chặn lưu, nói cách sửa', (t) async {
    final actions = await _pump(t, const PayItemEditPage());
    await t.tap(find.byKey(const ValueKey('pie-save')));
    await t.pump();
    expect(actions.saved, isEmpty);
    expect(
      find.textContaining('Nhập tên khoản.', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('tính thử: tổng tháng và chênh lệch với bộ đang dùng', (t) async {
    await _pump(t, const PayItemEditPage(itemId: 'i1'));
    await t.ensureVisible(find.byKey(const ValueKey('pie-preview-run')));
    await t.tap(find.byKey(const ValueKey('pie-preview-run')));
    await t.pump();
    await t.pump();
    expect(
      find.textContaining(RegExp(r'\+200\.000\s*đ so với bộ khoản đang dùng')),
      findsOneWidget,
    );
  });
}
