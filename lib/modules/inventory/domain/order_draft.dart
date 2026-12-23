/// Đơn đang soạn (Bản Chính đợt 4): mỗi người một giỏ, web và app dùng chung,
/// nằm ở máy chủ và không giữ hàng. Mọi số tiền, tình trạng món, tách đơn và
/// cảnh báo do máy chủ tính; tệp này chỉ có hình dữ liệu và thao tác trên giỏ.
/// Cùng cách làm với web `orders/domain/order-draft.ts`.
library;

import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../../core/domain/item_specs.dart';
import '../../../core/utils/json.dart';

/// Chế độ VAT của đơn đang soạn (Wave 1–5 dynamic `vat_mode`: `none`, `0|5|8|10|12|15|20`,
/// `incl`, `incl:<rate>`, `custom`). Giữ nguyên `wire` lạ từ Web để không mất VAT khi mở giỏ chung.
@immutable
final class DraftVat {
  const DraftVat._(this.wire, this.label);

  static const none = DraftVat._('none', 'Không xuất');
  static const plus8 = DraftVat._('8', 'Cộng VAT 8%');
  static const incl = DraftVat._('incl', 'Giá đã gồm VAT 8%');
  static const custom = DraftVat._('custom', 'Tự nhập');

  /// Bộ mặc định tương thích ngược khi chưa có `salesPolicy.vatRates`.
  static const values = <DraftVat>[none, plus8, incl, custom];

  final String wire;
  final String label;

  bool get isIncl => wire == 'incl' || wire.startsWith('incl:');

  bool get isNone => wire == 'none';

  bool get isCustom => wire == 'custom';

  /// Tỉ lệ % của chế độ đã gồm VAT (`incl` = 8, `incl:10` = 10); null nếu không phải `incl`.
  double? get inclRatePct {
    if (wire == 'incl') return 8;
    if (wire.startsWith('incl:')) return double.tryParse(wire.substring(5));
    return null;
  }

  /// Tạo lựa chọn cộng VAT theo % (`0`, `5`, `8`, `10`…).
  static DraftVat rate(num pct) {
    final w = pct == pct.roundToDouble() ? '${pct.round()}' : '$pct';
    if (w == '8') return plus8;
    return DraftVat._(w, 'Cộng VAT $w%');
  }

  /// Tạo lựa chọn giá đã gồm VAT theo % (`incl` / `incl:10`).
  static DraftVat inclRate(num? pct) {
    if (pct == null || pct == 8) return incl;
    final w = pct == pct.roundToDouble() ? '${pct.round()}' : '$pct';
    return DraftVat._('incl:$w', 'Giá đã gồm VAT $w%');
  }

  /// Danh sách lựa chọn theo `vat_rates` của công ty (Wave 1–5); trống thì giữ bộ mặc định.
  static List<DraftVat> optionsFor(List<num>? rates, {DraftVat? current}) {
    final list = <DraftVat>[
      none,
      if (rates != null && rates.isNotEmpty)
        for (final r in rates) rate(r)
      else
        plus8,
      incl,
      custom,
    ];
    if (current != null && !list.contains(current)) {
      list.insert(list.length - 1, current);
    }
    return list;
  }

  static DraftVat parse(Object? raw) {
    final s = raw?.toString().trim() ?? '';
    if (s.isEmpty || s == 'none') return none;
    if (s == '8') return plus8;
    if (s == 'incl') return incl;
    if (s == 'custom') return custom;
    if (s.startsWith('incl:')) {
      final r = s.substring(5).trim();
      return r.isEmpty ? incl : DraftVat._('incl:$r', 'Giá đã gồm VAT $r%');
    }
    final numRate = double.tryParse(s);
    if (numRate != null && numRate >= 0 && numRate <= 100) {
      return DraftVat._(s, 'Cộng VAT $s%');
    }
    // Giữ nguyên wire chưa biết thay vì âm thầm xoá về `none`.
    return DraftVat._(s, 'VAT ($s)');
  }

  @override
  bool operator ==(Object other) => other is DraftVat && other.wire == wire;

  @override
  int get hashCode => wire.hashCode;

  @override
  String toString() => 'DraftVat($wire)';
}

/// Bảng giá của đơn (`price_mode`); [custom] là báo giá có giá gõ tay.
enum DraftPrice {
  wholesale('Giá sỉ'),
  retail('Giá lẻ'),
  custom('Giá tự nhập');

