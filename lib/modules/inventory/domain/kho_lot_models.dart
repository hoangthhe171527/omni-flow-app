import 'package:flutter/foundation.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/fx_money.dart';
import '../../../core/utils/json.dart';
import 'kho_attrs.dart';
import 'kho_files.dart';

/// Lô hàng của Kho mới trên app (rà soát Kho/NK/Bán hàng 01/12/2026, câu 25 —
/// artifact `nhap-khau.html` › App): đọc `GET /kho/lots`, `/kho/lots/{id}`
/// như web `src/modules/kho` (`khoLotSchema`, `lot-money.ts`).
///
/// Thiếu `kho.cost` thì API bỏ giá Yên, tỉ lệ, khoản chi và tổng tiền của lô
/// (`KhoPresenter::lot`) — mọi trường tiền ở đây nullable, màn không vỡ.

/// Chặng của lô — trạng thái duy nhất (quyết định #11). Nhãn khớp web
/// `kho.json lots.stage / stageShort`; lấy từ Gói ngành
/// (`industry.catalogs.import_stages`: `label`, `short`), thiếu thì chữ ở đây.
enum KhoLotStage {
  ordered('ordered', 'Đặt hàng', 'Đã đặt hàng'),
  departed('departed', 'Xuất cảng', 'Đã xuất cảng'),
  onBoard('on_board', 'Trên tàu', 'Đang trên tàu'),
  atPort('at_port', 'Về cảng', 'Đã về cảng'),
  clearing('clearing', 'Thông quan', 'Đang thông quan'),
  received('received', 'Về kho', 'Đã về kho');

  const KhoLotStage(this.wire, this._short, this._label);
  final String wire;

  /// Chữ dự phòng khi gói ngành không gửi nhãn (API cũ).
  final String _short;
  final String _label;

  String get short => Vocab.catalogs.stageShort(wire) ?? _short;

  String get label => Vocab.catalogs.stageLabel(wire) ?? _label;

  static KhoLotStage? parse(Object? raw) =>
      values.where((s) => s.wire == raw).firstOrNull;
}

/// Trạng thái một cây trong lô.
enum KhoLotItemStatus {
  pending('Chờ về'),
  received('Đã nhận'),
  missing('Báo thiếu');

  const KhoLotItemStatus(this.label);
  final String label;

  static KhoLotItemStatus parse(Object? raw) => switch (raw) {
    'received' => received,
    'missing' => missing,
    _ => pending,
  };
}

/// Một cây trong danh sách của lô (`items[]`).
@immutable
class KhoLotItem {
  const KhoLotItem({
    required this.iid,
    this.brand = '',
    this.model = '',
    this.serial = '',
    this.yen,
    this.rt,
    this.status = KhoLotItemStatus.pending,
    this.unitId,
    this.presale = false,
    this.preOrderId,
    this.prePrice,
    this.hasPre = false,
    this.extra = false,
    this.kindId = '',
    this.color,
    this.size,
    this.pedal,
    this.invoiceYen,
    this.ws,
    this.retailOnly = false,
    this.actualModel,
    this.actualSerial,
    this.note,
    this.attrs = const {},
  });

  factory KhoLotItem.fromJson(Map<String, dynamic> j) {
    final pre = j['pre'] is Map ? j.child('pre') : null;
    final actual = j['actual'] is Map ? j.child('actual') : null;
    return KhoLotItem(
      iid: j.strOr('iid', ''),
      brand: j.strOr('brand', ''),
      model: j.strOr('model', ''),
      serial: j.strOr('serial', ''),
      // Đa ngành Đợt 4: chỉ đọc khoá chung `fx`.
      yen: j.dbl('fx'),
      rt: j.dbl('rt'),
      status: KhoLotItemStatus.parse(j['status']),
      unitId: j.str('unit_id'),
      presale: j.flag('presale'),
      preOrderId: pre?.str('order_id'),
      prePrice: pre?.dbl('price'),
      hasPre: pre != null,
      extra: j.flag('extra'),
      kindId: j.strOr('kind_id', ''),
      color: j['color']?.toString(),
      size: j['size']?.toString(),
      pedal: j['pedal']?.toString(),
      invoiceYen: j.dbl('invoice_fx'),
      ws: j.dbl('ws'),
      retailOnly: j.flag('retail_only'),
      actualModel: actual?.str('model'),
      actualSerial: actual?['serial']?.toString(),
      note: j.str('note'),
      attrs: khoAttrValues(j['attrs']),
    );
  }

