import 'package:flutter/foundation.dart';

/// Nhãn một chặng lô nhập (`industry.catalogs.import_stages[]`).
@immutable
final class IndustryStageLabel {
  const IndustryStageLabel({this.label, this.short, this.long});

  /// Tên đầy đủ ("Đã xuất cảng").
  final String? label;

  /// Nhãn trên thanh chặng ("Xuất cảng").
  final String? short;

  /// Chỉ có khi khác [label] ("Đã xuất cảng Nhật" — chuông, màn Nhập khẩu).
  final String? long;

  @override
  bool operator ==(Object other) =>
      other is IndustryStageLabel &&
      other.label == label &&
      other.short == short &&
      other.long == long;

  @override
  int get hashCode => Object.hash(label, short, long);
}

/// Một mục yêu cầu xử lý trên dòng đơn (`industry.catalogs.work_requests[]`,
/// Đợt 3a — `omni-flow-docs/api/da-nganh/03-YEU-CAU-XU-LY.md`).
@immutable
final class IndustryWorkRequest {
  const IndustryWorkRequest({
    required this.key,
    this.label,
    this.kind,
    this.short,
  });

  /// Mã lưu trên dòng đơn (`work_request.value`, `ep_request`).
  final String key;

  /// Nhãn hiển thị; `null` khi API gửi rỗng / sai kiểu (module hiện mã).
  final String? label;

  /// Quy trình nhận yêu cầu (`ep_refurb`, …); có thể `null`.
  final String? kind;

  /// Nhãn ngắn trên bảng việc (Đợt 3b); chỉ có khi khác [label].
  final String? short;

  @override
  bool operator ==(Object other) =>
      other is IndustryWorkRequest &&
      other.key == key &&
      other.label == label &&
      other.kind == kind &&
      other.short == short;

  @override
  int get hashCode => Object.hash(key, label, kind, short);

  @override
  String toString() => 'IndustryWorkRequest($key, $label, $kind, $short)';
}

/// Mã bộ máy cố định của quy trình (Đợt 3b, `04-QUY-TRINH.md` §0).
abstract final class IndustryFlow {
  /// Bảng việc (`GET /tasks/ap/project`) — piano: Đàn cơ.
  static const board = 'board';

  /// Danh sách đánh dấu theo cây (`/tasks/ep…`) — piano: Đàn điện.
  static const checklist = 'checklist';

  /// Việc lẻ (`/tasks/loose…`).
  static const loose = 'loose';

  static const all = {board, checklist, loose};
}

/// Nhãn một tình trạng của quy trình checklist (`workflows[].marks[]`). Mã
/// cố định (`todo | ready | error | missing`), gói chỉ đổi nhãn.
@immutable
final class IndustryWorkflowMark {
  const IndustryWorkflowMark({this.label, this.choice});

  /// Nhãn tình trạng (danh sách, bộ lọc).
  final String? label;

  /// Nhãn nút chọn của thợ; chỉ có khi khác [label].
  final String? choice;

  @override
  bool operator ==(Object other) =>
      other is IndustryWorkflowMark &&
      other.label == label &&
      other.choice == choice;

  @override
  int get hashCode => Object.hash(label, choice);
}

/// Một quy trình xử lý hàng của gói (`industry.catalogs.workflows[]`, Đợt 3b).
@immutable
final class IndustryWorkflow {
  const IndustryWorkflow({
    required this.key,
    required this.flow,
    this.name,
    this.sections = const [],
    this.marks = const {},
    this.requests,
    this.defaultRequest,
  });

  /// Khoá quy trình = `projects.kind` (`ap_refurb`, `ep_refurb`, `xu_ly`…).
  final String key;

  /// Bộ máy ([IndustryFlow]).
  final String flow;

  /// Tên kế hoạch ("Tân trang đàn điện", "Xử lý hàng").
  final String? name;

  /// Nhóm tạo cùng kế hoạch.
  final List<String> sections;

  /// Nhãn tình trạng theo mã (chỉ checklist).
  final Map<String, IndustryWorkflowMark> marks;