  const DraftPrice(this.label);
  final String label;

  static DraftPrice? parse(Object? raw) =>
      values.where((v) => v.name == raw).firstOrNull;
}

/// Tình trạng một món lúc máy chủ đọc giỏ.
enum DraftLineState {
  ok,
  held,
  sold,
  short,
  retailOnly,
  lotClosed;

  static DraftLineState parse(Object? raw) => switch (raw) {
    'held' => held,
    'sold' => sold,
    'short' => short,
    'retail_only' => retailOnly,
    'lot_closed' => lotClosed,
    _ => ok,
  };
}

enum DraftKind {
  unit,
  item,
  lot,
  free;

  static DraftKind parse(Object? raw) => switch (raw) {
    'unit' => unit,
    'item' => item,
    'lot' => lot,
    _ => free,
  };
}

@immutable
class DraftLot {
  const DraftLot({required this.id, required this.code, this.eta});

  static DraftLot? maybe(Object? raw) {
    if (raw is! Map) return null;
    final j = raw.cast<String, dynamic>();
    final id = j.str('id');
    return id == null
        ? null
        : DraftLot(id: id, code: j.strOr('code', ''), eta: j.str('eta'));
  }

  final String id;
  final String code;

  /// Y-m-d.
  final String? eta;
}

/// Món gửi máy chủ: đúng một trong cây, hàng mới theo mã, cây hoặc hàng của lô
/// chưa về; không có thì là dòng khác ([name]).
@immutable
class DraftLine {
  const DraftLine({
    required this.key,
    this.unitId,
    this.itemId,
    this.lotId,
    this.iid,
    this.nid,
    this.name,
    this.qty,
    this.unitPrice,
    this.unitCost,
    this.intact = false,
    this.request,
    this.warrantyMonths,
  });

  /// Dòng mới: [key] sinh tại máy.
  factory DraftLine.unit(String unitId) =>
      DraftLine(key: _newKey(), unitId: unitId);
  factory DraftLine.item(String itemId, {int qty = 1}) =>
      DraftLine(key: _newKey(), itemId: itemId, qty: qty);
  factory DraftLine.lotUnit(String lotId, String iid) =>
      DraftLine(key: _newKey(), lotId: lotId, iid: iid);
  factory DraftLine.lotItem(String lotId, String nid, {int qty = 1}) =>
      DraftLine(key: _newKey(), lotId: lotId, nid: nid, qty: qty);
  factory DraftLine.free({
    required String name,
    required int qty,
    required int unitPrice,
    int? unitCost,
  }) => DraftLine(
    key: _newKey(),
    name: name,
    qty: qty,
    unitPrice: unitPrice,
    unitCost: unitCost,
  );

  factory DraftLine.fromJson(Map<String, dynamic> j) => DraftLine(
    key: j.strOr('key', ''),
    unitId: j.str('unit_id'),
    itemId: j.str('item_id'),
    lotId: j.str('lot_id'),
    iid: j.str('iid'),
    nid: j.str('nid'),
    name: j.str('name'),
    qty: j['qty'] == null ? null : j.intOr('qty', 1),
    unitPrice: j.dbl('unit_price')?.round(),
    unitCost: j.dbl('unit_cost')?.round(),
    intact: j.flag('intact'),
    request: j.str('ep_request'),
    warrantyMonths: j['warranty_months'] is num
        ? (j['warranty_months'] as num).toInt()
        : null,
  );

  final String key;
  final String? unitId;
  final String? itemId;
  final String? lotId;
  final String? iid;
  final String? nid;
  final String? name;
  final int? qty;

  /// null = lấy giá gợi ý theo bảng giá đang chọn.
  final int? unitPrice;
  final int? unitCost;

  /// Nguyên kiện: giao ngay, không vào xưởng.
  final bool intact;

  /// Yêu cầu xưởng (`ep_request`).
  final String? request;

  /// Bảo hành riêng cho dòng đơn (`warranty_mode = per_order_line`).
  final int? warrantyMonths;

  int get count => qty ?? 1;

  /// Món của kho hoặc của lô (không phải dòng khác).
  bool get isStock => unitId != null || itemId != null || lotId != null;

  /// Món có số lượng (hàng mới, hàng mới của lô, dòng khác).
  bool get hasQty => unitId == null && iid == null;

