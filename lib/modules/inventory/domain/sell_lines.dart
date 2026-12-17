/// Dòng hàng của tấm Bán / Đặt trước → dòng gửi máy chủ (Bản Chính đợt 2).
/// Tạo đơn (`POST /orders` `lines[]`), thêm vào đơn đang mở và lưu báo giá
/// (`POST /quotes` `line_items[]`) cùng đọc MỘT danh sách nên không lệch giá,
/// thứ tự hay món. Cùng cách làm với web `kho/domain/sell-lines.ts`.
library;

import 'package:flutter/foundation.dart';

/// Một dòng đã chốt số lượng, đơn giá (chưa VAT). [key] = dòng trên tấm, để
/// gắn lỗi 422 về đúng dòng.
@immutable
sealed class SellLine {
  const SellLine({
    required this.key,
    required this.name,
    required this.unitPrice,
    this.qty = 1,
  });

  final String key;
  final String name;
  final int qty;

  /// null = chưa có giá: máy chủ lấy theo bảng giá của đơn.
  final int? unitPrice;

  Map<String, Object?> get _goods;

  /// Dòng của `POST /orders`.
  Map<String, Object?> toPlace() => {..._goods, 'unit_price': ?unitPrice};

  ({String kind, String? id}) get _ref;

  /// Dòng của `POST /quotes`: `item_ref` giữ đúng món để chuyển đơn lấy lại
  /// cây / mã hàng đó.
  Map<String, Object?> toQuote() => {
    'item_ref': {'kind': _ref.kind, 'id': _ref.id},
    'name': name,
    'qty': qty,
    'unit_price': unitPrice ?? 0,
  };
}

/// Một cây trong kho.
final class SellUnitLine extends SellLine {
  const SellUnitLine({
    required super.key,
    required super.name,
    required super.unitPrice,
    required this.unitId,
    this.serial,
    this.intact = false,
  });

  final String unitId;
  final String? serial;

  /// Nguyên kiện: giao ngay, không vào xưởng (API đòi `kho.write`).
  final bool intact;

  @override
  Map<String, Object?> get _goods => {
    'unit_id': unitId,
    if (intact) 'intact': true,
  };

  @override
  ({String kind, String? id}) get _ref => (kind: 'unit', id: unitId);

  @override
  Map<String, Object?> toQuote() => {...super.toQuote(), 'serial': ?serial};
}

/// Hàng mới theo mã (`/kho/items`), có số lượng.
final class SellItemLine extends SellLine {
  const SellItemLine({
    required super.key,
    required super.name,
    required super.unitPrice,
    required super.qty,
    required this.itemId,
  });

  final String itemId;

  @override
  Map<String, Object?> get _goods => {'item_id': itemId, 'qty': qty};

  @override
  ({String kind, String? id}) get _ref => (kind: 'sku', id: itemId);
}

/// Một cây của lô chưa về ([iid]).
final class SellLotUnitLine extends SellLine {
  const SellLotUnitLine({
    required super.key,
    required super.name,
    required super.unitPrice,
    required this.lotId,
    required this.iid,
  });

  final String lotId;
  final String iid;

  @override
  Map<String, Object?> get _goods => {'lot_id': lotId, 'iid': iid};

  @override
  ({String kind, String? id}) get _ref => (kind: 'lot', id: '$lotId:$iid');
}

/// Hàng mới của lô chưa về ([nid]), có số lượng.
final class SellLotItemLine extends SellLine {
  const SellLotItemLine({
    required super.key,
    required super.name,
    required super.unitPrice,
    required super.qty,
    required this.lotId,
    required this.nid,
  });

  final String lotId;
  final String nid;

  @override
  Map<String, Object?> get _goods => {'lot_id': lotId, 'nid': nid, 'qty': qty};

  @override
  ({String kind, String? id}) get _ref => (kind: 'lot_item', id: '$lotId:$nid');
}

/// Dòng khác (phí, phụ kiện gõ tay), không chạm kho.
final class SellFreeLine extends SellLine {
  const SellFreeLine({
    required super.key,
    required super.name,
    required super.unitPrice,
    required super.qty,
    this.unitCost,
  });

  final int? unitCost;

  @override
  Map<String, Object?> get _goods => {
    'name': name,
    'qty': qty,
    'unit_cost': ?unitCost,
  };

  @override
  ({String kind, String? id}) get _ref => (kind: 'free', id: null);
}

/// Số đơn máy chủ sẽ tạo: mỗi lô một đơn, hàng có sẵn một đơn; dòng khác đi
/// theo đơn đầu.
int sellOrderCount(Iterable<SellLine> lines) {
  final groups = <String>{
    for (final l in lines)
      ?switch (l) {
        SellLotUnitLine(:final lotId) || SellLotItemLine(:final lotId) => lotId,
        SellFreeLine() => null,
        _ => '',
      },
  };
  return groups.isEmpty ? 1 : groups.length;
}