  final String iid;
  final String brand;
  final String model;
  final String serial;

  /// Giá ngoại tệ (đơn vị nhỏ của [KhoLot.fxCurrency]; lô JPY = giá Yên) —
  /// vắng khi thiếu `kho.cost`.
  final double? yen;
  final double? rt;
  final KhoLotItemStatus status;

  /// Cây đã vào Tồn kho (chỉ khi đã nhận).
  final String? unitId;

  /// Cờ mở bán trước riêng cây (lô "Chọn cây", `presale = 2`).
  final bool presale;
  final String? preOrderId;
  final double? prePrice;

  /// Có khách đặt trước. `pre` bị API bỏ khi thiếu `kho.cost`.
  final bool hasPre;
  final bool extra;

  /// Loại hàng (theo từng cây), màu, cỡ, pedal của cây — lưới "Hàng cũ ·
  /// theo từng cây" của form lô (NK-2).
  final String kindId;
  final String? color;
  final String? size;
  final String? pedal;

  /// Giá trên invoice của cây (đơn vị nhỏ ngoại tệ của lô) — vắng khi thiếu
  /// `kho.cost`.
  final double? invoiceYen;

  /// Giá sỉ ₫ (giá lẻ là [rt]).
  final double? ws;

  /// Dành bán lẻ (không hiện với khách đại lý).
  final bool retailOnly;

  /// Model / serial thực tế lúc nhận khi khác list (`actual`) — "Khác list".
  final String? actualModel;
  final String? actualSerial;

  /// Ghi chú của cây (cây thừa ngoài list).
  final String? note;

  /// Thuộc tính của loại hàng; màu, cỡ, pedal cũng nằm ở trường riêng.
  final Map<String, Object> attrs;

  Object? attr(String key) => switch (key) {
    'color' => color,
    'size' => size,
    'pedal' => pedal,
    _ => khoAttrOf(key, attrs),
  };

  /// Nhận khác list (đổi model / serial lúc nhập kho).
  bool get differs => actualModel != null || actualSerial != null;

  String get name => [brand, model].where((s) => s.isNotEmpty).join(' ');
}

/// Hàng mới đi chung lô (`news[]`).
@immutable
class KhoLotNews {
  const KhoLotNews({
    required this.nid,
    this.brand = '',
    this.model = '',
    this.color = '',
    this.qty = 0,
    this.receivedQty = 0,
    this.yen,
    this.kindId = '',
    this.ws,
    this.rt,
    this.attrs = const {},
  });

  factory KhoLotNews.fromJson(Map<String, dynamic> j) => KhoLotNews(
    nid: j.strOr('nid', ''),
    brand: j.strOr('brand', ''),
    model: j.strOr('model', ''),
    color: j.strOr('color', ''),
    qty: j.intOr('qty'),
    receivedQty: j.intOr('received_qty'),
    yen: j.dbl('fx'),
    kindId: j.strOr('kind_id', ''),
    ws: j.dbl('ws'),
    rt: j.dbl('rt'),
    attrs: khoAttrValues(j['attrs']),
  );

  final String nid;
  final String brand;
  final String model;
  final String color;
  final int qty;
  final int receivedQty;
  final double? yen;

  /// Loại hàng theo số lượng; giá sỉ / lẻ ₫ của một chiếc (NK-17).
  final String kindId;
  final double? ws;
  final double? rt;

  final Map<String, Object> attrs;

  Object? attr(String key) => key == 'color' ? color : khoAttrOf(key, attrs);

  String get name => model.isNotEmpty ? model : brand;
}