  /// Món, không phụ thuộc [key]: dòng do web hay báo giá thêm có key khác.
  String get source {
    if (unitId != null) return 'u:$unitId';
    if (lotId != null && iid != null) return 'l:$lotId:$iid';
    if (lotId != null && nid != null) return 'n:$lotId:$nid';
    if (itemId != null) return 'i:$itemId';
    return 'f:$key';
  }

  DraftLine copyWith({
    String? unitId,
    String? name,
    int? qty,
    int? Function()? unitPrice,
    int? Function()? unitCost,
    bool? intact,
    String? Function()? request,
    int? Function()? warrantyMonths,
  }) => DraftLine(
    key: key,
    unitId: unitId ?? this.unitId,
    itemId: itemId,
    lotId: lotId,
    iid: iid,
    nid: nid,
    name: name ?? this.name,
    qty: qty ?? this.qty,
    unitPrice: unitPrice == null ? this.unitPrice : unitPrice(),
    unitCost: unitCost == null ? this.unitCost : unitCost(),
    intact: intact ?? this.intact,
    request: request == null ? this.request : request(),
    warrantyMonths: warrantyMonths == null
        ? this.warrantyMonths
        : warrantyMonths(),
  );

  Map<String, Object?> toJson() => {
    'key': key,
    'unit_id': ?unitId,
    'item_id': ?itemId,
    'lot_id': ?lotId,
    'iid': ?iid,
    'nid': ?nid,
    'name': ?name,
    'qty': ?qty,
    'unit_price': ?unitPrice,
    'unit_cost': ?unitCost,
    if (intact) 'intact': true,
    'ep_request': ?request,
    'warranty_months': ?warrantyMonths,
  };

  static final _random = Random();
  static String _newKey() =>
      List.generate(12, (_) => _random.nextInt(16).toRadixString(16)).join();
}

@immutable
class DraftDeposit {
  const DraftDeposit({
    required this.amount,
    this.accountId,
    this.paidOn,
    this.method,
  });

  static DraftDeposit? maybe(Object? raw) {
    if (raw is! Map) return null;
    final j = raw.cast<String, dynamic>();
    final amount = (j.dbl('amount') ?? 0).round();
    return amount <= 0
        ? null
        : DraftDeposit(
            amount: amount,
            accountId: j.str('account_id'),
            paidOn: j.str('paid_on'),
            method: j.str('method'),
          );
  }

  final int amount;
  final String? accountId;
  final String? paidOn;
  final String? method;

  DraftDeposit copyWith({int? amount, String? accountId, String? paidOn}) =>
      DraftDeposit(
        amount: amount ?? this.amount,
        accountId: accountId ?? this.accountId,
        paidOn: paidOn ?? this.paidOn,
        method: method,
      );

  Map<String, Object?> toJson() => {
    'amount': amount,
    'account_id': accountId,
    'paid_on': paidOn,
    'method': method ?? 'transfer',
  };
}

/// Phần người bán soạn — đúng thân `PUT /order-draft` (thêm `rev`).
@immutable
class DraftFields {
  const DraftFields({
    this.customerId,
    this.priceMode,
    this.vat = DraftVat.none,
    this.vatAmount,
    this.deliverOn,
    this.holdUntil,
    this.note,
    this.quoteId,
    this.opportunityId,
    this.deposit,
    this.lines = const [],
  });

  factory DraftFields.fromJson(Map<String, dynamic> j) => DraftFields(
    customerId: j.str('customer_id'),
    priceMode: DraftPrice.parse(j['price_mode']),
    vat: DraftVat.parse(j['vat_mode']),
    vatAmount: j.dbl('vat_amount')?.round(),
    deliverOn: j.str('deliver_on'),
    holdUntil: j.str('hold_until'),
    note: j.str('note'),
    quoteId: j.str('quote_id'),
    opportunityId: j.str('sales_opportunity_id'),
    deposit: DraftDeposit.maybe(j['deposit']),
    lines: [for (final l in j.mapList('lines')) DraftLine.fromJson(l)],
  );

  final String? customerId;

  /// null = theo loại khách.
  final DraftPrice? priceMode;
  final DraftVat vat;
  final int? vatAmount;
  final String? deliverOn;
  final String? holdUntil;
  final String? note;
  final String? quoteId;
  final String? opportunityId;
  final DraftDeposit? deposit;
  final List<DraftLine> lines;

  bool get isEmpty => lines.isEmpty && customerId == null;

