import 'package:flutter/material.dart';

import '../../../../core/domain/industry_vocabulary.dart';
import '../../../../security/session/sales_policy.dart';
import '../../application/order_draft_sync.dart';
import '../widgets/kho_ui.dart';

/// Chữ và luật hiển thị chung của màn Tạo đơn, cùng câu với web.
abstract final class DraftUi {
  static String tier(String? priceTier) => switch (priceTier) {
    'dealer' => 'Đại lý',
    'ctv' => 'GV-CTV',
    _ => 'Khách lẻ',
  };

  static String discount(double pct) =>
      'Chiết khấu ${pct == pct.roundToDouble() ? pct.toInt() : '$pct'.replaceAll('.', ',')}%';

  static String? state(DraftLineInfo i) => switch (i.state) {
    DraftLineState.ok => null,
    DraftLineState.held => 'Đã có đơn khác giữ',
    DraftLineState.sold => 'Đã bán',
    DraftLineState.short => 'Chỉ còn ${i.available ?? 0}',
    DraftLineState.retailOnly => 'Chỉ bán lẻ, không bán cho đại lý',
    DraftLineState.lotClosed => 'Lô không còn mở bán',
  };

  static String group(DraftLot? lot) =>
      lot == null ? 'Hàng có sẵn' : 'Lô ${lot.code}';

  static String count(int n) => '$n món';

  static String request(String key) =>
      Vocab.catalogs.workRequestLabel(key) ??
      IndustryCatalogs.piano.workRequestLabel(key) ??
      key;

  /// "Tạo đơn" · "Tạo 2 đơn" · "Gửi duyệt" · "Gửi duyệt 2 đơn".
  static String placeLabel(int orders, {required bool approve}) =>
      switch ((approve, orders > 1)) {
        (true, false) => 'Tạo đơn',
        (true, true) => 'Tạo $orders đơn',
        (false, false) => 'Gửi duyệt',
        (false, true) => 'Gửi duyệt $orders đơn',
      };

  /// Câu cảnh báo ở sheet xem lại.
  static List<String> warnings(OrderDraft d) => [
    for (final l in d.fields.lines)
      if (d.infos[l.key] case final i? when i.belowFloor)
        [
          '${i.label} bán ${KhoUi.vnd(i.price)}, dưới giá sàn',
          if (i.floorPrice != null) KhoUi.vnd(i.floorPrice),
        ].join(' '),
    if (d.wrongTier) wrongTier(d),
    if (d.overCredit > 0)
      'Nợ sau đơn ${KhoUi.vnd(d.creditAfter)}, vượt hạn mức '
          '${KhoUi.vnd(d.creditLimit)}',
  ];

  static String wrongTier(OrderDraft d) =>
      '${tier(d.customer?.priceTier)} đang dùng giá '
      '${d.priceLevel == DraftPrice.wholesale ? 'sỉ' : 'lẻ'}';
}

/// Ngày giữ hàng của đơn chưa cọc: người bán chọn, không thì theo cài đặt của
/// công ty. Có cọc, công ty không giới hạn, hoặc đơn chỉ có dòng khác → không
/// cần ngày.
({bool shown, DateTime? value}) holdOf(
  SalesPolicy policy,
  DraftFields f,
  DateTime today,
) {
  final shown =
      f.lines.any((l) => l.isStock) &&
      !policy.unlimited &&
      (f.deposit?.amount ?? 0) <= 0;
  final chosen = DateTime.tryParse(f.holdUntil ?? '');
  return (
    shown: shown,
    value: chosen == null
        ? policy.defaultHoldUntil(today)
        : policy.clampHold(chosen, today),
  );
}

/// Điều còn thiếu để tạo đơn; null = tạo được.
String? draftBlock(OrderDraftState s, {required bool holdMissing}) {
  final f = s.fields;
  if (f.customerId == null) return 'Chọn khách trước.';
  if (f.lines.isEmpty) return 'Thêm ít nhất một món.';
  if (s.rows.any((r) => !r.ok)) return 'Bỏ món không bán được rồi tạo đơn.';
  for (final r in s.rows) {
    if (r.info.kind != DraftKind.free && r.price <= 0) {
      return 'Nhập giá bán cho ${r.label}.';
    }
  }
  if (f.vat == DraftVat.custom && f.vatAmount == null) return 'Nhập tiền VAT.';
  if (s.server?.totals.depositOver ?? false) return 'Cọc lớn hơn tổng đơn.';
  if (holdMissing) return 'Chọn ngày giữ hàng.';
  if (s.server?.placing ?? false) {
    return 'Đơn này đang được tạo ở máy khác.';
  }
  return null;
}

/// Chữ phụ nhiều mẩu màu khác nhau, mỗi mẩu một dòng.
Widget draftSubtitle(List<(String, Color?)> lines) => Text.rich(
  TextSpan(
    children: [
      for (final (i, (text, color)) in lines.indexed)
        TextSpan(
          text: i == 0 ? text : '\n$text',
          style: color == null ? null : TextStyle(color: color),
        ),
    ],
  ),
);
