import '../../../security/permissions/access_policy.dart';
import '../../../security/permissions/resource_access.dart';

abstract final class OpportunityPermissions {
  static const base = 'crm.sales_opportunities';

  static const read = '$base.read';
  static const readOwn = '$base.read.own';
  static const readTeam = '$base.read.team';
  static const readAll = '$base.read.all';
  static const create = '$base.create';
  static const update = '$base.update';
  static const delete = '$base.delete';

  static const anyRead = [read, readOwn, readTeam, readAll];

  static const all = [read, readOwn, readTeam, readAll, create, update, delete];

  static ResourceAccess of(AccessPolicy policy) => policy.crud(base);
}