  DraftFields copyWith({
    String? Function()? customerId,
    DraftPrice? Function()? priceMode,
    DraftVat? vat,
    int? Function()? vatAmount,
    String? Function()? deliverOn,
    String? Function()? holdUntil,
    String? Function()? note,
    String? Function()? quoteId,
    String? Function()? opportunityId,
    DraftDeposit? Function()? deposit,
    List<DraftLine>? lines,
  }) => DraftFields(
    customerId: customerId == null ? this.customerId : customerId(),
    priceMode: priceMode == null ? this.priceMode : priceMode(),
    vat: vat ?? this.vat,
    vatAmount: vatAmount == null ? this.vatAmount : vatAmount(),
    deliverOn: deliverOn == null ? this.deliverOn : deliverOn(),
    holdUntil: holdUntil == null ? this.holdUntil : holdUntil(),
    note: note == null ? this.note : note(),
    quoteId: quoteId == null ? this.quoteId : quoteId(),
    opportunityId: opportunityId == null ? this.opportunityId : opportunityId(),
    deposit: deposit == null ? this.deposit : deposit(),
    lines: lines ?? this.lines,
  );

  Map<String, Object?> toJson() => {
    'customer_id': customerId,
    'price_mode': priceMode?.name,
    'vat_mode': vat.wire,
    'vat_amount': vatAmount,
    'deliver_on': deliverOn,
    'hold_until': holdUntil,
    'note': note,
    'quote_id': quoteId,
    'sales_opportunity_id': opportunityId,
    'deposit': deposit?.toJson(),
    'lines': [for (final l in lines) l.toJson()],
  };

  /// Cùng nội dung thì không gửi.
  bool sameAs(DraftFields other) =>
      jsonEncode(toJson()) == jsonEncode(other.toJson());

  /// Các dòng của [after] mới thêm hoặc khác nội dung — nhãn "Vừa đổi".
  Set<String> changedKeys(DraftFields after) {
    final old = {for (final l in lines) l.key: jsonEncode(l.toJson())};
    return {
      for (final l in after.lines)
        if (old[l.key] != jsonEncode(l.toJson())) l.key,
    };
  }
}

// ---------------- thao tác ----------------

typedef DraftOp = DraftFields Function(DraftFields f);

abstract final class DraftOps {
  /// Thêm món; món đã có trong giỏ thì bỏ qua.
  static DraftOp add(List<DraftLine> lines) => (f) {
    final have = {for (final l in f.lines) l.source};
    final fresh = [
      for (final l in lines)
        if (have.add(l.source)) l,
    ];
    return fresh.isEmpty ? f : f.copyWith(lines: [...f.lines, ...fresh]);
  };

  static DraftOp patch(String key, DraftLine Function(DraftLine l) change) =>
      (f) => f.copyWith(
        lines: [for (final l in f.lines) l.key == key ? change(l) : l],
      );

  static DraftOp remove(Set<String> keys) =>
      (f) => f.copyWith(
        lines: [
          for (final l in f.lines)
            if (!keys.contains(l.key)) l,
        ],
      );

  /// Đổi khách: bảng giá theo khách mới; báo giá, cơ hội của khách cũ không
  /// còn gắn.
  static DraftOp customer(String id) =>
      (f) => f.customerId == id
      ? f
      : f.copyWith(
          customerId: () => id,
          priceMode: () => null,
          quoteId: f.customerId == null ? null : () => null,
          opportunityId: f.customerId == null ? null : () => null,
        );

  /// Đơn từ cơ hội: khách và cơ hội đi cùng nhau.
  static DraftOp opportunity(String customerId, String opportunityId) => (f) {
    final g = customer(customerId)(f);
    return g.opportunityId == opportunityId
        ? g
        : g.copyWith(opportunityId: () => opportunityId, quoteId: () => null);
  };
}

// ---------------- bản máy chủ ----------------

/// Phần máy chủ điền cho một món.
@immutable
class DraftLineInfo {
  const DraftLineInfo({
    this.state = DraftLineState.ok,
    this.available,
    this.kind = DraftKind.free,
    this.label = '',
    this.serial,
    this.lot,
    this.category,
    this.refurbTpl,
    this.defaultWarrantyMonths,
    this.suggestedPrice,
    this.price = 0,
    this.belowFloor = false,
    this.floorPrice,
    this.cost,
    this.wholesale,
    this.retail,
    this.specs = const [],
  });

