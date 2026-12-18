import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/design/components/components.dart';
import 'package:omni_app/modules/inventory/application/kho_providers.dart';
import 'package:omni_app/modules/inventory/application/kho_out_providers.dart';
import 'package:omni_app/modules/inventory/domain/kho_models.dart';
import 'package:omni_app/modules/inventory/presentation/kho_out_page.dart';
import 'package:omni_app/modules/inventory/presentation/kho_returns_page.dart';
import 'package:omni_app/modules/inventory/presentation/kho_vat_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

/// Xuất hàng (KHO-6, artifact kho-out · kho-out-filter · kho-returns ·
/// kho-doc-new · kho-vat · kho-vat-select · kho-vat-rate · kho-confirm-doc;
/// web `out-page.tsx`, `returns-page.tsx`, `vat-page.tsx`,
/// `invoice-dialog.tsx`).
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  const allPerms = {
    'kho.read',
    'kho.write',
    'kho.cost',
    'kho.close',
    'kho.adjust',
  };
  const allCaps = {'kho', 'kho.dot3a', 'kho.dot4', 'kho.invoices'};

  // ------------------------------------------------------------ dữ liệu giả

  final xk204 = {
    'id': 'xk-204',
    'type': 'XK',
    'code': 'XK-0204',
    'date': '2026-12-05',
    'status': 'posted',
    'ref': {'order_id': 'dh-139'},
    'order_money': {'total': 44400000, 'paid': 24400000, 'due': 20000000},
    'lines': [
      {
        'unit_id': 'u-w106',
        'name': 'YAMAHA W106',
        'brand': 'YAMAHA',
        'model': 'W106',
        'serial': 'W3006104',
        'price': 42000000,
        'cost': 32200000,
        'vat': 0,
        'revalue': 0,
        'returned': false,
        'invoice': {'status': 'none'},
      },
    ],
    'qty_lines': [
      {
        'item_id': 'i-ghe',
        'name': 'Ghế piano BC-1',
        'qty': 2,
        'returned_qty': 0,
        'price': 1200000,
        'cost': 900000,
        'vat': 0,
      },
    ],
  };
  final xk198 = {
    'id': 'xk-198',
    'type': 'XK',
    'code': 'XK-0198',
    'date': '2026-11-28',
    'status': 'posted',
    'ref': {'order_id': 'dh-128'},
    'order_money': {'total': 0, 'paid': 0, 'due': 0},
    'lines': [
      {
        'unit_id': 'u-ks2f',
        'name': 'KAWAI KS-2F',
        'serial': '2210744',
        'price': 31500000,
        'cost': 21000000,
        'returned': true,
      },
    ],
    'qty_lines': [],
  };
  final orders = {
    'dh-139': {
      'id': 'dh-139',
      'code': 'DH-2026-0139',
      'customer_name': 'Lê Hoàng Nam',
    },
    'dh-128': {
      'id': 'dh-128',
      'code': 'DH-2026-0128',
      'customer_name': 'Lê Thu Hà',
    },
    'dh-131': {
      'id': 'dh-131',
      'code': 'DH-2026-0131',
      'customer_name': 'Trần Quốc Bảo',
    },
  };
  final meta = {
    'warehouses': [
      {'id': 'w1', 'name': 'Kho chính', 'is_default': true},
      {'id': 'w2', 'name': 'Kho Q7'},
    ],
    'multi_warehouse': true,
    'kinds': [],
    'can': {'write': true, 'cost': true},
    'doc_types': [],
    'locked_through': '2026-10',
  };

  Map<String, Object? Function(RequestOptions)> orderRoutes() => {
    for (final e in orders.entries) 'GET /orders/${e.key}': (_) => e.value,
  };

  // ------------------------------------------------------------ miền

  group('miền: Hàng đã giao', () {
    test('dòng XK: giá gồm VAT, giá vốn + đánh giá lại, hàng mới trả', () {
      final rows = KhoOutRow.ofDoc({
        ...xk204,
        'lines': [
          {
            ...(xk204['lines']! as List).first as Map<String, dynamic>,
            'vat': 3360000,
            'revalue': 500000,
            'invoice': {'status': 'issued', 'no': '0001291'},
          },
        ],
        'qty_lines': [
          {
            'item_id': 'i-ghe',
            'name': 'Ghế piano BC-1',
            'qty': 4,
            'returned_qty': 1,
            'price': 1000000,
            'cost': 600000,
            'vat': 400000,
          },
          {
            'item_id': 'i-led',
            'name': 'Đèn piano LED',
            'qty': 2,
            'returned_qty': 2,
            'price': 500000,
          },
        ],
      });
      expect(rows.first.price, 45360000);
      expect(rows.first.cost, 32700000);
      expect(rows.first.profit, 12660000);
      expect(rows.first.due, 20000000);
      expect(rows.first.orderId, 'dh-139');
      expect(rows.first.invoice?.label, 'Đã xuất');
      // Trả một phần: 3 chiếc còn lại, VAT chia theo số chiếc.
      expect(rows[1].qty, 3);
      expect(rows[1].returnedQty, 1);
      expect(rows[1].price, 3300000);
      expect(rows[1].cost, 1800000);
      expect(rows[1].returned, isFalse);
      // Trả hết: dòng xám ghi số đã giao, không lãi.
      expect(rows[2].qty, 2);
      expect(rows[2].returned, isTrue);
      expect(rows[2].profit, isNull);
    });

    test('Thu tiền lọc trên máy; dòng đầu của đơn; bảng Excel', () {
      final rows = [...KhoOutRow.ofDoc(xk204), ...KhoOutRow.ofDoc(xk198)];
      expect(khoOutVisible(rows, pay: KhoOutPay.owing).length, 2);
      expect(khoOutVisible(rows, pay: KhoOutPay.paid), isEmpty);
      expect(khoOutVisible(rows).length, 3);
      final first = khoOutFirstOfOrder(rows);
      expect(first, contains(rows[0].key));
      expect(first, isNot(contains(rows[1].key)), reason: 'cùng đơn');
      expect(khoOutDayGroups(rows).map((g) => g.date), [
        '2026-12-05',
        '2026-11-28',
      ]);
      final table = khoOutExcelRows(
        rows,
        kindName: (_) => null,
        customer: (id) => id == 'dh-139' ? 'Lê Hoàng Nam' : null,
        orderCode: (id) => id == 'dh-139' ? 'DH-2026-0139' : null,
        cost: true,
        dot4: false,
      );
      expect(table.first.keys, [
        'Ngày giao',
        'Khách hàng',
        'Hãng',
        'Model',
        'Serial / số lượng',
        'Giá bán',
        'Giá vốn',
        'Lãi',
        'Mã đơn',
        'Khách đã trả',
      ]);
      expect(table.first['Ngày giao'], '05/12/2026');
      expect(table[1]['Serial / số lượng'], 2);
      expect(table.last['Khách đã trả'], 'Có');
      expect(table.last['Lãi'], '');
    });
  });

  group('miền: Khách trả + hóa đơn', () {
    test('giá trị trả, thân phiếu, dòng "Sau khi trả"', () {
      final d = KhoDelivery.fromJson(xk204);
      const pick = KhoReturnPick(units: {'u-w106'}, items: {'i-ghe': 1});
      expect(pick.count, 2);
      expect(pick.value(d), 43200000);
      expect(
        khoReturnBody(
          orderId: 'dh-139',
          date: '2026-12-07',
          warehouseId: 'w1',
          unitIds: pick.unitIds(d),
          items: pick.itemBody(d),
          refund: 0,
          accountId: 'ma-vcb',
          reason: '  ',
        ),
        {
          'order_id': 'dh-139',
          'date': '2026-12-07',
          'warehouse_id': 'w1',
          'unit_ids': ['u-w106'],
          'items': [
            {'item_id': 'i-ghe', 'qty': 1},
          ],
          'refund': 0,
          'account_id': null,
          'reason': null,
          'refurb_unit_ids': ['u-w106'],
        },
      );
      final after = khoReturnAfter(d.money!, 43200000, 23200000);
      expect(after.left, 1200000);
      expect(after.diff, 0, reason: 'đơn đã thu đủ');
      expect(
        KhoReturnPreviewKey(
          orderId: 'o',
          date: 'd',
          unitIds: const ['a'],
          items: const [],
        ),
        KhoReturnPreviewKey(
          orderId: 'o',
          date: 'd',
          unitIds: const ['a'],
          items: const [],
        ),
      );
    });

    test('hóa đơn: chỉ gửi trường đã đổi; tỉ giá; tháng khoá sổ', () {
      const inv = KhoUnitInvoice(
        status: 'created',
        no: '0001284',
        date: '2026-12-03',
        price: 31000000,
        vr: '8',
      );
      final init = KhoInvoiceDraft.of(inv);
      expect(
        khoInvoiceChanges(
          init: init,
          draft: init.copyWith(status: 'issued', no: ' 0001284 '),
          today: '2026-12-07',
          full: true,
        ),
        {'status': 'issued'},
      );
      // Bật từ Chưa xuất: ngày mặc định hôm nay, thuế suất mặc định 10%.
      final none = KhoInvoiceDraft.of(KhoUnitInvoice.none);
      expect(
        khoInvoiceChanges(
          init: none,
          draft: none.copyWith(status: 'issued', no: '0001291'),
          today: '2026-12-07',
          full: true,
          rate: 178.5,
          rateChanged: true,
        ),
        {
          'status': 'issued',
          'no': '0001291',
          'date': '2026-12-07',
          'vr': '10',
          'rate': 178.5,
        },
      );
      expect(khoRateText(172.5), '172,5');
      expect(khoRateText(1212.25), '1.212,25');
      final rows = [
        KhoInvoiceRow.fromJson({
          'id': 'a',
          'invoice': {'status': 'issued', 'date': '2026-10-28'},
        }),
        KhoInvoiceRow.fromJson({
          'id': 'b',
          'invoice': {'status': 'none'},
        }),
      ];
      expect(
        khoInvoiceLockedCount(
          rows,
          issued: true,
          lockedThrough: '2026-10',
          today: '2026-12-07',
        ),
        1,
      );
    });
  });

  // ------------------------------------------------------------ màn

  Future<_Api> pump(
    WidgetTester t,
    Widget home,
    _Api api, {
    Set<String> perms = allPerms,
    Set<String> caps = allCaps,
  }) async {
    t.view.physicalSize = const Size(390, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final dio = Dio(BaseOptions(baseUrl: 'http://api.test'))
      ..httpClientAdapter = api;
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          khoApiProvider.overrideWithValue(KhoApi(ApiClient(dio))),
          khoTodayProvider.overrideWithValue('2026-12-07'),
          sessionProvider.overrideWithValue(
            Session(
              status: SessionStatus.authenticated,
              policy: AccessPolicy(perms),
              apiCapabilities: caps,
            ),
          ),
        ],
        child: MaterialApp(home: home),
      ),
    );
    await t.pumpAndSettle();
    return api;
  }

  group('Hàng đã giao', () {
    _Api api({int total = 2}) => _Api({
      'GET /kho/meta': (_) => meta,
      'GET /kho/docs': (o) => _Raw({
        'data': o.queryParameters['page'] == 2 ? <Object>[] : [xk204, xk198],
        'meta': {'total': total, 'page': o.queryParameters['page']},
      }),
      'GET /kho/docs/summary': (_) => {
        'orders': 2,
        'units': 1,
        'qty': 2,
        'price': 44400000,
        'cost': 34000000,
        'profit': 10400000,
        'receivable': 20000000,
        'receivable_orders': 1,
      },
      ...orderRoutes(),
    });

    testWidgets('ô tổng máy chủ, khách · đơn, Còn phải thu, cùng đơn', (
      t,
    ) async {
      final server = await pump(t, const KhoOutPage(), api());
      final docs = server.gets.firstWhere((g) => g.$1 == '/kho/docs');
      expect(docs.$2['type'], 'XK');
      expect(docs.$2['from'], '2026-09-08');
      expect(docs.$2['with_returned'], 1);
      expect(docs.$2['per_page'], 100);
      final total = find.byKey(const ValueKey('kho-out-total'));
      Finder inTotal(String s) =>
          find.descendant(of: total, matching: find.text(s));
      expect(inTotal('44.400.000đ'), findsOneWidget);
      expect(inTotal('3 món · 2 đơn'), findsOneWidget);
      expect(inTotal('10.400.000đ'), findsOneWidget);
      expect(inTotal('20.000.000đ'), findsOneWidget);
      expect(
        find.textContaining('W3006104 · Lê Hoàng Nam · DH-2026-0139'),
        findsOneWidget,
      );
      expect(find.text('Còn 20.000.000đ'), findsOneWidget);
      expect(find.text('cùng đơn'), findsOneWidget);
      expect(find.text('Ghế piano BC-1 × 2'), findsOneWidget);
      expect(find.text('Khách đã trả'), findsOneWidget);
      expect(find.textContaining('không tính tổng'), findsOneWidget);
      // Đã hiện hết: không cắt ở 100 phiếu.
      expect(find.byKey(const ValueKey('kho-out-end')), findsOneWidget);
      // Viên Còn phải thu: chỉ dòng của đơn còn nợ.
      final owing = find.byKey(const ValueKey('kho-out-pay-owing'));
      await t.ensureVisible(owing);
      await t.pumpAndSettle();
      await t.tap(owing);
      await t.pumpAndSettle();
      expect(find.text('KAWAI KS-2F'), findsNothing);
      expect(find.text('YAMAHA W106'), findsOneWidget);
    });

    testWidgets('quá 100 phiếu: tải trang sau, không cắt', (t) async {
      final server = await pump(t, const KhoOutPage(), api(total: 150));
      final more = find.byKey(const ValueKey('kho-out-load-more'));
      await t.ensureVisible(more);
      await t.tap(more);
      await t.pumpAndSettle();
      expect(server.gets.where((g) => g.$1 == '/kho/docs').last.$2['page'], 2);
    });
  });

  group('Khách trả hàng', () {
    final th9 = {
      'id': 'th-9',
      'type': 'TH',
      'code': 'TH-0009',
      'date': '2026-12-01',
      'status': 'posted',
      'warehouse_id': 'w1',
      'reason': 'Khách đổi ý',
      'ref': {'order_id': 'dh-128'},
      'meta': {'refund': 31500000},
      'lines': [
        {'unit_id': 'u-ks2f', 'name': 'KAWAI KS-2F', 'price': 31500000},
      ],
      'qty_lines': [],
    };
    final th7 = {
      ...th9,
      'id': 'th-7',
      'code': 'TH-0007',
      'status': 'cancelled',
      'meta': {'refund': 0},
      'lines': [],
      'qty_lines': [
        {
          'item_id': 'i-ghe',
          'name': 'Ghế piano BC-1',
          'qty': 1,
          'price': 1200000,
        },
      ],
    };

    _Api api({Object? reply, List<Object>? accounts}) => _Api({
      'GET /kho/meta': (_) => meta,
      'GET /kho/docs': (o) => o.queryParameters['type'] == 'TH'
          ? [th9, th7]
          : _Raw({
              'data': [xk204],
              'meta': {'total': 1},
            }),
      'GET /kho/docs/summary': (_) => {
        'docs': 2,
        'units': 1,
        'qty': 1,
        'refund': 32350000,
      },
      'GET /kho/money-accounts': (_) =>
          accounts ??
          [
            {'id': 'ma-vcb', 'name': 'Vietcombank'},
          ],
      'POST /kho/returns/preview': (_) => {
        'value': 43200000,
        'refund_max': 23200000,
      },
      'POST /kho/returns': (_) =>
          reply ??
          {
            'id': 'th-10',
            'code': 'TH-0010',
            'type': 'TH',
            'lines': [],
            'qty_lines': [],
            'meta': {
              'refund': 23200000,
              'refurb_reset': {
                'created': {'u-w106': 't1'},
                'skipped': {},
              },
            },
          },
      'POST /kho/docs/th-9/void-request': (_) => {
        'doc': {...th9, 'status': 'cancelled'},
        'requested': false,
      },
      ...orderRoutes(),
    });

    testWidgets('ô tổng mọi phiếu, phiếu huỷ xám, huỷ phiếu có khoá', (
      t,
    ) async {
      final server = await pump(t, const KhoReturnsPage(), api());
      expect(find.text('32.350.000đ'), findsOneWidget);
      expect(find.text('2 phiếu'), findsOneWidget);
      expect(find.text('Lê Thu Hà · KAWAI KS-2F'), findsOneWidget);
      expect(find.text('hoàn 31.500.000đ'), findsOneWidget);
      expect(find.text('Đã huỷ'), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-returns-add')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-return-th-9')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-void')));
      await t.pumpAndSettle();
      // Bản Chính 5B-2: sheet chi tiết đóng, sheet lý do mở (một sheet).
      expect(find.text('Huỷ phiếu TH-0009?'), findsOneWidget);
      expect(
        find.textContaining('Khoản hoàn 31.500.000đ gỡ khỏi đơn.'),
        findsOneWidget,
      );
      await t.enterText(
        find.byKey(const ValueKey('kho-void-reason')),
        'Nhận nhầm hàng trả',
      );
      await t.pump();
      await t.tap(find.byKey(const ValueKey('kho-void-save')));
      await t.pumpAndSettle();
      expect(server.writes.single.$1, 'POST /kho/docs/th-9/void-request');
      expect(server.writes.single.$2, {'reason': 'Nhận nhầm hàng trả'});
      expect(server.keys.single, isNotEmpty);
      expect(find.text('Đã huỷ TH-0009.'), findsOneWidget);
    });

    testWidgets('không kho.close: không có Huỷ phiếu; không kho.write: '
        'không nhận hàng', (t) async {
      await pump(
        t,
        const KhoReturnsPage(),
        api(),
        perms: const {'kho.read', 'kho.cost'},
      );
      expect(find.byKey(const ValueKey('kho-returns-add')), findsNothing);
      await t.tap(find.byKey(const ValueKey('kho-return-th-9')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-void')), findsNothing);
    });

    Future<void> fill(WidgetTester t) async {
      await t.tap(find.text('mở'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-ret-new-delivery')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-ret-delivery-xk-204')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-ret-unit-u-w106')));
      await t.pumpAndSettle();
      final ghe = find.byKey(const ValueKey('kho-ret-item-i-ghe'));
      await t.tap(find.descendant(of: ghe, matching: find.byTooltip('Thêm')));
      await t.pumpAndSettle();
    }

    testWidgets('lần giao → cây + số hàng mới → hoàn = trần máy chủ → POST', (
      t,
    ) async {
      final server = await pump(t, const _Launcher(), api());
      await fill(t);
      final preview = server.writes.lastWhere(
        (w) => w.$1 == 'POST /kho/returns/preview',
      );
      expect(preview.$2, {
        'order_id': 'dh-139',
        'date': '2026-12-07',
        'unit_ids': ['u-w106'],
        'items': [
          {'item_id': 'i-ghe', 'qty': 1},
        ],
      });
      final refund = t.widget<OmniGroupRow>(
        find.byKey(const ValueKey('kho-ret-new-refund')),
      );
      expect(refund.value, '23.200.000đ');
      expect(
        find.textContaining('Tối đa 23.200.000đ: phần khách đã trả'),
        findsOneWidget,
      );
      expect(find.textContaining('đơn đã thu đủ'), findsOneWidget);
      final save = find.byKey(const ValueKey('kho-ret-new-save'));
      expect(find.text('Nhận 2 món'), findsOneWidget);
      await t.ensureVisible(save);
      await t.tap(save);
      await t.tap(save, warnIfMissed: false);
      await t.pumpAndSettle();
      final posts = server.writes.where((w) => w.$1 == 'POST /kho/returns');
      expect(posts.length, 1);
      expect(posts.single.$2, {
        'order_id': 'dh-139',
        'date': '2026-12-07',
        'warehouse_id': 'w1',
        'unit_ids': ['u-w106'],
        'items': [
          {'item_id': 'i-ghe', 'qty': 1},
        ],
        'refund': 23200000,
        'account_id': 'ma-vcb',
        'reason': null,
        'refurb_unit_ids': ['u-w106'],
      });
      expect(server.keys, isNotEmpty);
      expect(
        find.text('Đã nhận hàng trả · TH-0010. Đã mở 1 việc tân trang.'),
        findsOneWidget,
      );
    });

    testWidgets('Bản Chính 5B-2: tắt "Cần tân trang lại" của cây → '
        'refurb_unit_ids rỗng', (t) async {
      final server = await pump(t, const _Launcher(), api());
      await fill(t);
      final sw = find.byKey(const ValueKey('kho-ret-refurb-switch-u-w106'));
      await t.ensureVisible(sw);
      await t.tap(sw);
      await t.pumpAndSettle();
      final save = find.byKey(const ValueKey('kho-ret-new-save'));
      await t.ensureVisible(save);
      await t.tap(save);
      await t.pumpAndSettle();
      final post = server.writes.lastWhere((w) => w.$1 == 'POST /kho/returns');
      expect((post.$2! as Map)['refurb_unit_ids'], isEmpty);
    });

    testWidgets('gõ quá trần: báo ngay, khoá nút', (t) async {
      await pump(t, const _Launcher(), api());
      await fill(t);
      await t.tap(find.byKey(const ValueKey('kho-ret-new-refund')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('inv-key-0')));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('inv-keypad-done')));
      await t.pumpAndSettle();
      final refund = t.widget<OmniGroupRow>(
        find.byKey(const ValueKey('kho-ret-new-refund')),
      );
      expect(
        refund.error,
        'Số tiền hoàn không được vượt 23.200.000đ (phần khách đã trả cho '
        'hàng trả lại).',
      );
      final save = t.widget<FilledButton>(
        find.byKey(const ValueKey('kho-ret-new-save')),
      );
      expect(save.onPressed, isNull);
    });

    testWidgets('422: câu của máy chủ dưới ô Ngày nhận lại', (t) async {
      await pump(
        t,
        const _Launcher(),
        api(
          reply: const _Reply(422, {
            'message': 'Ngày thuộc kỳ đã khoá sổ.',
            'errors': {
              'date': ['Ngày thuộc kỳ đã khoá sổ.'],
            },
          }),
        ),
      );
      await fill(t);
      final save = find.byKey(const ValueKey('kho-ret-new-save'));
      await t.ensureVisible(save);
      await t.tap(save);
      await t.pumpAndSettle();
      final date = t.widget<OmniGroupRow>(
        find.byKey(const ValueKey('kho-ret-new-date')),
      );
      expect(date.error, 'Ngày thuộc kỳ đã khoá sổ.');
      expect(save, findsOneWidget);
    });

    testWidgets('có tiền + hai tài khoản: chưa chọn thì khoá nút', (t) async {
      await pump(
        t,
        const _Launcher(),
        api(
          accounts: [
            {'id': 'ma-vcb', 'name': 'Vietcombank'},
            {'id': 'ma-cash', 'name': 'Tiền mặt'},
          ],
        ),
      );
      await fill(t);
      final account = t.widget<OmniGroupRow>(
        find.byKey(const ValueKey('kho-ret-new-account')),
      );
      expect(account.error, 'Chọn tài khoản');
      final save = t.widget<FilledButton>(
        find.byKey(const ValueKey('kho-ret-new-save')),
      );
      expect(save.onPressed, isNull);
    });
  });

  group('Xuất hóa đơn VAT', () {
    Map<String, Object?> row(
      String id,
      String model, {
      String sale = 'delivered',
      Map<String, Object?> invoice = const {'status': 'none'},
    }) => {
      'id': id,
      'brand': 'YAMAHA',
      'model': model,
      'serial': 'S-$id',
      'sale': sale,
      'invoice_jpy': 92000,
      'rate': 178.5,
      'rate_set': false,
      'lot_rate': 178.5,
      'invoice_vnd': 16422000,
      'sale_price': 42000000,
      'invoice': invoice,
    };

    _Api api({Object? putReply}) => _Api({
      'GET /kho/meta': (_) => meta,
      'GET /kho/invoices': (_) => _Raw({
        'data': [
          row('u1', 'W106'),
          row('u2', 'U1M', invoice: {'status': 'none', 'date': null}),
          row('u3', 'U3H', sale: 'available'),
        ],
        'meta': {
          'total': 3,
          'page': 1,
          'counts': {'all': 88, 'none': 23, 'created': 4, 'issued': 61},
          'kpi': {
            'none_vnd': 377706000,
            'created_price': 0,
            'issued_price': 0,
            'jpy': 8540000,
            'vnd': 1524390000,
          },
          'truncated': false,
        },
      }),
      'PUT /kho/units/u1/invoice': (_) =>
          putReply ??
          row('u1', 'W106', invoice: {'status': 'issued', 'no': '0001291'}),
      'POST /kho/units/invoice-mark': (_) => {'updated': 1, 'locked': 1},
      'POST /kho/units/invoice-rate': (_) => {'updated': 23},
    });

    testWidgets('tab có số, nhóm Trong kho / Đã giao, sheet lưu trường đổi', (
      t,
    ) async {
      final server = await pump(t, const KhoVatPage(), api());
      expect(
        server.gets.firstWhere((g) => g.$1 == '/kho/invoices').$2['status'],
        'none',
      );
      expect(find.text('1.524.390.000đ'), findsOneWidget);
      expect(find.text('88 cây đang lọc'), findsOneWidget);
      expect(find.text('ĐÃ GIAO · 2'), findsOneWidget);
      expect(find.text('ĐANG TRONG KHO · 1'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-vat-row-u1')));
      await t.pumpAndSettle();
      expect(find.text('Tình trạng xuất hóa đơn'), findsOneWidget);
      await t.tap(find.text('Đã xuất').last);
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('kho-inv-no')), '0001291');
      await t.tap(find.byKey(const ValueKey('kho-inv-save')));
      await t.pumpAndSettle();
      expect(server.writes.single.$1, 'PUT /kho/units/u1/invoice');
      expect(server.writes.single.$2, {
        'status': 'issued',
        'no': '0001291',
        'date': '2026-12-07',
        'vr': '10',
      });
      expect(server.keys.single, isNotEmpty);
      expect(find.text('Đã lưu tình trạng xuất hóa đơn.'), findsOneWidget);
    });

    testWidgets('422 trong sheet: câu dưới ô Số hóa đơn, sheet ở lại', (
      t,
    ) async {
      await pump(
        t,
        const KhoVatPage(),
        api(
          putReply: const _Reply(422, {
            'message': 'Số hóa đơn quá dài.',
            'errors': {
              'no': ['Số hóa đơn quá dài.'],
            },
          }),
        ),
      );
      await t.tap(find.byKey(const ValueKey('kho-vat-row-u1')));
      await t.pumpAndSettle();
      await t.tap(find.text('Đã tạo').last);
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('kho-inv-no')), 'X');
      await t.tap(find.byKey(const ValueKey('kho-inv-save')));
      await t.pumpAndSettle();
      expect(find.text('Số hóa đơn quá dài.'), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-inv-save')), findsOneWidget);
    });

    testWidgets('chọn nhiều → Đánh dấu đã xuất; báo cây tháng khoá sổ', (
      t,
    ) async {
      final server = await pump(t, const KhoVatPage(), api());
      await t.tap(find.byKey(const ValueKey('kho-vat-select-1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-vat-row-u1')));
      await t.tap(find.byKey(const ValueKey('kho-vat-row-u2')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-vat-mark')));
      await t.pumpAndSettle();
      expect(server.writes.single.$1, 'POST /kho/units/invoice-mark');
      expect(server.writes.single.$2, {
        'ids': ['u1', 'u2'],
        'issued': true,
      });
      expect(server.keys.single, isNotEmpty);
      expect(
        find.text(
          'Đã đánh dấu đã xuất hóa đơn 1 cây. 1 cây thuộc tháng đã khoá '
          'sổ, không đổi.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('⋯ Điền tỉ giá: "172,5" là thập phân, chỉ cây chưa có', (
      t,
    ) async {
      final server = await pump(t, const KhoVatPage(), api());
      await t.tap(find.byKey(const ValueKey('kho-vat-more')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-menu-rate')));
      await t.pumpAndSettle();
      expect(find.text('Áp dụng · 3 cây'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('kho-vat-rate')), '172,5');
      await t.tap(find.byKey(const ValueKey('kho-vat-rate-apply')));
      await t.pumpAndSettle();
      expect(server.writes.single.$1, 'POST /kho/units/invoice-rate');
      expect(server.writes.single.$2, {
        'status': 'none',
        'rate': 172.5,
        'only_empty': true,
      });
      expect(find.text('Đã điền tỉ giá cho 23 cây.'), findsOneWidget);
    });

    testWidgets('không kho.cost: báo như web, không gọi máy chủ', (t) async {
      final server = await pump(
        t,
        const KhoVatPage(),
        api(),
        perms: const {'kho.read', 'kho.write'},
      );
      expect(
        find.text('Chỉ người xem được giá vốn mới xem mục này'),
        findsOneWidget,
      );
      expect(server.gets.where((g) => g.$1 == '/kho/invoices'), isEmpty);
    });
  });
}

/// Màn đứng trước form Nhận hàng khách trả.
class _Launcher extends StatelessWidget {
  const _Launcher();

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: TextButton(
        onPressed: () => openKhoReturnNew(context),
        child: const Text('mở'),
      ),
    ),
  );
}

class _Reply {
  const _Reply(this.code, this.body);
  final int code;
  final Map<String, Object?> body;
}

/// Thân trả nguyên (có `meta`), không bọc `{success, data}`.
class _Raw {
  const _Raw(this.body);
  final Map<String, Object?> body;
}

class _Api implements HttpClientAdapter {
  _Api(this.routes);

  final Map<String, Object? Function(RequestOptions o)> routes;
  final gets = <(String, Map<String, dynamic>)>[];
  final writes = <(String, Object?)>[];
  final keys = <String>[];

  ResponseBody _json(Object? body, [int code = 200]) => ResponseBody.fromString(
    jsonEncode(body),
    code,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path.replaceFirst('/api/v1', '');
    final key = '${options.method} $path';
    if (options.method == 'GET') {
      gets.add((path, options.queryParameters));
    } else {
      writes.add((key, options.data));
      if (options.headers['Idempotency-Key'] case final String k) keys.add(k);
    }
    final route = routes[key];
    if (route == null) {
      return _json({'success': false, 'message': 'Không có'}, 404);
    }
    final out = route(options);
    if (out is _Reply) {
      return _json({'success': false, ...out.body}, out.code);
    }
    if (out is _Raw) return _json({'success': true, ...out.body});
    return _json({'success': true, 'data': out});
  }

  @override
  void close({bool force = false}) {}
}
