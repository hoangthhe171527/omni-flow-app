import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/opportunities_api.dart';

/// Năm mã gốc của danh mục `CRM_LOST_REASON` (như web `LOST_REASON_CODES`):
/// dùng khi công ty chưa có danh mục riêng hoặc tải lỗi.
const lostReasonDefaults = [
  (code: 'price', name: 'Giá cao'),
  (code: 'competitor', name: 'Mua nơi khác'),
  (code: 'no_need', name: 'Chưa có nhu cầu'),
  (code: 'unreachable', name: 'Không liên lạc được'),
  (code: 'other', name: 'Khác'),
];

/// Lý do khách không mua của công ty đang mở; rỗng / lỗi → [lostReasonDefaults].
final lostReasonsProvider =
    FutureProvider.autoDispose<List<({String code, String name})>>((ref) async {
      try {
        final list = await ref.watch(opportunitiesApiProvider).lostReasons();
        return list.isEmpty ? lostReasonDefaults : list;
      } on Object {
        return lostReasonDefaults;
      }
    });