  factory DraftLineInfo.fromJson(Map<String, dynamic> j) => DraftLineInfo(
    state: DraftLineState.parse(j['state']),
    available: j['available'] == null ? null : j.intOr('available'),
    kind: DraftKind.parse(j['kind']),
    label: j.strOr('label', ''),
    serial: j.str('serial'),
    lot: DraftLot.maybe(j['lot']),
    category: j.str('category'),
    refurbTpl: j.str('refurb_tpl'),
    defaultWarrantyMonths: j['default_warranty_months'] is num
        ? (j['default_warranty_months'] as num).toInt()
        : null,
    suggestedPrice: j.dbl('suggested_price')?.round(),
    price: (j.dbl('price') ?? 0).round(),
    belowFloor: j.flag('below_floor'),
    floorPrice: j.dbl('floor_price')?.round(),
    cost: j.dbl('cost')?.round(),
    wholesale: j.dbl('wholesale_price')?.round(),
    retail: j.dbl('retail_price')?.round(),
    specs: ItemSpec.parseList(j['specs']),
  );

  final DraftLineState state;
  final int? available;
  final DraftKind kind;
  final String label;
  final String? serial;
  final DraftLot? lot;
  final String? category;
  final String? refurbTpl;
  final int? defaultWarrantyMonths;
  final int? suggestedPrice;
  final int price;
  final bool belowFloor;
  final int? floorPrice;
  final int? cost;

  /// Giá niêm yết của món, trước chiết khấu đại lý.
  final int? wholesale;
  final int? retail;

  /// Thuộc tính của món (máy chủ trả).
  final List<ItemSpec> specs;

  bool get ok => state == DraftLineState.ok;
}

/// Cái nơi bấm "Thêm" biết về món, để hiện ngay khi máy chủ chưa trả lời.
typedef DraftHint = DraftLineInfo;

/// Món đưa vào giỏ kèm gợi ý hiện ngay.
typedef DraftPick = ({DraftLine line, DraftHint hint});

@immutable
class DraftGroup {
  const DraftGroup({
    this.lot,
    this.keys = const [],
    this.goods = 0,
    this.vat = 0,
    this.total = 0,
    this.deposit = 0,
  });

  factory DraftGroup.fromJson(Map<String, dynamic> j) => DraftGroup(
    lot: DraftLot.maybe(j['lot']),
    keys: j.strList('keys'),
    goods: (j.dbl('goods') ?? 0).round(),
    vat: (j.dbl('vat') ?? 0).round(),
    total: (j.dbl('total') ?? 0).round(),
    deposit: (j.dbl('deposit') ?? 0).round(),
  );

  /// null = hàng có sẵn.
  final DraftLot? lot;
  final List<String> keys;
  final int goods;
  final int vat;
  final int total;
  final int deposit;
}

@immutable
class DraftTotals {
  const DraftTotals({
    this.goods = 0,
    this.vat = 0,
    this.total = 0,
    this.deposit = 0,
    this.depositOver = false,
    this.due = 0,
    this.profit,
  });

  factory DraftTotals.fromJson(Map<String, dynamic> j) => DraftTotals(
    goods: (j.dbl('goods') ?? 0).round(),
    vat: (j.dbl('vat') ?? 0).round(),
    total: (j.dbl('total') ?? 0).round(),
    deposit: (j.dbl('deposit') ?? 0).round(),
    depositOver: j.flag('deposit_over'),
    due: (j.dbl('due') ?? 0).round(),
    profit: j.dbl('profit')?.round(),
  );

  final int goods;
  final int vat;
  final int total;
  final int deposit;
  final bool depositOver;
  final int due;

  /// Chỉ người xem được giá vốn.
  final int? profit;
}

@immutable
class DraftCustomer {
  const DraftCustomer({
    required this.id,
    required this.name,
    this.priceTier,
    this.discountPct = 0,
  });

  static DraftCustomer? maybe(Object? raw) {
    if (raw is! Map) return null;
    final j = raw.cast<String, dynamic>();
    return DraftCustomer(
      id: j.strOr('id', ''),
      name: j.strOr('name', ''),
      priceTier: j.str('price_tier'),
      discountPct: j.dbl('discount_pct') ?? 0,
    );
  }

  final String id;
  final String name;

  /// `dealer` · `retail` · `ctv`; null = chưa đặt, tính như khách lẻ.
  final String? priceTier;
  final double discountPct;

  bool get isDealer => priceTier == 'dealer';
}

/// Đơn đã tạo từ giỏ (kể cả ở máy khác).
typedef DraftPlacedOrder = ({String id, String code, int? value, bool waiting});

