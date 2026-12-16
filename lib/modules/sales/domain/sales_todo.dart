import 'package:flutter/foundation.dart';

import '../../../core/utils/json.dart';

/// Quyền, cờ của Bán hàng trên app (chép API `Crm/Interfaces/routes.php`).
abstract final class SalesPermissions {
  /// `GET /sales/todo` — cùng quyền màn Việc cần làm cũ.
  static const todoRead = 'analytics.sales_action.read';

  /// Duyệt đơn (`PATCH /orders/{id}/status`).
  static const ordersWrite = 'orders.write';

  /// `GET /sales/summary` (Tổng quan bán hàng): `.read.all` → cả công ty,
  /// `.read` → phần của mình / nhóm mình quản lý.
  static const overviewRead = [
    'crm.sales_overview.read',
    'crm.sales_overview.read.all',
  ];

  /// `GET /sales/process`: người có một trong ba quyền.
  static const processRead = [
    todoRead,
    'crm.sales_overview.read',
    'crm.sales_overview.read.all',
  ];
}

/// Cờ của `GET /sales/todo` (`feature:crm_sales_action`).
const salesTodoFeature = 'crm_sales_action';

/// Cờ của `GET /sales/summary` (`feature:crm_overview`).
const salesOverviewFeature = 'crm_overview';

/// Bốn nhóm đơn của `GET /sales/todo`, theo thứ tự trên màn.
enum SalesTodoKind {
  wait('Chờ duyệt', 'Đơn đã tạo, chờ quản lý duyệt'),
  hold(
    'Giữ hàng quá hạn chưa cọc',
    'Đơn đã duyệt, quá ngày giữ hàng mà chưa thu cọc',
  ),
  ship('Giao hàng', 'Đơn đã xác nhận nhưng chưa giao hết cho khách'),
  owe('Thu tiền', 'Đơn khách còn nợ');

  const SalesTodoKind(this.title, this.hint);

  final String title;
  final String hint;
}

/// Một đơn trong nhóm (`salesTodoOrderSchema` của web).
@immutable
class SalesTodoOrder {
  const SalesTodoOrder({
    required this.id,
    required this.status,
    required this.total,
    required this.paid,
    required this.outstanding,
    this.code,
    this.rep,
    this.repName,
    this.customerName,
    this.customerTier,
    this.product,
    this.createdAt,
    this.holdUntil,
    this.belowCost = false,
  });

  factory SalesTodoOrder.fromJson(Map<String, dynamic> j) => SalesTodoOrder(
    id: j.str('id') ?? '',
    code: j.str('code'),
    status: j.str('status') ?? '',
    rep: j.str('rep'),
    repName: j.str('rep_name'),
    customerName: j.str('customer_name'),
    customerTier: j.str('customer_tier'),
    product: j.str('product'),
    total: (j.dbl('total') ?? 0).round(),
    paid: (j.dbl('paid') ?? 0).round(),
    outstanding: (j.dbl('outstanding') ?? 0).round(),
    createdAt: _day(j['created_at']),
    holdUntil: _day(j['hold_until']),
    belowCost: j.flag('below_cost'),
  );

  final String id;
  final String? code;
  final String status;

  /// Id người bán; null = đơn chưa giao cho ai.
  final String? rep;
  final String? repName;
  final String? customerName;

  /// `price_tier` của khách (`dealer` / `retail` / …).
  final String? customerTier;

  /// Tên hàng gộp sẵn của server.
  final String? product;
  final int total;
  final int paid;
  final int outstanding;
  final DateTime? createdAt;

  /// Hạn giữ hàng (nhóm `hold`).
  final DateTime? holdUntil;

  /// Giá bán dưới giá vốn — quản lý nên xem trước khi duyệt.
  final bool belowCost;

  /// "Bán sỉ" / "Bán lẻ"; loại khác không ghi.
  String? get tierLabel => switch (customerTier) {
    'dealer' => 'Bán sỉ',
    'retail' => 'Bán lẻ',
    _ => null,
  };

  /// Trạng thái đọc được (chép `crm.json` `orderStatus` của web).
  String get statusLabel => switch (status) {
    'new' => 'Mới',
    'pending' => 'Chờ xử lý',
    'processing' || 'awaiting' || 'partial' => 'Đã chốt',
    'ready' => 'Sẵn sàng giao',
    'delivered' => 'Đã giao',
    'completed' => 'Hoàn tất',
    'cancelled' => 'Đã huỷ',
    'merged' => 'Đã gộp',
    _ => status,
  };

  /// Số ngày đã quá hạn giữ (so với [today]); 0 khi chưa quá hoặc không hạn.
  int holdOverdueDays(DateTime today) {
    final h = holdUntil;
    if (h == null) return 0;
    final d = DateTime(
      today.year,
      today.month,
      today.day,
    ).difference(DateTime(h.year, h.month, h.day)).inDays;
    return d > 0 ? d : 0;
  }
}

/// `GET /sales/todo`: đơn còn việc chia bốn nhóm, cùng định nghĩa số ở Tổng
/// quan bán hàng. Một đơn có thể vừa ở `ship`, `hold` vừa ở `owe`. Mỗi nhóm
/// tối đa 200 đơn (cũ trước) — [truncated] báo danh sách bị cắt, số đếm vẫn đủ.
@immutable
class SalesTodo {
  const SalesTodo({
    required this.counts,
    required this.oweAmount,
    required this.groups,
    this.scopeUserIds,
    this.truncated = false,
  });

  factory SalesTodo.fromJson(Map<String, dynamic> j) {
    final c = _map(j['counts']);
    final g = _map(j['groups']);
    final scope = j['scope_user_ids'];
    return SalesTodo(
      counts: {for (final k in SalesTodoKind.values) k: c.intOr(k.name)},
      oweAmount: (c.dbl('owe_amount') ?? 0).round(),
      groups: {
        for (final k in SalesTodoKind.values)
          k: g.mapList(k.name).map(SalesTodoOrder.fromJson).toList(),
      },
      scopeUserIds: scope is List ? [for (final s in scope) '$s'] : null,
      truncated: j.flag('truncated'),
    );
  }

  final Map<SalesTodoKind, int> counts;

  /// Tổng còn nợ của nhóm Thu tiền.
  final int oweAmount;
  final Map<SalesTodoKind, List<SalesTodoOrder>> groups;

  /// Người trong phạm vi xem; null = cả công ty.
  final List<String>? scopeUserIds;
  final bool truncated;

  int count(SalesTodoKind k) => counts[k] ?? 0;
  List<SalesTodoOrder> orders(SalesTodoKind k) => groups[k] ?? const [];

  /// Người xem chọn được "Cả đội" / từng sale khi phạm vi > 1 người.
  bool get canPickPeople => scopeUserIds == null || scopeUserIds!.length > 1;

  /// Người có đơn trong các nhóm, xếp theo tên (như web `todoPeople`).
  List<({String id, String? name})> get people {
    final seen = <String, String?>{};
    for (final k in SalesTodoKind.values) {
      for (final o in orders(k)) {
        final rep = o.rep;
        if (rep != null && !seen.containsKey(rep)) seen[rep] = o.repName;
      }
    }
    return [for (final e in seen.entries) (id: e.key, name: e.value)]
      ..sort((a, b) => (a.name ?? '').compareTo(b.name ?? ''));
  }
}

Map<String, dynamic> _map(Object? v) =>
    v is Map ? v.cast<String, dynamic>() : const {};

DateTime? _day(Object? v) {
  if (v is! String || v.isEmpty) return null;
  return DateTime.tryParse(v)?.toLocal();
}
