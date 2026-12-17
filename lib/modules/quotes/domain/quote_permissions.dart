import '../../../security/permissions/access_policy.dart';

/// Quyền Báo giá (`crm.quotes.*`).
abstract final class QuotePermissions {
  static const base = 'crm.quotes';

  static const anyRead = [
    '$base.read',
    '$base.read.own',
    '$base.read.team',
    '$base.read.all',
  ];
  static const create = '$base.create';
  static const update = '$base.update';
  static const delete = '$base.delete';

  /// Ghi khách đồng ý / từ chối, lên đơn.
  static const approve = '$base.approve';
}

/// Việc người dùng làm được với báo giá.
class QuoteAccess {
  const QuoteAccess({
    required this.create,
    required this.update,
    required this.delete,
    required this.answer,
    required this.orders,
  });

  factory QuoteAccess.of(AccessPolicy p) => QuoteAccess(
    create: p.can(QuotePermissions.create),
    update: p.can(QuotePermissions.update),
    delete: p.can(QuotePermissions.delete),
    answer: p.can(QuotePermissions.approve),
    orders: p.can('orders.read'),
  );

  final bool create;
  final bool update;
  final bool delete;
  final bool answer;
  final bool orders;
}
