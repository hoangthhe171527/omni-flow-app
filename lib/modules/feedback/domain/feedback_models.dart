import '../../../core/utils/json.dart';

/// Góp ý và báo lỗi (hợp đồng `omni-flow-docs/api/da-nganh/08-GOP-Y.md` §2).
///
/// Trạng thái là mã cố định (§2.3), công ty không sửa được. Ưu tiên là danh
/// mục `FEEDBACK_PRIORITY` — nhãn lấy từ `meta.priorities` của máy chủ, ba mã
/// mặc định chỉ để dùng khi API chưa gửi danh mục.
abstract final class FeedbackStatus {
  static const moi = 'moi';
  static const dangLam = 'dang_lam';
  static const daSua = 'da_sua';
  static const daKiemTra = 'da_kiem_tra';

  static const all = [moi, dangLam, daSua, daKiemTra];

  static const labels = {
    moi: 'Mới',
    dangLam: 'Đang làm',
    daSua: 'Đã sửa',
    daKiemTra: 'Đã kiểm tra',
  };

  static String labelOf(String key) => labels[key] ?? key;
}

abstract final class FeedbackPriority {
  static const gap = 'gap';
  static const binhThuong = 'binh_thuong';
  static const thap = 'thap';

  /// Danh mục mặc định (§2.4) khi `meta.priorities` thiếu.
  static const defaults = [
    FeedbackOption(gap, 'Gấp'),
    FeedbackOption(binhThuong, 'Bình thường'),
    FeedbackOption(thap, 'Thấp'),
  ];
}

/// Quyền (§2.1).
abstract final class FeedbackPermissions {
  static const report = 'feedback.report';
  static const manage = 'feedback.manage';
  static const any = [report, manage];
}

/// Cờ, khả năng API, và khoá menu của module.
const feedbackFeature = 'app_feedback';
const feedbackCapability = 'feedback.core';

/// Một mục `{key, label}` của `meta.statuses` / `meta.priorities`.
class FeedbackOption {
  const FeedbackOption(this.key, this.label);

  final String key;
  final String label;

  static List<FeedbackOption> listFrom(List<Map<String, dynamic>> raw) => [
    for (final o in raw)
      if (o.str('key') case final k?) FeedbackOption(k, o.strOr('label', k)),
  ];
}

class FeedbackPerson {
  const FeedbackPerson({required this.id, required this.name, this.kind});

  final String id;
  final String name;

  /// `user` | `agent` (dòng tiến độ).
  final String? kind;

  bool get isAgent => kind == 'agent';

  static FeedbackPerson? fromJson(Map<String, dynamic> j) {
    if (j.isEmpty) return null;
    return FeedbackPerson(
      id: j.strOr('user_id', ''),
      name: j.strOr('name', 'Không rõ'),
      kind: j.str('kind'),
    );
  }
}

/// Kiểu màn đã chọn (API #299): một màn của menu, cả một ứng dụng, hoặc
/// "Khác / không rõ màn". Phiếu cũ (chỉ nhãn / link) không có kiểu.
enum FeedbackScreenKind {
  item,
  app,
  other;

  static FeedbackScreenKind? parse(String? v) => switch (v) {
    'item' => item,
    'app' => app,
    'other' => other,
    _ => null,
  };
}

/// Màn của góp ý: `{kind, app, item, label, url, record}` — khoá theo bản khai
/// báo ứng dụng, nhãn lưu lúc gửi (chỉ hiện khi màn không còn trong menu),
/// link, mã bản ghi đang xem.
class FeedbackScreen {
  const FeedbackScreen({
    this.kind,
    this.app,
    this.item,
    this.label,
    this.url,
    this.record,
  });

  final FeedbackScreenKind? kind;
  final String? app;
  final String? item;
  final String? label;
  final String? url;
  final String? record;

  static FeedbackScreen? fromJson(Map<String, dynamic> j) {
    final s = FeedbackScreen(
      kind: FeedbackScreenKind.parse(j.str('kind')),
      app: j.str('app'),
      item: j.str('item'),
      label: j.str('label'),
      url: j.str('url'),
      record: j.str('record'),
    );
    final empty =
        s.kind == null &&
        s.app == null &&
        s.item == null &&
        s.label == null &&
        s.url == null;
    return empty ? null : s;
  }

  /// Đủ sáu trường (trống = null) — sửa phiếu cũng xoá được trường cũ.
  Map<String, dynamic> toJson() => {
    'kind': kind?.name,
    'app': app,
    'item': item,
    'label': label,
    'url': url,
    'record': record,
  };
}

