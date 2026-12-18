import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/inventory/inventory.dart';
import 'package:omni_app/modules/notifications/application/push_notifications.dart';
import 'package:omni_app/modules/orders/application/orders_providers.dart';
import 'package:omni_app/modules/orders/domain/payment_plan.dart';
import 'package:omni_app/modules/orders/presentation/order_units_page.dart';
import 'package:omni_app/modules/orders/presentation/orders_page.dart';
import 'package:omni_app/modules/orders/presentation/widgets/merge_request_sheet.dart';
import 'package:omni_app/modules/orders/presentation/widgets/order_ui.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session_controller.dart';

import '../inventory/fake_inventory_api.dart';

/// Lịch thu, huỷ đơn chia tiền và gộp đơn trên app (Bản Chính đợt 3B), chạy
/// qua [OrdersApi] thật với máy chủ giả nên kiểm luôn thân yêu cầu.
Map<String, dynamic> _order([Map<String, dynamic> more = const {}]) => {
  'id': 'o1',
  'code': 'DH-0001',
  'customer_id': 'c1',
  'customer_name': 'Nguyễn Hà',
  'status': 'processing',
  'value': 100000000,
  'total': 100000000,
  'paid': 30000000,
  'pay_status': 'partial',
  'lines': [
    {
      'id': 'l1',
      'name': 'YAMAHA U1H',
      'kind': 'unit',
      'unit_id': 'U1',
      'quantity': 1,
      'unit_price': 100000000,
    },
  ],
  ...more,
};

const _plan = [
  {
    'id': 'p1',
    'name': 'Cọc 30%',
    'amount': 30000000,
    'due_on': '2026-12-01',
    'paid': 30000000,
    'due': 0,
    'state': 'paid',
  },
  {
    'id': 'p2',
    'name': 'Khi giao hàng',
    'amount': 60000000,
    'due_on': '2026-12-10',
    'paid': 0,
    'due': 60000000,
    'state': 'overdue',
  },
];

Map<String, dynamic> _row(
  String id, {
  String customer = 'c1',
  String? status,
}) => {
  'id': id,
  'code': id.toUpperCase(),
  'customer_id': customer,
  'customer_name': 'Khách $customer',
  'status': status ?? 'processing',
  'value': 10000000,
  'created_at': '2026-12-16T03:00:00Z',
};

Map<String, dynamic> _request([Map<String, dynamic> more = const {}]) => {
  'id': 'r1',
  'status': 'pending',
  'customer_name': 'Nguyễn Hà',
  'order_ids': ['o1', 'o2'],
  'order_codes': ['DH-0001', 'DH-0002'],
  'reason': 'Khách lấy chung',
  'requested_by_name': 'Thu Trang',
  'created_at': '2026-12-15T03:00:00Z',
  ...more,
};

Map<String, dynamic> _preview({bool mixed = false, Object? vat}) => {
  'status': 'new',
  'lines': [
    {
      'id': 'l1',
      'name': 'YAMAHA U1H',
      'quantity': 1,
      'order_code': 'DH-0001',
      'amount': 100000000,
    },
  ],
  'goods': 110000000,
  'vat_mixed': mixed,
  'vat_amount': vat == '8' ? 8800000 : 0,
  'total': vat == '8' ? 118800000 : 110000000,
  'paid': 30000000,
  'remaining': vat == '8' ? 88800000 : 80000000,
  'notices': ['needs_approval', 'ma_moi_chua_biet'],
};

const _writer = {'orders.read', 'orders.write'};
const _boss = {'orders.read', 'orders.write', 'orders.approve'};

