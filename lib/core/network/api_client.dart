import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../error/app_exception.dart';
import '../net/idempotency.dart';
import 'api_envelope.dart';
import 'active_tenant.dart';
import 'api_exception_mapper.dart';
import 'api_path.dart';
import 'dio_provider.dart';

/// Một tệp để tải lên: [path] trên máy (Android / iOS) hoặc [bytes] đã đọc
/// (bản web, ảnh vừa chụp). Có [bytes] thì dùng [bytes].
typedef UploadSource = ({String name, String? path, Uint8List? bytes});

/// The single seam between the app and the HTTP API.
///
/// Paths passed in are relative to `/api/v1` (`'/inbox/conversations'`), so no
/// caller ever repeats the version prefix.
class ApiClient {
  ApiClient(this._dio);

  final Dio _dio;

  /// Khoá chống ghi trùng của các lệnh tạo ([needsIdempotencyKey]). Một kho mỗi
  /// client, mà client dựng lại khi đổi công ty: khoá không lẫn giữa công ty.
  final _autoKeys = IdempotencyKeys();

  Future<ApiEnvelope> get(
    String path, {
    Map<String, dynamic>? query,
    CancelToken? cancelToken,
  }) => _send(
    () => _dio.get<Map<String, dynamic>>(
      _url(path),
      queryParameters: _clean(query),
      cancelToken: cancelToken,
    ),
  );

  Future<ApiEnvelope> post(
    String path, {
    Object? body,
    Map<String, dynamic>? query,
    CancelToken? cancelToken,
  }) {
    Future<ApiEnvelope> run([Map<String, String>? headers]) => _send(
      () => _dio.post<Map<String, dynamic>>(
        _url(path),
        data: body,
        queryParameters: _clean(query),
        cancelToken: cancelToken,
        options: headers == null ? null : Options(headers: headers),
      ),
    );
    if (!needsIdempotencyKey(path)) return run();
    return _autoKeys.run(IdempotencyKeys.signature('POST', path, body), run);
  }

  Future<ApiEnvelope> put(String path, {Object? body}) =>
      _send(() => _dio.put<Map<String, dynamic>>(_url(path), data: body));

  Future<ApiEnvelope> patch(String path, {Object? body}) =>
      _send(() => _dio.patch<Map<String, dynamic>>(_url(path), data: body));

  Future<ApiEnvelope> delete(String path, {Object? body}) =>
      _send(() => _dio.delete<Map<String, dynamic>>(_url(path), data: body));

  /// Lệnh ghi kèm header riêng của lượt gửi (vd `Idempotency-Key`, xem
  /// `core/net/idempotency.dart`). [method]: `POST` | `PUT` | `PATCH` |
  /// `DELETE`.
  Future<ApiEnvelope> send(
    String method,
    String path, {
    Object? body,
    Map<String, String> headers = const {},
  }) => _send(
    () => _dio.request<Map<String, dynamic>>(
      _url(path),
      data: body,
      options: Options(method: method, headers: headers),
    ),
  );

  Future<ApiEnvelope> upload(
    String path, {
    required String field,
    required String filePath,
    String? filename,
    Map<String, dynamic> fields = const {},
    ProgressCallback? onSendProgress,
  }) async {
    Future<FormData> buildForm() async => FormData.fromMap({
      ...fields,
      field: await MultipartFile.fromFile(filePath, filename: filename),
    });

    final FormData form;
    try {
      form = await buildForm();
    } on Object catch (_) {
      // Reading the file is I/O outside Dio, so it throws a raw
      // FileSystemException rather than a DioException — and callers only catch
      // AppException. That escaped every handler above: the outgoing bubble sat
      // on "đang gửi" forever, with no error and no retry. Android reclaiming a
      // picked image from its cache before the upload starts makes this a
      // routine occurrence, not an edge case.
      throw const NetworkException(
        'Không đọc được tệp đã chọn. Vui lòng chọn lại.',
        code: 'file_unreadable',
      );
    }

    return _send(
      () => _dio.post<Map<String, dynamic>>(
        _url(path),
        data: form,
        options: Options(extra: {'formDataFactory': buildForm}),
        onSendProgress: onSendProgress,
      ),
    );
  }

  /// POST multipart MỘT tệp lấy từ đường dẫn trên máy HOẶC từ byte đã đọc
  /// ([UploadSource.bytes] — bản web, ảnh vừa chụp). Lỗi đọc tệp thành
  /// [NetworkException] như [upload].
  Future<ApiEnvelope> uploadSource(
    String path, {
    required String field,
    required UploadSource file,
    Map<String, dynamic> fields = const {},
  }) async {
    Future<FormData> buildForm() async => FormData.fromMap({
      ...fields,
      field: file.bytes != null
          ? MultipartFile.fromBytes(file.bytes!, filename: file.name)
          : await MultipartFile.fromFile(file.path ?? '', filename: file.name),
    });

    final FormData form;
    try {
      form = await buildForm();
    } on Object catch (_) {
      throw const NetworkException(
        'Không đọc được tệp đã chọn. Vui lòng chọn lại.',
        code: 'file_unreadable',
      );
    }

    return _send(
      () => _dio.post<Map<String, dynamic>>(
        _url(path),
        data: form,
        options: Options(extra: {'formDataFactory': buildForm}),
      ),
    );
  }