  /// Mã yêu cầu quy trình nhận, theo thứ tự (chỉ checklist); `null` = không
  /// gửi.
  final List<String>? requests;

  /// Yêu cầu mặc định (chỉ checklist), đã kiểm thuộc [requests].
  final String? defaultRequest;

  @override
  bool operator ==(Object other) =>
      other is IndustryWorkflow &&
      other.key == key &&
      other.flow == flow &&
      other.name == name &&
      listEquals(other.sections, sections) &&
      mapEquals(other.marks, marks) &&
      listEquals(other.requests, requests) &&
      other.defaultRequest == defaultRequest;

  @override
  int get hashCode => Object.hash(
    key,
    flow,
    name,
    Object.hashAll(sections),
    Object.hashAllUnordered([
      for (final e in marks.entries) Object.hash(e.key, e.value),
    ]),
    requests == null ? null : Object.hashAll(requests!),
    defaultRequest,
  );

  @override
  String toString() => 'IndustryWorkflow($key, $flow, $name)';
}

/// Một mẫu xử lý (`refurb_tpl`) của gói (`industry.catalogs.templates[]`, và
/// `templates` của Phân bổ / Năng suất — Đợt 3b).
@immutable
final class IndustryTemplate {
  const IndustryTemplate({
    required this.key,
    this.label,
    this.short,
    this.workflow,
    this.alloc,
  });

  /// Khoá mẫu đã lưu (`acoustic`, `electric`, `none`, `xu_ly`…).
  final String key;

  /// Chữ ô chọn ở Loại hàng ("Piano cơ · 10 việc").
  final String? label;

  /// Tiêu đề cột ở Phân bổ / Năng suất ("Đàn cơ").
  final String? short;

  /// Khoá quy trình; `null` = không xử lý (mẫu `none`).
  final String? workflow;

  /// Cách chia trong nhóm: `points` | `equal`; `null` với mẫu không quy trình.
  final String? alloc;

  /// Đọc một mảng mẫu: không phải mảng → `null`; phần tử hỏng bị bỏ, mã trùng
  /// giữ mục đầu; mảng khác rỗng mà không phần tử nào hợp lệ → `null`.
  static List<IndustryTemplate>? listFromJson(Object? list) {
    if (list is! List) return null;
    final seen = <String>{};
    final out = <IndustryTemplate>[
      for (final e in IndustryCatalogs._entries(list))
        if (seen.add(e.key))
          IndustryTemplate(
            key: e.key,
            label: IndustryCatalogs._text(e.value['label']),
            short: IndustryCatalogs._text(e.value['short']),
            workflow: IndustryCatalogs._text(e.value['workflow']),
            alloc: IndustryCatalogs._text(e.value['alloc']),
          ),
    ];
    if (out.isEmpty && list.isNotEmpty) return null;
    return List.unmodifiable(out);
  }

  @override
  bool operator ==(Object other) =>
      other is IndustryTemplate &&
      other.key == key &&
      other.label == label &&
      other.short == short &&
      other.workflow == workflow &&
      other.alloc == alloc;

  @override
  int get hashCode => Object.hash(key, label, short, workflow, alloc);

  @override
  String toString() => 'IndustryTemplate($key, $label, $short, $workflow)';
}

