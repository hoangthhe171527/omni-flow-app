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

/// Lệnh tạo tiền, đơn, lương, KPI, hàng kho mà API khai `idempotency:required`:
/// `ApiClient.post` tự gắn khoá. Phải khớp API (và `auto-idempotency.ts` của
/// web); route thiếu ở đây hiện trong nhật ký API là `idempotency.key_missing`.
final _autoKeyRoute = RegExp(
  r'^/?(?:'
  r'orders(?:/from-units|/merge)?'
  r'|orders/[^/]+/(?:extra-lines|payments|refunds|cancel|cancel-refunds'
  r'|extend-hold|release-hold)'
  r'|order-draft/place'
  r'|order-merge-requests(?:/[^/]+/(?:approve|reject|withdraw))?'
  r'|orders/[^/]+/batches/[^/]+/(?:deliver|undeliver)'
  r'|finance/(?:expense-groups|money-accounts|expenses|expenses/merge|periods'
  r'|expense-imports|cash|opening-debts)'
  r'|finance/expense-imports/[^/]+/undo'
  r'|finance/opening-debts/[^/]+/payments'
  r'|hr/(?:cont-loads|payroll-items)'
  r'|hr/payroll/[^/]+/(?:reload|lock|unlock)'
  r'|hr/imports/tanca/[^/]+/commit'
  r'|hr/imports/[^/]+/undo'
  r'|kpi/plans'
  r'|kpi/plans/[^/]+/(?:adjustments|close|void-close)'
  r'|kho/(?:items|units-retail)'
  r'|quotes'
  r'|quotes/[^/]+/(?:approve|convert-to-order)'
  r'|sales-opportunities/[^/]+/win'
  r')$',
);

bool needsIdempotencyKey(String path) => _autoKeyRoute.hasMatch(path);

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
  IdempotencyKeys({String Function()? newKey, DateTime Function()? now})
    : _newKey = newKey ?? newIdempotencyKey,
      _now = now ?? DateTime.now;

  /// Quá hạn này thì cùng nội dung là một lệnh mới, không phải bấm lại.
  static const keepFor = Duration(minutes: 10);

  final String Function() _newKey;
  final DateTime Function() _now;
  final _pending = <String, ({String key, DateTime at})>{};

  /// Chữ ký của một lượt gửi.
  static String signature(String method, String path, [Object? body]) =>
      '$method $path ${body == null ? '' : jsonEncode(body)}';

  /// Khoá sẽ dùng cho [sig] (test đọc để kiểm dùng lại).
  String? pendingFor(String sig) => _pending[sig]?.key;

  /// Chạy [send] với header khoá; giữ khoá khi lượt gửi không có câu trả lời.
  Future<T> run<T>(
    String sig,
    Future<T> Function(Map<String, String> headers) send,
  ) async {
    final held = _pending[sig];
    final String key;
    if (held != null && _now().difference(held.at) < keepFor) {
      key = held.key;
    } else {
      key = _newKey();
      _pending[sig] = (key: key, at: _now());
    }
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