DraftPlacedOrder draftPlacedOrder(Map<String, dynamic> j) => (
  id: j.strOr('id', ''),
  code: j.str('code') ?? j.strOr('id', ''),
  value: j.dbl('value')?.round(),
  waiting: j.str('status') == 'new',
);

/// Giỏ như máy chủ trả.
@immutable
class OrderDraft {
  const OrderDraft({
    required this.rev,
    required this.fields,
    this.placing = false,
    this.infos = const {},
    this.customer,
    this.priceLevel = DraftPrice.retail,
    this.groups = const [],
    this.totals = const DraftTotals(),
    this.creditLimit,
    this.creditDebt,
    this.creditAfter,
    this.warnings = const {},
  });

  factory OrderDraft.fromJson(Map<String, dynamic> j) {
    final credit = j['credit'] is Map ? j.child('credit') : null;
    return OrderDraft(
      rev: j.intOr('rev'),
      placing: j.flag('placing'),
      fields: DraftFields.fromJson(j),
      infos: {
        for (final l in j.mapList('lines'))
          l.strOr('key', ''): DraftLineInfo.fromJson(l),
      },
      customer: DraftCustomer.maybe(j['customer']),
      priceLevel: DraftPrice.parse(j['price_level']) ?? DraftPrice.retail,
      groups: [for (final g in j.mapList('groups')) DraftGroup.fromJson(g)],
      totals: DraftTotals.fromJson(j.child('totals')),
      creditLimit: credit?.dbl('limit')?.round(),
      creditDebt: credit?.dbl('debt')?.round(),
      creditAfter: credit?.dbl('after')?.round(),
      warnings: {for (final w in j.mapList('warnings')) w.strOr('code', '')},
    );
  }

  final int rev;

  /// Máy khác đang tạo đơn từ giỏ này.
  final bool placing;
  final DraftFields fields;

  /// Theo `key` của dòng.
  final Map<String, DraftLineInfo> infos;
  final DraftCustomer? customer;

  /// Bảng giá đang áp (đã tính cả loại khách).
  final DraftPrice priceLevel;

  /// Mỗi nhóm thành một đơn khi tạo.
  final List<DraftGroup> groups;
  final DraftTotals totals;

  /// 0 / null = chưa đặt hạn mức.
  final int? creditLimit;
  final int? creditDebt;
  final int? creditAfter;
  final Set<String> warnings;

  /// Số tiền vượt hạn mức nợ; 0 = không vượt hoặc chưa đặt hạn mức.
  int get overCredit {
    final limit = creditLimit ?? 0;
    final after = creditAfter ?? 0;
    return limit > 0 && after > limit ? after - limit : 0;
  }

  bool get wrongTier => warnings.contains('price_tier_mismatch');
}

/// Dòng trên màn: phần đang soạn + phần máy chủ (hoặc gợi ý lúc vừa thêm).
@immutable
class DraftRow {
  const DraftRow(this.line, this.info, {required this.price, this.suggested});

  final DraftLine line;
  final DraftLineInfo info;

  /// Đơn giá đang hiện: giá vừa gõ, không thì giá gợi ý.
  final int price;
  final int? suggested;

  String get key => line.key;
  String get label => info.label.isNotEmpty ? info.label : (line.name ?? '');
  int get amount => price * line.count;
  bool get ok => info.ok;
}

/// Các đơn sẽ tạo. Dòng vừa thêm mà máy chủ chưa chia thì xếp theo lô của món.
typedef DraftGroupView = ({DraftLot? lot, List<DraftRow> rows, int? total});

List<DraftGroupView> draftGroups(List<DraftRow> rows, List<DraftGroup> known) {
  final out = [
    for (final g in known) (lot: g.lot, rows: <DraftRow>[], total: g.total),
  ];
  final at = {
    for (final (i, g) in known.indexed)
      for (final k in g.keys) k: i,
  };
  final views = <DraftGroupView>[...out];
  for (final r in rows) {
    final i =
        at[r.key] ??
        views.indexWhere(
          (g) => r.info.kind == DraftKind.free || g.lot?.id == r.info.lot?.id,
        );
    if (i >= 0) {
      views[i].rows.add(r);
    } else {
      views.add((lot: r.info.lot, rows: [r], total: null));
    }
  }
  return [
    for (final g in views)
      if (g.rows.isNotEmpty) g,
  ];
}