/// Danh mục của Gói ngành (Đợt 2 — `omni-flow-docs/api/da-nganh/02-DANH-MUC.md`).
///
/// API trả kèm `GET /api/v1/apps` → `industry.catalogs`:
/// `{import_stages: [{key, label, short, long?}], service_kinds: [{key, label}]}`.
///
/// **Mã cố định, gói chỉ đổi nhãn:** module giữ enum mã và chữ gói `piano`
/// (chữ của lần vẽ đầu, ngoại tuyến, demo); ở đây chỉ tra nhãn theo mã.
/// Thiếu mã / nhãn rỗng / sai kiểu → `null`, module dùng chữ đó. Mã lạ được
/// giữ nhưng không ai đọc tới.
///
/// Đợt 3a thêm `work_requests: [{key, label, kind}]` → [workRequests]: khác
/// hai danh mục trên, ở đây danh mục quyết định cả **mã** (thứ tự mảng = thứ
/// tự hiển thị). Mảng rỗng là hợp lệ.
///
/// Đợt 3b (`04-QUY-TRINH.md`) thêm `workflows` → [workflows] và `templates`
/// → [templates].
///
/// API hiện hành luôn gửi ba danh mục `work_requests`, `workflows`,
/// `templates` (bước contract, 08/12): app không còn nhánh "API cũ". Trước khi
/// có bản khai báo (lần vẽ đầu, ngoại tuyến, demo) app dùng [piano] — đúng
/// danh mục API trả cho gói `piano`. Danh mục vắng / hỏng (không phải mảng,
/// mảng có phần tử mà không phần tử nào đọc được) cũng lấy bản [piano].
@immutable
final class IndustryCatalogs {
  const IndustryCatalogs._(
    this._stages,
    this._serviceKinds,
    this.workRequests,
    this.workflows,
    this.templates,
  );

  /// Danh mục gói `piano` đóng sẵn trong app — đúng `industry_packs.php` →
  /// `piano` mà API trả (bỏ trường chỉ máy chủ dùng). Dùng khi chưa có bản
  /// khai báo (lần vẽ đầu, ngoại tuyến, demo). Chặng lô và loại phiếu dịch vụ
  /// không đóng ở đây: module giữ chữ piano của mình.
  static const piano = IndustryCatalogs._(
    {},
    {},
    _pianoWorkRequests,
    _pianoWorkflows,
    _pianoTemplates,
  );

  static const _pianoWorkRequests = [
    IndustryWorkRequest(key: 'dung', label: 'Dựng đàn', kind: 'ep_refurb'),
    IndustryWorkRequest(
      key: 'k2',
      label: 'Đóng kiện 2 đầu',
      kind: 'ep_refurb',
      short: 'Kiện 2 đầu',
    ),
    IndustryWorkRequest(
      key: 'kall',
      label: 'Đóng kiện toàn bộ',
      kind: 'ep_refurb',
      short: 'Kiện toàn bộ',
    ),
  ];

  static const _pianoWorkflows = [
    IndustryWorkflow(
      key: 'ap_refurb',
      flow: IndustryFlow.board,
      name: 'Tân trang đàn piano cơ',
      sections: ['Hàng chưa bán'],
    ),
    IndustryWorkflow(
      key: 'ep_refurb',
      flow: IndustryFlow.checklist,
      name: 'Tân trang đàn điện',
      sections: ['Đang làm', 'Đã duyệt'],
      marks: {
        'todo': IndustryWorkflowMark(label: 'Chờ làm'),
        'ready': IndustryWorkflowMark(label: 'Chờ duyệt', choice: 'Đã xong'),
        'error': IndustryWorkflowMark(label: 'Lỗi'),
        'missing': IndustryWorkflowMark(label: 'Không thấy'),
      },
      requests: ['dung', 'k2', 'kall'],
      defaultRequest: 'dung',
    ),
    IndustryWorkflow(
      key: 'loose_tasks',
      flow: IndustryFlow.loose,
      name: 'Việc lẻ',
      sections: ['Bảo hành', 'Xưởng', 'Nội bộ'],
    ),
  ];

  static const _pianoTemplates = [
    IndustryTemplate(
      key: 'acoustic',
      label: 'Piano cơ · 10 việc',
      short: 'Đàn cơ',
      workflow: 'ap_refurb',
      alloc: 'points',
    ),
    IndustryTemplate(
      key: 'electric',
      label: 'Piano điện · 3 khâu',
      short: 'Đàn điện',
      workflow: 'ep_refurb',
      alloc: 'equal',
    ),
    IndustryTemplate(
      key: 'none',
      label: 'Không tân trang',
      short: 'Không tân trang',
    ),
  ];

