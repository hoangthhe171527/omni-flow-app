import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../error/app_exception.dart';

/// Khoá chống gửi lặp cho lệnh ghi tiền / chứng từ (`Idempotency-Key`, API
/// `EnforceIdempotencyKey`: 1–128 ký tự ASCII; vắng thì cho qua).
///
/// Luật (BRIEF-APP 07/12/2026): một khoá cho MỘT lượt gửi. Lượt chưa có câu
/// trả lời của máy chủ (mất mạng, hết giờ, 409 "đang xử lý") mà người dùng bấm
/// lại cùng nội dung → dùng lại khoá cũ, máy chủ trả lại kết quả lần trước
/// thay vì ghi hai lần. Máy chủ đã trả lời (thành công hay 4xx) → khoá mới:
/// API lưu cả 422 theo khoá, gửi nội dung đã sửa bằng khoá cũ sẽ bị 409.
const idempotencyHeader = 'Idempotency-Key';

/// UUID v4 (122 bit ngẫu nhiên an toàn).
String newIdempotencyKey([Random? random]) {
  final r = random ?? Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
      '${h.substring(16, 20)}-${h.substring(20)}';
}

/// Giữ khoá của các lượt gửi chưa có câu trả lời, theo chữ ký lượt gửi
/// (phương thức + đường + thân). Đổi nội dung = chữ ký khác = khoá mới.
class IdempotencyKeys {
  IdempotencyKeys({String Function()? newKey})
    : _newKey = newKey ?? newIdempotencyKey;

  final String Function() _newKey;
  final _pending = <String, String>{};

  /// Chữ ký của một lượt gửi.
  static String signature(String method, String path, [Object? body]) =>
      '$method $path ${body == null ? '' : jsonEncode(body)}';

  /// Khoá sẽ dùng cho [sig] (test đọc để kiểm dùng lại).
  String? pendingFor(String sig) => _pending[sig];

  /// Chạy [send] với header khoá; giữ khoá khi lượt gửi không có câu trả lời.
  Future<T> run<T>(
    String sig,
    Future<T> Function(Map<String, String> headers) send,
  ) async {
    final key = _pending[sig] ??= _newKey();
    try {
      final out = await send({idempotencyHeader: key});
      _pending.remove(sig);
      return out;
    } on Object catch (e) {
      if (!_unanswered(e)) _pending.remove(sig);
      rethrow;
    }
  }

  static bool _unanswered(Object e) =>
      e is TimeoutException ||
      (e is NetworkException && e.code == null) ||
      (e is RequestRejectedException &&
          e.reason == 'IDEMPOTENCY_REQUEST_IN_PROGRESS');
}

/// Một kho khoá cho cả app (khoá theo chữ ký nên không lẫn giữa các màn).
final idempotencyKeysProvider = Provider<IdempotencyKeys>(
  (ref) => IdempotencyKeys(),
);
