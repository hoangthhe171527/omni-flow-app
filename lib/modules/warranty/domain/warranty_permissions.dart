import '../../../security/permissions/access_policy.dart';

/// Quyền Bảo hành (`warranty.*`).
abstract final class WarrantyPermissions {
  static const read = 'warranty.read';
  static const write = 'warranty.write';
  static const manage = 'warranty.manage';

  static const readOnly = [read];
}

/// Việc người dùng làm được ở Bảo hành. Người chỉ có `warranty.read` thấy cây
/// và yêu cầu của đơn mình; nút trên từng yêu cầu theo `can` của máy chủ.
class WarrantyAccess {
  const WarrantyAccess({
    this.read = false,
    this.write = false,
    this.manage = false,
  });

  factory WarrantyAccess.of(AccessPolicy p) => WarrantyAccess(
    read: p.can(WarrantyPermissions.read),
    write: p.can(WarrantyPermissions.write),
    manage: p.can(WarrantyPermissions.manage),
  );

  final bool read;
  final bool write;
  final bool manage;
}