  /// Đọc `industry.catalogs`. Không phải Map → [piano]; phần tử hỏng bị bỏ
  /// qua, không bao giờ ném lỗi.
  factory IndustryCatalogs.fromJson(Object? json) {
    if (json is! Map) return piano;
    final stages = <String, IndustryStageLabel>{};
    for (final e in _entries(json['import_stages'])) {
      final key = e.key;
      final stage = IndustryStageLabel(
        label: _text(e.value['label']),
        short: _text(e.value['short']),
        long: _text(e.value['long']),
      );
      if (stage.label == null && stage.short == null && stage.long == null) {
        continue;
      }
      stages.putIfAbsent(key, () => stage);
    }
    final kinds = <String, String>{};
    for (final e in _entries(json['service_kinds'])) {
      final label = _text(e.value['label']);
      if (label != null) kinds.putIfAbsent(e.key, () => label);
    }
    return IndustryCatalogs._(
      Map.unmodifiable(stages),
      Map.unmodifiable(kinds),
      _workRequests(json['work_requests']) ?? _pianoWorkRequests,
      _workflows(json['workflows']) ?? _pianoWorkflows,
      IndustryTemplate.listFromJson(json['templates']) ?? _pianoTemplates,
    );
  }

  final Map<String, IndustryStageLabel> _stages;
  final Map<String, String> _serviceKinds;

  /// Yêu cầu xử lý trên dòng đơn, theo thứ tự của API (Đợt 3a). `[]` = gói
  /// không có yêu cầu nào (ẩn ô chọn).
  final List<IndustryWorkRequest> workRequests;

  /// Quy trình của gói (Đợt 3b), theo thứ tự API; mỗi bộ máy tối đa một. Bộ
  /// máy vắng = gói không có quy trình đó.
  final List<IndustryWorkflow> workflows;

  /// Mẫu xử lý của gói (Đợt 3b), theo thứ tự API.
  final List<IndustryTemplate> templates;

  /// Quy trình của bộ máy [flow] ([IndustryFlow]); `null` khi gói không khai
  /// bộ máy này.
  IndustryWorkflow? workflowOf(String flow) =>
      workflows.where((w) => w.flow == flow).firstOrNull;

  /// Gói có bộ máy [flow] không.
  bool hasFlow(String flow) => workflowOf(flow) != null;

  /// Mẫu theo mã; `null` khi mã lạ.
  IndustryTemplate? template(String key) =>
      templates.where((t) => t.key == key).firstOrNull;

  /// Mã yêu cầu của quy trình checklist, theo thứ tự; `[]` khi gói không có
  /// checklist hoặc checklist không khai yêu cầu.
  List<String> get checklistRequests =>
      workflowOf(IndustryFlow.checklist)?.requests ?? const [];

  /// Yêu cầu mặc định của checklist (thuộc [checklistRequests]); `null` khi
  /// không có yêu cầu nào.
  String? get checklistDefaultRequest {
    final r = checklistRequests;
    if (r.isEmpty) return null;
    final d = workflowOf(IndustryFlow.checklist)?.defaultRequest;
    return d != null && r.contains(d) ? d : r.first;
  }

  IndustryWorkRequest? _request(String key) =>
      workRequests.where((r) => r.key == key).firstOrNull;

  /// Nhãn của yêu cầu [key] (`work_requests[].label`).
  String? workRequestLabel(String key) => _request(key)?.label;

  /// Nhãn ngắn (`short ?? label`) của yêu cầu [key].
  String? workRequestShort(String key) {
    final r = _request(key);
    return r?.short ?? r?.label;
  }

  /// Có danh mục chặng lô từ API.
  bool get hasImportStages => _stages.isNotEmpty;

  /// Có danh mục loại phiếu dịch vụ từ API.
  bool get hasServiceKinds => _serviceKinds.isNotEmpty;

  /// Tên đầy đủ của chặng (`label`) — Kho (`KhoLotStage`), bước quy trình.
  String? stageLabel(String key) => _stages[key]?.label;

  /// Nhãn ngắn của chặng (`short`) — thanh chặng, chip lọc.
  String? stageShort(String key) => _stages[key]?.short;

  /// `long ?? label` — các màn Nhập khẩu (`NkStage`).
  String? stageLong(String key) {
    final s = _stages[key];
    return s?.long ?? s?.label;
  }

