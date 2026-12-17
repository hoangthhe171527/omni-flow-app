import 'package:flutter/foundation.dart';

import '../../../core/utils/json.dart';
import 'nk_format.dart';

/// Một lần trả của một khoản (Bản Chính đợt 5, `pays[]` của khoản chi lô,
/// cược vỏ, khoản chia nhiều lô): một khoản trả được từ nhiều tài khoản.
/// [id] giữ lần trả đã lưu để API không tạo dòng Sổ quỹ mới.
@immutable
class NkPaySrc {
  const NkPaySrc({this.id, this.accountId, this.amount = 0});

  factory NkPaySrc.fromJson(Map<String, dynamic> j) => NkPaySrc(
    id: j.str('id'),
    accountId: j.str('account_id'),
    amount: j.dbl('amount')?.round() ?? 0,
  );

  final String? id;
  final String? accountId;
  final int amount;

  NkPaySrc copyWith({String? Function()? accountId, int? amount}) => NkPaySrc(
    id: id,
    accountId: accountId == null ? this.accountId : accountId(),
    amount: amount ?? this.amount,
  );
}

/// Tối đa lần trả của một khoản (`LotPays::MAX` ở API).
const nkPaySourcesMax = 10;

int nkPaySourcesSum(List<NkPaySrc> rows) =>
    rows.fold(0, (a, r) => a + (r.amount > 0 ? r.amount : 0));

/// Lỗi của khối nhiều tài khoản (null = gửi được). Một dòng: số tiền là cả
/// khoản, không cần kiểm.
String? nkPaySourcesProblem(List<NkPaySrc> rows, int total) {
  if (rows.length <= 1) return null;
  final used = rows.where((r) => r.amount > 0).toList();
  if (used.isEmpty) return 'Nhập số tiền trả.';
  if (used.any((r) => (r.accountId ?? '').isEmpty)) {
    return 'Chọn tài khoản cho từng dòng tiền trả.';
  }
  if (nkPaySourcesSum(rows) != total) {
    return 'Tổng các tài khoản phải bằng ${NkFormat.vnd(total)}.';
  }
  return null;
}

/// `pays[]` gửi API (web `paySourcesBody`): bỏ dòng 0 ₫, cùng ngày trả.
List<Map<String, Object?>> nkPaySourcesList(
  List<NkPaySrc> rows,
  String? paidOn,
) => [
  for (final r in rows)
    if (r.amount > 0)
      {
        'id': ?r.id,
        'account_id': r.accountId,
        'amount': r.amount,
        'paid_on': ?paidOn,
      },
];

/// Trường gửi API: nhiều dòng → `pays` (bỏ dòng 0 ₫,
/// cùng ngày trả) + `account_id` dòng đầu; một dòng mà khoản đã lưu từng có
/// nhiều lần trả → một `pays` giữ id lần đầu; còn lại không gửi `pays`.
Map<String, Object?> nkPaySourcesFields({
  required List<NkPaySrc> rows,
  required int total,
  required String? paidOn,
  int prevCount = 0,
}) {
  if (rows.length > 1) {
    return {
      'account_id': rows.first.accountId,
      'pays': nkPaySourcesList(rows, paidOn),
    };
  }
  if (rows.length == 1 && prevCount > 1) {
    return {
      'pays': nkPaySourcesList([rows.single.copyWith(amount: total)], paidOn),
    };
  }
  return const {};
}
