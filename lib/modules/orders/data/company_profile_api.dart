import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/dio_provider.dart';
import '../../../core/utils/web_url.dart';
import '../domain/company_profile.dart';

final companyProfileApiProvider = Provider<CompanyProfileApi>((ref) {
  return CompanyProfileApi(
    ref.watch(apiClientProvider),
    CompanyProfileApi.filesDio(ref.watch(httpClientAdapterProvider)),
  );
});

/// Đọc thông tin công ty cho phiếu in (treo D #49).
class CompanyProfileApi {
  CompanyProfileApi(this._api, this._files);

  final ApiClient _api;
  final Dio _files;

  /// Logo tải bằng Dio TRẦN (không interceptor): ảnh nằm ở kho tệp / CDN,
  /// không được mang token và mã công ty của phiên ra host khác. Vẫn dùng lớp
  /// mạng của app ([adapter] — bản demo gắn máy chủ trong bộ nhớ ở đây).
  static Dio filesDio([HttpClientAdapter? adapter]) {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 8),
        responseType: ResponseType.bytes,
      ),
    );
    if (adapter != null) dio.httpClientAdapter = adapter;
    return dio;
  }

  /// Logo lớn hơn mức này coi như hỏng (phiếu A5 chỉ cần ô 24 pt).
  static const maxLogoBytes = 4 * 1024 * 1024;

  /// `GET /tenant/profile` (mọi thành viên). API cũ trả 404 → ném lỗi; lớp
  /// application quy về "không có hồ sơ".
  Future<CompanyProfile> profile() async =>
      CompanyProfile.fromJson((await _api.get('/tenant/profile')).object);

  /// Byte ảnh logo; null khi URL không phải http(s), tải lỗi, rỗng hay quá
  /// lớn. Đường tương đối (`/storage/…`) tính theo máy chủ API.
  Future<Uint8List?> logo(String url) async {
    final raw = url.trim();
    final uri = raw.startsWith('/')
        ? webUriOrNull(Uri.parse(AppConfig.apiBaseUrl).resolve(raw).toString())
        : webUriOrNull(raw);
    if (uri == null) return null;
    try {
      final res = await _files.getUri<List<int>>(uri);
      final data = res.data;
      if (data == null || data.isEmpty || data.length > maxLogoBytes) {
        return null;
      }
      return Uint8List.fromList(data);
    } catch (_) {
      return null;
    }
  }
}
