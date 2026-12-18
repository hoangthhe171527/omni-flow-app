import 'package:flutter/foundation.dart';

import '../../../core/utils/json.dart';

/// Nhập hàng của Kho (KHO-4, artifact `kho.src.html` khối kho-in,
/// kho-manual, kho-purchases, kho-purchase*, kho-tradein, kho-confirm-del2;
/// web `inbound-page.tsx`, `inbound-dialogs.tsx`, `purchases-page.tsx`,
/// `purchase-pay-panel.tsx`, `purchase-paper.tsx`, `trade-in.tsx`; API
/// `KhoInboundController`, `KhoPurchases`, `KhoStockController::docs`).
///
/// Trường tiền VẮNG khi người gọi thiếu `kho.cost` (`KhoPresenter::doc`,
/// `::purchase`) — nên đều nullable.

/// Trả tiền mặt từ mức này cho người bán là cá nhân → khoản mua không được
/// tính vào chi phí được trừ (web `CASH_WARN`, API `KhoPurchases::CASH_WARN`).
const khoCashWarn = 5000000;

/// Nguồn của một lần nhập (web `srcType.*`, `inboundSource`): lô / nhập lẻ /
/// hàng mới / khách trả theo loại chứng từ, phiếu mua `PM` theo `meta.source`.
enum KhoInSource {
  lot('LO', 'Lô nhập khẩu'),
  domestic('PM', 'Mua trong nước'),
  buyback('PM', 'Thu mua của khách'),
  manual('NL', 'Nhập lẻ'),
  newGoods('NK', 'Hàng mới'),
  returned('TH', 'Khách trả hàng');

  const KhoInSource(this.type, this.label);

  /// Loại chứng từ gửi `GET /kho/docs?type=`.
  final String type;
  final String label;

  /// Mọi loại chứng từ nhập (web `INBOUND_TYPES`).
  static const allTypes = 'LO,PM,NL,NK,TH';

  /// `meta.source` của phiếu mua (`GET /kho/docs?source=`); nguồn khác null.
  String? get purchaseSource => switch (this) {
    domestic => 'domestic',
    buyback => 'buyback',
    _ => null,
  };

  static KhoInSource? of(String type, String? purchaseSource) => switch (type) {
    'LO' => lot,
    'PM' => purchaseSource == 'buyback' ? buyback : domestic,
    'NL' => manual,
    'NK' => newGoods,
    'TH' => returned,
    _ => null,
  };
}

/// Một dòng cây của chứng từ (`lines[]`).
@immutable
class KhoDocLine {
  const KhoDocLine({
    this.unitId,
    this.name = '',
    this.serial = '',
    this.cost,
    this.price,
  });

  factory KhoDocLine.fromJson(Map<String, dynamic> j) => KhoDocLine(
    unitId: j.str('unit_id'),
    name: j.strOr('name', ''),
    serial: j.strOr('serial', ''),
    cost: j.dbl('cost')?.round(),
    price: j.dbl('price')?.round(),
  );

  final String? unitId;
  final String name;
  final String serial;
  final int? cost;
  final int? price;
}

/// Một dòng hàng mới của chứng từ (`qty_lines[]`).
@immutable
class KhoDocQtyLine {
  const KhoDocQtyLine({
    this.itemId,
    this.name = '',
    this.qty = 0,
    this.cost,
    this.price,
  });

  factory KhoDocQtyLine.fromJson(Map<String, dynamic> j) => KhoDocQtyLine(
    itemId: j.str('item_id'),
    name: j.strOr('name', ''),
    qty: j.intOr('qty'),
    cost: j.dbl('cost')?.round(),
    price: j.dbl('price')?.round(),
  );

  final String? itemId;
  final String name;
  final int qty;
  final int? cost;
  final int? price;
}

/// Trạng thái phiếu NK / PM lưu không giá (Bản Chính 5B-3): hàng đã vào tồn,
/// chưa ghi sổ tới khi kế toán điền giá (`PUT /kho/docs/{id}/prices`).
const khoAwaitingPrice = 'awaiting_price';

/// Một chứng từ nhập của sổ Nhập kho (`GET /kho/docs?type=LO,PM,NL,NK,TH`).
@immutable
class KhoInDoc {
  const KhoInDoc({
    required this.id,
    required this.type,
    this.code = '',
    this.date = '',
    this.status = 'posted',
    this.warehouseId,
    this.lines = const [],
    this.qtyLines = const [],
    this.purchaseSource,
    this.party,
    this.lotId,
    this.lotCode,
  });