/// Trạng thái khoản chi của lô.
enum KhoCostStatus {
  planned('Dự kiến'),
  unpaid('Chưa trả'),
  paid('Đã trả');

  const KhoCostStatus(this.label);
  final String label;

  static KhoCostStatus parse(Object? raw) => switch (raw) {
    'paid' => paid,
    'unpaid' => unpaid,
    _ => planned,
  };
}

/// Một khoản chi của lô (`costs[]`, chỉ khi có `kho.cost`).
@immutable
class KhoLotCost {
  const KhoLotCost({
    required this.cid,
    this.name = '',
    this.jpy = 0,
    this.vnd = 0,
    this.date,
    this.status = KhoCostStatus.planned,
    this.refund = false,
    this.dueDate,
    this.perUnit = false,
    this.note,
    this.splitId,
    this.billId,
  });

  factory KhoLotCost.fromJson(Map<String, dynamic> j) => KhoLotCost(
    cid: j.strOr('cid', ''),
    name: j.strOr('name', ''),
    jpy: j.dbl('fx') ?? 0,
    vnd: j.dbl('vnd') ?? 0,
    date: j.str('date'),
    status: KhoCostStatus.parse(j['status']),
    refund: j.flag('refund'),
    dueDate: j.str('due_date'),
    perUnit: j.str('alloc') == 'per_unit',
    note: j.str('note'),
    splitId: j['split'] is Map ? j.child('split').str('id') : null,
    billId: j.str('bill_id'),
  );

  final String cid;
  final String name;

  /// Số ngoại tệ (đơn vị nhỏ của lô; `fx`, thiếu thì `jpy`); 0 = khoản ₫.
  final double jpy;
  final double vnd;
  final String? date;
  final KhoCostStatus status;
  final bool refund;

  /// Hạn trả của khoản chưa trả (đợt thanh toán NCC).
  final String? dueDate;

  /// Chia đều theo cây (không theo ¥).
  final bool perUnit;
  final String? note;

  /// Nhóm "chia nhiều lô" của khoản (`split.id`, NK-12).
  final String? splitId;

  /// Khoản sinh từ bảng kê phí đại lý (`bill_id`).
  final String? billId;

  bool get open => status != KhoCostStatus.paid;
}

/// Tổng của lô (`totals`). Trường tiền null khi thiếu `kho.cost`.
@immutable
class KhoLotTotals {
  const KhoLotTotals({
    this.units = 0,
    this.received = 0,
    this.missing = 0,
    this.newsQty = 0,
    this.pre = 0,
    this.plannedCosts = 0,
    this.presaleOpen = 0,
    this.goodsYen,
    this.paidYen,
    this.paidInvoiceYen,
    this.paidOutsideYen,
    this.invoiceTargetYen,
    this.outsideTargetYen,
    this.dueYen,
    this.missingYen,
    this.netDueYen,
    this.costBasisVnd,
    this.vatDeductibleVnd,
    this.vatIntoCost = false,
    this.suggestedRate,
    this.perUnitVnd,
    this.plannedVnd,
    this.nextDue,
    this.receivedYen,
    this.perUnitShare,
    this.yenWithoutVnd = 0,
    this.paidVnd,
    this.diffVnd,
    this.readyToClose = false,
    this.fxCurrency,
    this.fxExponent,
  });

