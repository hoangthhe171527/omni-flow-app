import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/net/idempotency.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_path.dart';
import '../domain/mcp_models.dart';

/// `/api/v1/mcp/*` phần app dùng (hợp đồng `03-KHOA-VA-DUYET.md` §2, §4, §5).
/// Duyệt / từ chối gắn `Idempotency-Key` (tuyến có middleware `idempotency`):
/// mất mạng rồi bấm lại → máy chủ trả kết quả cũ, không chạy hai lần.
class McpApi {
  McpApi(this._client, this._keys);

  final ApiClient _client;
  final IdempotencyKeys _keys;

  static const _base = '/mcp';

  Future<McpConnectionInfo> connection() async =>
      McpConnectionInfo.fromJson((await _client.get('$_base/ket-noi')).object);

  /// Khoá còn hiệu lực của tôi (`tat_ca=0`, mặc định của API).
  Future<List<McpKey>> myKeys() async {
    final res = await _client.get('$_base/khoa');
    return [for (final j in res.list) McpKey.fromJson(j)];
  }

  /// Đề xuất tôi thấy được, theo trạng thái (mặc định đang chờ).
  Future<List<McpProposal>> proposals({
    String status = McpProposalStatus.cho,
    int perPage = 100,
  }) async {
    final res = await _client.get(
      '$_base/de-xuat',
      query: {'trang_thai': status, 'per_page': perPage},
    );
    return [for (final j in res.list) McpProposal.fromJson(j)];
  }

  Future<McpProposal> proposal(String id) async => McpProposal.fromJson(
    (await _client.get('$_base/de-xuat/${pathSegment(id)}')).object,
  );

  /// Duyệt: thân rỗng — máy chủ chạy đúng `tham_so` đã lưu bằng quyền người
  /// duyệt. Trả đề xuất sau khi chạy (`da_duyet` | `loi`).
  Future<McpProposal> approve(String id) {
    final path = '$_base/de-xuat/${pathSegment(id)}/duyet';
    const body = <String, dynamic>{};
    return _keys.run(
      IdempotencyKeys.signature('POST', path, body),
      (headers) async => McpProposal.fromJson(
        (await _client.send('POST', path, body: body, headers: headers)).object,
      ),
    );
  }

  /// Từ chối (người duyệt được) hoặc rút (người đề xuất). [reason] trống →
  /// không gửi `ly_do`.
  Future<McpProposal> reject(String id, {String? reason}) {
    final path = '$_base/de-xuat/${pathSegment(id)}/tu-choi';
    final body = mcpRejectBody(reason);
    return _keys.run(
      IdempotencyKeys.signature('POST', path, body),
      (headers) async => McpProposal.fromJson(
        (await _client.send('POST', path, body: body, headers: headers)).object,
      ),
    );
  }
}

/// Thân `POST /mcp/de-xuat/{id}/tu-choi`: `{ly_do}` đã cắt khoảng trắng, tối
/// đa 500 ký tự (luật API); trống → `{}`.
Map<String, dynamic> mcpRejectBody(String? reason) {
  final text = reason?.trim() ?? '';
  if (text.isEmpty) return const {};
  return {'ly_do': text.length > 500 ? text.substring(0, 500) : text};
}

final mcpApiProvider = Provider<McpApi>(
  (ref) =>
      McpApi(ref.watch(apiClientProvider), ref.watch(idempotencyKeysProvider)),
);