  factory KhoInDoc.fromJson(Map<String, dynamic> j) {
    final meta = j.child('meta');
    final ref = j.child('ref');
    final seller = meta.child('seller');
    return KhoInDoc(
      id: j.strOr('id', ''),
      type: j.strOr('type', ''),
      code: j.strOr('code', ''),
      date: j.strOr('date', ''),
      status: j.strOr('status', 'posted'),
      warehouseId: j.str('warehouse_id'),
      lines: j.mapList('lines').map(KhoDocLine.fromJson).toList(),
      qtyLines: j.mapList('qty_lines').map(KhoDocQtyLine.fromJson).toList(),
      purchaseSource: meta.str('source'),
      party: seller.str('name') ?? meta.str('supplier_name'),
      lotId: ref.str('lot_id'),
      lotCode: ref.str('lot_code'),
    );
  }

  final String id;
  final String type;
  final String code;

  /// `YYYY-MM-DD`.
  final String date;
  final String status;
  final String? warehouseId;
  final List<KhoDocLine> lines;
  final List<KhoDocQtyLine> qtyLines;

  /// `meta.source` của phiếu mua (`domestic` | `buyback`).
  final String? purchaseSource;

  /// Người bán / nhà cung cấp / nhà phân phối (`meta.seller.name`,
  /// `meta.supplier_name`).
  final String? party;
  final String? lotId;
  final String? lotCode;

  KhoInSource? get source => KhoInSource.of(type, purchaseSource);

  bool get cancelled => status == 'cancelled';

  bool get awaitingPrice => status == khoAwaitingPrice;

  /// Dòng cần giá theo đúng thứ tự `prices` của API: NK theo `qty_lines`,
  /// PM theo `lines` (từng cây).
  List<({String name, String serial, int qty})> get priceLines => [
    if (type == 'NK')
      for (final l in qtyLines) (name: l.name, serial: '', qty: l.qty)
    else
      for (final l in lines) (name: l.name, serial: l.serial, qty: 1),
  ];

  int get units => lines.length;

  int get qty => qtyLines.fold(0, (a, l) => a + l.qty);

  /// Giá trị nhập: Σ giá vốn cây + Σ số lượng × đơn giá hàng mới; null khi
  /// không có số nào (thiếu `kho.cost`) — web `docValue`.
  int? get value {
    var v = 0;
    var any = false;
    for (final l in lines) {
      if (l.cost case final c?) {
        v += c;
        any = true;
      }
    }
    for (final l in qtyLines) {
      if (l.price ?? l.cost case final each?) {
        v += each * l.qty;
        any = true;
      }
    }
    return any ? v : null;
  }

  /// Tên hàng của dòng ("YAMAHA U1H, Ghế × 10").
  String get goods => [
    for (final l in lines)
      if (l.name.isNotEmpty) l.name,
    for (final l in qtyLines)
      if (l.name.isNotEmpty) '${l.name} × ${l.qty}',
  ].join(', ');
}

/// Ô số của sổ Nhập kho trên MỌI chứng từ khớp lọc (`GET /kho/docs/summary`):
/// số lần nhập, cây, chiếc, giá vốn (vắng khi thiếu `kho.cost`).
@immutable
class KhoDocsSummary {
  const KhoDocsSummary({
    this.docs = 0,
    this.units = 0,
    this.qty = 0,
    this.cost,
  });

  factory KhoDocsSummary.fromJson(Map<String, dynamic> j) => KhoDocsSummary(
    docs: j.intOr('docs'),
    units: j.intOr('units'),
    qty: j.intOr('qty'),
    cost: j.dbl('cost')?.round(),
  );

  final int docs;
  final int units;
  final int qty;
  final int? cost;
}

/// Lọc của sổ Nhập kho: nguồn, ô tìm, khoảng ngày (`YYYY-MM-DD`).
@immutable
class KhoInQuery {
  const KhoInQuery({this.source, this.q = '', this.from, this.to});

  final KhoInSource? source;
  final String q;
  final String? from;
  final String? to;

  KhoInQuery copyWith({
    Object? source = _keep,
    String? q,
    Object? from = _keep,
    Object? to = _keep,
  }) => KhoInQuery(
    source: identical(source, _keep) ? this.source : source as KhoInSource?,
    q: q ?? this.q,
    from: identical(from, _keep) ? this.from : from as String?,
    to: identical(to, _keep) ? this.to : to as String?,
  );

