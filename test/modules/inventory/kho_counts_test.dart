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
import 'package:omni_app/modules/inventory/presentation/kho_counts_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

/// Kiểm kê (KHO-5, artifact kho-counts-list · kho-count-new · kho-counts ·
/// kho-count-serial · kho-count-done): danh sách Đang kiểm / Đã xong, mở
/// phiếu (kho đang có phiếu mờ), Có / Không thấy một chạm, đánh dấu tất cả,
/// lưu số đếm, hoàn tất (sheet xem lại, Bản Chính 5B), bỏ phiếu, ghi Sai
/// serial, kết quả + phiếu điều chỉnh chờ duyệt. Mọi lệnh ghi có
/// `Idempotency-Key`.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  Map<String, dynamic> line(String id, String serial, [String? r]) => {
    'unit_id': id,
    'name': 'YAMAHA $id',
    'serial': serial,
    'lot_text': 'EP 63',
    'r': r,
  };

  Map<String, dynamic> counting() => {
    'id': 'kk7',
    'code': 'KK-0007',
    'type': 'KK',
    'date': '2026-12-07',
    'status': 'counting',
    'warehouse_id': 'w1',
    'by_name': 'Lan',
    'lines': [
      line('u1', '4410023', 'ok'),
      line('u2', '2076942'),
      line('u3', 'K880102'),
      line('u4', '5310288', 'miss'),
    ],
    'qty_lines': [
      {'item_id': 'i-ghe', 'name': 'Ghế piano', 'sys': 10, 'cnt': null},
    ],
    'meta': {},
  };

  Map<String, dynamic> done() => {
    'id': 'kk6',
    'code': 'KK-0006',
    'type': 'KK',
    'date': '2026-11-30',
    'status': 'posted',
    'warehouse_id': 'w2',
    'by_name': 'Minh',
    'lines': [line('u5', 'K3001187', 'miss'), line('u6', 'W3006104', 'ok')],
    'qty_lines': [
      {
        'item_id': 'i-led',
        'name': 'Đèn piano LED',
        'sys': 5,
        'cnt': 4,
        'diff': -1,
      },
    ],
    'meta': {'done_date': '2026-11-30'},
  };

  Future<_Api> pump(
    WidgetTester t,
    Widget home,
    _Api api, {
    Set<String> perms = const {'kho.read', 'kho.adjust'},
  }) async {
    t.view.physicalSize = const Size(390, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final dio = Dio(BaseOptions(baseUrl: 'http://api.test'))
      ..httpClientAdapter = api;
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          khoApiProvider.overrideWithValue(KhoApi(ApiClient(dio))),
          sessionProvider.overrideWithValue(
            Session(
              status: SessionStatus.authenticated,
              policy: AccessPolicy(perms),
              apiCapabilities: const {'kho', 'kho.dot3a'},
            ),
          ),
        ],
        child: MaterialApp(home: home),
      ),
    );
    await t.pumpAndSettle();
    return api;
  }

  Map<String, dynamic> meta() => {
    'warehouses': [
      {'id': 'w1', 'name': 'Kho chính', 'is_default': true},
      {'id': 'w2', 'name': 'Kho Q7'},
    ],
    'multi_warehouse': true,
    'kinds': [],
    'can': {'adjust': true, 'adjust.approve': true},
    'doc_types': [],
  };

  group('KhoCount', () {
    test('hàng mới lệch, serial sổ cũ', () {
      final c = KhoCount.fromJson(done());
      expect(c.done, isTrue);
      expect(c.qtyDiffText, '1 model · 1 chiếc');
      expect(c.doneDate, '2026-11-30');
      final fixed = KhoCountLine.fromJson({
        ...line('u9', 'K880120', 'ok'),
        'ser': {'from': 'K880102', 'to': 'K880120'},
      });
      expect(fixed.serialWas, 'K880102');
      expect(KhoCount.fromJson(counting()).qtyDiffText, isNull);
    });
  });

  group('Danh sách + Mở phiếu', () {
    _Api api({Object? openReply}) => _Api({
      'GET /kho/meta': (_) => meta(),
      'GET /kho/docs': (_) => [counting(), done()],
      'POST /kho/counts': (_) => openReply ?? {...counting(), 'id': 'kk8'},
    });

    testWidgets('dòng phiếu: Có / theo sổ, chưa kiểm, hàng mới lệch', (
      t,
    ) async {
      await pump(t, const KhoCountsPage(), api());
      expect(find.text('KK-0007 · Kho chính'), findsOneWidget);
      expect(find.text('1 / 4'), findsOneWidget);
      expect(
        find.text('07/12 · Lan · không thấy 1 · chưa kiểm 2'),
        findsOneWidget,
      );
      expect(
        find.text(
          '30/11 · Minh · không thấy 1 · hàng mới lệch 1 model · 1 chiếc',
        ),
        findsOneWidget,
      );
      await t.tap(find.text('Đã xong').first);
      await t.pumpAndSettle();
      expect(find.text('KK-0007 · Kho chính'), findsNothing);
    });

    testWidgets('mở phiếu: kho đang kiểm mờ, chọn Kho Q7 → POST có khoá', (
      t,
    ) async {
      final server = await pump(t, const KhoCountsPage(), api());
      await t.tap(find.byKey(const ValueKey('kho-count-open')));
      await t.pumpAndSettle();
      expect(find.text('đang có KK-0007'), findsOneWidget);
      // Kho chính bị chặn: chạm không chọn.
      final busy = t.widget<OmniGroupRow>(
        find.byKey(const ValueKey('kho-count-open-wh-w1')),
      );
      expect(busy.onTap, isNull);
      await t.tap(find.byKey(const ValueKey('kho-count-open-save')));
      await t.pumpAndSettle();
      expect(server.writes.single.$1, 'POST /kho/counts');
      expect(server.writes.single.$2, {'warehouse_id': 'w2'});
      expect(server.keys.single, isNotEmpty);
    });

    testWidgets('422 kho đang có phiếu: câu dưới dòng kho, sheet ở lại', (
      t,
    ) async {
      await pump(
        t,
        const KhoCountsPage(),
        api(
          openReply: const _Reply(422, {
            'message': 'Kho này đang có một phiếu kiểm kê chưa xong.',
            'errors': {
              'warehouse_id': ['Kho này đang có một phiếu kiểm kê chưa xong.'],
            },
          }),
        ),
      );
      await t.tap(find.byKey(const ValueKey('kho-count-open')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-count-open-save')));
      await t.pumpAndSettle();
      expect(
        find.text('Kho này đang có một phiếu kiểm kê chưa xong.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('kho-count-open-save')), findsOneWidget);
    });

    testWidgets('không kho.adjust: không có khay Mở phiếu', (t) async {
      await pump(t, const KhoCountsPage(), api(), perms: const {'kho.read'});
      expect(find.byKey(const ValueKey('kho-count-open')), findsNothing);
    });
  });

  group('Phiếu đang kiểm', () {
    _Api api({Object? serialReply}) => _Api({
      'GET /kho/meta': (_) => meta(),
      'GET /kho/docs/kk7': (_) => counting(),
      'PUT /kho/counts/kk7': (_) => counting(),
      'POST /kho/counts/kk7/scan': (o) => {
        'result': (o.data as Map)['serial'] == '2076942' ? 'found' : 'unknown',
        'line': {'unit_id': 'u2', 'name': 'YAMAHA u2'},
        'unit': null,
      },
      'POST /kho/counts/kk7/serial': (_) =>
          serialReply ??
          {
            ...counting(),
            'lines': [
              {...line('u3', 'K880102', 'wrong'), 'serial_found': 'K880120'},
            ],
          },
      'POST /kho/counts/kk7/complete': (_) => {
        ...counting(),
        'status': 'posted',
        'meta': {'adjust_code': 'DC-0031', 'adjust_doc_id': 'dc31'},
      },
      'DELETE /kho/counts/kk7': (_) => {'deleted': true},
    });

    testWidgets('Có / Không thấy một chạm, đánh dấu tất cả, có khoá', (
      t,
    ) async {
      final server = await pump(t, const KhoCountPage(countId: 'kk7'), api());
      expect(find.text('KK-0007'), findsOneWidget);
      expect(find.text('Kho chính · Đang kiểm'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-count-ok-u2')));
      await t.pumpAndSettle();
      expect(server.writes.last.$2, {
        'lines': [
          {'unit_id': 'u2', 'r': 'ok'},
        ],
      });
      await t.tap(find.byKey(const ValueKey('kho-count-miss-u3')));
      await t.pumpAndSettle();
      expect(server.writes.last.$2, {
        'lines': [
          {'unit_id': 'u3', 'r': 'miss'},
        ],
      });
      await t.tap(find.byKey(const ValueKey('kho-count-mark-all')));
      await t.pumpAndSettle();
      expect(server.writes.last.$2, {
        'lines': [
          {'unit_id': 'u2', 'r': 'ok'},
          {'unit_id': 'u3', 'r': 'ok'},
        ],
      });
      expect(server.keys.length, server.writes.length);
    });

    testWidgets('đếm hàng mới: chưa lưu thì khoá Hoàn tất; Lưu số đếm', (
      t,
    ) async {
      final server = await pump(t, const KhoCountPage(countId: 'kk7'), api());
      await t.tap(find.byKey(const ValueKey('kho-count-start-i-ghe')));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Bớt'));
      await t.pumpAndSettle();
      expect(find.text('sổ 10 · thiếu 1'), findsOneWidget);
      final complete = find.byKey(const ValueKey('kho-count-complete'));
      expect(t.widget<FilledButton>(complete).onPressed, isNull);
      await t.tap(find.byKey(const ValueKey('kho-count-save-qty')));
      await t.pumpAndSettle();
      expect(server.writes.last.$2, {
        'qty_lines': [
          {'item_id': 'i-ghe', 'cnt': 9},
        ],
      });
      expect(t.widget<FilledButton>(complete).onPressed, isNotNull);
    });

    testWidgets(
      'hoàn tất: sheet xem lại (chưa kiểm, Không thấy −1, chưa đếm) → '
      'POST fix_serials, toast mã DC',
      (t) async {
        final server = await pump(t, const KhoCountPage(countId: 'kk7'), api());
        expect(find.text('Hoàn tất · 2 cây chưa kiểm'), findsOneWidget);
        await t.tap(find.byKey(const ValueKey('kho-count-complete')));
        await t.pumpAndSettle();
        expect(find.text('Hoàn tất kiểm kê'), findsOneWidget);
        expect(find.text('KK-0007 · Kho chính'), findsOneWidget);
        expect(find.text('Giữ nguyên là chưa kiểm'), findsOneWidget);
        expect(find.text('Hàng mới chưa đếm'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('kho-count-finish-adjust')),
          findsOneWidget,
        );
        expect(find.text('5310288 · Không thấy'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('kho-count-finish-fix')),
          findsNothing,
          reason: 'không có dòng Sai serial',
        );
        expect(find.text('Kiểm tiếp 2 cây'), findsOneWidget);
        await t.tap(find.text('Hoàn tất, gửi duyệt điều chỉnh'));
        await t.pumpAndSettle();
        expect(server.writes.last.$1, 'POST /kho/counts/kk7/complete');
        expect(server.writes.last.$2, {'fix_serials': false});
        expect(
          find.text('Đã hoàn tất, lập DC-0031 chờ duyệt.'),
          findsOneWidget,
        );
      },
    );

    testWidgets('hoàn tất: Kiểm tiếp đóng sheet, không gửi', (t) async {
      final server = await pump(t, const KhoCountPage(countId: 'kk7'), api());
      await t.tap(find.byKey(const ValueKey('kho-count-complete')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-count-finish-more')));
      await t.pumpAndSettle();
      expect(find.text('Hoàn tất kiểm kê'), findsNothing);
      expect(server.writes.where((w) => w.$1.endsWith('/complete')), isEmpty);
    });

    testWidgets('hoàn tất có Sai serial: công tắc bật sẵn → fix_serials true', (
      t,
    ) async {
      final server = await pump(
        t,
        const KhoCountPage(countId: 'kk7'),
        _Api({
          'GET /kho/meta': (_) => meta(),
          'GET /kho/docs/kk7': (_) => {
            ...counting(),
            'lines': [
              line('u1', '4410023', 'ok'),
              {...line('u3', 'K880102', 'wrong'), 'serial_found': 'K880120'},
            ],
            'qty_lines': const <Object>[],
          },
          'POST /kho/counts/kk7/complete': (_) => {
            ...counting(),
            'status': 'posted',
          },
        }),
      );
      await t.tap(find.byKey(const ValueKey('kho-count-complete')));
      await t.pumpAndSettle();
      final sw = t.widget<Switch>(
        find.byKey(const ValueKey('kho-count-finish-fix')),
      );
      expect(sw.value, isTrue);
      expect(find.text('Sửa 1 serial trong sổ theo đàn'), findsOneWidget);
      await t.tap(find.text('Hoàn tất').last);
      await t.pumpAndSettle();
      expect(server.writes.last.$2, {'fix_serials': true});
      expect(find.text('Đã hoàn tất, không lệch.'), findsOneWidget);
    });

    testWidgets('quét / gõ serial rồi Enter → POST scan', (t) async {
      final server = await pump(t, const KhoCountPage(countId: 'kk7'), api());
      await t.enterText(find.byKey(const ValueKey('kho-count-scan')), 'X9');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      expect(server.writes.last.$1, 'POST /kho/counts/kk7/scan');
      expect(server.writes.last.$2, {'serial': 'X9'});
      expect(
        find.text('Không tìm thấy serial X9. Sai serial? Chạm cây để sửa.'),
        findsOneWidget,
      );
    });

    testWidgets('bỏ phiếu: ⋯ → hỏi lại nêu số đã quét → DELETE', (t) async {
      final server = await pump(t, const KhoCountPage(countId: 'kk7'), api());
      await t.tap(find.byKey(const ValueKey('kho-count-more')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-count-discard')));
      await t.pumpAndSettle();
      expect(find.text('Bỏ phiếu kiểm kê KK-0007?'), findsOneWidget);
      expect(find.text('Kết quả đã quét 2 cây sẽ mất.'), findsOneWidget);
      await t.tap(find.text('Bỏ phiếu').last);
      await t.pumpAndSettle();
      expect(server.writes.last.$1, 'DELETE /kho/counts/kk7');
    });

    testWidgets('ghi Sai serial: giống sổ chặn tại máy; gửi serial trên đàn', (
      t,
    ) async {
      final server = await pump(t, const KhoCountPage(countId: 'kk7'), api());
      await t.tap(find.text('YAMAHA u3'));
      await t.pumpAndSettle();
      expect(find.text('Serial trên đàn'), findsWidgets);
      expect(find.text('Phiếu KK-0007 · YAMAHA u3'), findsOneWidget);
      await t.enterText(
        find.byKey(const ValueKey('kho-count-serial-input')),
        'K880102',
      );
      await t.pump();
      await t.tap(find.byKey(const ValueKey('kho-count-serial-save')));
      await t.pumpAndSettle();
      expect(find.text('Giống sổ, bấm Có.'), findsOneWidget);
      await t.enterText(
        find.byKey(const ValueKey('kho-count-serial-input')),
        'K880120',
      );
      await t.pump();
      await t.tap(find.byKey(const ValueKey('kho-count-serial-save')));
      await t.pumpAndSettle();
      expect(server.writes.last.$1, 'POST /kho/counts/kk7/serial');
      expect(server.writes.last.$2, {'unit_id': 'u3', 'serial': 'K880120'});
      expect(find.text('Đã ghi vào Sai serial.'), findsOneWidget);
      expect(find.text('Trên đàn K880120 · sổ ghi K880102'), findsOneWidget);
    });

    testWidgets('sửa serial 422 trùng: câu dưới ô, sheet ở lại', (t) async {
      await pump(
        t,
        const KhoCountPage(countId: 'kk7'),
        api(
          serialReply: const _Reply(422, {
            'message': 'Serial K880120 đã có trong tồn kho.',
            'errors': {
              'serial': ['Serial K880120 đã có trong tồn kho.'],
            },
          }),
        ),
      );
      await t.tap(find.text('YAMAHA u3'));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('kho-count-serial-input')),
        'K880120',
      );
      await t.pump();
      await t.tap(find.byKey(const ValueKey('kho-count-serial-save')));
      await t.pumpAndSettle();
      expect(find.text('Serial K880120 đã có trong tồn kho.'), findsOneWidget);
      expect(find.text('Ghi sai serial'), findsOneWidget);
    });
  });

  group('Kết quả phiếu đã xong', () {
    _Api api() => _Api({
      'GET /kho/meta': (_) => meta(),
      'GET /kho/docs/kk6': (_) => done(),
      'GET /kho/items': (_) => const <Object>[],
      'GET /kho/money-accounts': (_) => const <Object>[],
    });

    testWidgets('Có / theo sổ, Không thấy, hàng mới lệch; không còn nút lập '
        'phiếu tay', (t) async {
      await pump(t, const KhoCountPage(countId: 'kk6'), api());
      expect(find.text('Kho Q7 · Đã xong · Minh'), findsOneWidget);
      expect(find.text('1 / 2 cây'), findsOneWidget);
      expect(find.text('−1'), findsOneWidget);
      expect(find.text('sổ 5 · đếm được 4'), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-count-complete')), findsNothing);
      expect(find.byKey(const ValueKey('kho-count-to-adjust')), findsNothing);
      expect(find.byKey(const ValueKey('kho-count-adjust')), findsNothing);
    });

    testWidgets('phiếu sinh điều chỉnh: hiện mã DC; serial lạ đã quét', (
      t,
    ) async {
      await pump(
        t,
        const KhoCountPage(countId: 'kk6'),
        _Api({
          'GET /kho/meta': (_) => meta(),
          'GET /kho/docs/kk6': (_) => {
            ...done(),
            'meta': {
              'done_date': '2026-11-30',
              'adjust_code': 'DC-0031',
              'adjust_doc_id': 'dc31',
              'strangers': [
                {'serial': 'ZZ-1', 'kind': 'unknown'},
                {'serial': 'GX-9', 'kind': 'elsewhere', 'model': 'U1H'},
              ],
            },
          },
        }),
      );
      expect(find.text('DC-0031'), findsOneWidget);
      await t.scrollUntilVisible(find.text('ZZ-1'), 200);
      expect(find.text('Không có trong sổ'), findsOneWidget);
      expect(find.text('U1H · Thuộc kho khác hoặc đã rời kho'), findsOneWidget);
    });
  });
}

class _Reply {
  const _Reply(this.code, this.body);
  final int code;
  final Map<String, Object?> body;
}

/// Máy chủ giả theo "METHOD /path": ghi lại lượt ghi (đường + thân) và khoá
/// `Idempotency-Key` của từng lượt.
class _Api implements HttpClientAdapter {
  _Api(this.routes);

  final Map<String, Object? Function(RequestOptions o)> routes;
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
    if (options.method != 'GET') {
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
