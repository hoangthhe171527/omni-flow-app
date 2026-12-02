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

/// Lô còn mở bán trước (cây chưa có khách) — gom từ `presale[]` (mỗi phần tử
/// một cây).
@immutable
class PresaleLot {
  const PresaleLot({
    required this.lotId,
    this.lotCode = '',
    this.models = const {},
  });

  final String lotId;
  final String lotCode;

  /// Model → số cây, theo thứ tự gặp.
  final Map<String, int> models;

  int get units => models.values.fold(0, (a, b) => a + b);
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
    final presale = <String, PresaleLot>{};
    for (final p in j.mapList('presale')) {
      final id = p.strOr('lot_id', '');
      final cur =
          presale[id] ??
          PresaleLot(lotId: id, lotCode: p.strOr('lot_code', ''));
      final model = p.strOr('model', p.strOr('brand', ''));
      presale[id] = PresaleLot(
        lotId: id,
        lotCode: cur.lotCode,
        models: {...cur.models, model: (cur.models[model] ?? 0) + 1},
      );
    }
    return Preorders(
      orders: t.intOr('orders'),
      unitsWaiting: t.intOr('units_waiting'),
      itemsWaiting: t.intOr('items_waiting'),
      value: t.dbl('value') ?? 0,
      deposited: t.dbl('deposited') ?? 0,
      remaining: t.dbl('remaining') ?? 0,
      lots: j.mapList('lots').map(PreorderLot.fromJson).toList(),
      presale: presale.values.toList(),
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
