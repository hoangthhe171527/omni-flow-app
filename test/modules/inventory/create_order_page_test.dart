import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/demo/demo_backend.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/inventory/domain/inventory_permissions.dart';
import 'package:omni_app/modules/inventory/presentation/create_order/create_order_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/sales_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

import 'order_draft_server.dart';

/// Màn Tạo đơn (artifact app `bh/tao-don` đã duyệt): tách đơn theo lô, giữ
/// hàng theo cài đặt công ty, cảnh báo, gửi duyệt, đơn đã tạo ở máy khác.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  late DraftServer server;

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> open(
    WidgetTester t, {
    SalesPolicy policy = const SalesPolicy(),
    Set<String> can = const {'orders.approve'},
    bool sell = true,
    String? customerId,
  }) async {
    t.view.physicalSize = const Size(390, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final access = AccessPolicy({...can});
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWith((_) => server.client()),
          sessionProvider.overrideWithValue(
            Session(
              status: SessionStatus.authenticated,
              policy: access,
              salesPolicy: policy,
            ),
          ),
          inventoryPermsProvider.overrideWithValue(
            InventoryPerms(read: true, reserve: sell, sell: sell),
          ),
          inventoryTodayProvider.overrideWithValue(DateTime(2026, 12, 2)),
        ],
        child: MaterialApp(
          theme: OmniTheme.light(),
          home: CreateOrderPage(customerId: customerId),
        ),
      ),
    );
    await settle(t);
  }

  Finder key(String k) => find.byKey(ValueKey(k));
  Finder inside(String k, String text) =>
      find.descendant(of: key(k), matching: find.text(text));
  Future<void> tap(WidgetTester t, String k) async {
    await t.ensureVisible(key(k));
    await t.tap(key(k));
    await settle(t);
  }

  void cart(String? customer, List<Map<String, dynamic>> lines) =>
      server.draft.change({
        'customer_id': customer,
        'lines': [
          for (final (i, l) in lines.indexed) {'key': 'k$i', ...l},
        ],
      });

  setUp(() {
    server = DraftServer();
    server.routes
      ..get(
        '/customers/{id}',
        (req) => ok({
          'id': req.params['id'],
          'display_name': server.customers[req.params['id']]?['name'],
          'tax_code': null,
        }),
      )
      ..get(
        '/sales/preorders',
        (_) => ok({
          'presale': [
            for (final iid in ['a', 'b'])
              {
                'lot_id': 'L1',
                'lot_code': 'EP 64',
                'iid': iid,
                'model': 'YAMAHA YUS1',
                'ws': 36000000,
                'rt': 40000000,
              },
          ],
          'presale_items': <Object>[],
        }),
      );
  });

  testWidgets('hàng có sẵn và hàng của lô tách thành hai đơn, tạo cả hai', (
    t,
  ) async {
    cart('c1', [
      {'unit_id': 'u1'},
      {'lot_id': 'L1', 'iid': 'a'},
    ]);
    await open(t);
    expect(find.text('ĐƠN 1 · HÀNG CÓ SẴN'), findsOneWidget);
    expect(find.text('ĐƠN 2 · LÔ EP 64'), findsOneWidget);
    expect(find.text('28/12/2026'), findsOneWidget);
    expect(inside('create-order-dock', 'Tạo 2 đơn'), findsOneWidget);
    expect(inside('create-order-dock', '75.000.000đ'), findsOneWidget);

    await tap(t, 'create-order-place');
    expect(key('place-group-stock'), findsOneWidget);
    expect(key('place-group-L1'), findsOneWidget);
    expect(find.text('Tạo 2 đơn · 75.000.000đ'), findsOneWidget);
    expect(server.draft.placedAt, isEmpty);

    await tap(t, 'place-confirm');
    expect(server.draft.placedAt.values.single, hasLength(2));
    expect(find.textContaining('Đã gửi duyệt DH-'), findsOneWidget);
  });

  testWidgets('bấm Tạo đơn hai lần liền chỉ tạo một lượt', (t) async {
    cart('c1', [
      {'unit_id': 'u1'},
    ]);
    await open(t);
    await tap(t, 'create-order-place');
    await t.tap(key('place-confirm'));
    await t.tap(key('place-confirm'), warnIfMissed: false);
    await settle(t);
    expect(server.count('POST /order-draft/place'), 1);
  });

  for (final (name, policy, day, hint) in [
    ('công ty chưa đặt: giữ 7 ngày', const SalesPolicy(), '09/12/2026', null),
    (
      'chặn 14 ngày: nhắc tối đa',
      const SalesPolicy(unpaidHoldDays: 14, unpaidHoldCapped: true),
      '16/12/2026',
      'Chưa cọc: giữ tối đa 14 ngày.',
    ),
  ]) {
    testWidgets('chưa cọc, $name', (t) async {
      cart('c1', [
        {'unit_id': 'u1'},
      ]);
      await open(t, policy: policy);
      expect(inside('create-order-hold', day), findsOneWidget);
      expect(
        find.textContaining('giữ tối đa'),
        hint == null ? findsNothing : findsOneWidget,
      );
      await tap(t, 'create-order-place');
      // Ngày đang hiện được ghi vào giỏ trước khi tạo.
      final iso = day.split('/').reversed.join('-');
      expect(server.draft.fields['hold_until'], iso);
    });
  }

  testWidgets('không giới hạn, hoặc đã cọc: không hỏi ngày giữ', (t) async {
    cart('c1', [
      {'unit_id': 'u1'},
    ]);
    await open(t, policy: const SalesPolicy(unpaidHoldDays: null));
    expect(key('create-order-deliver'), findsOneWidget);
    expect(key('create-order-hold'), findsNothing);

    server.draft.change({
      'deposit': {'amount': 5000000},
    });
    await t.pumpWidget(const SizedBox());
    await open(t);
    expect(key('create-order-hold'), findsNothing);
    expect(inside('create-order-deposit', '5.000.000đ'), findsOneWidget);
  });

  testWidgets('đại lý: giá sỉ trừ chiết khấu, nợ sau đơn vượt hạn mức', (
    t,
  ) async {
    cart('d1', [
      {'unit_id': 'u1'},
    ]);
    await open(t);
    expect(inside('create-order-line-k0', '29.400.000đ'), findsOneWidget);
    expect(find.textContaining('Đại lý', findRichText: true), findsWidgets);
    expect(find.text('Vượt hạn mức nợ 9.400.000đ.'), findsOneWidget);
    await tap(t, 'create-order-place');
    expect(
      find.text('Nợ sau đơn 59.400.000đ, vượt hạn mức 50.000.000đ'),
      findsOneWidget,
    );
    // Chỉ cảnh báo, vẫn tạo được.
    await tap(t, 'place-confirm');
    expect(server.draft.placedAt, hasLength(1));
  });

  testWidgets('món bị đơn khác giữ: không tạo được, bỏ món là xong', (t) async {
    server.held.add('u2');
    cart('c1', [
      {'unit_id': 'u1'},
      {'unit_id': 'u2'},
    ]);
    await open(t);
    expect(
      find.textContaining('Đã có đơn khác giữ', findRichText: true),
      findsOneWidget,
    );
    await tap(t, 'create-order-place');
    expect(find.text('Bỏ món không bán được rồi tạo đơn.'), findsOneWidget);
    expect(server.draft.placedAt, isEmpty);
    await t.tap(find.text('Bỏ món này'));
    await settle(t);
    expect(server.draft.fields['lines'], hasLength(1));
  });

  testWidgets('đặt trước hàng của lô: chọn số cây, vào giỏ đúng mã', (t) async {
    cart('c1', const []);
    await open(t);
    await tap(t, 'create-order-add-presale');
    final row = key('pick-presale-L1-0');
    await t.tap(find.descendant(of: row, matching: find.byTooltip('Thêm')));
    await t.pump();
    await t.tap(find.descendant(of: row, matching: find.byTooltip('Thêm')));
    await t.pump();
    await tap(t, 'pick-presale-done');
    expect(
      [
        for (final l in server.draft.fields['lines'] as List)
          ((l as Map)['lot_id'], l['iid']),
      ],
      [('L1', 'a'), ('L1', 'b')],
    );
    expect(inside('create-order-dock', '80.000.000đ'), findsOneWidget);
  });

  testWidgets('người bán không duyệt được: nút Gửi duyệt', (t) async {
    cart('c1', [
      {'unit_id': 'u1'},
    ]);
    await open(t, can: const {});
    expect(inside('create-order-dock', 'Gửi duyệt'), findsOneWidget);
  });

  testWidgets('mở từ hồ sơ khách: chọn sẵn khách đó', (t) async {
    await open(t, customerId: 'd1');
    expect(server.draft.fields['customer_id'], 'd1');
    expect(inside('create-order-customer', 'Phím Vàng'), findsOneWidget);
  });

  testWidgets('đơn đã tạo ở máy khác: báo, chọn soạn đơn mới', (t) async {
    cart('c1', [
      {'unit_id': 'u1'},
    ]);
    await open(t);
    final rev = server.draft.rev;
    await t.runAsync(
      () => server.client().post('/order-draft/place', body: {'rev': rev}),
    );
    await tap(t, 'create-order-place');
    await settle(t);
    expect(find.text('Đơn này đã tạo ở máy khác'), findsOneWidget);
    await tap(t, 'placed-new');
    expect(find.text('Đơn này đã tạo ở máy khác'), findsNothing);
    expect(server.draft.placedAt, hasLength(1));
    expect(key('create-order-dock'), findsNothing);
  });

  testWidgets('mất mạng: báo trên màn, Thử lại gửi tiếp', (t) async {
    cart('c1', [
      {'unit_id': 'u1'},
      {'unit_id': 'u2'},
    ]);
    await open(t);
    server.before = (o) => throw offline(o);
    await tap(t, 'create-order-line-k1');
    await tap(t, 'draft-line-remove');
    expect(key('create-order-unsaved'), findsOneWidget);
    expect(server.draft.fields['lines'], hasLength(2));
    server.before = null;
    await t.tap(find.text('Thử lại'));
    await settle(t);
    expect(key('create-order-unsaved'), findsNothing);
    expect(server.draft.fields['lines'], hasLength(1));
  });

  testWidgets('không có quyền bán: không hiện giỏ', (t) async {
    await open(t, sell: false);
    expect(find.text('Bạn chưa có quyền tạo đơn'), findsOneWidget);
    expect(key('create-order-add'), findsNothing);
  });
}