/// Số góp ý theo màn (`meta.screen_counts`): số cạnh từng ứng dụng / màn của
/// bộ lọc. [items] theo khoá mục.
class FeedbackScreenCounts {
  const FeedbackScreenCounts({
    this.apps = const {},
    this.items = const {},
    this.other = 0,
  });

  final Map<String, int> apps;
  final Map<String, int> items;
  final int other;

  int app(String key) => apps[key] ?? 0;
  int item(String key) => items[key] ?? 0;

  factory FeedbackScreenCounts.fromJson(Map<String, dynamic> j) =>
      FeedbackScreenCounts(
        apps: j.countMap('apps'),
        items: j.countMap('items'),
        other: j.intOr('other'),
      );
}

class FeedbackAttachment {
  const FeedbackAttachment({
    required this.id,
    required this.name,
    required this.url,
    this.type,
    this.size,
  });

  final String id;
  final String name;
  final String url;
  final String? type;
  final int? size;

  bool get isImage =>
      type == 'image' ||
      RegExp(
        r'\.(png|jpe?g|webp|gif|heic)$',
        caseSensitive: false,
      ).hasMatch(name);

  factory FeedbackAttachment.fromJson(Map<String, dynamic> j) =>
      FeedbackAttachment(
        id: j.strOr('id', ''),
        name: j.strOr('name', 'Tệp'),
        url: j.strOr('url', ''),
        type: j.str('type'),
        size: j['size'] is num ? (j['size'] as num).toInt() : null,
      );
}

/// Một dòng danh sách (§2.5).
class FeedbackSummary {
  const FeedbackSummary({
    required this.id,
    required this.number,
    required this.title,
    required this.status,
    required this.statusLabel,
    required this.priority,
    required this.priorityLabel,
    this.screen,
    this.reporter,
    this.commentCount = 0,
    this.attachmentCount = 0,
    this.agentTouched = false,
    this.createdAt,
    this.lastActivityAt,
  });

  final String id;
  final int number;
  final String title;
  final String status;
  final String statusLabel;
  final String priority;
  final String priorityLabel;
  final FeedbackScreen? screen;
  final FeedbackPerson? reporter;
  final int commentCount;
  final int attachmentCount;
  final bool agentTouched;
  final DateTime? createdAt;
  final DateTime? lastActivityAt;

  bool get urgent => priority == FeedbackPriority.gap;

  factory FeedbackSummary.fromJson(Map<String, dynamic> j) {
    final status = j.strOr('status', FeedbackStatus.moi);
    final priority = j.strOr('priority', FeedbackPriority.binhThuong);
    return FeedbackSummary(
      id: j.strOr('id', ''),
      number: j.intOr('number'),
      title: j.strOr('title', ''),
      status: status,
      statusLabel: j.str('status_label') ?? FeedbackStatus.labelOf(status),
      priority: priority,
      priorityLabel: j.strOr('priority_label', priority),
      screen: FeedbackScreen.fromJson(j.child('screen')),
      reporter: FeedbackPerson.fromJson(j.child('reporter')),
      commentCount: j.intOr('comment_count'),
      attachmentCount: j.intOr('attachment_count'),
      agentTouched: j['agent_touched'] == true,
      createdAt: DateTime.tryParse(j.strOr('created_at', '')),
      lastActivityAt: DateTime.tryParse(
        j.str('last_activity_at') ?? j.strOr('updated_at', ''),
      ),
    );
  }
}

/// `meta` của danh sách: số đếm theo trạng thái (không theo bộ lọc), danh
/// mục trạng thái / ưu tiên, `can_manage`.
class FeedbackListMeta {
  const FeedbackListMeta({
    this.total = 0,
    this.page = 1,
    this.lastPage = 1,
    this.counts = const {},
    this.statuses = const [],
    this.priorities = FeedbackPriority.defaults,
    this.canManage = false,
    this.screenCounts = const FeedbackScreenCounts(),
  });

  final int total;
  final int page;
  final int lastPage;
  final Map<String, int> counts;
  final List<FeedbackOption> statuses;
  final List<FeedbackOption> priorities;
  final bool canManage;
  final FeedbackScreenCounts screenCounts;

  int countOf(String key) => counts[key] ?? 0;

