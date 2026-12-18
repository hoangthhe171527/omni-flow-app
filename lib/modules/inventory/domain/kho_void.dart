import 'package:flutter/foundation.dart';

import '../../../core/utils/json.dart';

/// Yêu cầu huỷ phiếu đang chờ duyệt (Bản Chính 5B-2).
@immutable
class KhoVoidRequest {
  const KhoVoidRequest({this.reason = '', this.by});

  final String reason;
  final String? by;
}

/// Yêu cầu huỷ đang chờ của một phiếu kho: `void_request.status = pending`.
/// Không có → null. `meta.cancel_request` kiểu cũ không còn yêu cầu nào đang
/// chờ (Bản Chính đợt 7B); API chỉ còn ghi bản sao cho app bản cũ.
KhoVoidRequest? khoVoidPending(Map<String, dynamic> j) {
  final v = j.child('void_request');
  if (v.str('status') != 'pending') return null;
  return KhoVoidRequest(reason: v.strOr('reason', ''), by: v.str('by'));
}