  /// GET trả byte thô (tải tệp có xác thực, vd `/business-documents/{id}/
  /// download`). Lỗi JSON của API (404 "Tệp … không còn") vẫn thành
  /// [AppException] có lời của API.
  Future<Uint8List> getBytes(String path) async {
    try {
      final res = await _dio.get<List<int>>(
        _url(path),
        options: Options(responseType: ResponseType.bytes),
      );
      final data = res.data ?? const <int>[];
      return data is Uint8List ? data : Uint8List.fromList(data);
    } on DioException catch (error) {
      final body = error.response?.data;
      if (body is List<int>) {
        try {
          final decoded = jsonDecode(utf8.decode(body));
          if (decoded is Map) {
            throw mapDioException(
              error.copyWith(
                response: Response<dynamic>(
                  requestOptions: error.requestOptions,
                  statusCode: error.response?.statusCode,
                  headers: error.response?.headers,
                  data: decoded.cast<String, dynamic>(),
                ),
              ),
            );
          }
        } on FormatException {
          // Thân không phải JSON: rơi xuống lỗi chung.
        }
      }
      throw mapDioException(error);
    }
  }

  /// POST multipart nhiều tệp cùng các trường chữ, giữ ĐÚNG tên khoá đã cho
  /// (`files[]`, `mentioned_user_ids[]`) để PHP đọc thành mảng. [fields] là
  /// danh sách cặp (lặp khoá được), không phải map.
  Future<ApiEnvelope> uploadMany(
    String path, {
    required List<({String field, String path, String? filename})> files,
    List<MapEntry<String, String>> fields = const [],
  }) async {
    Future<FormData> buildForm() async {
      final f = FormData()..fields.addAll(fields);
      for (final file in files) {
        f.files.add(
          MapEntry(
            file.field,
            await MultipartFile.fromFile(file.path, filename: file.filename),
          ),
        );
      }
      return f;
    }

    final FormData form;
    try {
      form = await buildForm();
    } on Object catch (_) {
      // Như [upload]: lỗi đọc tệp là I/O ngoài Dio, phải thành AppException.
      throw const NetworkException(
        'Không đọc được tệp đã chọn. Vui lòng chọn lại.',
        code: 'file_unreadable',
      );
    }

    return _send(
      () => _dio.post<Map<String, dynamic>>(
        _url(path),
        data: form,
        options: Options(extra: {'formDataFactory': buildForm}),
      ),
    );
  }

  Future<ApiEnvelope> _send(
    Future<Response<Map<String, dynamic>>> Function() request,
  ) async {
    try {
      final response = await request();
      return ApiEnvelope(response.data ?? const {});
    } on DioException catch (error) {
      throw mapDioException(error);
    }
  }

  /// Đường có đoạn `..`/`.` (kể cả `%2e%2e`, hay `..%2F` trong một id đã mã
  /// hoá) không bao giờ là đường hợp lệ của API: Dio gộp dot-segment và máy
  /// chủ giải mã đường trước khi khớp route, nên một id độc từ link có thể dẫn
  /// request sang endpoint khác bằng phiên người dùng. Chặn trước khi gửi.
  String _url(String path) {
    if (hasDotSegment(path)) {
      throw const NotFoundException('Không tìm thấy.');
    }
    return path.startsWith('/')
        ? '${AppConfig.apiPrefix}$path'
        : '${AppConfig.apiPrefix}/$path';
  }

  /// Dio serialises nulls as the literal string "null"; drop them instead so an
  /// unset filter simply isn't sent.
  Map<String, dynamic>? _clean(Map<String, dynamic>? query) {
    if (query == null) return null;
    final cleaned = <String, dynamic>{};
    query.forEach((key, value) {
      if (value == null) return;
      if (value is String && value.isEmpty) return;
      cleaned[key] = value;
    });
    return cleaned.isEmpty ? null : cleaned;
  }
}

/// Dựng lại MỖI KHI đổi không gian làm việc (hay đăng xuất: tenant về null).
///
/// Mọi provider API của module theo dõi provider này, và mọi provider dữ liệu
/// theo dõi provider API của nó — nên đổi tenant đánh dấu bẩn cả chuỗi, và lần
/// đọc sau tải lại từ server. Không có dòng này thì provider giữ cache cả phiên
/// (danh sách nhân viên, kênh, tổng quan cơ hội…) vẫn trả dữ liệu của không
/// gian CŨ sau khi đổi sang không gian mới — một lỗi rò dữ liệu giữa hai công
/// ty, không phải chỉ là số liệu cũ.
final apiClientProvider = Provider<ApiClient>((ref) {
  ref.watch(activeTenantIdProvider);
  return ApiClient(ref.watch(dioProvider));
});
