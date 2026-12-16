import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Máy chủ báo bản app này quá cũ (426 `APP_TOO_OLD`).
class AppOutdated {
  const AppOutdated({this.storeUrl});

  /// Trang Viomni trên cửa hàng; null khi máy chủ chưa khai hoặc khai sai.
  final Uri? storeUrl;

  static AppOutdated? fromResponse(Response<dynamic>? response) {
    if (response?.statusCode != 426) return null;
    final body = response?.data;
    if (body is! Map) return null;
    if (body['code'] != 'APP_TOO_OLD' && body['error_code'] != 'APP_TOO_OLD') {
      return null;
    }
    final raw = body['store_url'];
    final url = raw is String ? Uri.tryParse(raw.trim()) : null;
    final valid = url != null && url.scheme == 'https' && url.host.isNotEmpty;
    return AppOutdated(storeUrl: valid ? url : null);
  }
}

/// Khác null = cả app nhường chỗ cho màn "Cần cập nhật" (`AppUpdateGate`).
final appOutdatedProvider = StateProvider<AppOutdated?>((ref) => null);
