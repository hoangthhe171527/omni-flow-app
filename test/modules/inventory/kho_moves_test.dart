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
import 'package:omni_app/modules/inventory/domain/kho_models.dart';
import 'package:omni_app/modules/inventory/presentation/kho_moves_page.dart';

/// Chuyển kho (KHO-5, artifact kho-moves · kho-move-new; web
/// `moves-page.tsx`): danh sách phiếu CK theo tháng, một kho → câu như web,
/// lập phiếu (kho đích, cây còn trong kho, cây đã ở kho đích mờ, hàng mới
/// theo kho nguồn), nút "Chuyển N món" (cây + số dòng hàng mới), POST
/// `/kho/transfers` có `Idempotency-Key`, 422 dưới đúng ô.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  Map<String, dynamic> unit(
    String id,
    String model, {
    String wh = 'w1',
    String sale = 'available',
  }) => {
    'id': id,
    'serial': 'S-$id',
    'kind_id': 'k-up',
    'brand': 'YAMAHA',
    'model': model,
    'warehouse_id': wh,
    'sale': sale,
  };

  final units = [
    unit('u1', 'U1H', sale: 'reserved'),
    unit('u2', 'U3H'),
    unit('u3', 'K-300', wh: 'w2'),
  ];

  final ghe = {
    'id': 'i-ghe',
    'code': 'N-0001',
    'kind_id': 'k-acc',
    'brand': 'YAMAHA',
    'model': 'Ghế piano',
    'qty': 10,
    'stock': [
      {'warehouse_id': 'w1', 'qty': 10, 'held': 0, 'retail_qty': 0},
    ],
  };

  Map<String, dynamic> meta({bool single = false}) => {
    'warehouses': [
      {'id': 'w1', 'name': 'Kho chính', 'is_default': true},
      if (!single) {'id': 'w2', 'name': 'Kho Q7'},
    ],
    'multi_warehouse': !single,
    'kinds': [],
    'can': {'write': true},
    'doc_types': [],
  };

  final ck = {
    'id': 'ck12',
    'code': 'CK-0012',
    'type': 'CK',
    'date': '2026-12-06',
    'status': 'posted',
    'to_warehouse_id': 'w2',
    'by_name': 'Minh',
    'lines': [
      {'unit_id': 'u3', 'name': 'KAWAI K-300', 'serial': 'K1', 'from': 'w1'},
      {'unit_id': 'u9', 'name': 'YAMAHA W106', 'serial': 'W1', 'from': 'w1'},
    ],
    'qty_lines': [
      {'item_id': 'i-ghe', 'name': 'Ghế piano', 'qty': 4, 'from': 'w1'},
    ],
  };

  group('miền: phiếu chuyển', () {
    test('đọc phiếu CK: kho nguồn, hàng, lọc kho', () {
      final d = KhoMoveDoc.fromJson(ck);
      expect(d.units, 2);
      expect(d.qty, 4);
      expect(d.fromWarehouseIds, ['w1']);
      expect(d.touches('w1'), isTrue);
      expect(d.touches('w2'), isTrue);
      expect(d.touches('w3'), isFalse);
      expect(d.goods, 'KAWAI K-300, YAMAHA W106, Ghế piano × 4');
      // Thiếu kho.cost: API bỏ `from` → không có kho nguồn.
      final noFrom = KhoMoveDoc.fromJson({
        ...ck,
        'lines': [
          {'unit_id': 'u3', 'name': 'KAWAI K-300'},
        ],
        'qty_lines': [],
      });
      expect(noFrom.fromWarehouseIds, isEmpty);
    });

    test('"Chuyển N món" = cây sẽ chuyển + số dòng hàng mới; thân phiếu', () {
      final us = [for (final u in units) KhoUnit.fromJson(u)];
      final item = KhoItem.fromJson(ghe);
      final lines = [
        KhoMoveItemDraft(item: item, fromWarehouseId: 'w1', qty: 4),
      ];
      // u3 đã ở Kho Q7: không tính, không gửi.
      expect(khoMoveCount(us, lines, 'w2'), 3);
      expect(khoMoveCount(us, const [], 'w2'), 2);
      expect(khoTransferBody(to: 'w2', units: us, items: lines, note: '  '), {
        'to_warehouse_id': 'w2',
        'unit_ids': ['u1', 'u2'],
        'items': [
          {'item_id': 'i-ghe', 'from_warehouse_id': 'w1', 'qty': 4},
        ],
        'note': null,
      });
      expect(khoMoveDefaultSource(item, 'w2'), 'w1');
      expect(lines.single.left, 10);
    });

    test('chia theo tháng, năm khác ghi kèm năm', () {
      final g = khoMonthGroups(
        ['2026-12-06', '2026-12-02', '2026-11-30', '2025-12-01'],
        (s) => s,
        '2026-12-08',
      );
      expect(g.map((x) => x.label), ['Tháng 12', 'Tháng 11', 'Tháng 12/2025']);
      expect(g.first.docs.length, 2);
    });
  });

  Future<_Api> pump(
    WidgetTester t,
    Widget home,
    _Api api, {
    KhoPerms perms = const KhoPerms(read: true, write: true),
  }) async {
    t.view.physicalSize = const Size(390, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final dio = Dio(BaseOptions(baseUrl: 'http://api.test'))
      ..httpClientAdapter = api;
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          khoApiProvider.overrideWithValue(KhoApi(ApiClient(dio))),
          khoPermsProvider.overrideWithValue(perms),
          khoTodayProvider.overrideWithValue('2026-12-08'),
        ],
        child: MaterialApp(home: home),
      ),
    );
    await t.pumpAndSettle();
    return api;
  }

  group('Danh sách Chuyển kho', () {
    testWidgets('phiếu theo tháng: Kho chính › Kho Q7 · cây · chiếc', (
      t,
    ) async {
      final server = await pump(
        t,
        const KhoMovesPage(),
        _Api({
          'GET /kho/meta': (_) => meta(),
          'GET /kho/docs': (_) => [ck],
        }),
      );
      final list = server.gets.lastWhere((g) => g.$2['status'] == null);
      expect(list.$2['type'], 'CK');
      expect(list.$2['from'], '2026-12-01');
      // Lọc gọn (09/12/2026): kỳ "Tháng 12/2026 ⌄ ‹ ›" đầu danh sách, Kho
      // là nút lọc trong ô tìm.
      expect(find.text('Tháng 12/2026'), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-moves-warehouse')), findsOneWidget);
      expect(find.text('Kho chính › Kho Q7'), findsOneWidget);
      expect(find.text('2 cây · 4 chiếc'), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-moves-add')), findsOneWidget);
    });

    testWidgets('một kho: câu như web, không có khay Chuyển kho', (t) async {
      await pump(
        t,
        const KhoMovesPage(),
        _Api({
          'GET /kho/meta': (_) => meta(single: true),
          'GET /kho/docs': (_) => const <Object>[],
        }),
      );
      expect(
        find.text('Công ty đang dùng một kho, chưa cần chuyển.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('kho-moves-add')), findsNothing);
    });
  });

  group('Chờ nhận (Bản Chính 5B-2)', () {
    final wait = {
      ...ck,
      'id': 'ck13',
      'code': 'CK-0013',
      'date': '2026-12-08',
      'status': 'in_transit',
      'lines': [
        {'unit_id': 'u3', 'name': 'KAWAI K-300', 'serial': 'K1', 'from': 'w1'},
      ],
    };
    _Api api() => _Api({
      'GET /kho/meta': (_) => meta(),
      'GET /kho/docs': (o) =>
          o.queryParameters['status'] == 'in_transit' ? [wait] : [wait, ck],
      'POST /kho/docs/ck13/receive': (_) => {...wait, 'status': 'posted'},
      'POST /kho/docs/ck13/void-request': (_) => {
        'doc': wait,
        'requested': true,
      },
    });

    testWidgets('mục Chờ nhận đầu màn; nhận thiếu món → missing_item_ids', (
      t,
    ) async {
      final server = await pump(t, const KhoMovesPage(), api());
      expect(find.byKey(const ValueKey('kho-moves-waiting')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-move-wait-ck13')));
      await t.pumpAndSettle();
      expect(find.text('CK-0013'), findsWidgets);
      await t.tap(find.byKey(const ValueKey('kho-move-receive')));
      await t.pumpAndSettle();
      expect(find.text('Nhận tại Kho Q7'), findsOneWidget);
      expect(find.text('Nhận 2 món'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-move-recv-i:i-ghe')));
      await t.pump();
      expect(
        find.textContaining(
          '1 món chưa nhận sẽ ở lại Kho chính.',
          findRichText: true,
        ),
        findsOneWidget,
      );
      await t.tap(find.byKey(const ValueKey('kho-move-receive-save')));
      await t.pumpAndSettle();
      expect(server.writes.single.$1, 'POST /kho/docs/ck13/receive');
      expect(server.writes.single.$2, {
        'missing_unit_ids': <Object>[],
        'missing_item_ids': ['i-ghe'],
        'note': null,
      });
      expect(server.keys.single, isNotEmpty);
      expect(find.text('Kho Q7 đã nhận 1 món.'), findsOneWidget);
    });

    testWidgets('bỏ tích hết: nút khoá', (t) async {
      await pump(t, const KhoMovesPage(), api());
      await t.tap(find.byKey(const ValueKey('kho-move-wait-ck13')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-move-receive')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-move-recv-i:i-ghe')));
      await t.tap(find.byKey(const ValueKey('kho-move-recv-u:u3')));
      await t.pump();
      final save = t.widget<FilledButton>(
        find.byKey(const ValueKey('kho-move-receive-save')),
      );
      expect(save.onPressed, isNull);
      expect(find.text('Chưa chọn hàng nào'), findsOneWidget);
    });

    testWidgets('không kho.close: Xin huỷ phiếu (lý do ≥ 3) → yêu cầu', (
      t,
    ) async {
      final server = await pump(t, const KhoMovesPage(), api());
      await t.tap(find.byKey(const ValueKey('kho-move-wait-ck13')));
      await t.pumpAndSettle();
      expect(find.text('Xin huỷ phiếu'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-void')));
      await t.pumpAndSettle();
      expect(find.text('Xin huỷ CK-0013'), findsOneWidget);
      expect(
        find.text('Phiếu chưa ghi sổ. Hàng ở lại Kho chính.'),
        findsOneWidget,
      );
      await t.enterText(find.byKey(const ValueKey('kho-void-reason')), 'ab');
      await t.pump();
      await t.tap(find.byKey(const ValueKey('kho-void-save')));
      await t.pumpAndSettle();
      expect(server.writes, isEmpty);
      await t.enterText(
        find.byKey(const ValueKey('kho-void-reason')),
        'Chuyển nhầm kho',
      );
      await t.pump();
      await t.tap(find.byKey(const ValueKey('kho-void-save')));
      await t.pumpAndSettle();
      expect(server.writes.single.$1, 'POST /kho/docs/ck13/void-request');
      expect(server.writes.single.$2, {'reason': 'Chuyển nhầm kho'});
      expect(find.text('Đã gửi yêu cầu huỷ CK-0013.'), findsOneWidget);
    });

    testWidgets('chỉ xem: không Nhận hàng, không Huỷ', (t) async {
      await pump(
        t,
        const KhoMovesPage(),
        api(),
        perms: const KhoPerms(read: true),
      );
      await t.tap(find.byKey(const ValueKey('kho-move-wait-ck13')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-move-receive')), findsNothing);
      expect(find.byKey(const ValueKey('kho-void')), findsNothing);
    });
  });

  group('Lập phiếu chuyển', () {
    _Api api({Object? reply}) => _Api({
      'GET /kho/meta': (_) => meta(),
      'GET /kho/units': (_) => units,
      'GET /kho/items': (_) => [ghe],
      'POST /kho/transfers': (_) =>
          reply ??
          {
            'doc': {'id': 'ck13', 'code': 'CK-0013'},
            'warnings': [
              {'unit_id': 'u1', 'code': 'reserved'},
            ],
          },
    });

    Future<void> pick(WidgetTester t, String key) async {
      final f = find.byKey(ValueKey(key));
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    testWidgets('kho đích, cây, hàng mới → POST đủ thân + khoá', (t) async {
      final server = await pump(t, const _Launcher(), api());
      await t.tap(find.text('mở'));
      await t.pumpAndSettle();
      expect(server.gets.any((g) => g.$2['tab'] == 'all'), isTrue);
      final save = find.byKey(const ValueKey('kho-move-save'));
      expect(t.widget<FilledButton>(save).onPressed, isNull);
      await pick(t, 'kho-move-to');
      await t.tap(find.text('Kho Q7').last);
      await t.pumpAndSettle();
      // Cây đã ở Kho Q7 mờ, không chọn được.
      final there = t.widget<OmniGroupRow>(
        find.byKey(const ValueKey('kho-move-unit-u3')),
      );
      expect(there.onTap, isNull);
      expect(there.subtitle, contains('đã ở kho này'));
      await pick(t, 'kho-move-unit-u1');
      await pick(t, 'kho-move-unit-u2');
      expect(
        find.text('Đang giữ cho đơn: YAMAHA U1H. Vẫn chuyển, đơn giữ nguyên.'),
        findsOneWidget,
      );
      await pick(t, 'kho-move-item-add');
      await t.tap(find.text('YAMAHA Ghế piano · còn 10'));
      await t.pumpAndSettle();
      expect(find.text('từ Kho chính · còn 10'), findsOneWidget);
      await t.tap(find.byTooltip('Thêm').last);
      await t.pumpAndSettle();
      expect(find.text('Chuyển 3 món'), findsOneWidget);
      await t.ensureVisible(save);
      await t.tap(save);
      await t.tap(save, warnIfMissed: false);
      await t.pumpAndSettle();
      expect(server.writes.length, 1);
      expect(server.writes.single.$1, 'POST /kho/transfers');
      expect(server.writes.single.$2, {
        'to_warehouse_id': 'w2',
        'unit_ids': ['u1', 'u2'],
        'items': [
          {'item_id': 'i-ghe', 'from_warehouse_id': 'w1', 'qty': 2},
        ],
        'note': null,
      });
      expect(server.keys.single, isNotEmpty);
      expect(find.text('Đã chuyển kho · CK-0013'), findsOneWidget);
    });

    testWidgets('422: câu của máy chủ dưới ô Kho đích, form ở lại', (t) async {
      await pump(
        t,
        const _Launcher(),
        api(
          reply: const _Reply(422, {
            'message': 'Cần ít nhất hai kho đang dùng mới chuyển kho được.',
            'errors': {
              'to_warehouse_id': [
                'Cần ít nhất hai kho đang dùng mới chuyển kho được.',
              ],
            },
          }),
        ),
      );
      await t.tap(find.text('mở'));
      await t.pumpAndSettle();
      await pick(t, 'kho-move-to');
      await t.tap(find.text('Kho Q7').last);
      await t.pumpAndSettle();
      await pick(t, 'kho-move-unit-u2');
      await pick(t, 'kho-move-save');
      final to = t.widget<OmniGroupRow>(
        find.byKey(const ValueKey('kho-move-to')),
      );
      expect(to.error, 'Cần ít nhất hai kho đang dùng mới chuyển kho được.');
      expect(find.byKey(const ValueKey('kho-move-save')), findsOneWidget);
    });
  });
}

/// Màn đứng trước form (form là màn đẩy lên, đóng xong báo trên màn này).
class _Launcher extends StatelessWidget {
  const _Launcher();

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: TextButton(
        onPressed: () => openKhoMoveNew(context),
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
    if (route == null) throw StateError('Chưa giả lập: $key');
    final out = route(options);
    if (out is _Reply) {
      return _json({'success': false, ...out.body}, out.code);
    }
    return _json({'success': true, 'data': out});
  }

  @override
  void close({bool force = false}) {}
}