  factory KhoLotTotals.fromJson(Map<String, dynamic> j) => KhoLotTotals(
    units: j.intOr('units'),
    received: j.intOr('received'),
    missing: j.intOr('missing'),
    newsQty: j.intOr('news_qty'),
    pre: j.intOr('pre'),
    plannedCosts: j.intOr('planned_costs'),
    presaleOpen: j.intOr('presale_open'),
    // Đa ngành Đợt 4: chỉ đọc `*_fx` (số đơn vị nhỏ của `fx_currency`).
    goodsYen: j.dbl('goods_fx'),
    paidYen: j.dbl('paid_fx'),
    paidInvoiceYen: j.dbl('paid_invoice_fx'),
    paidOutsideYen: j.dbl('paid_outside_fx'),
    invoiceTargetYen: j.dbl('invoice_target_fx'),
    outsideTargetYen: j.dbl('outside_target_fx'),
    dueYen: j.dbl('due_fx'),
    missingYen: j.dbl('missing_fx') ?? j.dbl('missing_yen'),
    netDueYen: j.dbl('net_due_fx') ?? j.dbl('net_due_yen'),
    costBasisVnd: j.dbl('cost_basis_vnd'),
    vatDeductibleVnd: j.dbl('vat_deductible_vnd'),
    vatIntoCost: j.flag('vat_into_cost'),
    suggestedRate: j.dbl('suggested_rate'),
    perUnitVnd: j.dbl('per_unit_vnd'),
    plannedVnd: j.dbl('planned_vnd'),
    nextDue: j.str('next_due'),
    receivedYen: j.dbl('received_fx'),
    perUnitShare: j.dbl('per_unit_share'),
    yenWithoutVnd: j['fx_without_vnd'] != null
        ? j.intOr('fx_without_vnd')
        : j.intOr('yen_without_vnd'),
    paidVnd: j.dbl('paid_vnd'),
    diffVnd: j.dbl('diff_vnd'),
    readyToClose: j.flag('ready_to_close'),
    fxCurrency: FxMoney.iso(j['fx_currency']),
    fxExponent: j['fx_exponent'] is num
        ? (j['fx_exponent'] as num).toInt()
        : null,
  );

  final int units;
  final int received;
  final int missing;
  final int newsQty;
  final int pre;

  /// Số khoản chi Dự kiến / chưa trả (chặn chốt — API #173).
  final int plannedCosts;

  /// Cây chưa về, chưa có khách, đang mở bán trước.
  final int presaleOpen;
  final double? goodsYen;
  final double? paidYen;

  /// Bản Chính 14/12 (API #326): đã trả theo invoice / ngoài invoice và mức
  /// cần trả mỗi phần (đơn vị nhỏ của `fx_currency`). Null ở API cũ hoặc
  /// thiếu `kho.cost` — màn khi đó hiện một dòng "Đã trả" như cũ.
  final double? paidInvoiceYen;
  final double? paidOutsideYen;
  final double? invoiceTargetYen;
  final double? outsideTargetYen;

  /// Còn trả NCC (¥): > 0 còn nợ, < 0 trả trước, 0 đã trả đủ (#10).
  final double? dueYen;

  /// Giá trị hàng báo thiếu theo ngoại tệ lô (Đợt 3 ERP).
  final double? missingYen;

  /// Công nợ ròng sau khi trừ phần hàng báo thiếu.
  final double? netDueYen;
  final double? costBasisVnd;
  final double? vatDeductibleVnd;
  final bool vatIntoCost;
  final double? suggestedRate;
  final double? perUnitVnd;
  final double? plannedVnd;
  final String? nextDue;

  /// ¥ của hàng đã nhận (cây + hàng mới) — mẫu số tỉ lệ chốt.
  final double? receivedYen;

  /// Phần chi phí chia đều cho mỗi cây / chiếc (ước giá vốn một cây).
  final double? perUnitShare;

  /// Khoản Đã trả có ¥ mà chưa ghi số ₫ — chặn chốt (API `close_yen_no_vnd`).
  final int yenWithoutVnd;

  /// ₫ đã trả của các khoản (Chi phí nhập hàng: "Đã chi cho các lô này").
  final double? paidVnd;

  /// Chênh lệch giá vốn ghi sổ (₫) — chỉ khi lô đã trả đủ tiền hàng.
  final double? diffVnd;

  /// Về kho, trả đủ, không khoản dự kiến, chưa chốt: chốt giá vốn được ngay.
  final bool readyToClose;

  /// `totals.fx_currency` / `fx_exponent` (đa ngành Đợt 4) — null ở API cũ.
  final String? fxCurrency;
  final int? fxExponent;
}

