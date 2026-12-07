import 'package:intl/intl.dart';

import '../../../core/network/api_envelope.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';

/// Quản trị tổng (API `/api/v1/platform/*`, chỉ quản trị tổng) — artifact app
/// đã duyệt 07/12/2026: Công ty · Tài khoản · Sao lưu.

enum TenantStatus {
  active('Đang dùng'),
  trial('Dùng thử'),
  suspended('Tạm ngưng'),
  inactive('Ngưng');

  const TenantStatus(this.label);
  final String label;

  static TenantStatus parse(String? v) => TenantStatus.values.firstWhere(
    (s) => s.name == v,
    orElse: () => TenantStatus.inactive,
  );
}

enum UserStatus {
  active('Hoạt động'),
  suspended('Đã khoá'),
  pendingVerification('Chờ xác minh'),
  inactive('Ngưng');

  const UserStatus(this.label);
  final String label;

  String get api => this == pendingVerification ? 'pending_verification' : name;

  static UserStatus parse(String? v) => UserStatus.values.firstWhere(
    (s) => s.api == v,
    orElse: () => UserStatus.inactive,
  );
}

enum BackupKind {
  auto('tự động'),
  manual('bấm tay'),
  beforeDelete('trước khi xoá');

  const BackupKind(this.label);
  final String label;

  static BackupKind parse(String? v) => switch (v) {
    'manual' => manual,
    'before_delete' => beforeDelete,
    _ => auto,
  };
}

enum BackupStatus {
  queued('Đang chờ'),
  running('Đang chạy'),
  done('Xong'),
  failed('Lỗi');

  const BackupStatus(this.label);
  final String label;

  static BackupStatus parse(String? v) => BackupStatus.values.firstWhere(
    (s) => s.name == v,
    orElse: () => BackupStatus.queued,
  );
}

class LastBackup {
  const LastBackup({
    required this.id,
    required this.status,
    required this.kind,
    this.sizeBytes,
    this.createdAt,
    this.finishedAt,
  });

  factory LastBackup.fromJson(Map<String, dynamic> j) => LastBackup(
    id: j.strOr('id', ''),
    status: BackupStatus.parse(j.str('status')),
    kind: BackupKind.parse(j.str('kind')),
    sizeBytes: j['size_bytes'] is num ? (j['size_bytes'] as num).toInt() : null,
    createdAt: DateUtilsX.parse(j['created_at']),
    finishedAt: DateUtilsX.parse(j['finished_at']),
  );

  final String id;
  final BackupStatus status;
  final BackupKind kind;
  final int? sizeBytes;
  final DateTime? createdAt;
  final DateTime? finishedAt;
}

class PlatformTenant {
  const PlatformTenant({
    required this.id,
    required this.code,
    required this.name,
    required this.status,
    required this.memberCount,
    this.lastActivityAt,
    this.lastBackup,
    this.apps = const [],
    this.createdAt,
  });

  factory PlatformTenant.fromJson(Map<String, dynamic> j) => PlatformTenant(
    id: j.strOr('id', ''),
    code: j.strOr('code', ''),
    name: j.strOr('name', j.strOr('code', '')),
    status: TenantStatus.parse(j.str('status')),
    memberCount: j.intOr('member_count'),
    lastActivityAt: DateUtilsX.parse(j['last_activity_at']),
    lastBackup: j['last_backup'] is Map
        ? LastBackup.fromJson(j.child('last_backup'))
        : null,
    apps: [
      for (final a in j.mapList('apps')) a.strOr('name', a.strOr('key', '')),
    ],
    createdAt: DateUtilsX.parse(j['created_at']),
  );

  final String id;
  final String code;
  final String name;
  final TenantStatus status;

  /// Thành viên đang hoạt động.
  final int memberCount;
  final DateTime? lastActivityAt;
  final LastBackup? lastBackup;

  /// Tên ứng dụng đang bật theo cờ công ty, đúng thứ tự menu.
  final List<String> apps;
  final DateTime? createdAt;

