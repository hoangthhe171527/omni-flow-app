import 'package:flutter/foundation.dart';

import '../../../security/permissions/access_policy.dart';

/// Quyền Kho hàng. Kho cũ (`/inventory/*`) đã gỡ ngày 03/12/2026: mọi màn Kho
/// là Kho mới (`/kho/*`, capability `kho`, quyền `kho.read`). Hai quyền
/// `inventory.*` còn lại là quyền của API Đơn hàng: tạo đơn từ cây
/// (`POST /orders/from-units`) và gỡ cây khỏi đơn đòi `inventory.reserve`.
abstract final class InventoryPermissions {
  /// Đọc Kho mới — route và mục menu của mọi màn Kho đòi quyền này.
  static const read = 'kho.read';

  /// Khả năng API (`/auth/context` → `api_capabilities`). Thiếu = API chưa có
  /// Kho mới: ẩn mọi lối vào, không gọi request nào.
  static const capability = 'kho';

  /// Bán từ cây / gỡ cây khỏi đơn (API Đơn hàng).
  static const reserve = 'inventory.reserve';

  /// Tạo đơn từ cây (`POST /orders/from-units`) cần thêm quyền ghi đơn.
  static const ordersWrite = 'orders.write';

  /// Menu và route cùng một yêu cầu — deep link không lách được lớp ẩn.
  static const List<String> readOnly = [read];

  static const List<String> all = [
    read,
    'kho.write',
    'kho.adjust',
    'kho.cost',
    'kho.close',
    reserve,
  ];
}

/// Quyền đọc Kho mới (`/kho/*`) — route của các màn Kho đòi quyền này.
abstract final class KhoMoiReadAccess {
  static const read = InventoryPermissions.read;
}

/// Quyền bán của người đang đăng nhập. Thiếu capability `kho` → mọi quyền
/// false.
@immutable
class InventoryPerms {
  const InventoryPerms({
    this.read = false,
    this.reserve = false,
    this.sell = false,
  });

  /// [supports]: API có capability tên này không (`Session.apiSupports`).
  factory InventoryPerms.from({
    required bool Function(String capability) supports,
    required AccessPolicy policy,
  }) {
    final read =
        supports(InventoryPermissions.capability) &&
        policy.can(InventoryPermissions.read);
    final reserve = read && policy.can(InventoryPermissions.reserve);
    return InventoryPerms(
      read: read,
      reserve: reserve,
      sell: reserve && policy.can(InventoryPermissions.ordersWrite),
    );
  }

  static const none = InventoryPerms();

  /// Có capability `kho` + `kho.read` — được vào Kho.
  final bool read;

  /// Gỡ cây khỏi đơn (`inventory.reserve`).
  final bool reserve;

  /// Tạo đơn từ cây (cần thêm `orders.write`).
  final bool sell;
}