  /// Nhãn loại phiếu dịch vụ (`service_kinds[].label`).
  String? serviceKindLabel(String key) => _serviceKinds[key];

  /// `work_requests` → danh sách (bỏ phần tử hỏng, mã trùng giữ mục đầu).
  /// Không phải mảng, hoặc mảng khác rỗng mà không phần tử nào hợp lệ →
  /// `null` (coi như vắng).
  static List<IndustryWorkRequest>? _workRequests(Object? list) {
    if (list is! List) return null;
    final seen = <String>{};
    final out = <IndustryWorkRequest>[
      for (final e in _entries(list))
        if (seen.add(e.key))
          IndustryWorkRequest(
            key: e.key,
            label: _text(e.value['label']),
            kind: _text(e.value['kind']),
            short: _text(e.value['short']),
          ),
    ];
    if (out.isEmpty && list.isNotEmpty) return null;
    return List.unmodifiable(out);
  }

  /// `workflows` → danh sách (bộ máy lạ / thiếu bị bỏ; mỗi bộ máy giữ quy
  /// trình đầu). Không phải mảng, hoặc mảng khác rỗng mà không phần tử nào
  /// hợp lệ → `null`.
  static List<IndustryWorkflow>? _workflows(Object? list) {
    if (list is! List) return null;
    final flows = <String>{};
    final out = <IndustryWorkflow>[];
    for (final e in _entries(list)) {
      final flow = _text(e.value['flow']);
      if (flow == null || !IndustryFlow.all.contains(flow)) continue;
      if (!flows.add(flow)) continue;
      final marks = <String, IndustryWorkflowMark>{};
      for (final m in _entries(e.value['marks'])) {
        final mark = IndustryWorkflowMark(
          label: _text(m.value['label']),
          choice: _text(m.value['choice']),
        );
        if (mark.label == null && mark.choice == null) continue;
        marks.putIfAbsent(m.key, () => mark);
      }
      final rawReq = e.value['requests'];
      final requests = rawReq is List
          ? List<String>.unmodifiable(<String>{
              for (final r in rawReq)
                if (r is String && r.isNotEmpty) r,
            })
          : null;
      final def = _text(e.value['default_request']);
      out.add(
        IndustryWorkflow(
          key: e.key,
          flow: flow,
          name: _text(e.value['name']),
          sections: List.unmodifiable([
            if (e.value['sections'] case final List l)
              for (final s in l)
                if (_text(s) case final String t) t,
          ]),
          marks: Map.unmodifiable(marks),
          requests: requests,
          defaultRequest: def != null && (requests?.contains(def) ?? false)
              ? def
              : null,
        ),
      );
    }
    if (out.isEmpty && list.isNotEmpty) return null;
    return List.unmodifiable(out);
  }

  /// Phần tử Map có `key` là chuỗi khác rỗng, theo thứ tự mảng.
  static Iterable<MapEntry<String, Map<Object?, Object?>>> _entries(
    Object? list,
  ) sync* {
    if (list is! List) return;
    for (final item in list) {
      if (item is! Map) continue;
      final key = item['key'];
      if (key is! String || key.isEmpty) continue;
      yield MapEntry(key, item);
    }
  }

  static String? _text(Object? v) =>
      v is String && v.trim().isNotEmpty ? v : null;

  @override
  bool operator ==(Object other) =>
      other is IndustryCatalogs &&
      mapEquals(other._stages, _stages) &&
      mapEquals(other._serviceKinds, _serviceKinds) &&
      listEquals(other.workRequests, workRequests) &&
      listEquals(other.workflows, workflows) &&
      listEquals(other.templates, templates);

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered([
      for (final e in _stages.entries) Object.hash(e.key, e.value),
    ]),
    Object.hashAllUnordered([
      for (final e in _serviceKinds.entries) Object.hash(e.key, e.value),
    ]),
    Object.hashAll(workRequests),
    Object.hashAll(workflows),
    Object.hashAll(templates),
  );

  @override
  String toString() =>
      'IndustryCatalogs($_stages, $_serviceKinds, $workRequests, $workflows, '
      '$templates)';
}