void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  Future<_Server> pump(
    WidgetTester t,
    Widget home, {
    Map<String, dynamic>? order,
    Set<String> perms = _writer,
    void Function(_Server s)? setUp,
  }) async {
    t.view.physicalSize = const Size(390, 2000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final s = _Server(order ?? _order());
    setUp?.call(s);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          ordersApiProvider.overrideWithValue(OrdersApi(ApiClient(s.dio))),
          inventoryApiProvider.overrideWithValue(FakeInventoryApi()),
          orderMoneyAccountsProvider.overrideWith(
            (ref) async => const [
              MoneyAccount(id: 'vcb', name: 'Vietcombank'),
              MoneyAccount(id: 'tm', name: 'Tiền mặt'),
            ],
          ),
          inventoryPermsProvider.overrideWithValue(
            const InventoryPerms(read: true),
          ),
          inventoryTodayProvider.overrideWithValue(DateTime(2026, 12, 17, 9)),
          accessProvider.overrideWithValue(AccessPolicy(perms)),
        ],
        child: MaterialApp(home: home),
      ),
    );
    await t.pumpAndSettle();
    return s;
  }

  const page = OrderUnitsPage(orderId: 'o1');
  Finder key(String k) => find.byKey(ValueKey(k));
  Finder inKey(String k, String text) =>
      find.descendant(of: key(k), matching: find.text(text));
  Future<void> tap(WidgetTester t, String k) async {
    await t.ensureVisible(key(k));
    await t.pumpAndSettle();
    await t.tap(key(k));
    await t.pumpAndSettle();
  }

  /// Lệnh ghi duy nhất đã gửi và thân của nó.
  void expectSent(_Server s, String request, Object? body) {
    expect(s.writes.map((w) => w.$1), [request]);
    expect(s.writes.single.$2, body);
  }

  bool enabled(WidgetTester t, String k) =>
      t.widget<ButtonStyleButton>(key(k)).onPressed != null;

  group('lịch thu', () {
    testWidgets('hiện từng đợt, phần chưa xếp; Ghi thu điền đợt kế tiếp', (
      t,
    ) async {
      await pump(
        t,
        page,
        order: _order({'payment_plan': _plan, 'unplanned': 10000000}),
      );
      expect(inKey('order-plan-p1', 'Đã thu'), findsOneWidget);
      expect(inKey('order-plan-p2', 'Quá hạn'), findsOneWidget);
      expect(inKey('order-unplanned', '10.000.000 ₫'), findsOneWidget);

      await tap(t, 'order-plan-p2');
      expect(find.text('Ghi thu · 60.000.000 ₫'), findsOneWidget);
      expect(inKey('pay-note', 'Khi giao hàng'), findsOneWidget);
      await tap(t, 'pay-full');
      expect(find.text('Ghi thu · 70.000.000 ₫'), findsOneWidget);
    });

    testWidgets('lập theo mẫu rồi lưu đủ tên, tiền, hạn', (t) async {
      final s = await pump(t, page);
      await tap(t, 'order-plan-edit');
      expect(enabled(t, 'plan-save'), isFalse);
      await tap(t, 'plan-template-threeSteps');
      expect(find.text('Lưu 3 đợt'), findsOneWidget);
      await tap(t, 'plan-save');
      expectSent(s, 'PUT /orders/o1/payment-plan', {
        'plan': [
          {'name': 'Cọc 30%', 'amount': 30000000, 'due_on': '2026-12-17'},
          {'name': 'Khi giao hàng', 'amount': 60000000, 'due_on': '2026-12-24'},
          {
            'name': 'Sau giao 30 ngày',
            'amount': 10000000,
            'due_on': '2027-01-23',
          },
        ],
      });
      expect(find.text('Đã lưu lịch thu 3 đợt.'), findsOneWidget);
    });

    testWidgets('người chỉ xem: thấy lịch, không có nút sửa', (t) async {
      await pump(
        t,
        page,
        order: _order({'payment_plan': _plan}),
        perms: const {'orders.read'},
      );
      expect(key('order-plan-p2'), findsOneWidget);
      expect(key('order-plan-edit'), findsNothing);
    });

    test('mẫu chia hết tổng đơn, số lẻ dồn vào đợt cuối', () {
      final p = PlanDraft(
        const [],
        total: 100000001,
        today: DateTime(2026, 12, 17),
      );
      for (final tpl in PlanTemplate.values) {
        final d = p.apply(tpl);
        expect(d.left, 0, reason: tpl.name);
        expect(d.error, isNull, reason: tpl.name);
      }
      final over = p.add().edit(0, amount: 100000002);
      expect(over.error, 'Tổng các đợt vượt tổng đơn.');
      var many = p;
      for (var i = 0; i < PlanDraft.max; i++) {
        many = many.add();
      }
      expect(many.canAdd, isFalse);
    });

    test('số hay thu: bỏ số trùng và số vượt phần còn phải thu', () {
      const next = PlanItem(id: 'p', name: 'Cọc', amount: 50, due: 50);
      final s = paySuggestions(
        plan: const [next],
        batch: (no: 2, due: 50),
        remaining: 80,
      );
      expect(s.map((x) => (x.key, x.amount)), [('plan', 50), ('full', 80)]);
      expect(
        paySuggestions(
          plan: const [next],
          batch: null,
          remaining: 40,
        ).map((x) => x.key),
        ['full'],
      );
    });
  });

  group('huỷ và hoàn', () {
    testWidgets('trả lại đàn thu cũ: chỉ chia phần tiền mặt', (t) async {
      final s = await pump(
        t,
        page,
        order: _order({
          'payments': [
            {'id': 'a', 'amount': 10000000, 'method': 'bank_transfer'},
            {
              'id': 'b',
              'amount': 20000000,
              'method': 'trade_in',
              'source': {'id': 'd1', 'code': 'PM-0028'},
            },
          ],
        }),
      );
      await tap(t, 'order-cancel');
      expect(find.text('Huỷ đơn, hoàn 30.000.000 ₫'), findsOneWidget);
      await tap(t, 'cancel-trade-in-d1');
      await t.tap(find.textContaining('Trả lại').last);
      await t.pumpAndSettle();
      expect(find.text('Huỷ đơn, hoàn 10.000.000 ₫'), findsOneWidget);

      await t.enterText(key('cancel-reason'), 'Khách đổi ý');
      await tap(t, 'cancel-save');
      // Hai tài khoản: chưa chọn thì chưa gửi.
      expect(find.text('Chọn tài khoản chi tiền hoàn.'), findsOneWidget);
      expect(s.writes, isEmpty);
      await tap(t, 'cancel-account');
      await t.tap(find.text('Vietcombank'));
      await t.pumpAndSettle();
      await tap(t, 'cancel-save');
      expectSent(s, 'POST /orders/o1/cancel', {
        'reason': 'Khách đổi ý',
        'refund': 10000000,
        'keep': 0,
        'account_id': 'vcb',
        'trade_ins': [
          {'doc_id': 'd1', 'action': 'return'},
        ],
      });
    });

    testWidgets('lỗi 422 của máy chủ hiện đúng ô, tấm vẫn mở', (t) async {
      await pump(
        t,
        page,
        setUp: (s) => s.errors = {
          'reason': ['Lý do quá ngắn.'],
        },
        order: _order({'paid': 0, 'pay_status': 'unpaid'}),
      );
      await tap(t, 'order-cancel');
      await t.enterText(key('cancel-reason'), 'x');
      await tap(t, 'cancel-save');
      expect(find.text('Lý do quá ngắn.'), findsOneWidget);
      expect(enabled(t, 'cancel-save'), isTrue);
    });

    testWidgets('đơn huỷ còn nợ khách: khối đầu, hoàn nốt', (t) async {
      final s = await pump(
        t,
        page,
        order: _order({
          'status': 'cancelled',
          'payment_plan': _plan,
          'cancel_settlement': {
            'paid': 30000000,
            'refunded': 10000000,
            'kept': 5000000,
            'owed': 15000000,
          },
        }),
      );
      expect(inKey('order-settled', 'Phải trả lại khách'), findsOneWidget);
      expect(inKey('order-settled', '15.000.000 ₫'), findsOneWidget);
      expect(key('order-plan'), findsNothing);

      await tap(t, 'order-refund');
      expect(enabled(t, 'refund-save'), isFalse);
      await tap(t, 'refund-account');
      await t.tap(find.text('Tiền mặt'));
      await t.pumpAndSettle();
      await tap(t, 'refund-save');
      expectSent(s, 'POST /orders/o1/cancel-refunds', {
        'amount': 15000000,
        'date': '2026-12-17',
        'account_id': 'tm',
      });
      expect(find.text('Đã hoàn khách 15.000.000 ₫.'), findsOneWidget);
    });

    testWidgets('đơn huỷ đã hoàn đủ: không còn nút hoàn', (t) async {
      await pump(
        t,
        page,
        order: _order({
          'status': 'cancelled',
          'cancel_settlement': {'paid': 30000000, 'refunded': 30000000},
        }),
      );
      expect(inKey('order-settled', 'Đã thu trước khi huỷ'), findsOneWidget);
      expect(key('order-refund'), findsNothing);
    });
  });

  group('gộp đơn', () {
    testWidgets('người duyệt: chọn đơn, VAT lệch mặc định 8%, gộp ngay', (
      t,
    ) async {
      final s = await pump(
        t,
        page,
        perms: _boss,
        setUp: (s) => s.vatMixed = true,
      );
      await tap(t, 'order-more');
      await tap(t, 'order-merge');
      expect(find.text('Chọn từ hai đơn'), findsOneWidget);
      expect(inKey('merge-order-o3', 'Người bán khác'), findsOneWidget);
      // Đơn bị chặn thì chạm không chọn được.
      await tap(t, 'merge-order-o3');
      expect(find.text('Chọn từ hai đơn'), findsOneWidget);

      await tap(t, 'merge-order-o2');
      expect(find.text('Gộp 2 đơn'), findsOneWidget);
      expect(inKey('merge-money', '118.800.000 ₫'), findsOneWidget);
      expect(
        inKey('merge-notices', 'Có đơn chưa duyệt nên đơn mới phải duyệt lại.'),
        findsOneWidget,
      );
      await tap(t, 'merge-vat-none');
      expect(inKey('merge-money', '118.800.000 ₫'), findsNothing);
      await tap(t, 'merge-save');
      expectSent(s, 'POST /orders/merge', {
        'order_ids': ['o1', 'o2'],
        'vat_mode': 'none',
      });
      expect(find.text('Đã gộp 2 đơn thành DH-0009.'), findsOneWidget);
    });

    testWidgets('người bán: gửi yêu cầu, bắt buộc lý do', (t) async {
      final s = await pump(t, page);
      await tap(t, 'order-more');
      await tap(t, 'order-merge');
      await tap(t, 'merge-order-o2');
      expect(find.text('Gửi yêu cầu gộp'), findsOneWidget);
      await tap(t, 'merge-save');
      expect(find.text('Nhập lý do gộp.'), findsOneWidget);
      await t.enterText(key('merge-reason'), ' Khách lấy chung ');
      await tap(t, 'merge-save');
      expectSent(s, 'POST /order-merge-requests', {
        'order_ids': ['o1', 'o2'],
        'reason': 'Khách lấy chung',
      });
    });

    testWidgets('đơn đã gộp và đơn mới: dẫn sang nhau, không còn lệnh ghi', (
      t,
    ) async {
      await pump(
        t,
        page,
        order: _order({
          'status': 'merged',
          'merged_into': {'id': 'o9', 'code': 'DH-0009'},
          'value': 0,
          'paid': 0,
          'merged_snapshot': {
            'total': 41580000,
            'paid': 10000000,
            'lines': [
              {'name': 'Yamaha U1H', 'quantity': 1},
              {'name': 'Ghế đàn', 'quantity': 2},
            ],
          },
        }),
      );
      expect(inKey('order-merged-into', 'DH-0009'), findsOneWidget);
      expect(key('order-dock'), findsNothing);
      expect(key('order-cancel'), findsNothing);
      expect(key('order-more'), findsNothing);
      // Hàng và tiền lúc gộp thay cho các số đang bằng 0.
      expect(
        inKey('order-merged-total', OrderUi.vnd(41580000)),
        findsOneWidget,
      );
      expect(
        inKey('order-merged-total', OrderUi.vnd(10000000)),
        findsOneWidget,
      );
      expect(inKey('order-merged-lines', 'Ghế đàn'), findsOneWidget);
      expect(inKey('order-merged-lines', '× 2'), findsOneWidget);
      expect(key('order-group-extras'), findsNothing);
    });

    testWidgets('yêu cầu đang chờ hiện trên đơn; người duyệt từ chối', (
      t,
    ) async {
      final s = await pump(
        t,
        page,
        perms: _boss,
        setUp: (s) => s.request = _request({'can_decide': true}),
      );
      await tap(t, 'order-merge-request-r1');
      expect(find.text('Khách lấy chung'), findsOneWidget);
      expect(enabled(t, 'merge-request-approve'), isTrue);
      await tap(t, 'merge-request-reject');
      await tap(t, 'merge-request-reject-save');
      expect(find.text('Nhập lý do từ chối.'), findsOneWidget);
      await t.enterText(key('merge-reject-note'), 'Hai địa chỉ giao');
      await tap(t, 'merge-request-reject-save');
      expectSent(s, 'POST /order-merge-requests/r1/reject', {
        'note': 'Hai địa chỉ giao',
      });
    });

    testWidgets('người gửi rút được, không thấy nút gộp', (t) async {
      final s = await pump(
        t,
        page,
        setUp: (s) => s.request = _request({'can_withdraw': true}),
      );
      await tap(t, 'order-merge-request-r1');
      expect(key('merge-request-approve'), findsNothing);
      await tap(t, 'merge-request-withdraw');
      expect(s.writes.last.$1, 'POST /order-merge-requests/r1/withdraw');
    });

    testWidgets('mở từ chuông cũ: yêu cầu đã xử lý chỉ hiện kết quả', (
      t,
    ) async {
      final s = await pump(
        t,
        const Scaffold(body: MergeRequestSheet(id: 'r1')),
        perms: _boss,
        setUp: (s) => s.request = _request({
          'status': 'approved',
          'result_order_id': 'o9',
          'result_order_code': 'DH-0009',
        }),
      );
      expect(
        inKey('merge-request-outcome', 'Đã gộp thành DH-0009.'),
        findsOneWidget,
      );
      expect(find.text('Mở DH-0009'), findsOneWidget);
      expect(key('merge-request-approve'), findsNothing);
      expect(s.writes, isEmpty);
    });

    testWidgets('danh sách: chọn nhiều, chỉ gộp đơn cùng khách', (t) async {
      await pump(
        t,
        const OrdersPage(),
        perms: _boss,
        setUp: (s) => s.rows = [
          _row('o1'),
          _row('o2', status: 'new'),
          _row('o4', customer: 'c2'),
          _row('o5', status: 'completed'),
        ],
      );
      await tap(t, 'orders-more');
      await tap(t, 'orders-select');
      await tap(t, 'order-row-o5');
      expect(find.text('0 đơn'), findsOneWidget);
      await tap(t, 'order-row-o1');
      await tap(t, 'order-row-o4');
      expect(find.text('Chỉ gộp đơn chưa giao của cùng khách'), findsOneWidget);
      expect(enabled(t, 'orders-merge'), isFalse);
      await tap(t, 'order-row-o4');
      await tap(t, 'order-row-o2');
      // Có đơn chờ duyệt: Duyệt là nút chính, Gộp là nút phụ.
      expect(find.text('Duyệt đơn'), findsOneWidget);
      await tap(t, 'orders-merge');
      expect(key('merge-candidates'), findsOneWidget);
      expect(find.text('Gộp 2 đơn'), findsWidgets);
    });

    testWidgets('danh sách: ⋮ mở yêu cầu gộp đang chờ', (t) async {
      await pump(
        t,
        const OrdersPage(),
        perms: _boss,
        setUp: (s) => s
          ..rows = [_row('o1')]
          ..request = _request({'can_decide': true}),
      );
      await tap(t, 'orders-more');
      expect(find.text('Yêu cầu gộp · 1'), findsOneWidget);
      await tap(t, 'orders-merge-requests');
      expect(key('merge-request-approve'), findsOneWidget);
    });
  });

  group('Bản Chính 6A — giữ hàng', () {
    // Hôm nay 17/12/2026 (inventoryTodayProvider); đơn chưa cọc giữ tới 15/12.
    Map<String, dynamic> late([Map<String, dynamic> more = const {}]) => _order(
      {'paid': 0, 'pay_status': 'unpaid', 'hold_until': '2026-12-15', ...more},
    );

    testWidgets('quá hạn, chưa cọc: dải + Gia hạn +7 gửi extend-hold', (
      t,
    ) async {
      final s = await pump(t, page, order: late());
      expect(
        find.textContaining(
          'Hết hạn giữ hàng từ 15/12/2026',
          findRichText: true,
        ),
        findsOneWidget,
      );
      await tap(t, 'order-hold-extend');
      // Đã quá hạn → cộng từ hôm nay; mặc định +3.
      expect(find.text('Giữ đến 20/12/2026'), findsOneWidget);
      await tap(t, 'order-hold-plus-7');
      expect(find.text('Giữ đến 24/12/2026'), findsOneWidget);
      await tap(t, 'order-hold-save');
      expectSent(s, 'POST /orders/o1/extend-hold', {
        'hold_until': '2026-12-24',
      });
      expect(find.text('DH-0001 giữ đến 24/12/2026.'), findsOneWidget);
    });

    testWidgets('máy chủ chặn quá hạn công ty: câu lỗi trong sheet', (t) async {
      final s = await pump(t, page, order: late());
      await tap(t, 'order-hold-extend');
      s.errors = {
        'hold_until': ['Đơn chưa cọc giữ tối đa 5 ngày.'],
      };
      await tap(t, 'order-hold-save');
      expect(
        find.textContaining(
          'Đơn chưa cọc giữ tối đa 5 ngày.',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(key('order-hold-save'), findsOneWidget);
    });

    testWidgets('Nhả hàng: hỏi rồi gửi release-hold', (t) async {
      final s = await pump(t, page, order: late());
      await tap(t, 'order-hold-release');
      expect(find.text('Nhả hàng của DH-0001?'), findsOneWidget);
      expect(
        find.text(
          'Nguyễn Hà chưa cọc. 1 món trở lại bán, đơn chuyển sang Đã huỷ.',
        ),
        findsOneWidget,
      );
      await t.tap(find.text('Nhả 1 món'));
      await t.pumpAndSettle();
      expectSent(s, 'POST /orders/o1/release-hold', null);
      expect(find.text('Đã nhả hàng của DH-0001.'), findsOneWidget);
    });

    testWidgets('Giữ tiếp: không gửi gì', (t) async {
      final s = await pump(t, page, order: late());
      await tap(t, 'order-hold-release');
      await t.tap(find.text('Giữ tiếp'));
      await t.pumpAndSettle();
      expect(s.writes, isEmpty);
    });

    testWidgets('đã cọc, chưa quá hạn hoặc chỉ đọc: không có dải', (t) async {
      await pump(t, page, order: late({'paid': 5000000}));
      expect(key('order-hold-late'), findsNothing);
      await pump(t, page, order: late({'hold_until': '2026-12-18'}));
      expect(key('order-hold-late'), findsNothing);
      await pump(t, page, order: late(), perms: const {'orders.read'});
      expect(key('order-hold-late'), findsNothing);
    });
  });

  group('thông báo', () {
    test('push đơn hàng và yêu cầu gộp mở đúng chỗ, đi kênh Công việc', () {
      final o = PushIntent.fromData({'type': 'order', 'order_id': 'o1'});
      expect((o?.target, o?.id), (PushTarget.order, 'o1'));
      final m = PushIntent.fromData({
        'type': 'order_merge_request',
        'merge_request_id': 'r1',
        'order_id': 'o9',
      });
      expect((m?.target, m?.id), (PushTarget.mergeRequest, 'r1'));
      for (final i in [o!, m!]) {
        expect(i.target.worksChannel, isTrue);
        expect(i.target.isHr, isFalse);
      }
      expect(PushIntent.fromData({'type': 'order'}), isNull);
    });

    test('dòng chuông: theo metadata, thiếu thì theo đối tượng liên quan', () {
      final a = PushIntent.orderFromInApp(
        entityType: 'order_merge_request',
        entityId: 'r1',
      );
      expect((a?.target, a?.id), (PushTarget.mergeRequest, 'r1'));
      final b = PushIntent.orderFromInApp(
        entityType: 'order',
        entityId: 'cu',
        metadata: {'type': 'order', 'order_id': 'o1'},
      );
      expect((b?.target, b?.id), (PushTarget.order, 'o1'));
      expect(
        PushIntent.orderFromInApp(entityType: 'task', entityId: 't1'),
        isNull,
      );
    });
  });
}

class _Server implements HttpClientAdapter {
  _Server(this.order);

  final Map<String, dynamic> order;
  List<Map<String, dynamic>> rows = const [];
  Map<String, dynamic>? request;
  Map<String, List<String>>? errors;
  bool vatMixed = false;
  final writes = <(String, Object?)>[];

  Dio get dio =>
      Dio(BaseOptions(baseUrl: 'http://api.test'))..httpClientAdapter = this;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path.replaceFirst('/api/v1', '');
    final preview = path == '/orders/merge/preview';
    final write = options.method != 'GET' && !preview;
    if (write) writes.add(('${options.method} $path', options.data));
    final failed = write && errors != null;
    final request = this.request;
    final Object data = switch (path) {
      '/orders' => rows,
      '/orders/merge/preview' => _preview(
        mixed: vatMixed,
        vat: (options.data as Map)['vat_mode'],
      ),
      '/orders/merge' => {'id': 'o9', 'code': 'DH-0009'},
      '/order-merge-requests' =>
        write || request != null ? [?request] : const <Object>[],
      '/orders/o1/merge-candidates' => {
        'order': _row('o1'),
        'candidates': [
          _row('o2'),
          {..._row('o3'), 'reason': 'other_seller'},
        ],
      },
      _ when path.endsWith('/units') => {
        'units': [
          {'id': 'U1', 'label': 'YAMAHA U1H', 'bucket': 'ready'},
        ],
      },
      _ when path.startsWith('/order-merge-requests/') =>
        request ?? const <String, Object>{},
      _ => order,
    };
    return ResponseBody.fromString(
      jsonEncode(
        failed
            ? {'success': false, 'message': 'Không hợp lệ.', 'errors': errors}
            : {'success': true, 'data': data},
      ),
      failed ? 422 : 200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