  bool get backupFailed => lastBackup?.status == BackupStatus.failed;
  bool get stopped =>
      status == TenantStatus.suspended || status == TenantStatus.inactive;

  /// Nhóm "Cần xem" đầu danh sách: sao lưu lỗi, tạm ngưng / ngưng.
  bool get needsAttention => backupFailed || stopped;
}

class PlatformUserCompany {
  const PlatformUserCompany({
    required this.tenantId,
    required this.name,
    this.jobTitle,
  });

  final String tenantId;
  final String name;
  final String? jobTitle;
}

class PlatformUser {
  const PlatformUser({
    required this.id,
    required this.fullName,
    required this.email,
    required this.status,
    required this.isPlatformAdmin,
    required this.activeSessions,
    required this.companies,
    this.phone,
    this.authSource,
    this.hasPassword = true,
    this.lastUsedAt,
    this.createdAt,
  });

  factory PlatformUser.fromJson(Map<String, dynamic> j) => PlatformUser(
    id: j.strOr('id', ''),
    fullName: j.strOr('full_name', j.strOr('email', '')),
    email: j.strOr('email', ''),
    phone: j.str('phone'),
    status: UserStatus.parse(j.str('status')),
    authSource: j.str('auth_source'),
    hasPassword: j.flag('has_password', fallback: true),
    isPlatformAdmin: j.flag('is_platform_admin'),
    activeSessions: j.intOr('active_sessions'),
    lastUsedAt: DateUtilsX.parse(j['last_used_at']),
    createdAt: DateUtilsX.parse(j['created_at']),
    companies: [
      for (final c in j.mapList('companies'))
        PlatformUserCompany(
          tenantId: c.strOr('tenant_id', ''),
          name: c.strOr('name', ''),
          jobTitle: c.str('job_title'),
        ),
    ],
  );

  final String id;
  final String fullName;
  final String email;
  final String? phone;
  final UserStatus status;
  final String? authSource;
  final bool hasPassword;
  final bool isPlatformAdmin;
  final int activeSessions;
  final DateTime? lastUsedAt;
  final DateTime? createdAt;
  final List<PlatformUserCompany> companies;

  /// "Mật khẩu", "Google", "Mật khẩu, Google".
  String get signInLabel {
    final google = authSource == 'google';
    if (google && hasPassword) return 'Mật khẩu, Google';
    if (google) return 'Google';
    return 'Mật khẩu';
  }

  /// Dòng phụ trong danh sách: email · một công ty hoặc "N công ty".
  String get listLine {
    final where = switch (companies.length) {
      0 => 'Không thuộc công ty nào',
      1 => companies.first.name,
      _ => '${companies.length} công ty',
    };
    return [if (email.isNotEmpty) email, where].join(' · ');
  }
}

class PlatformBackup {
  const PlatformBackup({
    required this.id,
    required this.tenantId,
    required this.tenantName,
    required this.kind,
    required this.status,
    this.sizeBytes,
    this.error,
    this.requestedByName,
    this.createdAt,
    this.dataDeletedAt,
  });

  factory PlatformBackup.fromJson(Map<String, dynamic> j) => PlatformBackup(
    id: j.strOr('id', ''),
    tenantId: j.strOr('tenant_id', ''),
    tenantName: j.strOr('tenant_name', j.strOr('tenant_id', '')),
    kind: BackupKind.parse(j.str('kind')),
    status: BackupStatus.parse(j.str('status')),
    sizeBytes: j['size_bytes'] is num ? (j['size_bytes'] as num).toInt() : null,
    error: j.str('error'),
    requestedByName: j.str('requested_by_name'),
    createdAt: DateUtilsX.parse(j['created_at']),
    dataDeletedAt: DateUtilsX.parse(j['data_deleted_at']),
  );

  final String id;
  final String tenantId;
  final String tenantName;
  final BackupKind kind;
  final BackupStatus status;
  final int? sizeBytes;
  final String? error;
  final String? requestedByName;
  final DateTime? createdAt;
  final DateTime? dataDeletedAt;

