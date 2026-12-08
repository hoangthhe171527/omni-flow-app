import '../permissions/access_policy.dart';
import 'sales_policy.dart';

enum SessionStatus {
  /// Still reading storage — the router must not redirect yet.
  restoring,

  /// Signed in but no tenant chosen: the workspace picker owns the screen.
  tenantPending,
  authenticated,
  unauthenticated,

  /// Was authenticated, then the API answered 401. Shown as "phiên đã hết hạn".
  expired,
}

class SessionUser {
  const SessionUser({
    required this.id,
    required this.fullName,
    required this.email,
    this.phone,
    this.avatarUrl,
    this.locale,
    this.background,
  });

  final String id;
  final String fullName;
  final String email;
  final String? phone;
  final String? avatarUrl;
  final String? locale;

  /// Tên nền cả app người này đã chọn (`OmniBackdrops`), null = mặc định.
  final String? background;
}

class SessionTenant {
  const SessionTenant({required this.id, required this.name, this.code});

  final String id;
  final String name;
  final String? code;
}

class SessionRole {
  const SessionRole({required this.id, required this.slug, required this.name});

  final String id;
  final String slug;
  final String name;
}

/// Everything the app knows about who is using it.
///
/// Note what is *not* here: no `MobileRole` enum. Roles are tenant-configurable
/// on the server, so mapping them to a fixed client-side enum — and then
/// branching the whole UI on it — breaks the moment a tenant renames or adds
/// one. The UI branches on [policy] (permissions) instead; [roles] is kept only
/// for display and support diagnostics.
class Session {
  const Session({
    required this.status,
    this.user,
    this.tenant,
    this.membershipId,
    this.roles = const [],
    this.policy = const AccessPolicy.empty(),
    this.features = const {},
    this.apiCapabilities = const {},
    this.isPlatformAdmin = false,
    this.mustChangePassword = false,
    this.salesPolicy = const SalesPolicy(),
  });

  const Session.restoring() : this(status: SessionStatus.restoring);

  const Session.unauthenticated() : this(status: SessionStatus.unauthenticated);

  const Session.expired() : this(status: SessionStatus.expired);

  final SessionStatus status;
  final SessionUser? user;
  final SessionTenant? tenant;
  final String? membershipId;
  final List<SessionRole> roles;
  final AccessPolicy policy;

  /// Cờ tính năng của workspace (`/auth/context` → `features`, MS-I33).
  /// Khoá THIẾU nghĩa là bật — API cũ không gửi khoá này thì mọi module hiện.
  final Map<String, bool> features;

  /// [key] null = mục không gắn cờ, luôn bật.
  bool featureEnabled(String? key) => key == null || features[key] != false;

  /// Khả năng của BẢN API đang chạy (`/auth/context` → `api_capabilities`,
  /// danh sách chuỗi như `tasks.pin`; tên ở `ApiCapability`). NGƯỢC với
  /// [features]: khoá THIẾU nghĩa là CHƯA CÓ — API cũ hay API vừa lùi bản
  /// không gửi gì thì mọi nút phụ thuộc đều ẩn.
  final Set<String> apiCapabilities;

  /// Quản trị tổng (`/auth/me` → `is_platform_admin`, danh sách trên máy chủ):
  /// thấy dòng "Quản trị tổng" ở Tài khoản. API cũ không gửi = false.
  final bool isPlatformAdmin;

  /// Quản trị tổng vừa cấp mật khẩu tạm (`/auth/me` → `must_change_password`):
  /// app chặn bằng hộp đổi mật khẩu tới khi đổi xong.
  final bool mustChangePassword;

  /// Giữ hàng của đơn chưa cọc (`/auth/context` → `sales_policy`). API cũ
  /// không gửi = mặc định 7 ngày, không chặn.
  final SalesPolicy salesPolicy;

  /// API đang chạy có khả năng [name] không. Thiếu = không.
  bool apiSupports(String name) => apiCapabilities.contains(name);

  bool get isRestoring => status == SessionStatus.restoring;

  bool get isAuthenticated => status == SessionStatus.authenticated;

  bool get needsTenant => status == SessionStatus.tenantPending;

  /// Signed in at the token level — true both before and after a tenant is picked.
  bool get hasCredentials => isAuthenticated || needsTenant;

  String get displayName => user?.fullName ?? '';

  String get roleLabel =>
      roles.isEmpty ? 'Thành viên' : roles.map((r) => r.name).join(', ');

  Session copyWith({
    SessionStatus? status,
    SessionUser? user,
    SessionTenant? tenant,
    String? membershipId,
    List<SessionRole>? roles,
    AccessPolicy? policy,
    Map<String, bool>? features,
    Set<String>? apiCapabilities,
    bool? isPlatformAdmin,
    bool? mustChangePassword,
    SalesPolicy? salesPolicy,
  }) {
    return Session(
      status: status ?? this.status,
      user: user ?? this.user,
      tenant: tenant ?? this.tenant,
      membershipId: membershipId ?? this.membershipId,
      roles: roles ?? this.roles,
      policy: policy ?? this.policy,
      features: features ?? this.features,
      apiCapabilities: apiCapabilities ?? this.apiCapabilities,
      isPlatformAdmin: isPlatformAdmin ?? this.isPlatformAdmin,
      mustChangePassword: mustChangePassword ?? this.mustChangePassword,
      salesPolicy: salesPolicy ?? this.salesPolicy,
    );
  }
}
