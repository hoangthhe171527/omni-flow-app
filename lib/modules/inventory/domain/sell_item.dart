/// Một món bán được (cây trong kho, hàng mới, hàng của lô chưa về) và giá cho
/// khách đang chọn. Hàm thuần, cùng công thức với web `kho/domain/sell-item.ts`.
library;

import 'package:flutter/foundation.dart';

import '../../../core/domain/industry_vocabulary.dart';
import 'kho_models.dart';
import 'order_draft.dart';
import 'sell_money.dart';

/// Khách đang chọn ở giỏ: bảng giá, chiết khấu, có phải đại lý không.
@immutable
class Buyer {
  const Buyer({
    this.level = DraftPrice.retail,
    this.dealer = false,
    this.discountPct = 0,
  });

  factory Buyer.ofDraft(OrderDraft? server, DraftFields fields) => Buyer(
    level: switch (fields.priceMode) {
      DraftPrice.wholesale => DraftPrice.wholesale,
      DraftPrice.retail => DraftPrice.retail,
      _ => server?.priceLevel ?? DraftPrice.retail,
    },
    dealer: server?.customer?.isDealer ?? false,
    discountPct: server?.customer?.discountPct ?? 0,
  );

  static const anyone = Buyer();

  final DraftPrice level;
  final bool dealer;
  final double discountPct;
}

@immutable
class SellItem {
  const SellItem({
    required this.id,
    required this.kind,
    required this.name,
    this.serial,
    this.ws,
    this.rt,
    this.retailOnly = false,
    this.available,
    this.retailQty = 0,
    this.taken = false,
    this.lot,
    this.category,
    this.refurbTpl,
    this.note,
    this.specs = '',
    required DraftLine Function(int qty) line,
  }) : _line = line;

  factory SellItem.unit(KhoUnit u, {KhoMeta? meta}) => SellItem(
    id: u.id,
    kind: DraftKind.unit,
    name: u.name.isEmpty ? u.serial : u.name,
    serial: u.serial.isEmpty ? null : u.serial,
    ws: u.ws?.round(),
    rt: u.rt?.round(),
    retailOnly: u.retailOnly,
    taken: !u.sellable,
    category: meta?.kindName(u.kindId),
    refurbTpl: u.refurbTpl,
    note: u.work == KhoWork.none ? null : u.work.label,
    specs:
        meta?.attrLine(u.kindId, KhoAttrOn.unit, KhoAttrPlace.order, u.attr) ??
        '',
    line: (_) => DraftLine.unit(u.id),
  );

  factory SellItem.goods(KhoItem i, {KhoMeta? meta}) => SellItem(
    id: i.id,
    kind: DraftKind.item,
    name: [i.brand, i.model, i.color].where((s) => s.isNotEmpty).join(' '),
    ws: i.ws?.round(),
    rt: i.rt?.round(),
    available: i.available,
    retailQty: i.retailQty,
    taken: i.available <= 0,
    // Màu đã nằm trong tên.
    specs:
        meta?.attrLine(
          i.kindId,
          KhoAttrOn.item,
          KhoAttrPlace.order,
          i.attr,
          skip: const {'color'},
        ) ??
        '',
    line: (qty) => DraftLine.item(i.id, qty: qty),
  );

  final String id;
  final DraftKind kind;
  final String name;
  final String? serial;
  final int? ws;
  final int? rt;

  /// Cây chỉ bán lẻ (đại lý không mua). Hàng mới: xem [retailQty].
  final bool retailOnly;

  /// Số còn bán của món có số lượng; null = mỗi dòng một cây.
  final int? available;

  /// Phần dành bán lẻ trong [available].
  final int retailQty;

  /// Đã có khách khác giữ hoặc không còn bán.
  final bool taken;
  final DraftLot? lot;
  final String? category;
  final String? refurbTpl;

  /// Tình trạng tân trang của cây.
  final String? note;

  /// Thuộc tính hiện ở Dòng đơn: "Đen · 121 cm".
  final String specs;
  final DraftLine Function(int qty) _line;

  bool get hasQty => available != null;

  /// Giá gợi ý, cùng công thức máy chủ (`PriceTier::pick`): giá sỉ trừ chiết
  /// khấu đại lý, tròn 1.000 đ.
  int? priceFor(Buyer b) => sellPrice(ws, rt, b);

  /// Số bán được cho khách này; null = món một cây.
  int? roomFor(Buyer b) {
    final n = available;
    if (n == null) return null;
    final left = n - (b.dealer ? retailQty : 0);
    return left < 0 ? 0 : left;
  }

  /// Còn hàng nhưng khách là đại lý mà món chỉ bán lẻ.
  bool retailLocked(Buyer b) =>
      b.dealer && !taken && (retailOnly || roomFor(b) == 0);

  bool sellableTo(Buyer b) => !taken && !retailLocked(b);

