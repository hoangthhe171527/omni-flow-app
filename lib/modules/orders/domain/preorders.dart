import 'package:flutter/foundation.dart';

import '../../../core/utils/json.dart';

/// Bán hàng › Đơn đặt trước (rà soát Kho/NK/Bán hàng Đợt 5, câu 36–37, 39–40
/// — duyệt 02/12/2026): `GET /sales/preorders` (API #188). Chỉ đơn còn mở có
/// hàng CHƯA VỀ, gom theo lô (lô trễ lên đầu — server xếp). Quyền + phạm vi
/// như danh sách đơn.

/// Hạn giữ của đơn chưa cọc (`hold_state`); đơn có cọc luôn [none].
enum PreorderHold {
  none,

  /// Còn ≤ 2 ngày.
  soon,
  overdue;

  static PreorderHold parse(Object? raw) => switch (raw) {
    'soon' => soon,
    'overdue' => overdue,
    _ => none,
  };
}

/// Loại giá của khách (`price_tier`, câu 39): Đại lý → giá sỉ.
enum PriceTierOfCustomer {
  dealer('dealer', 'Đại lý'),
  retail('retail', 'Lẻ'),
  ctv('ctv', 'GV-CTV');

  const PriceTierOfCustomer(this.wire, this.label);
  final String wire;
  final String label;

  static PriceTierOfCustomer? parse(Object? raw) =>
      values.where((t) => t.wire == raw).firstOrNull;
}

/// Một đơn dưới một lô.
@immutable
class PreorderOrder {
  const PreorderOrder({
    required this.id,
    this.code = '',
    this.customerName = '',
    this.tier,
    this.value = 0,
    this.deposited = 0,
    this.remaining = 0,
    this.arrived = 0,
    this.total = 0,
    this.holdUntil,
    this.hold = PreorderHold.none,
    this.waitingHere = 0,
  });

  factory PreorderOrder.fromJson(Map<String, dynamic> j) => PreorderOrder(
    id: j.strOr('id', ''),
    code: j.strOr('code', ''),
    customerName: j.str('customer_name') ?? j.strOr('code', ''),
    tier: PriceTierOfCustomer.parse(j['price_tier']),
    value: j.dbl('value') ?? 0,
    deposited: j.dbl('deposited') ?? 0,
    remaining: j.dbl('remaining') ?? 0,
    arrived: j.intOr('arrived'),
    total: j.intOr('total'),
    holdUntil: j.str('hold_until'),
    hold: PreorderHold.parse(j['hold_state']),
    waitingHere: j.intOr('waiting_here'),
  );

  final String id;
  final String code;
  final String customerName;
  final PriceTierOfCustomer? tier;
  final double value;
  final double deposited;
  final double remaining;

  /// Cây đã về / tổng cây của đơn.
  final int arrived;
  final int total;

  /// Y-m-d; chỉ có ý nghĩa khi chưa cọc.
  final String? holdUntil;
  final PreorderHold hold;

  /// Số cây của đơn đang chờ ở lô này.
  final int waitingHere;

  bool get hasDeposit => deposited > 0;
}

/// Một lô đang về có đơn đặt trước.
@immutable
class PreorderLot {
  const PreorderLot({
    required this.lotId,
    this.lotCode = '',
    this.eta,
    this.stage,
    this.late = false,
    this.unitsWaiting = 0,
    this.orders = const [],
  });

  factory PreorderLot.fromJson(Map<String, dynamic> j) => PreorderLot(
    lotId: j.strOr('lot_id', ''),
    lotCode: j.strOr('lot_code', ''),
    eta: j.str('eta'),
    stage: j.str('stage'),
    late: j.flag('late'),
    unitsWaiting: j.intOr('units_waiting'),
    orders: j.mapList('orders').map(PreorderOrder.fromJson).toList(),
  );

  final String lotId;
  final String lotCode;
  final String? eta;

  /// Chặng của lô (`ordered` · `on_board` …).
  final String? stage;
  final bool late;
  final int unitsWaiting;
  final List<PreorderOrder> orders;
}

/// Một dòng còn mở bán trước của lô: cây gom theo model ([iids]) hoặc một
/// dòng hàng mới chờ lô ([nid], `presale_items[]`, treo A1).
@immutable
class PresaleEntry {
  const PresaleEntry({
    required this.label,
    this.iids = const [],
    this.nid,
    this.openQty = 0,
    this.ws,
    this.rt,
  });