  /// Loại chứng từ gửi API: phiếu mua cả hai nguồn chung loại `PM`.
  String get type => source?.type ?? KhoInSource.allTypes;

  /// Gửi cả `GET /kho/docs` lẫn `/kho/docs/summary`: phiếu mua tách nguồn
  /// bằng `source` (`meta.source`, API #278) — máy chủ lọc và cộng tổng,
  /// máy không lọc lại.
  Map<String, Object?> get params => {
    'type': type,
    'source': source?.purchaseSource,
    'q': q.trim().isEmpty ? null : q.trim(),
    'from': from,
    'to': to,
  };

  @override
  bool operator ==(Object other) =>
      other is KhoInQuery &&
      other.source == source &&
      other.q == q &&
      other.from == from &&
      other.to == to;

  @override
  int get hashCode => Object.hash(source, q, from, to);
}

const _keep = Object();

/// Khoảng ngày `[from, to]` của tháng chứa [ymd] (`YYYY-MM-DD`).
({String from, String to}) khoMonthRange(String ymd) {
  final y = int.parse(ymd.substring(0, 4));
  final m = int.parse(ymd.substring(5, 7));
  final last = DateTime(y, m + 1, 0).day;
  final mm = m.toString().padLeft(2, '0');
  return (from: '$y-$mm-01', to: '$y-$mm-${last.toString().padLeft(2, '0')}');
}

/// Ngày đầu tháng cách tháng của [ymd] [delta] tháng (`YYYY-MM-01`).
String khoShiftMonth(String ymd, int delta) {
  final y = int.parse(ymd.substring(0, 4));
  final m = int.parse(ymd.substring(5, 7));
  final d = DateTime(y, m + delta, 1);
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-01';
}

