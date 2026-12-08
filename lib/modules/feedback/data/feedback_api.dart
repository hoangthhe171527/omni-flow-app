import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/net/idempotency.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/network/api_path.dart';
import '../domain/feedback_models.dart';

/// `/api/v1/feedback/*` (hợp đồng `08-GOP-Y.md` §2.2). Lỗi đi theo RFC 9457
/// và thành [AppException] ở tầng mạng như mọi module.
class FeedbackApi {
  FeedbackApi(this._client, this._keys);

  final ApiClient _client;
  final IdempotencyKeys _keys;

  static const _base = '/feedback';

  Future<FeedbackPage> list(FeedbackQuery query, {int page = 1}) async {
    final res = await _client.get(_base, query: query.toQuery(page: page));
    final meta = res.raw['meta'];
    return FeedbackPage(
      items: [for (final j in res.list) FeedbackSummary.fromJson(j)],
      meta: FeedbackListMeta.fromJson(
        meta is Map ? meta.cast<String, dynamic>() : const {},
      ),
    );
  }

  Future<FeedbackDetail> show(String id) async =>
      _detail(await _client.get('$_base/${pathSegment(id)}'));

  /// Gửi góp ý (JSON). `Idempotency-Key` theo chữ ký lượt gửi: mất mạng rồi
  /// bấm lại cùng nội dung → máy chủ trả kết quả cũ, không tạo hai góp ý.
  /// Ảnh tải sau bằng [uploadAttachment].
  Future<FeedbackDetail> create(Map<String, dynamic> body) {
    final sig = IdempotencyKeys.signature('POST', _base, body);
    return _keys.run(
      sig,
      (headers) async => _detail(
        await _client.send('POST', _base, body: body, headers: headers),
      ),
    );
  }

  /// Sửa (chỉ khoá gửi lên mới đổi): `title`, `description`, `screen`,
  /// `priority`.
  Future<FeedbackDetail> update(String id, Map<String, dynamic> fields) async =>
      _detail(await _client.put('$_base/${pathSegment(id)}', body: fields));

  /// Bước người xử lý: `dang_lam` | `da_sua` (+ lời nhắn, liên kết PR).
  Future<FeedbackDetail> changeStatus(
    String id,
    String status, {
    String? comment,
    String? prUrl,
  }) async => _detail(
    await _client.post(
      '$_base/${pathSegment(id)}/status',
      body: {
        'status': status,
        'comment': ?_blank(comment),
        'pr_url': ?_blank(prUrl),
      },
    ),
  );

  Future<FeedbackDetail> verify(String id, {String? comment}) async => _detail(
    await _client.post(
      '$_base/${pathSegment(id)}/verify',
      body: {'comment': ?_blank(comment)},
    ),
  );

  Future<FeedbackDetail> reopen(String id, {String? comment}) async => _detail(
    await _client.post(
      '$_base/${pathSegment(id)}/reopen',
      body: {'comment': ?_blank(comment)},
    ),
  );

  Future<FeedbackComment> comment(String id, String body) async {
    final res = await _client.post(
      '$_base/${pathSegment(id)}/comments',
      body: {'body': body},
    );
    return FeedbackComment.fromJson(res.object);
  }

  Future<void> uploadAttachment(String id, UploadSource file) =>
      _client.uploadSource(
        '$_base/${pathSegment(id)}/attachments',
        field: 'file',
        file: file,
      );

  Future<void> deleteAttachment(String id, String attachmentId) =>
      _client.delete(
        '$_base/${pathSegment(id)}/attachments/${pathSegment(attachmentId)}',
      );

  static FeedbackDetail _detail(ApiEnvelope res) {
    final meta = res.raw['meta'];
    return FeedbackDetail.fromJson(
      res.object,
      meta: meta is Map ? meta.cast<String, dynamic>() : const {},
    );
  }

  static String? _blank(String? v) {
    final t = v?.trim() ?? '';
    return t.isEmpty ? null : t;
  }
}

final feedbackApiProvider = Provider<FeedbackApi>(
  (ref) => FeedbackApi(
    ref.watch(apiClientProvider),
    ref.watch(idempotencyKeysProvider),
  ),
);
