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
        'invoice_yen': null,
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
}