/// Một lô (`GET /kho/lots`, `/kho/lots/{id}`).
@immutable
class KhoLot {
  const KhoLot({
    required this.id,
    this.code = '',
    this.supplierName,
    this.invoice,
    this.status = 'ordered',
    this.stageWire,
    this.orderedAt,
    this.eta,
    this.etd,
    this.ata,
    this.receivedAt,
    this.rate,
    this.appliedRate,
    this.closed = false,
    this.closedRate,
    this.inco,
    this.incoPlace,
    this.vatIntoCost,
    this.presale = 0,
    this.closeOverride,
    this.container,
    this.seal,
    this.items = const [],
    this.news = const [],
    this.costs,
    this.totals = const KhoLotTotals(),
    this.files = const [],
    this.supplierId,
    this.deliveredAt,
    this.invoiceYen,
    this.presaleMode,
    this.reclose = false,
    this.forwarderName,
    this.presaleSales = const [],
    this.fxCurrency = FxMoney.legacy,
  });

  factory KhoLot.fromJson(Map<String, dynamic> j) {
    final ship = j.child('ship');
    final ovr = j['close_override'] is Map ? j.child('close_override') : null;
    final totals = KhoLotTotals.fromJson(j.child('totals'));
    return KhoLot(
      id: j.strOr('id', ''),
      code: j.strOr('code', ''),
      supplierName: j.str('supplier_name'),
      invoice: j.str('invoice'),
      status: j.strOr('status', 'ordered'),
      stageWire: j.str('stage'),
      orderedAt: j.str('ordered_at'),
      eta: j.str('eta'),
      etd: ship.str('etd'),
      ata: ship.str('ata'),
      receivedAt: j.str('received_at'),
      rate: j.dbl('rate'),
      appliedRate: j.dbl('applied_rate'),
      closed: j.flag('closed'),
      closedRate: j.dbl('closed_rate'),
      inco: j.str('inco'),
      incoPlace: j.str('inco_place'),
      vatIntoCost: j['vat_into_cost'] is bool
          ? j['vat_into_cost'] as bool
          : null,
      presale: j.intOr('presale'),
      closeOverride: ovr?.str('reason'),
      container: j.str('container'),
      seal: j.str('seal'),
      items: j.mapList('items').map(KhoLotItem.fromJson).toList(),
      news: j.mapList('news').map(KhoLotNews.fromJson).toList(),
      costs: j['costs'] is List
          ? j.mapList('costs').map(KhoLotCost.fromJson).toList()
          : null,
      totals: totals,
      files: khoFilesOf(j['files']),
      supplierId: j.str('supplier_id'),
      deliveredAt: j.str('delivered_at'),
      invoiceYen: j['invoice_fx'] is num
          ? (j['invoice_fx'] as num).round()
          : null,
      presaleMode: j.str('presale_mode'),
      reclose: j['reclose'] is Map,
      forwarderName: ship.str('forwarder_name'),
      presaleSales: [
        for (final x
            in j['presale_sales'] is List
                ? j['presale_sales'] as List
                : const [])
          if (x is String && x.isNotEmpty) x,
      ],
      // Thiếu `fx_currency` (API cũ, lô trước Đợt 4) = JPY.
      fxCurrency: FxMoney.code(j['fx_currency'] ?? totals.fxCurrency),
    );
  }

  final String id;
  final String code;
  final String? supplierName;
  final String? invoice;

  /// `ordered` · `in_transit` · `received`.
  final String status;
  final String? stageWire;
  final String? orderedAt;
  final String? eta;
  final String? etd;
  final String? ata;
  final String? receivedAt;

  /// Tỉ lệ tạm (₫ / 1 đơn vị lớn của [fxCurrency]; lô JPY = ₫/¥) — vắng khi
  /// thiếu `kho.cost`.
  final double? rate;
  final double? appliedRate;
  final bool closed;
  final double? closedRate;
  final String? inco;
  final String? incoPlace;

  /// VAT NK không được khấu trừ → vào giá vốn; null = theo công ty.
  final bool? vatIntoCost;

  /// Mở bán trước: 0 không mở, 1 cả lô, 2 chọn cây.
  final int presale;