  factory FeedbackListMeta.fromJson(Map<String, dynamic> j) {
    final priorities = FeedbackOption.listFrom(j.mapList('priorities'));
    return FeedbackListMeta(
      total: j.intOr('total'),
      page: j.intOr('page', 1),
      lastPage: j.intOr('last_page', 1),
      counts: j.countMap('counts'),
      statuses: FeedbackOption.listFrom(j.mapList('statuses')),
      priorities: priorities.isEmpty ? FeedbackPriority.defaults : priorities,
      canManage: j['can_manage'] == true,
      screenCounts: FeedbackScreenCounts.fromJson(j.child('screen_counts')),
    );
  }
}

class FeedbackPage {
  const FeedbackPage({required this.items, required this.meta});

  final List<FeedbackSummary> items;
  final FeedbackListMeta meta;
}

/// Nút được vẽ theo vai (`can`, §2.5). Máy chủ kiểm lại cùng luật.
class FeedbackCan {
  const FeedbackCan({
    this.edit = false,
    this.changePriority = false,
    this.start = false,
    this.fix = false,
    this.verify = false,
    this.reopen = false,
    this.comment = false,
    this.attachPr = false,
  });

  final bool edit;
  final bool changePriority;
  final bool start;
  final bool fix;
  final bool verify;
  final bool reopen;
  final bool comment;
  final bool attachPr;

  factory FeedbackCan.fromJson(Map<String, dynamic> j) => FeedbackCan(
    edit: j['edit'] == true,
    changePriority: j['change_priority'] == true,
    start: j['start'] == true,
    fix: j['fix'] == true,
    verify: j['verify'] == true,
    reopen: j['reopen'] == true,
    comment: j['comment'] == true,
    attachPr: j['attach_pr'] == true,
  );
}

/// Một bước tiến độ: `done` · `current` · `todo`.
class FeedbackStep {
  const FeedbackStep({
    required this.status,
    required this.label,
    required this.state,
    this.at,
    this.by,
  });

  final String status;
  final String label;
  final String state;
  final DateTime? at;
  final FeedbackPerson? by;

  bool get done => state == 'done';
  bool get current => state == 'current';

  factory FeedbackStep.fromJson(Map<String, dynamic> j) {
    final status = j.strOr('status', '');
    return FeedbackStep(
      status: status,
      label: j.str('label') ?? FeedbackStatus.labelOf(status),
      state: j.strOr('state', 'todo'),
      at: DateTime.tryParse(j.strOr('at', '')),
      by: FeedbackPerson.fromJson(j.child('by')),
    );
  }
}

/// Một mục trao đổi: trả lời (`comment`) hoặc dòng hệ thống đổi trạng thái
/// (`status`, có `from_status` / `to_status`, lời nhắn có thể null).
class FeedbackComment {
  const FeedbackComment({
    required this.id,
    required this.kind,
    this.body,
    this.fromStatus,
    this.toStatus,
    this.author,
    this.actorKind,
    this.prUrl,
    this.attachments = const [],
    this.createdAt,
  });

  final String id;
  final String kind;
  final String? body;
  final String? fromStatus;
  final String? toStatus;
  final FeedbackPerson? author;
  final String? actorKind;
  final String? prUrl;
  final List<FeedbackAttachment> attachments;
  final DateTime? createdAt;

  bool get isStatus => kind == 'status';

  /// Thao tác đi qua MCP (máy chủ tự đặt, client không gửi được).
  bool get byAgent => actorKind == 'agent';

  /// Số PR lấy từ `pr_url` (`…/pull/123`); không khớp → null.
  int? get prNumber => feedbackPrNumber(prUrl);

  /// Nhãn "Agent" / "Agent · PR #123" (§2.5); người thường → null.
  String? get agentBadge {
    if (!byAgent) return null;
    final n = prNumber;
    return n == null ? 'Agent' : 'Agent · PR #$n';
  }

  factory FeedbackComment.fromJson(Map<String, dynamic> j) => FeedbackComment(
    id: j.strOr('id', ''),
    kind: j.strOr('kind', 'comment'),
    body: j.str('body'),
    fromStatus: j.str('from_status'),
    toStatus: j.str('to_status'),
    author: FeedbackPerson.fromJson(j.child('author')),
    actorKind: j.str('actor_kind'),
    prUrl: j.str('pr_url'),
    attachments: [
      for (final a in j.mapList('attachments')) FeedbackAttachment.fromJson(a),
    ],
    createdAt: DateTime.tryParse(j.strOr('created_at', '')),
  );
}

int? feedbackPrNumber(String? url) {
  if (url == null) return null;
  final m = RegExp(r'/pull/(\d+)').firstMatch(url);
  return m == null ? null : int.tryParse(m.group(1)!);
}