  /// Chạy lại = một bản bấm tay mới; bản "trước khi xoá" lỗi thì xoá lại từ
  /// Công ty (chạy lại từ một dòng nhỏ sẽ xoá công ty lần nữa).
  bool get canRetry =>
      status == BackupStatus.failed &&
      kind != BackupKind.beforeDelete &&
      dataDeletedAt == null;
}

class BackupSummary {
  const BackupSummary({
    required this.autoLast24h,
    required this.autoDoneLast24h,
    required this.autoFailedLast24h,
    required this.keepPerTenant,
    required this.beforeDeleteDays,
    this.storage,
  });

  factory BackupSummary.fromJson(Map<String, dynamic> j) => BackupSummary(
    autoLast24h: j.intOr('auto_last_24h'),
    autoDoneLast24h: j.intOr('auto_done_last_24h'),
    autoFailedLast24h: j.intOr('auto_failed_last_24h'),
    keepPerTenant: j.intOr('keep_per_tenant', 14),
    beforeDeleteDays: j.intOr('before_delete_days', 90),
    storage: j.str('storage'),
  );

  final int autoLast24h;
  final int autoDoneLast24h;
  final int autoFailedLast24h;
  final int keepPerTenant;
  final int beforeDeleteDays;
  final String? storage;

  /// "lưu S3" / "lưu ổ máy chủ".
  String? get storageLabel => switch (storage) {
    null => null,
    's3' => 'lưu S3',
    'local' => 'lưu ổ máy chủ',
    final other => 'lưu $other',
  };
}

/// Một trang của Quản trị tổng kèm số theo trạng thái (`counts`, có `all`).
class PlatformList<T> {
  const PlatformList({
    required this.items,
    required this.pagination,
    this.counts = const {},
    this.summary,
  });

  factory PlatformList.fromEnvelope(
    ApiEnvelope env,
    T Function(Map<String, dynamic>) map,
  ) => PlatformList(
    items: env.list.map(map).toList(),
    pagination: env.pagination ?? const ApiPagination.empty(),
    counts: env.raw['counts'] is Map
        ? env.raw.countMap('counts')
        : const <String, int>{},
    summary: env.raw['summary'] is Map
        ? BackupSummary.fromJson(env.raw.child('summary'))
        : null,
  );

  final List<T> items;
  final ApiPagination pagination;
  final Map<String, int> counts;
  final BackupSummary? summary;

  int get total => counts['all'] ?? pagination.total;
}

/// Định dạng riêng của màn này (dùng chung `Formatters` cho ngày / giờ).
abstract final class PlatformFormat {
  static final _int = NumberFormat.decimalPattern('vi_VN');
  static final _one = NumberFormat('#,##0.0', 'vi_VN');

  static String number(int n) => _int.format(n);

  /// `212 MB`, `9,4 MB`, `< 0,1 MB` (tệp rất nhỏ không hiện "0").
  static String mb(int? bytes) {
    if (bytes == null) return '—';
    final mb = bytes / (1024 * 1024);
    if (bytes > 0 && mb < 0.05) return '< 0,1 MB';
    return mb >= 10 ? '${_int.format(mb.round())} MB' : '${_one.format(mb)} MB';
  }

  /// "02:00 hôm nay", "14:32 hôm qua", "02:00 05/12".
  static String stamp(DateTime? at, {DateTime? clock}) {
    if (at == null) return '—';
    final diff = VnTime.today(clock).difference(VnTime.day(at)).inDays;
    final day = switch (diff) {
      0 => 'hôm nay',
      1 => 'hôm qua',
      _ => Formatters.dayMonth(at),
    };
    return '${Formatters.time(at)} $day';
  }

  /// "5 phút trước", "Hôm qua", "12/03" — Formatters.relative + "trước".
  static String ago(DateTime? at) {
    if (at == null) return 'chưa có';
    final r = Formatters.relative(at);
    return RegExp(r'^\d').hasMatch(r) && !r.contains('/') ? '$r trước' : r;
  }
}