  /// Lý do chốt khi còn nợ (nếu lô đã chốt ghi đè).
  final String? closeOverride;
  final String? container;
  final String? seal;
  final List<KhoLotItem> items;
  final List<KhoLotNews> news;

  /// null = thiếu `kho.cost` (API bỏ khoản chi).
  final List<KhoLotCost>? costs;

  /// Chứng từ của lô có loại (Nhập khẩu Đợt 4, NK-14 — `files[]`).
  final List<KhoFile> files;
  final KhoLotTotals totals;

  final String? supplierId;

  /// Ngày giao hàng (NCC giao cho bên vận chuyển), `YYYY-MM-DD`.
  final String? deliveredAt;

  /// Giá trên invoice của cả lô (NK-22; đơn vị nhỏ của [fxCurrency]) — vắng
  /// khi thiếu `kho.cost`.
  final int? invoiceYen;

  /// Mở bán trước theo người: `none` · `admin` · `sales` (null = API cũ).
  final String? presaleMode;

  /// Lô bị mở chốt vì chi phí đổi (NK-08) — "Cần chốt lại".
  final bool reclose;

  /// Đại lý hải quan (`ship.forwarder_name`).
  final String? forwarderName;

  /// Sale được bán trước lô (membership id); rỗng = mọi sale (mức `sales`).
  final List<String> presaleSales;

  /// Ngoại tệ của lô (đa ngành Đợt 4, ISO 4217; thiếu = JPY). Mọi số "yen"
  /// của lô ([KhoLotItem.yen], [KhoLotCost.jpy], [KhoLotTotals.goodsYen]…) là
  /// đơn vị nhỏ của mã này.
  final String fxCurrency;

  /// Số chữ số lẻ của đơn vị nhỏ: `totals.fx_exponent`, thiếu thì theo mã.
  int get fxExponent => FxMoney.exponent(fxCurrency, totals.fxExponent);

  /// ₫ = round(fx × rate ÷ 10^exponent) theo ngoại tệ của lô.
  int toVnd(num fx, num rate) =>
      FxMoney.toVnd(fx, rate, code: fxCurrency, exponent: fxExponent);

  /// Chặng: API trả `stage`; bản cũ chưa có thì suy từ trạng thái (web
  /// `lotStage`).
  KhoLotStage get stage {
    if (status == 'received') return KhoLotStage.received;
    return KhoLotStage.parse(stageWire) ??
        (status == 'in_transit' ? KhoLotStage.onBoard : KhoLotStage.ordered);
  }

  bool get arrived => stage == KhoLotStage.received;

  /// Về kho, chưa chốt giá vốn.
  bool get waitingClose => arrived && !closed;

  /// Số ngày trễ so với ETA (lô chưa về, ETA đã qua); 0 = không trễ.
  int lateDays(String today) {
    final e = eta;
    if (arrived || e == null || e.length < 10 || today.length < 10) return 0;
    final a = DateTime.tryParse(e.substring(0, 10));
    final b = DateTime.tryParse(today.substring(0, 10));
    if (a == null || b == null) return 0;
    final d = b.difference(a).inDays;
    return d > 0 ? d : 0;
  }

  /// Tỉ lệ đang dùng: chốt nếu đã chốt, không thì tạm.
  double? get rateInUse =>
      closed && closedRate != null ? closedRate : (appliedRate ?? rate);

  /// Còn chặn chốt giá vốn (API `KhoLots::close` blockers): còn nợ NCC, còn
  /// khoản chưa trả, hoặc khoản ¥ đã trả mà chưa ghi số ₫ (`yen_without_vnd`).
  bool get closeBlocked =>
      (totals.dueYen ?? 0) > 0 ||
      totals.plannedCosts > 0 ||
      totals.yenWithoutVnd > 0;

  /// Khoản chưa trả — mục "Còn chặn chốt" (hạn trả gần nhất lên đầu).
  List<KhoLotCost> get openCosts {
    final list = [
      for (final c in costs ?? const <KhoLotCost>[])
        if (c.open && !c.refund) c,
    ];
    list.sort((a, b) => (a.dueDate ?? '9999').compareTo(b.dueDate ?? '9999'));
    return list;
  }