/// Phần tiền và ghi chú chung của đơn và báo giá.
@immutable
class SellTerms {
  const SellTerms({
    required this.wholesale,
    this.vatMode,
    this.vatAmount,
    this.note = '',
  });

  /// Bảng giá đang bán: sỉ hay lẻ (`price_mode`).
  final bool wholesale;

  /// `8` = 8% tiền hàng (server tính) · `custom` = [vatAmount]; null = không
  /// xuất hóa đơn.
  final String? vatMode;
  final int? vatAmount;
  final String note;

  Map<String, Object?> toJson() => {
    'price_mode': wholesale ? 'wholesale' : 'retail',
    'vat_mode': ?vatMode,
    if (vatMode == 'custom') 'vat_amount': vatAmount ?? 0,
    if (note.trim().isNotEmpty) 'note': note.trim(),
  };
}

/// Thân `POST /orders`: một cửa tạo đơn cho mọi loại hàng.
@immutable
class PlaceOrderDraft {
  const PlaceOrderDraft({
    required this.customerId,
    required this.lines,
    required this.terms,
    this.paid = 0,
    this.paidAt,
    this.method,
    this.accountId,
    this.deliverOn,
    this.holdUntil,
  });

  final String customerId;
  final List<SellLine> lines;
  final SellTerms terms;

  /// Cọc nhận ngay: thành đợt thu đầu của đơn.
  final int paid;
  final String? paidAt;
  final String? method;
  final String? accountId;
  final String? deliverOn;

  /// Giữ hàng đến (câu 37): chỉ gửi khi chưa cọc.
  final String? holdUntil;

  Map<String, Object?> toJson() => {
    'customer_id': customerId,
    'lines': [for (final l in lines) l.toPlace()],
    ...terms.toJson(),
    if (paid > 0) ...{
      'paid': paid,
      'paid_at': ?paidAt,
      'method': ?method,
      'account_id': ?accountId,
    },
    'deliver_on': ?deliverOn,
    'hold_until': ?holdUntil,
  };
}

/// Thân `POST /orders/from-units` khi thêm hàng vào đơn đang mở ([orderId]).
@immutable
class AppendOrderDraft {
  const AppendOrderDraft({
    required this.customerId,
    required this.orderId,
    required this.lines,
  });

  final String customerId;
  final String orderId;
  final List<SellLine> lines;

  Map<String, Object?> toJson() {
    final units = lines.whereType<SellUnitLine>().toList();
    final items = lines.whereType<SellItemLine>().toList();
    final lots = [
      for (final l in lines)
        if (l is SellLotUnitLine || l is SellLotItemLine) l.toPlace(),
    ];
    final free = lines.whereType<SellFreeLine>().toList();
    return {
      'customer_id': customerId,
      'order_id': orderId,
      if (units.isNotEmpty) ...{
        'unit_ids': [for (final u in units) u.unitId],
        'prices': {for (final u in units) u.unitId: ?u.unitPrice},
        if (units.any((u) => u.intact))
          'intact_units': [
            for (final u in units)
              if (u.intact) u.unitId,
          ],
      },
      if (items.isNotEmpty)
        'items': [
          for (final i in items)
            {'product_id': i.itemId, 'qty': i.qty, 'price': ?i.unitPrice},
        ],
      if (lots.isNotEmpty) 'lot_lines': lots,
      if (free.isNotEmpty) 'free_lines': [for (final f in free) f.toPlace()],
    };
  }

  /// Khoá lỗi 422 (`unit_ids.N`, `items.N.*`, `lot_lines.N.*`,
  /// `free_lines.N.*`) → dòng của tấm.
  Map<String, List<SellLine>> get groups => {
    'unit_ids': lines.whereType<SellUnitLine>().toList(),
    'items': lines.whereType<SellItemLine>().toList(),
    'lot_lines': [
      for (final l in lines)
        if (l is SellLotUnitLine || l is SellLotItemLine) l,
    ],
    'free_lines': lines.whereType<SellFreeLine>().toList(),
  };
}

/// Thân `POST /quotes`: số do máy chủ cấp, tổng tiền máy chủ tính.
@immutable
class QuoteDraft {
  const QuoteDraft({
    required this.customerId,
    required this.title,
    required this.lines,
    required this.terms,
  });

  final String customerId;
  final String title;
  final List<SellLine> lines;
  final SellTerms terms;

  Map<String, Object?> toJson() => {
    'customer_id': customerId,
    'title': title,
    'line_items': [for (final l in lines) l.toQuote()],
    ...terms.toJson(),
    'metadata': {'source': 'sell_sheet'},
  };
}
