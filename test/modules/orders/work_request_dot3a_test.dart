import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/app/apps/app_manifest.dart';
import 'package:omni_app/core/domain/industry_vocabulary.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/orders/application/orders_providers.dart';
import 'package:omni_app/modules/orders/domain/order_list.dart';
import 'package:omni_app/modules/orders/domain/order_units.dart';
import 'package:omni_app/modules/orders/presentation/order_units_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session_controller.dart';
import 'empty_notes.dart';

/// Đa ngành Đợt 3a (`omni-flow-docs/api/da-nganh/03-YEU-CAU-XU-LY.md` §6):
/// yêu cầu xử lý trên đơn lấy từ `industry.catalogs.work_requests`; đọc
/// chỉ `work_request*`; ghi chỉ gửi `work_request`.

/// Danh mục gói `piano` đúng như API trả (§1).
const _pianoWorkRequests = [
  {'key': 'dung', 'label': 'Dựng đàn', 'kind': 'ep_refurb'},
  {'key': 'k2', 'label': 'Đóng kiện 2 đầu', 'kind': 'ep_refurb'},
  {'key': 'kall', 'label': 'Đóng kiện toàn bộ', 'kind': 'ep_refurb'},
];

/// Chữ cũ app viết cứng trước Đợt 3a — chép nguyên văn để ghim.
const _oldOptions = <(String, String)>[
  ('dung', 'Dựng đàn'),
  ('k2', 'Đóng kiện 2 đầu'),
  ('kall', 'Đóng kiện toàn bộ'),
];

void _useCatalog(Object? workRequests, {String pack = 'piano'}) {
  Vocab.current = IndustryVocabulary.fromJson({
    'pack': pack,
    'catalogs': {'work_requests': workRequests},
  });
}