  DraftPick pick(Buyer b, {int qty = 1}) => (
    line: _line(qty),
    hint: DraftLineInfo(
      kind: kind,
      label: name,
      serial: serial,
      lot: lot,
      suggestedPrice: priceFor(b),
      available: roomFor(b),
      category: category,
      refurbTpl: refurbTpl,
      wholesale: ws,
      retail: rt,
    ),
  );
}

int? sellPrice(int? ws, int? rt, Buyer b) {
  if (b.level != DraftPrice.wholesale || ws == null) return rt;
  return b.dealer && b.discountPct > 0
      ? (ws * (100 - b.discountPct) / 100000).round() * 1000
      : ws;
}

/// Món vào quy trình checklist thì mới hỏi yêu cầu xưởng (như web
/// `isChecklistUnit`): mẫu trỏ tới quy trình đó; mẫu lạ chỉ gói piano đoán
/// theo tên loại.
bool asksWorkRequest(DraftLine line, DraftLineInfo info) =>
    !line.hasQty &&
    Vocab.catalogs.checklistRequests.isNotEmpty &&
    isChecklistUnit(info.refurbTpl, info.category);

/// Đơn đang soạn → `POST /quotes`. Chỉ món còn bán. Báo giá ghi đơn giá chưa
/// VAT, nên "Giá đã gồm VAT 8%" tách VAT thành số tiền riêng, tổng khách trả
/// không đổi.
Map<String, Object?> quoteFromDraft(OrderDraft d) {
  final f = d.fields;
  final incl = f.vat == DraftVat.incl;
  int net(int price) => incl ? SellMoney.netOfGross(price) : price;
  final rows = [
    for (final l in f.lines)
      if (d.infos[l.key] case final i? when i.ok) (line: l, info: i),
  ];
  final vat = rows.fold(
    0,
    (sum, r) => sum + (r.info.price - net(r.info.price)) * r.line.count,
  );
  return {
    'customer_id': f.customerId,
    'sales_opportunity_id': ?f.opportunityId,
    'title': [
      ?rows.firstOrNull?.info.label,
      if (rows.length > 1) '+${rows.length - 1}',
    ].join(' '),
    'line_items': [
      for (final r in rows)
        {
          'item_ref': _refOf(r.line),
          'name': r.info.label,
          'serial': r.info.serial,
          'qty': r.line.count,
          'unit_price': net(r.info.price),
        },
    ],
    'price_mode': (f.priceMode ?? d.priceLevel).name,
    'vat_mode': incl ? DraftVat.custom.wire : f.vat.wire,
    if (incl) 'vat_amount': vat,
    if (f.vat == DraftVat.custom) 'vat_amount': f.vatAmount ?? 0,
    'note': ?f.note,
  };
}

/// Dòng báo giá của một món vừa chọn, giá như đang hiện ở sheet chọn.
Map<String, Object?> quoteLineOf(DraftPick p) => {
  'item_ref': _refOf(p.line),
  'name': p.hint.label,
  'serial': ?p.hint.serial,
  'qty': p.line.count,
  'unit_price': p.hint.suggestedPrice ?? 0,
};

Map<String, String?> _refOf(DraftLine l) {
  if (l.unitId != null) return {'kind': 'unit', 'id': l.unitId};
  if (l.iid != null) return {'kind': 'lot', 'id': '${l.lotId}:${l.iid}'};
  if (l.nid != null) return {'kind': 'lot_item', 'id': '${l.lotId}:${l.nid}'};
  if (l.itemId != null) return {'kind': 'sku', 'id': l.itemId};
  return {'kind': 'free', 'id': null};
}

/// Thân `POST /orders/from-units` khi thêm hàng vào đơn đang mở.
Map<String, Object?> appendOrderBody({
  required String customerId,
  required String orderId,
  required List<DraftLine> lines,
}) {
  final units = [
    for (final l in lines)
      if (l.unitId != null) l,
  ];
  final items = [
    for (final l in lines)
      if (l.itemId != null) l,
  ];
  final lots = [
    for (final l in lines)
      if (l.lotId != null) l,
  ];
  return {
    'customer_id': customerId,
    'order_id': orderId,
    if (units.isNotEmpty) ...{
      'unit_ids': [for (final u in units) u.unitId],
      'prices': {for (final u in units) u.unitId: ?u.unitPrice},
    },
    if (items.isNotEmpty)
      'items': [
        for (final i in items)
          {'product_id': i.itemId, 'qty': i.count, 'price': ?i.unitPrice},
      ],
    if (lots.isNotEmpty)
      'lot_lines': [
        for (final l in lots)
          {
            'lot_id': l.lotId,
            'iid': ?l.iid,
            'nid': ?l.nid,
            if (l.nid != null) 'qty': l.count,
            'unit_price': ?l.unitPrice,
          },
      ],
  };
}