  final String label;
  final List<String> iids;
  final String? nid;
  final int openQty;
  final double? ws;
  final double? rt;

  bool get isItem => nid != null;
  int get open => isItem ? openQty : iids.length;
}

/// Lô còn mở bán trước — gom từ `presale[]` (mỗi phần tử một cây chưa có
/// khách) và `presale_items[]` (hàng mới còn `open_qty`).
@immutable
class PresaleLot {
  const PresaleLot({
    required this.lotId,
    this.lotCode = '',
    this.eta,
    this.entries = const [],
  });

  final String lotId;
  final String lotCode;
  final String? eta;

  /// Cây theo model (thứ tự gặp), rồi hàng mới.
  final List<PresaleEntry> entries;

  /// Model → số cây (chỉ cây).
  Map<String, int> get models => {
    for (final e in entries)
      if (!e.isItem) e.label: e.iids.length,
  };

  int get units => [
    for (final e in entries)
      if (!e.isItem) e.iids.length,
  ].fold(0, (a, b) => a + b);

  /// Số chiếc hàng mới còn đặt được.
  int get items => [
    for (final e in entries)
      if (e.isItem) e.openQty,
  ].fold(0, (a, b) => a + b);
}

/// `GET /sales/preorders`.
@immutable
class Preorders {
  const Preorders({
    this.orders = 0,
    this.unitsWaiting = 0,
    this.itemsWaiting = 0,
    this.value = 0,
    this.deposited = 0,
    this.remaining = 0,
    this.lots = const [],
    this.presale = const [],
  });

  factory Preorders.fromJson(Map<String, dynamic> j) {
    final t = j.child('totals');
    // lot_id → (mã, dự kiến, model → cây, hàng mới) theo thứ tự gặp.
    final heads = <String, (String, String?)>{};
    final byModel = <String, Map<String, List<Map<String, dynamic>>>>{};
    final items = <String, List<PresaleEntry>>{};
    void head(Map<String, dynamic> p) => heads.putIfAbsent(
      p.strOr('lot_id', ''),
      () => (p.strOr('lot_code', ''), p.str('eta')),
    );
    for (final p in j.mapList('presale')) {
      head(p);
      final model = p.strOr('model', p.strOr('brand', ''));
      byModel
          .putIfAbsent(p.strOr('lot_id', ''), () => {})
          .putIfAbsent(model, () => [])
          .add(p);
    }
    for (final p in j.mapList('presale_items')) {
      final open = p.intOr('open_qty');
      if (open < 1) continue;
      head(p);
      items
          .putIfAbsent(p.strOr('lot_id', ''), () => [])
          .add(
            PresaleEntry(
              label: [
                p.str('brand'),
                p.str('model'),
              ].whereType<String>().where((x) => x.isNotEmpty).join(' '),
              nid: p.strOr('nid', ''),
              openQty: open,
              ws: p.dbl('ws'),
              rt: p.dbl('rt'),
            ),
          );
    }
    final presale = [
      for (final MapEntry(key: id, value: (code, eta)) in heads.entries)
        PresaleLot(
          lotId: id,
          lotCode: code,
          eta: eta,
          entries: [
            for (final MapEntry(key: model, value: rows)
                in (byModel[id] ?? const {}).entries)
              PresaleEntry(
                label: model,
                iids: [for (final r in rows) r.strOr('iid', '')],
                ws: rows.first.dbl('ws'),
                rt: rows.first.dbl('rt'),
              ),
            ...?items[id],
          ],
        ),
    ];
    return Preorders(
      orders: t.intOr('orders'),
      unitsWaiting: t.intOr('units_waiting'),
      itemsWaiting: t.intOr('items_waiting'),
      value: t.dbl('value') ?? 0,
      deposited: t.dbl('deposited') ?? 0,
      remaining: t.dbl('remaining') ?? 0,
      lots: j.mapList('lots').map(PreorderLot.fromJson).toList(),
      presale: presale,
    );
  }

  final int orders;
  final int unitsWaiting;
  final int itemsWaiting;
  final double value;
  final double deposited;
  final double remaining;
  final List<PreorderLot> lots;
  final List<PresaleLot> presale;
}
