import 'package:flutter/foundation.dart';

import '../../../security/session/session.dart';

/// Quyền KPI dùng chung (omni-flow-api `modules/Kpi/Interfaces/routes.php`,
/// omni-flow-docs/api/kpi-chung/00 §2 "Quyền"): `kpi.self` xem của mình, `kpi.read` xem đội /
/// người mình quản lý, `kpi.read.all`, `kpi.manage` ghi thưởng / phạt,
/// `kpi.close` chốt.
abstract final class KpiPermissions {
  static const self = 'kpi.self';
  static const read = 'kpi.read';
  static const readAll = 'kpi.read.all';
  static const manage = 'kpi.manage';
  static const close = 'kpi.close';

  static const all = [self, read, readAll, manage, close];

  /// `/kpi/my`, `/kpi/metrics`; và `/kpi/plans/{id}`, `/entries` của chỉ
  /// tiêu có mình (chủ chỉ tiêu / thành viên đội với `kpi.self`, API #161).
  static const anyView = all;

  /// `/kpi/overview`, chỉ tiêu của người / đội mình quản lý.
  static const team = [read, readAll, manage, close];
}

/// Cờ công ty (`/auth/context` → `features`).
abstract final class KpiFlags {
  static const kpi = 'kpi';
}

/// Khả năng API (`/auth/context` → `api_capabilities`).
abstract final class KpiCapabilities {
  static const core = 'kpi.core';

  /// Thanh KPI tháng của bảng việc (`GET /projects/{id}/kpi`).
  static const board = 'kpi.board';
}

/// Những gì phiên làm được với KPI dùng chung — đủ BA điều: cờ `kpi` bật, API
/// có `kpi.core`, và có quyền. Thiếu một là ẩn.
@immutable
class KpiAccess {
  const KpiAccess({
    this.on = false,
    this.self = false,
    this.read = false,
    this.manage = false,
  });

  factory KpiAccess.of(Session s) {
    final on =
        s.featureEnabled(KpiFlags.kpi) && s.apiSupports(KpiCapabilities.core);
    if (!on) return const KpiAccess();
    final p = s.policy;
    return KpiAccess(
      on: true,
      self: p.canAny(KpiPermissions.anyView),
      read: p.canAny(KpiPermissions.team),
      manage: p.can(KpiPermissions.manage),
    );
  }

  /// Công ty bật KPI dùng chung và API có `kpi.core` (chưa xét quyền).
  final bool on;

  /// KPI của tôi, thẻ trang chủ, bằng chứng của chỉ tiêu có mình.
  final bool self;

  /// Bảng kỳ của đội mình quản lý, Trưởng đội.
  final bool read;

  /// Ghi / hoàn tác thưởng, phạt.
  final bool manage;

  @override
  bool operator ==(Object other) =>
      other is KpiAccess &&
      other.on == on &&
      other.self == self &&
      other.read == read &&
      other.manage == manage;

  @override
  int get hashCode => Object.hash(on, self, read, manage);
}