/// Chi tiết (§2.5) = tóm tắt + mô tả, ngữ cảnh, người xử lý, ảnh, tiến độ,
/// trao đổi, `can`.
class FeedbackDetail {
  const FeedbackDetail({
    required this.summary,
    this.description,
    this.context = const {},
    this.handler,
    this.attachments = const [],
    this.timeline = const [],
    this.comments = const [],
    this.commentsTotal = 0,
    this.reopenedCount = 0,
    this.can = const FeedbackCan(),
    this.priorities = FeedbackPriority.defaults,
  });

  final FeedbackSummary summary;
  final String? description;
  final Map<String, dynamic> context;
  final FeedbackPerson? handler;
  final List<FeedbackAttachment> attachments;
  final List<FeedbackStep> timeline;
  final List<FeedbackComment> comments;
  final int commentsTotal;
  final int reopenedCount;
  final FeedbackCan can;
  final List<FeedbackOption> priorities;

  String get id => summary.id;

  factory FeedbackDetail.fromJson(
    Map<String, dynamic> j, {
    Map<String, dynamic> meta = const {},
  }) {
    final priorities = FeedbackOption.listFrom(meta.mapList('priorities'));
    return FeedbackDetail(
      summary: FeedbackSummary.fromJson(j),
      description: j.str('description'),
      context: j.child('context'),
      handler: FeedbackPerson.fromJson(j.child('handler')),
      attachments: [
        for (final a in j.mapList('attachments'))
          FeedbackAttachment.fromJson(a),
      ],
      timeline: [
        for (final s in j.mapList('timeline')) FeedbackStep.fromJson(s),
      ],
      comments: [
        for (final c in j.mapList('comments')) FeedbackComment.fromJson(c),
      ],
      commentsTotal: j.intOr('comments_total'),
      reopenedCount: j.intOr('reopened_count'),
      can: FeedbackCan.fromJson(j.child('can')),
      priorities: priorities.isEmpty ? FeedbackPriority.defaults : priorities,
    );
  }
}

/// Màn đang mở lúc bấm "Báo lỗi màn này" + ngữ cảnh máy (§2.5 `context`).
class FeedbackDraftContext {
  const FeedbackDraftContext({
    required this.client,
    required this.version,
    required this.platform,
    required this.viewport,
  });

  final String client;
  final String version;
  final String platform;
  final String viewport;

  Map<String, dynamic> toJson() => {
    'client': client,
    'version': version,
    'platform': platform,
    'viewport': viewport,
  };
}

/// Giá trị lọc `app=other`: góp ý không gắn ứng dụng (Khác, phiếu cũ, không
/// chọn màn).
const feedbackNoAppFilter = 'other';

/// Bộ lọc danh sách. [status] null = Tất cả; [mine] = "Của tôi"; [app] khoá
/// ứng dụng / `home` / [feedbackNoAppFilter]; [item] khoá màn (chỉ khi có
/// [app]).
class FeedbackQuery {
  const FeedbackQuery({
    this.status,
    this.priority,
    this.q = '',
    this.mine = false,
    this.app,
    this.item,
  });

  final String? status;
  final String? priority;
  final String q;
  final bool mine;
  final String? app;
  final String? item;

  FeedbackQuery copyWith({
    String? Function()? status,
    String? Function()? priority,
    String? q,
    bool? mine,
    String? Function()? app,
    String? Function()? item,
  }) => FeedbackQuery(
    status: status == null ? this.status : status(),
    priority: priority == null ? this.priority : priority(),
    q: q ?? this.q,
    mine: mine ?? this.mine,
    app: app == null ? this.app : app(),
    item: item == null ? this.item : item(),
  );

  /// Đổi ứng dụng / màn đang lọc: màn chỉ đi kèm ứng dụng, "Khác" không có màn.
  FeedbackQuery withScreen({String? app, String? item}) => copyWith(
    app: () => app,
    item: () => app == null || app == feedbackNoAppFilter ? null : item,
  );

  Map<String, dynamic> toQuery({int page = 1, int perPage = 50}) => {
    'status': ?status,
    'priority': ?priority,
    if (q.trim().isNotEmpty) 'q': q.trim(),
    if (mine) 'mine': 1,
    'app': ?app,
    if (app != null && app != feedbackNoAppFilter) 'item': ?item,
    'page': page,
    'per_page': perPage,
  };

  @override
  bool operator ==(Object other) =>
      other is FeedbackQuery &&
      other.status == status &&
      other.priority == priority &&
      other.q == q &&
      other.mine == mine &&
      other.app == app &&
      other.item == item;

  @override
  int get hashCode => Object.hash(status, priority, q, mine, app, item);
}