/// Chứng từ chia theo tuần (artifact kho-in: "Tuần này · 3 lần"). Tuần bắt
/// đầu thứ Hai; [today] `YYYY-MM-DD`. Giữ thứ tự của [docs] (mới nhất trước).
List<({String label, List<KhoInDoc> docs})> khoInWeekGroups(
  List<KhoInDoc> docs,
  String today,
) {
  DateTime day(String s) => DateTime(
    int.parse(s.substring(0, 4)),
    int.parse(s.substring(5, 7)),
    int.parse(s.substring(8, 10)),
  );
  DateTime monday(DateTime d) => d.subtract(Duration(days: d.weekday - 1));
  String dm(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
  final thisWeek = monday(day(today));
  final out = <({String label, List<KhoInDoc> docs})>[];
  for (final d in docs) {
    if (d.date.length < 10) continue;
    final start = monday(day(d.date));
    final weeks = thisWeek.difference(start).inDays ~/ 7;
    final label = switch (weeks) {
      0 => 'Tuần này',
      1 => 'Tuần trước',
      _ => 'Tuần ${dm(start)} – ${dm(start.add(const Duration(days: 6)))}',
    };
    if (out.isNotEmpty && out.last.label == label) {
      out.last.docs.add(d);
    } else {
      out.add((label: label, docs: [d]));
    }
  }
  return out;
}

// ============================================================ phiếu mua

/// Người bán của phiếu thu mua (`meta.seller`, `SavePurchaseRequest`).
@immutable
class KhoSeller {
  const KhoSeller({
    this.name = '',
    this.phone = '',
    this.addr = '',
    this.idNo = '',
    this.idDate,
    this.idPlace = '',
  });

  factory KhoSeller.fromJson(Map<String, dynamic> j) => KhoSeller(
    name: j.strOr('name', ''),
    phone: j.strOr('phone', ''),
    addr: j.strOr('addr', ''),
    idNo: j.strOr('id_no', ''),
    idDate: j.str('id_date'),
    idPlace: j.strOr('id_place', ''),
  );

  final String name;
  final String phone;
  final String addr;
  final String idNo;

  /// `YYYY-MM-DD`.
  final String? idDate;
  final String idPlace;

  KhoSeller copyWith({
    String? name,
    String? phone,
    String? addr,
    String? idNo,
    Object? idDate = _keep,
    String? idPlace,
  }) => KhoSeller(
    name: name ?? this.name,
    phone: phone ?? this.phone,
    addr: addr ?? this.addr,
    idNo: idNo ?? this.idNo,
    idDate: identical(idDate, _keep) ? this.idDate : idDate as String?,
    idPlace: idPlace ?? this.idPlace,
  );

  /// Thân `seller` như web (`id_date` / `id_place` trống → null).
  Map<String, Object?> toJson() => {
    'name': name.trim(),
    'phone': phone.trim(),
    'addr': addr.trim(),
    'id_no': idNo.trim(),
    'id_date': idDate,
    'id_place': idPlace.trim().isEmpty ? null : idPlace.trim(),
  };

  /// "079088001234 · cấp 12/03/2021 · Cục CS QLHC" (trống phần nào bỏ phần đó).
  String get idLine => [
    if (idNo.trim().isNotEmpty) idNo.trim(),
    if (idDate case final d? when d.length >= 10)
      'cấp ${d.substring(8, 10)}/${d.substring(5, 7)}/${d.substring(0, 4)}',
    if (idPlace.trim().isNotEmpty) idPlace.trim(),
  ].join(' · ');
}

/// Mã QR trên căn cước gắn chip: `số CCCD|số CMND cũ|họ tên|ngày sinh
/// ddMMyyyy|giới tính|địa chỉ|ngày cấp ddMMyyyy`. Không đúng dạng → null.
/// Mã không có nơi cấp — người dùng điền tay.
KhoSeller? khoParseCccdQr(String raw, {KhoSeller base = const KhoSeller()}) {
  final p = raw.trim().split('|');
  if (p.length < 7) return null;
  final id = p[0].trim();
  if (!RegExp(r'^\d{9,12}$').hasMatch(id)) return null;
  final issued = p[6].trim();
  String? idDate;
  if (RegExp(r'^\d{8}$').hasMatch(issued)) {
    idDate =
        '${issued.substring(4, 8)}-${issued.substring(2, 4)}-'
        '${issued.substring(0, 2)}';
  }
  return base.copyWith(
    idNo: id,
    name: p[2].trim().isEmpty ? null : p[2].trim(),
    addr: p[5].trim().isEmpty ? null : p[5].trim(),
    idDate: idDate ?? base.idDate,
  );
}

/// Một cây của phiếu mua (`lines[]`, kèm `current` khi xem chi tiết).
@immutable
class KhoPurchaseLine {
  const KhoPurchaseLine({
    this.unitId,
    this.name = '',
    this.serial = '',
    this.price,
    this.cost,
    this.sale,
  });

  factory KhoPurchaseLine.fromJson(Map<String, dynamic> j) => KhoPurchaseLine(
    unitId: j.str('unit_id'),
    name: j.strOr('name', ''),
    serial: j.strOr('serial', ''),
    price: j.dbl('price')?.round(),
    cost: j.dbl('cost')?.round(),
    sale: j.child('current').str('sale'),
  );

  final String? unitId;
  final String name;
  final String serial;

  /// Giá mua (`kho.cost`).
  final int? price;

  /// Giá vốn = giá mua + phần phí chia đều (`kho.cost`).
  final int? cost;

  /// Hiện trạng cây (`current.sale`): `available` · `reserved` · …
  final String? sale;
}

/// Một khoản trả của phiếu mua (`meta.pays[]`).
@immutable
class KhoPurchasePay {
  const KhoPurchasePay({
    this.id = '',
    this.date = '',
    this.amount = 0,
    this.method = 'bank',
    this.accountId,
  });

  factory KhoPurchasePay.fromJson(Map<String, dynamic> j) => KhoPurchasePay(
    id: j.strOr('id', ''),
    date: j.strOr('date', ''),
    amount: j.intOr('amount'),
    method: j.strOr('method', 'bank'),
    accountId: j.str('account_id'),
  );

  final String id;
  final String date;
  final int amount;

  /// `bank` · `cash` · `order` (trừ vào đơn).
  final String method;
  final String? accountId;

  /// Nhãn hình thức (web `purchase.bank|cash|byOrder`).
  String get methodLabel => khoPayMethodLabel(method);
}

String khoPayMethodLabel(String method) => switch (method) {
  'cash' => 'Tiền mặt',
  'order' => 'Trừ vào đơn hàng',
  _ => 'Chuyển khoản',
};

/// Tổng của phiếu mua (`totals`, vắng khi thiếu `kho.cost`).
typedef KhoPurchaseTotals = ({
  int total,
  int paid,
  int due,
  int cash,
  int units,
});

/// Phiếu mua trong nước / thu mua của khách (`GET /kho/purchases[/{id}]`).
@immutable
class KhoPurchase {
  const KhoPurchase({
    required this.id,
    this.code = '',
    this.date = '',
    this.status = 'posted',
    this.source = 'domestic',
    this.supplierName,
    this.seller,
    this.invoiceNo,
    this.fee,
    this.note,
    this.orderId,
    this.lines = const [],
    this.pays,
    this.totals,
    this.cashOver = false,
    this.returnedAt,
  });

  factory KhoPurchase.fromJson(Map<String, dynamic> j) {
    final meta = j.child('meta');
    final t = j['totals'] is Map ? j.child('totals') : null;
    final seller = meta['seller'] is Map ? meta.child('seller') : null;
    final ret = meta['ret'] is Map ? meta.child('ret') : null;
    return KhoPurchase(
      id: j.strOr('id', ''),
      code: j.strOr('code', ''),
      date: j.strOr('date', ''),
      status: j.strOr('status', 'posted'),
      source: meta.strOr('source', 'domestic'),
      supplierName: meta.str('supplier_name'),
      seller: seller == null ? null : KhoSeller.fromJson(seller),
      invoiceNo: meta.str('invoice_no'),
      fee: meta.dbl('fee')?.round(),
      note: j.str('note'),
      orderId: j.child('ref').str('order_id'),
      lines: j.mapList('lines').map(KhoPurchaseLine.fromJson).toList(),
      pays: meta['pays'] is List
          ? meta.mapList('pays').map(KhoPurchasePay.fromJson).toList()
          : null,
      totals: t == null
          ? null
          : (
              total: t.intOr('total'),
              paid: t.intOr('paid'),
              due: t.intOr('due'),
              cash: t.intOr('cash'),
              units: t.intOr('units'),
            ),
      cashOver:
          j['warnings'] is List &&
          (j['warnings'] as List).contains('cash_over_limit'),
      returnedAt: ret?.str('date'),
    );
  }

  final String id;
  final String code;
  final String date;
  final String status;

  /// `domestic` | `buyback`.
  final String source;
  final String? supplierName;
  final KhoSeller? seller;
  final String? invoiceNo;
  final int? fee;
  final String? note;

  /// Đơn của phiếu thu cũ đổi mới (`ref.order_id`).
  final String? orderId;
  final List<KhoPurchaseLine> lines;

  /// Khoản đã trả (vắng khi thiếu `kho.cost`).
  final List<KhoPurchasePay>? pays;
  final KhoPurchaseTotals? totals;

  /// Thu mua trả tiền mặt ≥ 5.000.000đ (`warnings: cash_over_limit`).
  final bool cashOver;

  /// Thu cũ đổi mới: đơn đã huỷ, đàn đã trả lại khách ngày này.
  final String? returnedAt;

  bool get buyback => source == 'buyback';
  bool get posted => status == 'posted';
  bool get cancelled => status == 'cancelled';
  bool get awaitingPrice => status == khoAwaitingPrice;

  /// Bên bán: người bán (thu mua) hoặc nhà cung cấp (web `sellerOf`).
  String get sellerName =>
      (buyback ? seller?.name : supplierName)?.trim().isNotEmpty == true
      ? (buyback ? seller!.name : supplierName!).trim()
      : '—';

  int? get due => totals?.due;
}

/// Ô số Mua trong nước trên MỌI phiếu (`meta.summary`); tiền vắng khi thiếu
/// `kho.cost`.
@immutable
class KhoPurchaseSummary {
  const KhoPurchaseSummary({
    this.month = '',
    this.monthTotal,
    this.monthDocs = 0,
    this.monthUnits = 0,
    this.due,
    this.dueDocs = 0,
    this.buybackUnits = 0,
    this.buybackTotal,
  });

  factory KhoPurchaseSummary.fromJson(Map<String, dynamic> j) =>
      KhoPurchaseSummary(
        month: j.strOr('month', ''),
        monthTotal: j.dbl('month_total')?.round(),
        monthDocs: j.intOr('month_docs'),
        monthUnits: j.intOr('month_units'),
        due: j.dbl('due')?.round(),
        dueDocs: j.intOr('due_docs'),
        buybackUnits: j.intOr('buyback_units'),
        buybackTotal: j.dbl('buyback_total')?.round(),
      );

  final String month;
  final int? monthTotal;
  final int monthDocs;
  final int monthUnits;
  final int? due;
  final int dueDocs;
  final int buybackUnits;
  final int? buybackTotal;
}

/// Một trang phiếu mua.
typedef KhoPurchaseList = ({
  List<KhoPurchase> items,
  int total,
  KhoPurchaseSummary summary,
});

/// Phiếu mua chia theo tháng của ngày phiếu ("Tháng 12" — artifact
/// kho-purchases), giữ thứ tự (mới nhất trước).
List<({String label, List<KhoPurchase> items})> khoPurchaseMonthGroups(
  List<KhoPurchase> items,
  String today,
) {
  final out = <({String label, List<KhoPurchase> items})>[];
  for (final p in items) {
    if (p.date.length < 7) continue;
    final m = int.parse(p.date.substring(5, 7));
    final y = p.date.substring(0, 4);
    final label = y == today.substring(0, 4) ? 'Tháng $m' : 'Tháng $m/$y';
    if (out.isNotEmpty && out.last.label == label) {
      out.last.items.add(p);
    } else {
      out.add((label: label, items: [p]));
    }
  }
  return out;
}

/// Một cây gõ trên phiếu mua (`lines.*`, `SavePurchaseRequest`).
@immutable
class KhoPurchaseDraftLine {
  const KhoPurchaseDraftLine({
    this.kindId,
    this.brand = '',
    this.model = '',
    this.serial = '',
    this.price = 0,
  });

  final String? kindId;
  final String brand;
  final String model;
  final String serial;

  /// Giá mua (≥ 1đ).
  final int price;

  bool get blank =>
      brand.trim().isEmpty &&
      model.trim().isEmpty &&
      serial.trim().isEmpty &&
      price == 0;

  /// Đủ để gửi: có loại, model, giá ≥ 1đ (web `valid`). [priced] false:
  /// người lập không có `kho.cost`, phiếu lưu không giá (Bản Chính 5B-3).
  bool ready(String? defaultKind, {bool priced = true}) =>
      (kindId ?? defaultKind) != null &&
      model.trim().isNotEmpty &&
      (!priced || price >= 1);

  String get name =>
      [brand.trim(), model.trim()].where((s) => s.isNotEmpty).join(' ');

  Map<String, Object?> toJson(String? defaultKind) => {
    'kind_id': kindId ?? defaultKind,
    'brand': brand.trim(),
    'model': model.trim(),
    'serial': serial.trim(),
    if (price > 0) 'price': price,
  };
}

/// Thân `POST /kho/purchases` như web `PurchaseDialog.submit`. [orderId] +
/// [orderCode]: thu đàn cũ đổi mới — tiền hàng (không gồm phí) trừ vào đơn
/// (`pays: [{method: order}]`), không có ô trả tiền.
Map<String, Object?> khoPurchaseBody({
  required bool buyback,
  required String date,
  required List<KhoPurchaseDraftLine> lines,
  required String? defaultKind,
  String? supplierId,
  KhoSeller? seller,
  String invoiceNo = '',
  int fee = 0,
  String note = '',
  int payNow = 0,
  String method = 'bank',
  String? accountId,
  String? orderId,
}) {
  final goods = lines.fold<int>(0, (a, l) => a + l.price);
  return {
    'source': buyback ? 'buyback' : 'domestic',
    'date': date,
    'supplier_id': buyback ? null : supplierId,
    'seller': buyback ? (seller ?? const KhoSeller()).toJson() : null,
    'invoice_no': !buyback && invoiceNo.trim().isNotEmpty
        ? invoiceNo.trim()
        : null,
    'fee': fee,
    'note': note.trim().isEmpty ? null : note.trim(),
    'lines': [for (final l in lines) l.toJson(defaultKind)],
    'order_id': ?orderId,
    'pays': orderId != null
        ? [
            {'date': date, 'amount': goods, 'method': 'order'},
          ]
        : payNow > 0
        ? [
            {
              'date': date,
              'amount': payNow,
              'method': method,
              'account_id': accountId,
            },
          ]
        : const <Object>[],
  };
}

/// Cảnh báo thuế khi trả tiền mặt cho người bán cá nhân (web `cashOver`).
bool khoCashOver({
  required bool buyback,
  required String method,
  required int amount,
}) => buyback && method == 'cash' && amount >= khoCashWarn;
