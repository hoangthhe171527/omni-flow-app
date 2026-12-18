import 'package:flutter/foundation.dart';

import '../../../core/utils/json.dart';

/// Yêu cầu huỷ phiếu đang chờ duyệt (Bản Chính 5B-2).
@immutable
class KhoVoidRequest {
  const KhoVoidRequest({this.reason = '', this.by});

  final String reason;
  final String? by;
}

/// Yêu cầu huỷ đang chờ của một phiếu kho: `void_request.status = pending`;
/// phiếu điều chỉnh cũ còn `meta.cancel_request` chưa duyệt (API ghi bản sao
/// tới đợt 7). Không có → null.
KhoVoidRequest? khoVoidPending(Map<String, dynamic> j) {
  final v = j.child('void_request');
  if (v.str('status') == 'pending') {
    return KhoVoidRequest(reason: v.strOr('reason', ''), by: v.str('by'));
  }
  final c = j.child('meta').child('cancel_request');
  if (c.isNotEmpty && c['approved'] != true) {
    return KhoVoidRequest(reason: c.strOr('reason', ''), by: c.str('by'));
  }
  return null;
}