  /// Hạn trả gần nhất của tiền hàng ¥ chưa trả (web `nextGoodsDue`).
  String? get nextGoodsDue {
    final due = [
      for (final c in costs ?? const <KhoLotCost>[])
        if (c.open && c.jpy > 0 && c.dueDate != null) c.dueDate!,
    ]..sort();
    return due.firstOrNull;
  }

  /// Hàng mới đã nhận (chiếc).
  int get newsReceived => news.fold(0, (s, n) => s + n.receivedQty);

  /// Cây đang mở bán trước, chưa có khách (lô chưa về).
  List<KhoLotItem> get presaleItems => arrived
      ? const []
      : [
          for (final i in items)
            if (!i.hasPre && (presale == 1 || (presale == 2 && i.presale))) i,
        ];
}

/// Một tài khoản ngân hàng của nhà cung cấp (`accts[]`).
@immutable
class KhoSupplierAccount {
  const KhoSupplierAccount({
    required this.no,
    this.kind = 'company',
    this.owner,
    this.bank,
    this.swift,
  });

  factory KhoSupplierAccount.fromJson(Map<String, dynamic> j) =>
      KhoSupplierAccount(
        no: j.strOr('no', ''),
        kind: j.strOr('kind', 'company'),
        owner: j.str('owner'),
        bank: j.str('bank'),
        swift: j.str('swift'),
      );

  final String no;

  /// `company` · `personal`.
  final String kind;
  final String? owner;
  final String? bank;
  final String? swift;
}

/// Nhà cung cấp Kho mới (`GET /kho/suppliers`, `/kho/suppliers/{id}`) — sổ
/// thật thay `/inventory/suppliers` (gỡ 03/12/2026). Số lô, số cây, còn phải
/// trả tính từ lô ([KhoSupStat], như web `suppliers-page.tsx`).
@immutable
class KhoSupplier {
  const KhoSupplier({
    required this.id,
    this.code = '',
    this.name = '',
    this.type = 'import',
    this.currency = 'JPY',
    this.country,
    this.contact,
    this.phone,
    this.fax,
    this.email,
    this.address,
    this.note,
    this.accounts = const [],
    this.off = false,
    this.rate0,
    this.inco0,
    this.iplace0,
  });

  factory KhoSupplier.fromJson(Map<String, dynamic> j) => KhoSupplier(
    id: j.strOr('id', ''),
    code: j.strOr('code', ''),
    name: j.strOr('name', ''),
    type: j.strOr('type', 'import'),
    currency: FxMoney.iso(j['currency']) ?? 'JPY',
    country: j.str('country'),
    contact: j.str('contact'),
    phone: j.str('phone'),
    fax: j.str('fax'),
    email: j.str('email'),
    address: j.str('address'),
    note: j.str('note'),
    accounts: j.mapList('accts').map(KhoSupplierAccount.fromJson).toList(),
    off: j.flag('off'),
    rate0: j.dbl('rate0'),
    inco0: j.str('inco0'),
    iplace0: j.str('iplace0'),
  );

  final String id;

  /// `NCC001`… (server cấp).
  final String code;
  final String name;

  /// `import` (nhập khẩu) · `domestic` (trong nước).
  final String type;

  /// Tiền mua hàng: mã ISO của API (`JPY`, `USD`, `CNY`… hoặc `VND`) — giữ
  /// nguyên mã, không ép về JPY (đa ngành Đợt 4).
  final String currency;
  final String? country;
  final String? contact;
  final String? phone;
  final String? fax;
  final String? email;
  final String? address;
  final String? note;
  final List<KhoSupplierAccount> accounts;

  /// Ngừng giao dịch.
  final bool off;

  /// Mặc định cho lô mới của NCC (thiết kế D:157): tỉ lệ tạm tính ₫/¥, điều
  /// kiện giao, địa điểm giao.
  final double? rate0;
  final String? inco0;
  final String? iplace0;

  String get typeLabel => type == 'domestic' ? 'Trong nước' : 'Nhập khẩu';
}
