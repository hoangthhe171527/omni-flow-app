/// Transport-agnostic failures. Nothing above [core/network] should ever see a
/// `DioException` — the client maps everything into one of these.
sealed class AppException implements Exception {
  const AppException(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => '$runtimeType($code): $message';
}

class NetworkException extends AppException {
  const NetworkException(super.message, {super.code});
}

class TimeoutException extends AppException {
  const TimeoutException(super.message) : super(code: 'timeout');
}

class UnauthorizedException extends AppException {
  const UnauthorizedException(super.message) : super(code: '401');
}

/// The server refused on permissions. [requiredPermissions] is echoed by the
/// API so the UI can name what is missing instead of a blank "no access".
class ForbiddenException extends AppException {
  const ForbiddenException(
    super.message, {
    this.requiredPermissions = const [],
    this.reason,
  }) : super(code: '403');

  final List<String> requiredPermissions;

  /// Mã nghiệp vụ API gửi kèm (`code`, vd `CHAT_NOT_MEMBER`,
  /// `FEATURE_DISABLED`). Null khi API không gửi.
  final String? reason;
}

class NotFoundException extends AppException {
  const NotFoundException(super.message, {this.routeMissing = false})
    : super(code: '404');

  /// 404 KHÔNG mang envelope `{success:false,…}` của API — tức là Laravel (hay
  /// proxy) không có route này, chứ không phải API đã từ chối/không thấy bản
  /// ghi. Chỗ gọi một route mới dùng nó để rơi về đường cũ với API chưa cập
  /// nhật mà không nuốt 404 thật của nghiệp vụ.
  final bool routeMissing;
}

/// 422 — field-level validation errors keyed by field name.
class ValidationException extends AppException {
  const ValidationException(
    super.message, {
    this.errors = const {},
    this.reason,
    this.data,
  }) : super(code: '422');

  final Map<String, List<String>> errors;

  /// Mã nghiệp vụ API gửi kèm (`code`, vd `personal_thread_not_reassignable`),
  /// để phân biệt các 422 cùng rơi vào một trường. Null khi API không gửi.
  final String? reason;

  /// `data` API gửi kèm lỗi (lượt chấm công bị từ chối trả `distance_m`).
  final Object? data;

  String? firstFor(String field) => errors[field]?.firstOrNull;
}

class ServerException extends AppException {
  const ServerException(super.message, {super.code});
}

/// The request never left the device — e.g. it was blocked because no tenant is
/// selected yet. Distinct from [NetworkException] so it is never retried.
class RequestBlockedException extends AppException {
  const RequestBlockedException(super.message) : super(code: 'blocked');
}

/// 429 — server bảo chậm lại. [retryAfter] lấy từ header `Retry-After`.
class RateLimitedException extends AppException {
  const RateLimitedException(super.message, {this.retryAfter})
    : super(code: '429');

  final Duration? retryAfter;
}

/// Mã 4xx khác (409, 410, 413…) mà API không gửi câu cho người đọc.
class RequestRejectedException extends AppException {
  const RequestRejectedException(
    super.message, {
    super.code,
    this.reason,
    this.data,
    this.body = const {},
  });

  /// Mã nghiệp vụ API gửi kèm (`code`, vd 409 `message_not_failed`).
  final String? reason;

  /// `data` của phản hồi lỗi khi API gửi kèm (vd 409 `/resend` trả tin hiện
  /// tại). Null khi không có.
  final Object? data;

  /// Cả thân lỗi, cho mã trả thêm khoá ngoài `data` (409 của đơn đang soạn
  /// kèm `orders`).
  final Map<String, dynamic> body;
}

/// Câu cho NGƯỜI đọc từ một lỗi bất kỳ: lời của API khi có, không thì câu chung.
/// Không bao giờ là `toString()` — `'ValidationException(422): …'` là chữ cho
/// lập trình viên (APP-I9).
String humanError(
  Object error, {
  String fallback = 'Đã có lỗi xảy ra. Vui lòng thử lại.',
}) => error is AppException && error.message.trim().isNotEmpty
    ? error.message
    : fallback;

/// Câu báo cho một lượt ghi hỏng: mất mạng / hết giờ thì [networkText]; mọi
/// lỗi khác là lời của API (422 phụ thuộc, 403 chỉ xem, ảnh quá 25 MB…) —
/// người dùng cần biết VÌ SAO, không phải thử lại mãi (CV-I6).
/// `NetworkException` có `code` (vd `file_unreadable`) là lỗi có lời riêng,
/// không phải mất mạng.
String failureText(AppException error, String networkText) =>
    (error is TimeoutException ||
        (error is NetworkException && error.code == null))
    ? networkText
    : error.message;