void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));
  tearDown(Vocab.reset);

  group('IndustryCatalogs.workRequests', () {
    test('chưa có bản khai báo / vắng danh mục → danh mục piano đóng sẵn', () {
      final piano = IndustryCatalogs.piano.workRequests;
      expect(piano.map((r) => r.key), ['dung', 'k2', 'kall']);
      expect(IndustryCatalogs.fromJson(null).workRequests, piano);
      expect(IndustryCatalogs.fromJson(const {}).workRequests, piano);
      expect(orderWorkRequests, _oldOptions);
    });

    test('gói piano: ba mục theo thứ tự, có kind', () {
      final c = IndustryCatalogs.fromJson(const {
        'work_requests': _pianoWorkRequests,
      });
      expect(c.workRequests, const [
        IndustryWorkRequest(key: 'dung', label: 'Dựng đàn', kind: 'ep_refurb'),
        IndustryWorkRequest(
          key: 'k2',
          label: 'Đóng kiện 2 đầu',
          kind: 'ep_refurb',
        ),
        IndustryWorkRequest(
          key: 'kall',
          label: 'Đóng kiện toàn bộ',
          kind: 'ep_refurb',
        ),
      ]);
      expect(c.workRequests, isNot(IndustryCatalogs.piano.workRequests));
    });

    test('/apps → industry.catalogs.work_requests tới Vocab.catalogs', () {
      Vocab.current = AppManifest.fromJson({
        'shell': true,
        'industry': {
          'pack': 'piano',
          'vocabulary': const {},
          'catalogs': {'work_requests': _pianoWorkRequests},
        },
      }).vocabulary;
      expect(Vocab.catalogs.workRequests.map((r) => r.key), [
        'dung',
        'k2',
        'kall',
      ]);
      expect(orderWorkRequests, _oldOptions);
    });

    test('mảng rỗng → [] (không lấy bản piano)', () {
      final c = IndustryCatalogs.fromJson(const {'work_requests': []});
      expect(c.workRequests, isEmpty);
    });

    test(
      'hỏng → bản piano đóng sẵn; phần tử hỏng bị bỏ, mã trùng giữ mục đầu',
      () {
        expect(
          IndustryCatalogs.fromJson(const {
            'work_requests': 'dung',
          }).workRequests,
          IndustryCatalogs.piano.workRequests,
        );
        expect(
          IndustryCatalogs.fromJson(const {
            'work_requests': [
              1,
              'x',
              {'label': 'Không mã'},
            ],
          }).workRequests,
          IndustryCatalogs.piano.workRequests,
        );
        final c = IndustryCatalogs.fromJson(const {
          'work_requests': [
            {'key': 'a', 'label': 'A'},
            {'key': 'a', 'label': 'A trùng'},
            {'key': '', 'label': 'rỗng'},
            {'key': 'b', 'label': '  '},
          ],
        });
        expect(c.workRequests, const [
          IndustryWorkRequest(key: 'a', label: 'A'),
          IndustryWorkRequest(key: 'b'),
        ]);
      },
    );
  });

  group('Lựa chọn và nhãn', () {
    test('chưa có bản khai báo: đúng ba lựa chọn và nhãn cũ', () {
      expect(orderWorkRequests, _oldOptions);
      expect(parseOrderEpRequest('kall'), 'kall');
      expect(parseOrderEpRequest('lạ'), isNull);
      expect(orderEpRequestLabel('k2'), 'Đóng kiện 2 đầu');
      expect(orderEpRequestLabel(null), 'Chưa chọn');
    });

    test('gói piano từ API: y hệt chữ cũ', () {
      _useCatalog(_pianoWorkRequests);
      expect(orderWorkRequests, _oldOptions);
      expect(orderEpRequestLabel('dung'), 'Dựng đàn');
      expect(
        OrderEpSummary.parse(const {
          'dung': 2,
          'k2': 1,
          'kall': 3,
          'none': 1,
        })?.text,
        '2 dựng đàn · 1 đóng kiện 2 đầu · 3 đóng kiện toàn bộ · 1 chưa chọn',
      );
    });

    test('danh mục hỏng: về hằng số dự phòng', () {
      _useCatalog('hỏng');
      expect(orderWorkRequests, _oldOptions);
    });

    test(
      'danh mục kiểu chung: lựa chọn, nhãn của gói; mã cũ ngoài danh mục',
      () {
        _useCatalog(const [
          {'key': 'lap', 'label': 'Lắp đặt', 'kind': 'install'},
          {'key': 'tv', 'label': 'TV treo tường'},
          {'key': 'k2'},
        ], pack: 'chung');
        expect(orderWorkRequests, const [
          ('lap', 'Lắp đặt'),
          ('tv', 'TV treo tường'),
          // Nhãn rỗng → chữ dự phòng của mã.
          ('k2', 'Đóng kiện 2 đầu'),
        ]);
        expect(parseOrderEpRequest('lap'), 'lap');
        expect(parseOrderEpRequest('dung'), isNull);
        expect(orderEpRequestLabel('tv'), 'TV treo tường');
        // Mã ngoài danh mục (công ty đổi gói) vẫn được đếm, xếp sau.
        final s = OrderEpSummary.parse(const {
          'dung': 1,
          'lap': 2,
          'tv': 1,
          'none': 0,
        });
        expect(s?.total, 4);
        expect(s?.text, '2 lắp đặt · 1 TV treo tường · 1 dựng đàn');
      },
    );

    test('danh mục rỗng: không có lựa chọn', () {
      _useCatalog(const [], pack: 'chung');
      expect(orderWorkRequests, isEmpty);
      expect(parseOrderEpRequest('dung'), isNull);
    });
  });

  group('Đọc đơn', () {
    test('chỉ đọc work_request_default (ep_request_default bị bỏ qua)', () {
      expect(
        readOrderWorkRequestDefault(const {
          'work_request_default': {'kind': 'ep_refurb', 'value': 'k2'},
        }),
        'k2',
      );
      expect(
        readOrderWorkRequestDefault(const {'ep_request_default': 'kall'}),
        isNull,
      );
      expect(
        readOrderWorkRequestDefault(const {'work_request_default': null}),
        isNull,
      );
    });

    test('summary: chỉ đọc work_request', () {
      expect(
        OrderEpSummary.fromSummary(const {
          'work_request': {'dung': 2, 'k2': 0, 'kall': 0, 'none': 1},
        })?.text,
        '2 dựng đàn · 1 chưa chọn',
      );
      expect(
        OrderEpSummary.fromSummary(const {
          'ep': {'dung': 2, 'k2': 0, 'kall': 0, 'none': 1},
        }),
        isNull,
      );
      expect(OrderEpSummary.fromSummary(const {'in_shop': 1}), isNull);
      expect(OrderEpSummary.fromSummary(null), isNull);
    });

    test('đơn đọc qua OrdersApi bằng work_request*', () async {
      final server = _Server(
        order: const {
          'code': 'DH-9',
          'customer_name': 'A',
          'status': 'processing',
          'work_request_default': {'kind': 'ep_refurb', 'value': 'kall'},
        },
        units: const {
          'units': [],
          'summary': {
            'work_request': {'dung': 1, 'k2': 0, 'kall': 2, 'none': 0},
          },
        },
      );
      final o = await OrdersApi(ApiClient(_dio(server))).orderUnits('o1');
      expect(o.epRequestDefault, 'kall');
      expect(o.epSummary?.text, '1 dựng đàn · 2 đóng kiện toàn bộ');
    });
  });

  group('Ghi đơn', () {
    test('thân PATCH: chỉ work_request', () async {
      final server = _Server();
      final api = OrdersApi(ApiClient(_dio(server)));
      await api.setEpRequestDefault('o1', 'k2');
      await api.setEpRequestDefault('o1', null);
      expect(server.patched.map((r) => r.$1), [
        '/orders/o1/ep-request',
        '/orders/o1/ep-request',
      ]);
      expect(server.patched[0].$2, {
        'work_request': {'value': 'k2'},
      });
      expect(server.patched[1].$2, {'work_request': null});
    });
  });

  group('Màn chi tiết đơn', () {
    Future<void> pump(WidgetTester t) async {
      t.view.physicalSize = const Size(390, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      const order = OrderUnits(
        code: 'DH-7',
        customerName: 'B',
        units: [],
        status: OrderStatus.processing,
        epSummary: OrderEpSummary(counts: {'lap': 2}, none: 1),
        epRequestDefault: 'lap',
      );
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            ...emptyOrderNotes,
            orderUnitsProvider('o1').overrideWith((ref) async => order),
            accessProvider.overrideWithValue(
              const AccessPolicy({'orders.write'}),
            ),
          ],
          child: const MaterialApp(home: OrderUnitsPage(orderId: 'o1')),
        ),
      );
      await t.pumpAndSettle();
      final row = find.byKey(const ValueKey('order-ep-request'));
      await t.scrollUntilVisible(
        row,
        200,
        scrollable: find.byType(Scrollable).first,
      );
    }

    testWidgets('danh mục của gói: ô chọn hiện lựa chọn của gói', (t) async {
      _useCatalog(const [
        {'key': 'lap', 'label': 'Lắp đặt', 'kind': 'install'},
        {'key': 'tv', 'label': 'TV treo tường'},
      ], pack: 'chung');
      await pump(t);
      expect(find.text('Yêu cầu đàn điện'), findsOneWidget);
      expect(find.text('2 lắp đặt · 1 chưa chọn'), findsOneWidget);
      expect(find.text('Lắp đặt'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('order-ep-request')));
      await t.pumpAndSettle();
      expect(find.text('TV treo tường'), findsOneWidget);
      expect(find.text('Dựng đàn'), findsNothing);
    });

    testWidgets('danh mục rỗng: ẩn ô chọn, chỉ đọc tóm tắt', (t) async {
      _useCatalog(const [], pack: 'chung');
      await pump(t);
      expect(find.text('Yêu cầu với đàn điện'), findsOneWidget);
      expect(find.text('Yêu cầu đàn điện'), findsNothing);
      expect(find.text('2 lap · 1 chưa chọn'), findsOneWidget);
    });
  });
}

Dio _dio(HttpClientAdapter a) =>
    Dio(BaseOptions(baseUrl: 'http://api.test'))..httpClientAdapter = a;

class _Server implements HttpClientAdapter {
  _Server({this.order = const {}, this.units = const {}});
  final Map<String, dynamic> order;
  final Map<String, dynamic> units;
  final patched = <(String, Object?)>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path.replaceFirst('/api/v1', '');
    final Object data = switch ((options.method, path)) {
      ('GET', '/orders/o1') => order,
      ('GET', '/orders/o1/units') => units,
      ('PATCH', _) => () {
        patched.add((path, jsonDecode(jsonEncode(options.data))));
        return order;
      }(),
      _ => throw StateError('Chưa giả lập: ${options.method} $path'),
    };
    return ResponseBody.fromString(
      jsonEncode({'success': true, 'data': data}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
