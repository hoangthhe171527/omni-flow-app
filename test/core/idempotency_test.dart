import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/net/idempotency.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/import/data/nk_api.dart';

/// Máy chủ giả ghi lại header của từng lượt gửi; [timeouts] lượt đầu hết giờ.
class _Recorder implements HttpClientAdapter {
  _Recorder({this.timeouts = 0, this.status = 200});

  int timeouts;
  int status;
  final calls = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls.add(options);
    if (timeouts > 0) {
      timeouts--;
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.receiveTimeout,
      );
    }
    final body = status == 200
        ? {
            'success': true,
            'data': {'id': 'l1', 'code': 'NK1', 'stage': 'ordered'},
          }
        : {
            'success': false,
            'message': 'Dữ liệu không hợp lệ.',
            'errors': {
              'amount': ['Nhập số tiền.'],
            },
          };
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}

  List<String?> get keys => [
    for (final c in calls) c.headers[idempotencyHeader] as String?,
  ];
}

NkApi _api(_Recorder rec) {
  final dio = Dio(BaseOptions(baseUrl: 'http://x'))..httpClientAdapter = rec;
  return NkApi(ApiClient(dio), IdempotencyKeys());
}

void main() {
  final uuid4 = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  test('khoá là UUID v4, mỗi lần một khoá khác', () {
    final a = newIdempotencyKey();
    expect(a, matches(uuid4));
    expect(newIdempotencyKey(), isNot(a));
  });

  test(
    'lệnh ghi Nhập khẩu gửi Idempotency-Key; xong rồi thì khoá mới',
    () async {
      final rec = _Recorder();
      final api = _api(rec);
      await api.addDeposit('l1', amount: 8000000, date: '2026-12-07');
      await api.addDeposit('l1', amount: 8000000, date: '2026-12-07');
      await api.deleteCost('l1', 'c1');
      await api.saveCostGrid('l1', cids: const ['c1'], setInvoice: true);
      expect(rec.keys, everyElement(matches(uuid4)));
      expect(rec.keys.toSet().length, 4, reason: 'lượt đã xong không dùng lại');
      expect(rec.calls.map((c) => c.method), ['POST', 'POST', 'DELETE', 'PUT']);
      expect(rec.calls.last.data, {
        'costs': [
          {'cid': 'c1'},
        ],
        'invoice_fx': null,
      });
    },
  );

  test(
    'hết giờ (chưa có câu trả lời): bấm lại cùng nội dung dùng lại khoá',
    () async {
      final rec = _Recorder(timeouts: 1);
      final api = _api(rec);
      await expectLater(
        api.returnDeposit('l1', 'd1', returned: 0, date: '2026-12-07'),
        throwsA(isA<TimeoutException>()),
      );
      await api.returnDeposit('l1', 'd1', returned: 0, date: '2026-12-07');
      expect(rec.keys[0], rec.keys[1]);
    },
  );

  test('máy chủ trả 422: lượt sau (đã sửa) dùng khoá mới', () async {
    final rec = _Recorder(status: 422);
    final api = _api(rec);
    await expectLater(
      api.addDeposit('l1', amount: 0, date: '2026-12-07'),
      throwsA(isA<ValidationException>()),
    );
    rec.status = 200;
    await api.addDeposit('l1', amount: 0, date: '2026-12-07');
    expect(rec.keys[0], isNot(rec.keys[1]));
  });

  test(
    'đổi nội dung khi đang chờ: khoá khác (không dính 409 khác thân)',
    () async {
      final keys = IdempotencyKeys();
      final seen = <String>[];
      Future<void> send(String sig) async {
        try {
          await keys.run<void>(sig, (h) async {
            seen.add(h[idempotencyHeader]!);
            throw const TimeoutException('x');
          });
        } on TimeoutException {
          // Lượt hết giờ: giữ khoá cho lần bấm lại.
        }
      }

      await send(IdempotencyKeys.signature('POST', '/a', {'n': 1}));
      await send(IdempotencyKeys.signature('POST', '/a', {'n': 2}));
      await send(IdempotencyKeys.signature('POST', '/a', {'n': 1}));
      expect(seen[0], isNot(seen[1]));
      expect(seen[2], seen[0]);
    },
  );

  test('POST lệnh tạo tiền tự gắn khoá; lệnh khác thì không', () async {
    final rec = _Recorder();
    final api = ApiClient(
      Dio(BaseOptions(baseUrl: 'http://x'))..httpClientAdapter = rec,
    );
    await api.post('/orders/o1/payments', body: {'amount': 1});
    await api.post('/orders/o1/payments', body: {'amount': 1});
    await api.post('/inbox/conversations/c1/messages', body: {'text': 'ok'});
    expect(rec.keys[0], matches(uuid4));
    expect(rec.keys[1], isNot(rec.keys[0]), reason: 'lượt trước đã xong');
    expect(rec.keys[2], isNull);
  });

  test('POST tạo đơn hết giờ rồi bấm lại: dùng lại khoá', () async {
    final rec = _Recorder(timeouts: 1);
    final api = ApiClient(
      Dio(BaseOptions(baseUrl: 'http://x'))..httpClientAdapter = rec,
    );
    await expectLater(
      api.post('/orders/from-units', body: {'a': 1}),
      throwsA(isA<TimeoutException>()),
    );
    await api.post('/orders/from-units', body: {'a': 1});
    expect(rec.keys[1], rec.keys[0]);
  });

  test('danh sách route khớp API', () {
    for (final p in [
      '/orders',
      '/orders/merge',
      '/orders/o1/cancel',
      '/orders/o1/cancel-refunds',
      '/orders/o1/extend-hold',
      '/orders/o1/release-hold',
      '/order-merge-requests',
      '/order-merge-requests/r1/approve',
      '/order-merge-requests/r1/reject',
      '/order-merge-requests/r1/withdraw',
      '/orders/o1/batches/2/deliver',
      '/orders/o1/batches/2/undeliver',
      '/finance/expenses/merge',
      '/finance/expense-imports/i1/undo',
      '/hr/cont-loads',
      '/hr/payroll/2026-12/lock',
      '/kpi/plans/p1/adjustments',
      '/kho/units-retail',
      '/quotes/q1/approve',
      '/sales-opportunities/s1/win',
    ]) {
      expect(needsIdempotencyKey(p), isTrue, reason: p);
    }
    for (final p in [
      '/orders/o1',
      '/orders/o1/batches',
      '/orders/o1/status',
      '/finance/reports',
    ]) {
      expect(needsIdempotencyKey(p), isFalse, reason: p);
    }
  });

  test('quá 10 phút: cùng nội dung là lệnh mới', () async {
    var now = DateTime(2026, 12, 15, 8);
    final keys = IdempotencyKeys(now: () => now);
    final seen = <String>[];
    Future<void> send() => keys
        .run<void>('s', (h) async {
          seen.add(h[idempotencyHeader]!);
          throw const TimeoutException('x');
        })
        .catchError((Object _) {});
    await send();
    now = now.add(const Duration(minutes: 9));
    await send();
    now = now.add(const Duration(minutes: 2));
    await send();
    expect(seen[1], seen[0]);
    expect(seen[2], isNot(seen[0]));
  });
}
