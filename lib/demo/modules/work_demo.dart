import '../../core/utils/formatters.dart';
import '../../core/utils/text_search.dart';
import '../../modules/plans/domain/plan.dart';
import '../../modules/plans/domain/progress_board.dart';
import '../demo_backend.dart';
import '../demo_seed.dart';
import 'ep_demo.dart';
import 'kho_demo.dart' show demoKhoUnitSummary;
import 'work_documents_demo.dart' show workDocumentsDemo;
import 'work_reports_demo.dart' show workDemoBonusTiersVnd;

/// Dữ liệu mẫu: công việc, dự án (kế hoạch), đội nhóm, thành viên, nhãn việc.
///
/// Mọi lượt ghi chỉ sống trong RAM của phiên: tạo/sửa việc, đổi trạng thái,
/// kéo cột, tick việc con, bình luận, tạo kế hoạch/team, yêu thích… đều hiện
/// ngay ở lượt đọc sau, và mất khi tắt app. Tên người, khách, sản phẩm đều BỊA.
///
/// Không có URL ảnh nào: tệp đính kèm chỉ mang tên (`type: file`, `url` rỗng),
/// ảnh nền kế hoạch là token gradient — không lượt nào chạm máy chủ thật.
void registerWorkDemo(DemoRoutes r, [DemoLinks? links]) =>
    _WorkDemo(links).register(r);

// ── Người trong dữ liệu mẫu ────────────────────────────────────────────────

final _me = demoPeople[0].id;
final _anh = demoPeople[1].id;
final _bao = demoPeople[2].id;
final _ha = demoPeople[3].id;
final _long = demoPeople[4].id;

// ── Id cố định của dữ liệu gốc (dạng uuid) ─────────────────────────────────

const _teamSales = '01900000-0000-7000-8000-00000000c001';
const _teamTech = '01900000-0000-7000-8000-00000000c002';

const _pDelivery = '01900000-0000-7000-8000-00000000b001';
const _pWarranty = '01900000-0000-7000-8000-00000000b002';
const _pTet = '01900000-0000-7000-8000-00000000b003';
const _pStore = '01900000-0000-7000-8000-00000000b004';

/// Kế hoạch hệ thống Đàn cơ (`GET /tasks/ap/project`, VIEC-1).
const _pAcoustic = '01900000-0000-7000-8000-00000000b005';

/// Năm giai đoạn Đàn cơ theo tiến độ (cùng chặng cũ của API: 0 · <80% ·
/// 80–99% · 100% · xác nhận trong 30 ngày).
List<Map<String, dynamic>> get _apSections => [
  {
    'id': 's1',
    'name': 'Chưa làm',
    'order': 0,
    'progress_by': 'percent',
    'progress_min': 0,
    'progress_max': 0,
    'ap_role': 'todo',
  },
  {
    'id': 's2',
    'name': 'Đang làm',
    'order': 1,
    'progress_by': 'percent',
    'progress_min': 1,
    'progress_max': 79,
    'ap_role': 'doing',
  },
  {
    'id': 's3',
    'name': 'Sắp hoàn thiện',
    'order': 2,
    'progress_by': 'percent',
    'progress_min': 80,
    'progress_max': 99,
    'ap_role': 'near',
  },
  {
    'id': 's4',
    'name': 'Đã hoàn thiện',
    'order': 3,
    'progress_by': 'all',
    'ap_role': 'done',
  },
  {
    'id': 's5',
    'name': 'Đã xác nhận',
    'order': 4,
    'approval': true,
    'visible_days': 30,
    'counts_for_kpi': true,
    'ap_role': 'confirmed',
  },
];

/// Kế hoạch hệ thống Việc lẻ (`GET /tasks/loose/project`, VIEC-4).
const _pLoose = '01900000-0000-7000-8000-00000000b006';

// Trang Dự án (VIEC-6): một dự án Đã xong, một Lưu trữ, một Mẫu; hai phòng
// ban cho Cơ cấu tổ chức.
const _pDoneNov = '01900000-0000-7000-8000-00000000b011';
const _pArchived = '01900000-0000-7000-8000-00000000b012';
const _pTemplate = '01900000-0000-7000-8000-00000000b013';
const _deptTech = '01900000-0000-7000-8000-00000000d001';
const _deptSales = '01900000-0000-7000-8000-00000000d002';

String _taskId(int n) =>
    '01900000-0000-7000-8000-00000000e${n.toString().padLeft(3, '0')}';

// ── Tiện ích nhỏ ───────────────────────────────────────────────────────────

String _ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// Ngày lịch VN cách hôm nay [offset] ngày, dạng `YYYY-MM-DD` như API.
String _day(int offset) => _ymd(VnTime.today().add(Duration(days: offset)));

String _now() => DateTime.now().toUtc().toIso8601String();

String _hoursAgo(num hours) => DateTime.now()
    .toUtc()
    .subtract(Duration(minutes: (hours * 60).round()))
    .toIso8601String();

String? _s(Object? v) {
  if (v == null) return null;
  final text = '$v'.trim();
  return text.isEmpty || text == 'null' ? null : text;
}

/// Mảng chuỗi (bỏ phần tử rỗng). Một chuỗi đơn — trường multipart chỉ có một
/// giá trị — thành mảng một phần tử.
List<String> _strs(Object? v) => switch (v) {
  final List list => [for (final x in list) ?_s(x)],
  _ => [?_s(v)],
};

/// Tham số query dạng `a,b,c` (`ids=`, `types=`).
List<String> _csv(Object? v) => [
  for (final part in _strs(v).expand((s) => s.split(',')))
    if (part.trim().isNotEmpty) part.trim(),
];

/// Id người (user id). Nhận cả membership id cho chắc.
String? _userId(Object? raw) {
  final id = _s(raw);
  if (id == null) return null;
  return demoPersonById(id)?.id;
}

String? _nameOf(Object? id) => demoPersonById(_s(id))?.name;

List<Map<String, dynamic>> _maps(Object? v) => v is List
    ? [
        for (final x in v)
          if (x is Map) Map<String, dynamic>.from(x),
      ]
    : <Map<String, dynamic>>[];

bool _bool(Object? v) => v == true || v == 1 || v == '1' || v == 'true';

/// Mức ưu tiên API nhận. Giá trị lạ giữ `med` như server.
String _priority(Object? v) => switch (_s(v)) {
  'low' => 'low',
  'high' => 'high',
  _ => 'med',
};

DemoResponse _locked() => const DemoResponse(423, {
  'success': false,
  'code': 'task_locked',
  'message': 'Việc đã khoá. Mở khoá trước khi sửa.',
});

DemoResponse _invalid(String field, String message) => DemoResponse(422, {
  'success': false,
  'message': message,
  'errors': {
    field: [message],
  },
});

/// Một việc con trong dữ liệu gốc: tên, đã xong, người làm.
typedef _Step = (String title, bool done, String? assignee);

class _WorkDemo {
  _WorkDemo([this._links]) {
    _seedLabels();
    _seedTeams();
    _seedProjects();
    _seedTasks();
  }

  final DemoLinks? _links;

  /// Tên khách của việc: tra danh sách khách (crm demo) theo `customer_id`;
  /// khách đã xoá → null. Dữ liệu gieo sẵn mang `customer_name` riêng.
  String? _customerName(Map<String, dynamic> t) {
    final id = _s(t['customer_id']);
    if (id == null) return null;
    return _links?.customerName?.call(id) ?? _s(t['customer_name']);
  }

  final _labels = <Map<String, dynamic>>[];
  final _teams = <Map<String, dynamic>>[];

  /// Phòng ban (`/org-units` type `department`); team nằm ở [_teams] kèm
  /// `parent_id`.
  final _depts = <Map<String, dynamic>>[
    {'id': _deptTech, 'name': 'Phòng Kỹ thuật'},
    {'id': _deptSales, 'name': 'Phòng Kinh doanh'},
  ];
  final _projects = <Map<String, dynamic>>[];
  final _tasks = <Map<String, dynamic>>[];

  /// Thùng rác: việc / dự án đã xoá mềm (kèm `deleted_at`).
  final _trashedTasks = <Map<String, dynamic>>[];
  final _trashedProjects = <Map<String, dynamic>>[];

  /// Lời nhắc theo id việc.
  final _reminders = <String, List<Map<String, dynamic>>>{};

  /// Kế hoạch người dùng demo đã đánh dấu yêu thích.
  final _favorites = <String>{_pDelivery};

  /// `zalo_user_id` theo membership id.
  final _zalo = <String, String>{};

  int _coverTurn = 0;

  // ── Dữ liệu gốc ──────────────────────────────────────────────────────────

  void _seedLabels() {
    const rows = [
      ('giao_gap', 'Giao gấp', '#DC2626'),
      ('khach_vip', 'Khách VIP', '#E8890C'),
      ('lap_dat', 'Lắp đặt', '#0A7D76'),
      ('bao_hanh', 'Bảo hành', '#2563EB'),
      ('cho_hang', 'Chờ hàng', '#56637A'),
    ];
    for (var i = 0; i < rows.length; i++) {
      final (code, label, color) = rows[i];
      _labels.add({
        'id': '01900000-0000-7000-8000-00000000f00${i + 1}',
        'tenant_id': demoTenantId,
        'group_key': 'TASK_LABEL',
        'code': code,
        'label': label,
        'color': color,
        'icon': null,
        'sort_order': i + 1,
        'is_default': false,
        'is_system': false,
        'is_active': true,
        'created_at': demoAgo(days: 60),
        'updated_at': demoAgo(days: 60),
      });
    }
  }

  void _seedTeams() {
    _teams.addAll([
      {
        'id': _teamSales,
        'name': 'Kinh doanh & CSKH',
        'description':
            'Bán hàng tại cửa hàng, tư vấn qua điện thoại, chăm sóc '
            'khách sau mua.',
        'color': '#2563EB',
        'member_ids': [_me, _anh, _bao, _ha],
        'archived': false,
        'org_unit_type': 'team',
        'parent_id': _deptSales,
        'leader_user_id': _anh,
        'use_sales': true,
        'use_inbox': true,
        'leader_scope': false,
        'created_at': demoAgo(days: 120),
        'updated_at': demoAgo(days: 10),
      },
      {
        'id': _teamTech,
        'name': 'Kỹ thuật – giao lắp',
        'description': 'Giao hàng, lắp đặt và bảo hành tại nhà khách.',
        'color': '#0A7D76',
        'member_ids': [_me, _long, _anh],
        'archived': false,
        'org_unit_type': 'team',
        'parent_id': _deptTech,
        'leader_user_id': _long,
        'use_sales': false,
        'use_inbox': false,
        'leader_scope': false,
        'created_at': demoAgo(days: 120),
        'updated_at': demoAgo(days: 12),
      },
    ]);
  }

  Map<String, dynamic> _seedProject({
    required String id,
    required String name,
    required String? teamId,
    required String cover,
    required String color,
    required List<String> sections,
    Set<String> kpiSections = const {},
    Set<String> gatedSections = const {},
    String? owner,
    String? description,
    List<String> members = const [],
    Map<String, String> roles = const {},
    List<Map<String, dynamic>> customFields = const [],
    int createdDaysAgo = 30,
  }) => {
    'id': id,
    'name': name,
    'description': description,
    'color': color,
    'cover': cover,
    'status': 'active',
    'team_id': teamId,
    'owner_id': owner ?? _me,
    // Đàn cơ: bảng theo tiến độ như sau `release:run bang-tien-do` (API #324).
    'sections': id == _pAcoustic
        ? _apSections
        : [
            for (var i = 0; i < sections.length; i++)
              {
                'id': 's${i + 1}',
                'name': sections[i],
                'order': i,
                if (gatedSections.contains(sections[i]))
                  'requires_checklist': true,
                if (kpiSections.contains(sections[i])) 'counts_for_kpi': true,
              },
          ],
    if (id == _pAcoustic) 'board_mode': 'progress',
    'member_ids': members,
    'member_roles': roles,
    'custom_fields': customFields,
    'is_template': false,
    // Kế hoạch hệ thống có mục riêng ở menu Công việc (ẩn ở trang Dự án).
    'kind': id == _pAcoustic
        ? 'ap_refurb'
        : id == _pLoose
        ? 'loose_tasks'
        : null,
    'statuses': <Map<String, dynamic>>[],
    'default_points': id == _pAcoustic ? 3 : (id == _pLoose ? 2 : 0),
    'start_date': _day(-createdDaysAgo),
    'end_date': null,
    'tenant_id': demoTenantId,
    'created_by': owner ?? _me,
    'created_at': demoAgo(days: createdDaysAgo),
    'updated_at': demoAgo(days: 1),
  };

  void _seedProjects() {
    _projects.addAll([
      _seedProject(
        id: _pDelivery,
        name: 'Giao lắp tháng này',
        description: 'Mọi đơn cần giao và lắp đặt tại nhà khách trong tháng.',
        teamId: _teamTech,
        cover: 'teal-1',
        color: '#0A7D76',
        sections: ['Chờ xếp lịch', 'Đang giao', 'Đang lắp đặt', 'Hoàn tất'],
        kpiSections: {'Hoàn tất'},
        gatedSections: {'Hoàn tất'},
        members: [_me, _long, _anh, _ha],
        roles: {_anh: 'manager', _long: 'member', _ha: 'member'},
        createdDaysAgo: 27,
      ),
      _seedProject(
        id: _pWarranty,
        name: 'Bảo hành – sửa chữa',
        description: 'Tiếp nhận và xử lý yêu cầu bảo hành của khách.',
        teamId: _teamTech,
        cover: 'indigo-1',
        color: '#2563EB',
        sections: ['Tiếp nhận', 'Đang kiểm tra', 'Chờ linh kiện', 'Đã xử lý'],
        members: [_me, _long, _ha],
        roles: {_long: 'manager', _ha: 'member'},
        customFields: [
          {'id': 'cf_serial', 'name': 'Số serial', 'type': 'text'},
          {'id': 'cf_han_bh', 'name': 'Hạn bảo hành', 'type': 'date'},
        ],
        createdDaysAgo: 90,
      ),
      _seedProject(
        id: _pTet,
        name: 'Chiến dịch khuyến mãi Tết',
        description: 'Chuẩn bị chương trình giảm giá và quà tặng dịp Tết.',
        teamId: _teamSales,
        cover: 'clay-1',
        color: '#E8890C',
        sections: ['Ý tưởng', 'Chuẩn bị', 'Đang chạy', 'Đã xong'],
        owner: _anh,
        members: [_anh, _me, _bao, _ha],
        roles: {_me: 'manager', _bao: 'member', _ha: 'member'},
        customFields: [
          {'id': 'cf_ngan_sach', 'name': 'Ngân sách (đ)', 'type': 'number'},
          {
            'id': 'cf_kenh',
            'name': 'Kênh',
            'type': 'select',
            'options': ['Facebook', 'Zalo', 'Tại cửa hàng'],
          },
        ],
        createdDaysAgo: 14,
      ),
      _seedProject(
        id: _pAcoustic,
        name: 'Đàn cơ',
        description:
            'Tân trang đàn cơ: mỗi cây một việc, đi qua các công đoạn.',
        teamId: _teamTech,
        cover: 'slate-1',
        color: '#56637A',
        sections: [
          'Hàng chưa bán',
          'Tháo máy',
          'Vệ sinh',
          'Sơn, đánh bóng',
          'Lắp ráp',
          'Lên dây, kiểm tra',
        ],
        kpiSections: {'Lắp ráp', 'Lên dây, kiểm tra'},
        gatedSections: {'Lên dây, kiểm tra'},
        members: [_me, _long, _anh, _ha],
        roles: {_long: 'manager', _anh: 'member', _ha: 'member'},
        createdDaysAgo: 40,
      ),
      _seedProject(
        id: _pStore,
        name: 'Việc chung cửa hàng',
        teamId: null,
        cover: 'slate-1',
        color: '#56637A',
        sections: ['Cần làm', 'Đang làm', 'Xong'],
        members: [_me, _anh, _bao, _ha, _long],
        createdDaysAgo: 60,
      ),
      {
        ..._seedProject(
          id: _pDoneNov,
          name: 'Giao lắp tháng 11',
          teamId: _teamTech,
          cover: 'teal-2',
          color: '#0A7D76',
          sections: ['Chờ xếp lịch', 'Đang giao', 'Hoàn tất'],
          owner: _long,
          members: [_long, _me, _anh],
          roles: {_me: 'manager', _anh: 'member'},
          createdDaysAgo: 45,
        ),
        'status': 'done',
      },
      {
        ..._seedProject(
          id: _pArchived,
          name: 'Bảo hành 2025',
          teamId: _teamTech,
          cover: 'indigo-1',
          color: '#2563EB',
          sections: ['Tiếp nhận', 'Đã xử lý'],
          members: [_me, _long],
          createdDaysAgo: 300,
        ),
        'status': 'archived',
      },
      {
        ..._seedProject(
          id: _pTemplate,
          name: 'Mẫu giao lắp',
          teamId: _teamTech,
          cover: 'moss-1',
          color: '#5E8C0A',
          sections: ['Chờ xếp lịch', 'Đang giao', 'Đang lắp đặt', 'Hoàn tất'],
          members: [_me],
          createdDaysAgo: 20,
        ),
        'is_template': true,
        'statuses': [
          {'id': 'todo', 'name': 'Cần làm', 'color': '#64748b', 'order': 0},
          {'id': 'doing', 'name': 'Đang làm', 'color': '#3b82f6', 'order': 1},
          {
            'id': 'st-parts',
            'name': 'Chờ linh kiện',
            'color': '#ef4444',
            'order': 2,
          },
          {'id': 'done', 'name': 'Hoàn thành', 'color': '#10b981', 'order': 3},
        ],
      },
    ]);
  }

  /// Một việc gốc, kèm nhật ký dựng sẵn để màn chi tiết và Dòng việc có cái
  /// mà đọc.
  void _seed(
    int n, {
    required String title,
    required String project,
    required String section,
    String status = 'todo',
    String priority = 'med',
    List<String> assignees = const [],
    int? due,
    int? start,
    List<_Step> steps = const [],
    List<String> labels = const [],
    String? description,
    String? customer,
    int createdDaysAgo = 5,
    String? createdBy,
    bool pinned = false,
    bool archived = false,
    Map<String, dynamic> customFields = const {},
    List<(String user, String body, double hoursAgo, List<String> mentions)>
        comments =
        const [],
    int? doneHoursAgo,
  }) {
    final id = _taskId(n);
    final creator = createdBy ?? _me;
    final createdHours = createdDaysAgo * 24.0;
    final firstSection = _sectionsOf(project).firstOrNull?['id'];
    final order =
        1000.0 * (_tasks.where((t) => t['project_id'] == project).length + 1);
    var seq = 0;
    String actId() => '$id-a${++seq}';

    final activity = <Map<String, dynamic>>[
      {
        'id': actId(),
        'type': 'created',
        'user_id': creator,
        'created_at': _hoursAgo(createdHours),
      },
    ];
    if (assignees.isNotEmpty) {
      activity.add({
        'id': actId(),
        'type': 'assignees',
        'user_id': creator,
        'created_at': _hoursAgo(createdHours - 0.2),
      });
    }
    if (section != firstSection && firstSection != null) {
      activity.add({
        'id': actId(),
        'type': 'section_id',
        'user_id': assignees.firstOrNull ?? creator,
        'from': firstSection,
        'to': section,
        'created_at': _hoursAgo(createdHours * 0.45),
      });
    }

    final doneSteps = steps.where((s) => s.$2).length;
    var doneIndex = 0;
    final checklist = <Map<String, dynamic>>[];
    for (var i = 0; i < steps.length; i++) {
      final (stepTitle, done, who) = steps[i];
      checklist.add({
        'id': '$id-c${i + 1}',
        'title': stepTitle,
        'done': done,
        'assignee_id': ?who,
      });
      if (done) {
        doneIndex++;
        // Rải đều các lần tick trong khoảng từ lúc tạo tới (gần) bây giờ.
        final at = createdHours * (doneSteps + 1 - doneIndex) / (doneSteps + 2);
        activity.add({
          'id': actId(),
          'type': 'subtask_completed',
          'user_id': who ?? assignees.firstOrNull ?? creator,
          'title': stepTitle,
          'created_at': _hoursAgo(at.clamp(0.5, createdHours)),
        });
      }
    }

    String? completedAt;
    if (status == 'done') {
      final hours = (doneHoursAgo ?? 20).toDouble();
      completedAt = _hoursAgo(hours);
      activity.add({
        'id': actId(),
        'type': 'status',
        'user_id': assignees.firstOrNull ?? creator,
        'from': 'doing',
        'to': 'done',
        'created_at': completedAt,
      });
    }
    activity.sort(
      (a, b) => '${a['created_at']}'.compareTo('${b['created_at']}'),
    );

    _tasks.add({
      'id': id,
      'title': title,
      'description': description,
      'status': status,
      'priority': priority,
      'project_id': project,
      'section_id': section,
      'assignee_ids': assignees,
      'due_date': due == null ? null : _day(due),
      'start_date': start == null ? null : _day(start),
      'checklist': checklist,
      'custom_fields': customFields,
      'attachments': <Map<String, dynamic>>[],
      'rating': 0,
      'viewers': [
        for (final (i, who) in assignees.indexed)
          {'user_id': who, 'viewed_at': _hoursAgo(1.5 + i * 3)},
      ],
      'comments': [
        for (final (i, (who, body, hours, mentions)) in comments.indexed)
          {
            'id': '$id-m${i + 1}',
            'body': body,
            'user_id': who,
            'mentioned_user_ids': mentions,
            'created_at': _hoursAgo(hours),
            'attachments': <Map<String, dynamic>>[],
          },
      ],
      'activity': activity,
      'labels': labels,
      'likes': <String>[],
      'archived': archived,
      'pinned': pinned,
      'locked': false,
      'follower_ids': null,
      'assigned_by': assignees.isEmpty ? null : creator,
      'created_by': creator,
      'customer_id': null,
      'customer_name': customer,
      'order': order,
      'created_at': _hoursAgo(createdHours),
      'updated_at': _hoursAgo(createdHours * 0.3),
      'completed_at': completedAt,
    });
  }

  void _seedTasks() {
    // ── Giao lắp tháng này ──
    _seed(
      1,
      title: 'Giao tủ lạnh Inverter 380L – chị Hoa, Bình Thạnh',
      project: _pDelivery,
      section: 's2',
      status: 'doing',
      priority: 'high',
      assignees: [_long, _me],
      due: 0,
      customer: 'Chị Hoa',
      labels: ['lap_dat'],
      pinned: true,
      description:
          'Nhà ở tầng 3, không có thang máy — cần 2 người khiêng. '
          'Khách còn thanh toán 4.500.000đ khi nhận hàng.',
      steps: [
        ('Gọi xác nhận giờ giao', true, _me),
        ('Kiểm tra hàng trước khi xuất kho', true, _long),
        ('Giao và hướng dẫn sử dụng', false, _long),
        ('Thu tiền còn lại', false, _long),
      ],
      comments: [
        (_long, 'Khách hẹn giao sau 14h, em đã gọi xác nhận lại.', 3, []),
        (
          _me,
          'Ok em. Nhớ mang phiếu bảo hành và chụp ảnh lúc bàn giao nhé '
              '@Nguyễn Đức Long',
          1.2,
          [_long],
        ),
      ],
      createdDaysAgo: 3,
    );
    _seed(
      2,
      title: 'Lắp máy lạnh 1.5HP – anh Tuấn, Thủ Đức',
      project: _pDelivery,
      section: 's3',
      status: 'doing',
      priority: 'high',
      assignees: [_long],
      due: -1,
      customer: 'Anh Tuấn',
      labels: ['lap_dat', 'giao_gap'],
      steps: [
        ('Khảo sát vị trí dàn nóng', true, _long),
        ('Đi ống đồng, khoan tường', true, _long),
        ('Hút chân không', false, _long),
        ('Chạy thử và bàn giao', false, _long),
      ],
      comments: [
        (
          _long,
          'Ống đồng thiếu 2m, chiều nay em lấy thêm ở kho rồi làm tiếp.',
          20,
          [],
        ),
      ],
      createdDaysAgo: 4,
    );
    _seed(
      3,
      title: 'Giao sofa góc chữ L – cô Lan, Quận 7',
      project: _pDelivery,
      section: 's1',
      assignees: [_me],
      due: 2,
      customer: 'Cô Lan',
      steps: [
        ('Hẹn lịch với khách', false, _me),
        ('Chuẩn bị xe tải nhỏ', false, _long),
      ],
      createdDaysAgo: 2,
    );
    _seed(
      4,
      title: 'Giao bộ bàn ăn 6 ghế gỗ sồi – anh Phúc',
      project: _pDelivery,
      section: 's1',
      assignees: [_long],
      due: 3,
      customer: 'Anh Phúc',
      createdDaysAgo: 1,
    );
    _seed(
      5,
      title: 'Lắp máy giặt cửa trước 9kg – chị Ngọc',
      project: _pDelivery,
      section: 's4',
      status: 'done',
      assignees: [_long],
      due: -2,
      customer: 'Chị Ngọc',
      labels: ['lap_dat'],
      steps: [
        ('Tháo bu lông vận chuyển', true, _long),
        ('Nối ống cấp và xả nước', true, _long),
        ('Chạy thử một chu trình', true, _long),
      ],
      createdDaysAgo: 6,
      doneHoursAgo: 30,
    );
    _seed(
      6,
      title: 'Giao và lắp kệ tivi treo tường – anh Khoa',
      project: _pDelivery,
      section: 's4',
      status: 'done',
      priority: 'low',
      assignees: [_long, _me],
      due: -4,
      customer: 'Anh Khoa',
      steps: [
        ('Khoan và bắt giá treo', true, _long),
        ('Cân thăng bằng, đi dây gọn', true, _long),
      ],
      createdDaysAgo: 8,
      doneHoursAgo: 75,
    );
    _seed(
      7,
      title: 'Giao tủ quần áo 3 cánh – chị My, Gò Vấp',
      project: _pDelivery,
      section: 's2',
      status: 'doing',
      assignees: [_me],
      due: 0,
      customer: 'Chị My',
      labels: ['khach_vip'],
      createdDaysAgo: 2,
    );

    // ── Bảo hành – sửa chữa ──
    _seed(
      8,
      title: 'Máy lạnh không mát – anh Dũng (mua tháng 3)',
      project: _pWarranty,
      section: 's2',
      status: 'doing',
      priority: 'high',
      assignees: [_long],
      due: -3,
      customer: 'Anh Dũng',
      labels: ['bao_hanh'],
      customFields: {'cf_serial': 'ML15-008721'},
      steps: [
        ('Kiểm tra gas', true, _long),
        ('Vệ sinh dàn lạnh', false, _long),
      ],
      comments: [
        (
          _ha,
          'Khách báo máy chạy khoảng 10 phút thì không còn mát. Đã hẹn kỹ '
              'thuật qua kiểm tra gas.',
          50,
          [],
        ),
      ],
      createdDaysAgo: 5,
      createdBy: _ha,
    );
    _seed(
      9,
      title: 'Tủ lạnh kêu to khi chạy – chị Thảo',
      project: _pWarranty,
      section: 's1',
      assignees: [_ha],
      due: 1,
      customer: 'Chị Thảo',
      labels: ['bao_hanh'],
      createdDaysAgo: 1,
      createdBy: _ha,
    );
    _seed(
      10,
      title: 'Thay bo mạch máy giặt – cô Bích',
      project: _pWarranty,
      section: 's3',
      assignees: [_long, _me],
      due: 5,
      customer: 'Cô Bích',
      labels: ['bao_hanh', 'cho_hang'],
      customFields: {'cf_serial': 'MG9-110354'},
      steps: [
        ('Đặt bo mạch với hãng', true, _me),
        ('Hẹn ngày thay với khách', false, _long),
      ],
      createdDaysAgo: 7,
    );
    _seed(
      11,
      title: 'Nồi chiên không dầu lỗi nút nguồn – đổi máy mới',
      project: _pWarranty,
      section: 's4',
      status: 'done',
      priority: 'low',
      assignees: [_ha],
      due: -6,
      labels: ['bao_hanh'],
      createdDaysAgo: 9,
      doneHoursAgo: 120,
      createdBy: _ha,
    );
    _seed(
      12,
      title: 'Ghế sofa bong da tay vịn – kiểm tra tại nhà',
      project: _pWarranty,
      section: 's1',
      priority: 'low',
      assignees: [_me],
      labels: ['bao_hanh'],
      createdDaysAgo: 2,
      createdBy: _ha,
    );

    // ── Chiến dịch khuyến mãi Tết ──
    _seed(
      13,
      title: 'Lên danh sách sản phẩm giảm giá Tết',
      project: _pTet,
      section: 's2',
      status: 'doing',
      priority: 'high',
      assignees: [_anh, _me],
      due: 4,
      createdBy: _anh,
      customFields: {'cf_kenh': 'Tại cửa hàng'},
      steps: [
        ('Chọn 20 mã điện lạnh', true, _anh),
        ('Chọn 10 mã nội thất', false, _me),
        ('Chốt mức giảm với kế toán', false, _anh),
      ],
      comments: [
        (_anh, 'Mọi người góp ý danh sách trước thứ Sáu nhé.', 26, []),
      ],
      createdDaysAgo: 6,
    );
    _seed(
      14,
      title: 'Thiết kế banner và tờ rơi khuyến mãi',
      project: _pTet,
      section: 's2',
      assignees: [_bao],
      due: 7,
      createdBy: _anh,
      customFields: {'cf_kenh': 'Facebook', 'cf_ngan_sach': 3000000},
      createdDaysAgo: 4,
    );
    _seed(
      15,
      title: 'Nhắn tin Zalo chúc Tết cho khách cũ',
      project: _pTet,
      section: 's1',
      assignees: [_ha],
      due: 10,
      createdBy: _anh,
      customFields: {'cf_kenh': 'Zalo'},
      createdDaysAgo: 3,
    );
    _seed(
      16,
      title: 'Chuẩn bị quà tặng kèm (bao lì xì, móc khoá)',
      project: _pTet,
      section: 's1',
      priority: 'low',
      assignees: [_me],
      due: 12,
      createdBy: _anh,
      createdDaysAgo: 3,
    );
    _seed(
      17,
      title: 'Chụp ảnh bộ sản phẩm mới cho fanpage',
      project: _pTet,
      section: 's4',
      status: 'done',
      assignees: [_bao],
      due: -5,
      createdBy: _anh,
      steps: [('Dọn góc trưng bày', true, _bao), ('Chụp 30 tấm', true, _bao)],
      createdDaysAgo: 10,
      doneHoursAgo: 100,
    );

    // ── Việc chung cửa hàng ──
    _seed(
      18,
      title: 'Kiểm kê kho cuối tháng',
      project: _pStore,
      section: 's1',
      priority: 'high',
      assignees: [_me, _bao],
      due: 2,
      steps: [
        ('Kho điện lạnh', false, _bao),
        ('Kho nội thất', false, _me),
        ('Phụ kiện và linh kiện', false, null),
      ],
      createdDaysAgo: 2,
    );
    _seed(
      19,
      title: 'Gửi báo giá điều hoà cho văn phòng anh Vinh',
      project: _pStore,
      section: 's2',
      status: 'doing',
      priority: 'high',
      assignees: [_bao, _me],
      due: -1,
      customer: 'Anh Vinh',
      labels: ['khach_vip'],
      steps: [
        ('Khảo sát diện tích các phòng', true, _bao),
        ('Lập báo giá 6 máy', false, _bao),
      ],
      createdDaysAgo: 4,
    );
    _seed(
      20,
      title: 'Gọi lại khách hỏi giá bếp từ đôi',
      project: _pStore,
      section: 's2',
      status: 'doing',
      assignees: [_me],
      due: 0,
      createdDaysAgo: 1,
    );
    _seed(
      21,
      title: 'Sắp xếp lại khu trưng bày sofa',
      project: _pStore,
      section: 's3',
      status: 'done',
      priority: 'low',
      assignees: [_anh, _long],
      due: -3,
      createdDaysAgo: 7,
      doneHoursAgo: 60,
    );
    _seed(
      22,
      title: 'Cập nhật bảng giá mới lên quầy',
      project: _pStore,
      section: 's1',
      assignees: [_ha],
      createdDaysAgo: 1,
    );
    _seed(
      23,
      title: 'Dọn hàng trưng bày mẫu cũ',
      project: _pStore,
      section: 's3',
      status: 'done',
      priority: 'low',
      assignees: [_long],
      due: -20,
      archived: true,
      createdDaysAgo: 25,
      doneHoursAgo: 400,
    );
    _seedAcoustic();
    _seedTaskCard();
    _seedLoose();
  }

  /// Việc lẻ (VIEC-4): kế hoạch hệ thống `loose_tasks` (nhóm Bảo hành ·
  /// Xưởng · Nội bộ như bảng web), việc có loại + chi phí, một việc gắn cây,
  /// một việc quá hạn, việc đã xong tháng này (ô Chi phí tháng này).
  void _seedLoose() {
    _projects.add(
      _seedProject(
        id: _pLoose,
        name: 'Việc lẻ',
        description: 'Bảo hành, sự vụ xưởng, việc phát sinh không cần dự án.',
        teamId: _teamTech,
        cover: 'slate-1',
        color: '#56637A',
        sections: ['Bảo hành', 'Xưởng', 'Nội bộ'],
        members: [_me, _bao, _ha, _long],
        createdDaysAgo: 40,
      ),
    );
    var n = 960;
    void loose(
      String title, {
      required String kind,
      required String section,
      String status = 'todo',
      List<String> assignees = const [],
      int? due,
      int? cost,
      Map<String, dynamic>? unit,
      int? doneHoursAgo,
    }) {
      _seed(
        ++n,
        title: title,
        project: _pLoose,
        section: section,
        status: status,
        assignees: assignees,
        due: due,
        createdDaysAgo: 6,
        doneHoursAgo: doneHoursAgo,
      );
      _tasks.last
        ..['loose_kind'] = kind
        ..['cost'] = cost;
      if (unit != null) {
        _tasks.last
          ..['subject'] = {'type': 'unit', 'id': unit['id'], 'role': 'loose'}
          ..['unit'] = unit;
      }
    }

    loose(
      'Thay búa nốt La3',
      kind: 'warranty',
      section: 's1',
      status: 'doing',
      assignees: [_bao],
      due: 1,
      cost: 850000,
      unit: {
        'id': 'unit-3301174',
        'maker': 'YAMAHA',
        'model': 'U1H',
        'serial': '3301174',
        'place': 'in_shop',
        'sale': 'sold',
      },
    );
    loose('Đánh bóng nắp KAWAI K-300', kind: 'polish', section: 's2', due: -3);
    loose(
      'Sửa pedal kêu nhà khách Phạm Minh Đức',
      kind: 'repair',
      section: 's1',
      status: 'doing',
      assignees: [_long],
      due: 4,
      cost: 1200000,
    );
    loose('Dọn kho linh kiện', kind: 'other', section: 's3', assignees: [_ha]);
    loose(
      'Thay dây Mi2 cây YAMAHA U3',
      kind: 'repair',
      section: 's2',
      status: 'done',
      assignees: [_bao],
      cost: 450000,
      doneHoursAgo: 30,
    );
    loose(
      'Vệ sinh bàn phím CASIO AP-550',
      kind: 'polish',
      section: 's2',
      status: 'done',
      assignees: [_ha],
      cost: 0,
      doneHoursAgo: 80,
    );
  }

  /// Bốn ô đầu màn Việc lẻ (`GET /tasks/loose/summary`) — cùng luật API
  /// `LooseTaskSummary`: chưa xong, quá hạn, xong tháng này, chi phí của việc
  /// xong tháng này.
  Map<String, dynamic> _looseSummary() {
    final today = _day(0);
    final month = today.substring(0, 7);
    var open = 0, overdue = 0, doneMonth = 0, cost = 0;
    for (final t in _tasks) {
      if (t['project_id'] != _pLoose || t['archived'] == true) continue;
      if (t['deleted_at'] != null) continue;
      if (t['status'] != 'done') {
        open++;
        final due = _s(t['due_date']);
        if (due != null && due.substring(0, 10).compareTo(today) < 0) {
          overdue++;
        }
        continue;
      }
      final done = _s(t['completed_at']);
      if (done != null &&
          _ymd(VnTime.day(DateTime.parse(done))).startsWith(month)) {
        doneMonth++;
        final c = t['cost'];
        if (c is int && c > 0) cost += c;
      }
    }
    return {
      'project_id': _pLoose,
      'month': month,
      'open': open,
      'overdue': overdue,
      'done_month': doneMonth,
      'cost_month': cost,
    };
  }

  /// Thẻ việc (VIEC-2): một việc Đàn cơ có điểm riêng, chờ một việc khác
  /// (phụ thuộc) và một việc lặp hàng tuần — để màn Thông tin thêm, Điểm KPI,
  /// Phụ thuộc, Lặp lại mở được có dữ liệu.
  void _seedTaskCard() {
    final acoustic = [
      for (final t in _tasks)
        if (t['project_id'] == _pAcoustic && t['status'] != 'done') t,
    ];
    if (acoustic.length >= 2) {
      acoustic[0]
        ..['points'] = 4
        ..['depends_on'] = [acoustic[1]['id']];
    }
    final weekly = _tasks
        .where((t) => t['project_id'] == _pStore && t['status'] != 'done')
        .firstOrNull;
    weekly?['recurrence'] = {
      'freq': 'weekly',
      'interval': 1,
      'until': _day(60),
    };
  }

  /// Bảng Đàn cơ (VIEC-1): việc gắn cây trong Kho (`unit`), công đoạn là
  /// việc con, một cây đã giao (cột ảo "Đã giao"), một việc chưa đặt lịch.
  void _seedAcoustic() {
    const steps = [
      'Tháo cơ',
      'Kiểm tra bộ máy',
      'Vệ sinh',
      'Thay nỉ búa',
      'Chỉnh búa',
      'Sơn',
      'Đánh bóng',
      'Lắp ráp',
      'Lên dây',
      'Kiểm tra cuối',
    ];
    List<_Step> done(int n, String? who) => [
      for (var i = 0; i < steps.length; i++) (steps[i], i < n, who),
    ];
    var n = 900;
    void unitTask({
      required String section,
      required String maker,
      required String model,
      required String serial,
      required int stepsDone,
      List<String> assignees = const [],
      int? due,
      int? start,
      String status = 'doing',
      String priority = 'med',
      String? customer,
      String? customerId,
      String place = 'in_shop',
      String sale = 'available',
      bool pinned = false,
    }) {
      _seed(
        ++n,
        title: '$maker $model · $serial',
        project: _pAcoustic,
        section: section,
        status: status,
        priority: priority,
        assignees: assignees,
        due: due,
        start: start,
        steps: done(stepsDone, assignees.firstOrNull),
        customer: customer,
        pinned: pinned,
        createdDaysAgo: 12,
      );
      final unitId = 'unit-$serial';
      _tasks.last
        ..['subject'] = {'type': 'kho_unit', 'id': unitId, 'role': 'refurbish'}
        ..['unit'] = {
          'id': unitId,
          'maker': maker,
          'model': model,
          'serial': serial,
          'lot_code': 'NK43827',
          'place': place,
          'sale': sale,
          'customer_id': ?customerId,
          'customer_name': ?customer,
        };
    }

    unitTask(
      section: 's2',
      maker: 'KAWAI',
      model: 'KU-2',
      serial: '1873320',
      stepsDone: 7,
      assignees: [_ha, _long],
      due: -2,
      start: -6,
      priority: 'high',
      customer: 'Phạm Minh Đức',
      customerId: 'cus-pmd',
      sale: 'sold',
    );
    unitTask(
      section: 's2',
      maker: 'YAMAHA',
      model: 'UX3',
      serial: '3561208',
      stepsDone: 9,
      assignees: [_anh],
      due: 4,
      start: -1,
    );
    unitTask(
      section: 's2',
      maker: 'YAMAHA',
      model: 'U1H',
      serial: '4410047',
      stepsDone: 2,
      assignees: [_long],
      due: 2,
      start: 0,
      status: 'todo',
    );
    unitTask(
      section: 's1',
      maker: 'YAMAHA',
      model: 'U3H',
      serial: '2076958',
      stepsDone: 0,
      status: 'todo',
    );
    unitTask(
      section: 's3',
      maker: 'KAWAI',
      model: 'BL-31',
      serial: '1544087',
      stepsDone: 3,
      assignees: [_ha],
      due: 7,
      start: 1,
    );
    unitTask(
      section: 's5',
      maker: 'KAWAI',
      model: 'K-300',
      serial: '3340117',
      stepsDone: 8,
      assignees: [_ha],
      due: -4,
      start: -10,
      status: 'waiting',
      priority: 'low',
    );
    unitTask(
      section: 's6',
      maker: 'YAMAHA',
      model: 'U1',
      serial: '2210457',
      stepsDone: 10,
      assignees: [_anh],
      due: -1,
      start: -8,
      status: 'done',
      customer: 'Trường Hoa Sen',
      customerId: 'cus-ths',
      place: 'delivered',
      sale: 'delivered',
    );
    // Đàn cơ theo tiến độ (14/12/2026): một cây đủ 10/10 chờ xác nhận, một
    // cây trễ hạn có khách gõ tay, một cây chưa làm.
    unitTask(
      section: 's6',
      maker: 'KAWAI',
      model: 'KS-2F',
      serial: '732104',
      stepsDone: 10,
      assignees: [_ha],
      due: 1,
      start: -5,
      customer: 'Emoji Music',
    );
    unitTask(
      section: 's2',
      maker: 'YAMAHA',
      model: 'U3A',
      serial: '3021457',
      stepsDone: 5,
      assignees: [_long],
      due: -6,
      start: -9,
    );
    _tasks.last['customer_name'] = 'Huỳnh Giao';
    _tasks.last['customer_id'] = 'demo-cus-huynh-giao';
    unitTask(
      section: 's1',
      maker: 'YAMAHA',
      model: 'YUS',
      serial: '3362878',
      stepsDone: 0,
      status: 'todo',
      customer: 'Andante Music Arts',
    );
    _seed(
      ++n,
      title: 'Mua thêm nỉ búa Đức',
      project: _pAcoustic,
      section: 's5',
      assignees: [_long],
      createdDaysAgo: 3,
    );
    // Thùng rác của bảng (Khôi phục đưa về nhóm cũ).
    _seed(
      ++n,
      title: 'Chụp ảnh lô NK43827 lần 2',
      project: _pAcoustic,
      section: 's1',
      createdDaysAgo: 6,
    );
    _trashedTasks.add(
      _tasks.removeLast()
        ..['deleted_at'] = demoAgo(days: 3)
        ..['deleted_by'] = _ha,
    );
    // Trang Dự án (VIEC-6): dự án Đã xong / Lưu trữ cũng có việc.
    _seed(
      ++n,
      title: 'Lắp đặt KAWAI K-300 nhà khách',
      project: _pDoneNov,
      section: 's3',
      status: 'done',
      assignees: [_long],
      createdDaysAgo: 40,
    );
    _seed(
      ++n,
      title: 'Bảo dưỡng YAMAHA U1H · 3301174',
      project: _pArchived,
      section: 's2',
      status: 'done',
      assignees: [_long],
      createdDaysAgo: 200,
      archived: true,
    );
    _seed(
      ++n,
      title: 'Tiếp nhận đàn ROLAND HP704',
      project: _pArchived,
      section: 's1',
      assignees: [_ha],
      createdDaysAgo: 210,
    );
  }

  // ── Tra cứu ──────────────────────────────────────────────────────────────

  Map<String, dynamic>? _project(Object? id) {
    final key = _s(id);
    for (final p in _projects) {
      if (p['id'] == key) return p;
    }
    return null;
  }

  /// Số thứ tự id cho việc Đàn cơ tạo trong demo (`e980`…).
  int _apCreated = 980;

  /// Khối `ap` của một việc Đàn cơ (cùng luật `ApRefurb::stage` ở API).
  Map<String, dynamic> _apInfo(Map<String, dynamic> t) {
    final steps = _maps(t['checklist']);
    final total = steps.length;
    final done = steps.where((c) => c['done'] == true).length;
    final ap = ((t['ap'] as Map?) ?? const {}).cast<String, dynamic>();
    final confirmed = t['status'] == 'done';
    final stage = confirmed
        ? 'confirmed'
        : total == 0 || done == 0
        ? 'todo'
        : done >= total
        ? 'done'
        : done * 5 < total * 4
        ? 'doing'
        : 'near';
    final unit = t['unit'] is Map ? t['unit'] as Map : null;
    final fromUnit = unit == null ? null : _s(unit['customer_name']);
    final customerId = _s(t['customer_id']);
    final linked = customerId == null ? null : _customerName(t);
    return {
      'stage': stage,
      'done': done,
      'total': total,
      'customer': fromUnit ?? linked,
      'customer_source': fromUnit != null
          ? 'order'
          : linked != null
          ? 'customer'
          : null,
      'customer_id': fromUnit == null ? customerId : null,
      'order': fromUnit == null
          ? null
          : {'code': _s(unit?['order_code']) ?? 'DH-2026-0139'},
      'confirmed': confirmed
          ? {'by': t['completed_by'] ?? _me, 'at': t['completed_at'] ?? _now()}
          : null,
      'reopen_count': ap['reopen_count'] ?? 0,
    };
  }

  Map<String, dynamic>? _task(Object? id) {
    final key = _s(id);
    for (final t in _tasks) {
      if (t['id'] == key) return t;
    }
    return null;
  }

  Map<String, dynamic>? _team(Object? id) {
    final key = _s(id);
    for (final t in _teams) {
      if (t['id'] == key) return t;
    }
    return null;
  }

  List<Map<String, dynamic>> _sectionsOf(Object? projectId) =>
      _maps(_project(projectId)?['sections']);

  void _log(
    Map<String, dynamic> task,
    String type, {
    String? from,
    String? to,
    String? title,
    String? name,
  }) {
    final activity = _maps(task['activity'])
      ..add({
        'id': demoNewId(),
        'type': type,
        'user_id': _me,
        'from': ?from,
        'to': ?to,
        'title': ?title,
        'name': ?name,
        'created_at': _now(),
      });
    // API giữ tối đa 200 dòng, cắt phần cũ nhất.
    task['activity'] = activity.length > 200
        ? activity.sublist(activity.length - 200)
        : activity;
  }

  void _touch(Map<String, dynamic> task) => task['updated_at'] = _now();

  // ── Trình bày như presenter của API ──────────────────────────────────────

  Map<String, dynamic> _presentStep(Map<String, dynamic> c) {
    final who = _s(c['assignee_id']);
    return {
      'id': c['id'],
      'title': c['title'],
      'done': c['done'] == true,
      'assignee_id': ?who,
      'assignee_name': ?_nameOf(who),
      'due_date': ?_s(c['due_date']),
      'start_date': ?_s(c['start_date']),
      'description': ?_s(c['description']),
    };
  }

  Map<String, dynamic> _presentComment(Map<String, dynamic> c) {
    final mentions = _strs(c['mentioned_user_ids']);
    return {
      'id': c['id'],
      'body': c['body'] ?? '',
      'user_id': c['user_id'],
      'user_name': ?_nameOf(c['user_id']),
      'mentioned_user_ids': mentions,
      'mentioned_user_names': [for (final id in mentions) ?_nameOf(id)],
      'created_at': c['created_at'],
      'attachments': _maps(c['attachments']),
    };
  }

  Map<String, dynamic> _present(Map<String, dynamic> t, {bool detail = false}) {
    final project = _project(t['project_id']);
    final sections = _sectionsOf(t['project_id']);
    final sectionId = _s(t['section_id']);
    String? sectionName;
    for (final s in sections) {
      if (s['id'] == sectionId) sectionName = _s(s['name']);
    }
    final assignees = _strs(t['assignee_ids']);
    final followers = t['follower_ids'] == null
        ? null
        : _strs(t['follower_ids']);
    final comments = _maps(t['comments']);
    final assignedBy = _s(t['assigned_by']);
    final due = _s(t['due_date']);

    return {
      'id': t['id'],
      'title': t['title'],
      'description': ?_s(t['description']),
      'status': t['status'],
      'priority': t['priority'],
      'project_id': ?_s(t['project_id']),
      'project_name': ?_s(project?['name']),
      'section_id': ?sectionId,
      'section_name': ?sectionName,
      'assignee_ids': assignees,
      'assignee_names': [
        for (final id in assignees) _nameOf(id) ?? 'Thành viên',
      ],
      'assignee_avatars': [for (final _ in assignees) null],
      'due_date': ?due,
      'deadline': ?due,
      'start_date': ?_s(t['start_date']),
      'checklist': [for (final c in _maps(t['checklist'])) _presentStep(c)],
      'custom_fields': t['custom_fields'] ?? <String, dynamic>{},
      'attachments': _maps(t['attachments']),
      'rating': t['rating'] ?? 0,
      'labels': _strs(t['labels']),
      if (_strs(t['likes']).isNotEmpty) 'likes': _strs(t['likes']),
      'archived': t['archived'] == true,
      'pinned': t['pinned'] == true,
      'locked': t['locked'] == true,
      if (followers != null) ...{
        'follower_ids': followers,
        'follower_names': [for (final id in followers) _nameOf(id)],
        'follower_avatars': [for (final _ in followers) null],
      },
      'assigned_by': ?assignedBy,
      'assigned_by_name': ?_nameOf(assignedBy),
      'created_by': t['created_by'],
      'created_by_name': ?_nameOf(t['created_by']),
      'customer_id': ?_s(t['customer_id']),
      'customer_name': ?_customerName(t),
      'subject': ?t['subject'],
      'unit': ?t['unit'],
      // KPI điểm (R4): khoá luôn có, null = theo mặc định kế hoạch.
      'points': t['points'],
      'recurrence': ?t['recurrence'],
      'depends_on': _strs(t['depends_on']),
      'loose_kind': ?_s(t['loose_kind']),
      'cost': ?t['cost'],
      'deleted_at': ?_s(t['deleted_at']),
      'deleted_by_name': ?_nameOf(t['deleted_by']),
      'order': t['order'],
      'comments_count': comments.length,
      'viewers': [
        for (final v in _maps(t['viewers']))
          {
            'user_id': v['user_id'],
            'name': ?_nameOf(v['user_id']),
            'viewed_at': v['viewed_at'],
          },
      ],
      'completed_at': ?_s(t['completed_at']),
      'created_at': t['created_at'],
      'updated_at': t['updated_at'],
      // Chi tiết mới mang những phần nặng, như `TaskController::listRow`.
      if (detail) ...{
        'plan_sections': [
          for (final s in sections)
            {'id': s['id'], 'name': s['name'], 'order': s['order']},
        ],
        'comments': [
          for (final c
              in comments.length > 20
                  ? comments.sublist(comments.length - 20)
                  : comments)
            _presentComment(c),
        ],
        'activity': [
          for (final a in _maps(t['activity']))
            {...a, 'user_name': ?_nameOf(a['user_id'])},
        ],
      },
    };
  }

  Map<String, int> _statsOf(String projectId) {
    final today = _day(0);
    var total = 0, done = 0, overdue = 0;
    for (final t in _tasks) {
      if (t['project_id'] != projectId || t['archived'] == true) continue;
      total++;
      if (t['status'] == 'done') {
        done++;
      } else if (_s(t['due_date']) case final due?
          when due.compareTo(today) < 0) {
        overdue++;
      }
    }
    return {
      'total': total,
      'done': done,
      'overdue': overdue,
      'progress': total == 0 ? 0 : (done * 100 / total).round(),
    };
  }

  Map<String, dynamic> _presentProject(Map<String, dynamic> p) {
    final id = p['id'] as String;
    final people = {..._strs(p['member_ids']), ?_s(p['owner_id'])};
    return {
      ...p,
      'team_name': ?_s(_team(p['team_id'])?['name']),
      'stats': _statsOf(id),
      'is_favorite': _favorites.contains(id),
      'member_names': {for (final u in people) u: _nameOf(u)},
      'member_avatars': {for (final u in people) u: null},
      'member_active': {for (final u in people) u: true},
    };
  }

  Map<String, dynamic> _membership(DemoPerson p) => {
    'id': p.membershipId,
    'tenant_id': demoTenantId,
    'user_id': p.id,
    'employee_code': null,
    'member_type': 'employee',
    'status': 'active',
    'job_title': p.jobTitle,
    'joined_at': demoAgo(days: 200),
    'left_at': null,
    'manager_membership_id': null,
    'zalo_user_id': _zalo[p.membershipId],
    'metadata': {'name': p.name},
    'created_at': demoAgo(days: 200),
    'updated_at': demoAgo(days: 3),
    'accepted': true,
    'can_activate': false,
    'invite_email': null,
  };

  Map<String, dynamic> _user(DemoPerson p) => {
    ...p.toUserJson(),
    'created_at': demoAgo(days: 200),
    'updated_at': demoAgo(days: 3),
  };

  // ── Lọc danh sách việc ───────────────────────────────────────────────────

  bool _inBucket(Map<String, dynamic> t, String bucket) {
    final done = t['status'] == 'done';
    final due = _s(t['due_date']);
    final today = _day(0);
    return switch (bucket) {
      'today' => !done && due == today,
      'overdue' => !done && due != null && due.compareTo(today) < 0,
      'upcoming' => !done && due != null && due.compareTo(today) > 0,
      'open' => !done,
      _ => true,
    };
  }

  bool _matches(Map<String, dynamic> t, String needle) {
    final hay = foldDiacritics(
      [
        t['title'],
        t['description'],
        t['customer_name'],
        _project(t['project_id'])?['name'],
      ].whereType<String>().join(' '),
    );
    return hay.contains(foldDiacritics(needle));
  }

  DemoResponse _listTasks(DemoRequest req) {
    final archived = req.q('archived') ?? 'active';
    final projectId = req.q('project_id');
    final assignee = req.q('assignee') == 'me'
        ? _me
        : _userId(req.q('assignee_id'));
    final search = req.q('search');
    final bucket = req.q('bucket') ?? 'all';

    final rows = _tasks.where((t) {
      final isArchived = t['archived'] == true;
      if (archived == 'active' && isArchived) return false;
      if (archived == 'archived' && !isArchived) return false;
      if (projectId != null && t['project_id'] != projectId) return false;
      if ((req.q('assignee') != null || req.q('assignee_id') != null) &&
          !_strs(t['assignee_ids']).contains(assignee)) {
        return false;
      }
      if (search != null && !_matches(t, search)) return false;
      return _inBucket(t, bucket);
    }).toList();

    if (projectId != null) {
      // Thứ tự bảng: ghim trước, rồi `order`, rồi ngày tạo.
      rows.sort((a, b) {
        final pin =
            (b['pinned'] == true ? 1 : 0) - (a['pinned'] == true ? 1 : 0);
        if (pin != 0) return pin;
        final order = ((a['order'] as num?) ?? 0).compareTo(
          (b['order'] as num?) ?? 0,
        );
        if (order != 0) return order;
        return '${a['created_at']}'.compareTo('${b['created_at']}');
      });
    } else {
      // Hàng đợi của một người: hạn gần nhất trước, việc không hạn xuống cuối.
      rows.sort((a, b) {
        final da = _s(a['due_date']) ?? '9999';
        final db = _s(b['due_date']) ?? '9999';
        final c = da.compareTo(db);
        if (c != 0) return c;
        return '${b['created_at']}'.compareTo('${a['created_at']}');
      });
    }

    return paged(req, [for (final t in rows) _present(t)], defaultPerPage: 30);
  }

  // ── Ghi một việc ─────────────────────────────────────────────────────────

  /// `PUT /tasks/{id}`: chỉ những khoá có gửi. Khoá gửi kèm null/'' là XOÁ
  /// (như `UpdateTaskDTO::$provided`).
  DemoResponse? _applyTaskPatch(
    Map<String, dynamic> t,
    Map<String, dynamic> body,
  ) {
    if (body.containsKey('title')) {
      final title = _s(body['title']);
      if (title == null) return _invalid('title', 'Tên việc không được trống.');
      t['title'] = title;
    }
    if (body.containsKey('description')) {
      t['description'] = _s(body['description']);
    }
    if (body.containsKey('customer_id')) {
      t['customer_id'] = _s(body['customer_id']);
      t.remove('customer_name');
    }
    if (body.containsKey('priority')) {
      t['priority'] = _priority(body['priority']);
    }
    if (body.containsKey('rating')) {
      t['rating'] = (int.tryParse('${body['rating']}') ?? 0).clamp(0, 5);
    }
    if (body.containsKey('due_date')) {
      final due = _s(body['due_date']);
      if (due != t['due_date']) {
        t['due_date'] = due;
        _log(t, 'due_date');
      }
    }
    if (body.containsKey('start_date')) {
      t['start_date'] = _s(body['start_date']);
    }
    if (body.containsKey('assignee_ids')) {
      final ids = <String>[];
      for (final raw in _strs(body['assignee_ids'])) {
        final id = _userId(raw);
        if (id == null) {
          return _invalid('assignee_ids', 'Người được giao không hợp lệ.');
        }
        if (!ids.contains(id)) ids.add(id);
      }
      final before = _strs(t['assignee_ids']);
      if (ids.any((id) => !before.contains(id))) t['assigned_by'] = _me;
      if (ids.length != before.length ||
          ids.any((id) => !before.contains(id))) {
        t['assignee_ids'] = ids;
        _log(t, 'assignees');
      }
    }
    if (body.containsKey('follower_ids')) {
      final ids = <String>[];
      for (final raw in _strs(body['follower_ids'])) {
        final id = _userId(raw);
        if (id == null) {
          return _invalid('follower_ids', 'Người theo dõi không hợp lệ.');
        }
        if (!ids.contains(id)) ids.add(id);
      }
      t['follower_ids'] = ids;
    }
    if (body.containsKey('labels')) t['labels'] = _strs(body['labels']);
    if (body.containsKey('archived')) t['archived'] = _bool(body['archived']);
    if (body.containsKey('custom_fields')) {
      final fields = body['custom_fields'];
      t['custom_fields'] = fields is Map
          ? Map<String, dynamic>.from(fields)
          : <String, dynamic>{};
    }
    if (body.containsKey('project_id')) {
      final projectId = _s(body['project_id']);
      if (projectId == null || _project(projectId) == null) {
        return _invalid('project_id', 'Kế hoạch không tồn tại.');
      }
      t['project_id'] = projectId;
    }
    if (body.containsKey('section_id')) {
      final to = _s(body['section_id']);
      final from = _s(t['section_id']);
      // Cổng chất lượng (API `QualityGate`): nhóm có `requires_checklist` mà
      // việc còn công đoạn chưa xong → 422.
      final gated = _sectionsOf(
        t['project_id'],
      ).any((s) => s['id'] == to && s['requires_checklist'] == true);
      final open = [
        for (final c in _maps(t['checklist']))
          if (c['done'] != true) '${c['title']}',
      ];
      if (to != from && gated && open.isNotEmpty) {
        final shown = open.length <= 3
            ? open.join(', ')
            : '${open.take(3).join(', ')} và ${open.length - 3} công đoạn nữa';
        return _invalid('section_id', 'Chưa qua được QC. Chưa xong: $shown');
      }
      if (to != from) {
        t['section_id'] = to;
        _log(t, 'section_id', from: from, to: to);
      }
    }
    if (body['order'] is num) t['order'] = (body['order'] as num).toDouble();
    // Lặp lại (`recurrence`): mảng rỗng / null = không lặp (web gửi `[]`).
    if (body.containsKey('recurrence')) {
      final r = body['recurrence'];
      if (r is Map && r['freq'] != null) {
        final freq = '${r['freq']}';
        if (!const {'daily', 'weekly', 'monthly'}.contains(freq)) {
          return _invalid('recurrence.freq', 'Kiểu lặp không hợp lệ.');
        }
        final n = r['interval'] is num ? (r['interval'] as num).toInt() : 1;
        if (n < 1 || n > 365) {
          return _invalid('recurrence.interval', 'Mỗi N phải từ 1 đến 365.');
        }
        t['recurrence'] = {
          'freq': freq,
          'interval': n,
          'until': ?_s(r['until']),
        };
      } else {
        t['recurrence'] = null;
      }
    }
    if (body.containsKey('depends_on')) {
      t['depends_on'] = [
        for (final id in _strs(body['depends_on']))
          if (id != t['id']) id,
      ];
    }
    if (body.containsKey('loose_kind')) {
      final kind = _s(body['loose_kind']);
      if (kind != null &&
          !const {'repair', 'polish', 'warranty', 'other'}.contains(kind)) {
        return _invalid('loose_kind', 'Loại việc không hợp lệ.');
      }
      t['loose_kind'] = kind;
    }
    if (body.containsKey('cost')) {
      final raw = body['cost'];
      final cost = raw is num ? raw.toInt() : int.tryParse('${raw ?? ''}');
      if (raw != null && '$raw' != '' && (cost == null || cost < 0)) {
        return _invalid('cost', 'Chi phí phải là số không âm.');
      }
      t['cost'] = cost;
    }
    if (body.containsKey('status')) _setStatus(t, _s(body['status']) ?? 'todo');
    _touch(t);
    return null;
  }

  void _setStatus(Map<String, dynamic> t, String status) {
    final from = _s(t['status']) ?? 'todo';
    if (from == status) return;
    t['status'] = status;
    t['completed_at'] = status == 'done' ? _now() : null;
    _log(t, 'status', from: from, to: status);
  }

  double _nextOrder(String? projectId) {
    var max = 0.0;
    for (final t in _tasks) {
      if (t['project_id'] != projectId) continue;
      final o = (t['order'] as num?)?.toDouble() ?? 0;
      if (o > max) max = o;
    }
    return max + 1000;
  }

  Map<String, dynamic> _newTask({
    required String title,
    String? projectId,
    String? sectionId,
    double? order,
    List<String> assignees = const [],
    String? due,
    String? start,
    String priority = 'med',
    String? description,
    List<Map<String, dynamic>> checklist = const [],
    List<String> labels = const [],
    Map<String, dynamic> customFields = const {},
    String? customerName,
  }) {
    final now = _now();
    final task = <String, dynamic>{
      'id': demoNewId(),
      'title': title,
      'description': description,
      'status': 'todo',
      'priority': priority,
      'project_id': projectId,
      'section_id': sectionId,
      'assignee_ids': assignees,
      'due_date': due,
      'start_date': start,
      'checklist': checklist,
      'custom_fields': {...customFields},
      'attachments': <Map<String, dynamic>>[],
      'rating': 0,
      'viewers': <Map<String, dynamic>>[],
      'comments': <Map<String, dynamic>>[],
      'activity': <Map<String, dynamic>>[],
      'labels': labels,
      'likes': <String>[],
      'archived': false,
      'pinned': false,
      'locked': false,
      'follower_ids': null,
      'assigned_by': assignees.isEmpty ? null : _me,
      'created_by': _me,
      'customer_id': null,
      'customer_name': customerName,
      'order': order ?? _nextOrder(projectId),
      'created_at': now,
      'updated_at': now,
      'completed_at': null,
    };
    _log(task, 'created');
    if (assignees.isNotEmpty) _log(task, 'assignees');
    _tasks.add(task);
    return task;
  }

  // ── KPI và dòng việc ─────────────────────────────────────────────────────

  Map<String, dynamic> _kpi(DemoRequest req) {
    final projectId = req.q('project_id');
    final today = VnTime.today();
    final asked = DateTime.tryParse(req.q('month') ?? '');
    final month = asked == null
        ? DateTime.utc(today.year, today.month)
        : DateTime.utc(asked.year, asked.month);
    final current = DateTime.utc(today.year, today.month);
    final nextMonth = DateTime.utc(month.year, month.month + 1);

    final counting = <String>[];
    var live = 0;
    for (final p in _projects) {
      if (projectId != null && p['id'] != projectId) continue;
      final kpiSections = {
        for (final s in _maps(p['sections']))
          if (s['counts_for_kpi'] == true) s['id'],
      };
      for (final s in _maps(p['sections'])) {
        if (s['counts_for_kpi'] == true) counting.add('${s['name']}');
      }
      for (final t in _tasks) {
        if (t['project_id'] == p['id'] &&
            t['archived'] != true &&
            kpiSections.contains(t['section_id'])) {
          live++;
        }
      }
    }

    // Tháng đang chạy: một nền cố định cộng số việc đang nằm ở cột đích, để
    // kéo một thẻ sang "Hoàn tất" là thấy KPI nhích. Tháng cũ: số cố định.
    final int delivered;
    if (counting.isEmpty || month.isAfter(current)) {
      delivered = 0;
    } else if (month == current) {
      delivered = 19 + live;
    } else {
      delivered = 24 + (month.month % 3) * 4;
    }

    // D3: bảng ĐỒNG (`tiers_vnd`, `*_bonus_vnd`) như API đợt W; trường cũ
    // (triệu khi tròn triệu, đồng khi lẻ — `BonusTiers::legacyAmount`) giữ
    // cho bản app cũ.
    final tiers = workDemoBonusTiersVnd();
    int legacy(int vnd) => vnd % 1000000 == 0 ? vnd ~/ 1000000 : vnd;
    var reached = 0;
    Map<String, dynamic>? next;
    for (final e in tiers.entries) {
      final count = int.parse(e.key);
      if (delivered >= count) {
        reached = e.value;
      } else {
        next ??= {
          'count': count,
          'bonus': legacy(e.value),
          'bonus_vnd': e.value,
          'remaining': count - delivered,
        };
      }
    }
    final lastDay = nextMonth.subtract(const Duration(days: 1));

    return {
      'from': _ymd(month),
      'until': _ymd(lastDay),
      'delivered': delivered,
      'reached_bonus': legacy(reached),
      'reached_bonus_vnd': reached,
      'next_tier': next,
      'tiers': {for (final e in tiers.entries) e.key: legacy(e.value)},
      'tiers_vnd': tiers,
      'days_left': month == current ? lastDay.day - today.day : 0,
      'counting_sections': counting,
      'rework': counting.isEmpty || month.isAfter(current) ? 0 : 1,
    };
  }

  DemoResponse _feed(DemoRequest req) {
    final types = _csv(req.q('types')).toSet();
    final since = req.q('since');
    final limit = req.qInt('limit', 30).clamp(1, 200);

    final entries = <Map<String, dynamic>>[];
    void add(Map<String, dynamic> t, Map<String, dynamic> a) {
      final at = DateTime.tryParse('${a['created_at']}');
      if (at == null) return;
      final day = _ymd(VnTime.day(at));
      if (since != null && day.compareTo(since) < 0) return;
      if (types.isNotEmpty && !types.contains(a['type'])) return;
      entries.add({
        ...a,
        'task_id': t['id'],
        'task_title': t['title'],
        'project_name': ?_s(_project(t['project_id'])?['name']),
        'user_name': ?_nameOf(a['user_id']),
        'day': day,
        'photos': <String>[],
      });
    }

    for (final t in _tasks) {
      if (t['archived'] == true) continue;
      for (final a in _maps(t['activity'])) {
        add(t, a);
      }
      // "Xong toàn bộ": một dòng riêng khi việc chuyển sang xong.
      if (t['status'] == 'done' && _s(t['completed_at']) != null) {
        add(t, {
          'id': '${t['id']}-done',
          'type': 'piano_done',
          'user_id': _strs(t['assignee_ids']).firstOrNull ?? t['created_by'],
          'created_at': t['completed_at'],
        });
      }
    }
    entries.sort(
      (a, b) => '${b['created_at']}'.compareTo('${a['created_at']}'),
    );

    return DemoResponse(200, {
      'success': true,
      'data': entries.length > limit ? entries.sublist(0, limit) : entries,
      'truncated': false,
    });
  }

  // ── Bảng route ───────────────────────────────────────────────────────────

  void register(DemoRoutes r) {
    _registerTasks(r);
    _registerChecklist(r);
    _registerTaskExtras(r);
    _registerProjects(r);
    _registerTeams(r);
    _registerPeople(r);
    _registerLabels(r);
  }

  void _registerTasks(DemoRoutes r) {
    // Đường tĩnh ĐỨNG TRƯỚC `/tasks/{id}`: route khớp theo thứ tự đăng ký.
    r.get('/tasks/kpi', (req) => ok(_kpi(req)));
    r.get('/tasks/feed', _feed);
    r.get('/tasks/stats', (req) {
      final who = _userId(req.q('assignee_id')) ?? _me;
      final overdue = _tasks
          .where(
            (t) =>
                t['archived'] != true &&
                _strs(t['assignee_ids']).contains(who) &&
                _inBucket(t, 'overdue'),
          )
          .length;
      return ok({'overdue': overdue});
    });

    r.get(
      '/tasks/ap/project',
      (req) => ok(_presentProject(_project(_pAcoustic)!)),
    );
    // Đàn cơ theo tiến độ (API #322 `ApRefurbController`): chặng tính từ
    // việc con, xác nhận = việc xong.
    r.get('/tasks/ap', (req) {
      // Bảng theo tiến độ: việc nằm ở giai đoạn khớp số việc con đã xong
      // (API `ProgressBoardReflow` dời việc khi lưu cài đặt / tick việc con).
      final project = _project(_pAcoustic)!;
      final sections = [
        for (final s in _maps(project['sections'])) PlanSection.fromJson(s),
      ];
      final progress = project['board_mode'] == 'progress';
      final approval = approvalSectionOf(sections);
      String? sectionOf(Map<String, dynamic> t, Map<String, dynamic> ap) {
        if (!progress) return _s(t['section_id']);
        if (ap['stage'] == 'confirmed' && approval != null) return approval.id;
        final at = stageIndexFor(
          sections,
          ap['done'] as int,
          ap['total'] as int,
        );
        return at < 0 ? _s(t['section_id']) : sections[at].id;
      }

      final rows = [
        for (final t in _tasks)
          if (t['project_id'] == _pAcoustic)
            if (_apInfo(t) case final ap)
              {..._present(t), 'section_id': sectionOf(t, ap), 'ap': ap},
      ];
      final counts = <String, int>{
        for (final k in ['todo', 'doing', 'near', 'done', 'confirmed']) k: 0,
        'confirmed_older': 0,
      };
      for (final r in rows) {
        final k = (r['ap'] as Map)['stage'] as String;
        counts[k] = (counts[k] ?? 0) + 1;
      }
      return DemoResponse(200, {
        'success': true,
        'data': rows,
        'meta': {'project_id': _pAcoustic, 'counts': counts, 'recent_days': 30},
      });
    });
    r.get(
      '/tasks/ap/older',
      (req) => DemoResponse(200, {
        'success': true,
        'data': const <Object>[],
        'meta': {'total': 0, 'page': 1, 'per_page': 50},
      }),
    );
    r.post('/tasks/ap', (req) {
      final title = _s(req.json['title']);
      if (title == null) return _invalid('title', 'Tên đàn không được trống.');
      _seed(
        ++_apCreated,
        title: title,
        project: _pAcoustic,
        section: 's1',
        assignees: [
          for (final v in (req.json['assignee_ids'] as List?) ?? const []) '$v',
        ],
        createdDaysAgo: 0,
      );
      final t = _tasks.last;
      t['customer_id'] = _s(req.json['customer_id']);
      return created({..._present(t), 'ap': _apInfo(t)});
    });
    r.post('/tasks/ap/confirm', (req) {
      final ids = [
        for (final v in (req.json['task_ids'] as List?) ?? const []) '$v',
      ];
      var confirmed = 0;
      final skipped = <Map<String, String>>[];
      for (final id in ids.toSet()) {
        final t = _task(id);
        final info = t == null ? null : _apInfo(t);
        final reason = t == null || t['project_id'] != _pAcoustic
            ? 'not_found'
            : info!['stage'] == 'confirmed'
            ? 'confirmed'
            : info['stage'] == 'done' ||
                  (info['stage'] == 'todo' && info['total'] == 0)
            ? null
            : 'not_finished';
        if (reason != null) {
          skipped.add({'id': id, 'reason': reason});
          continue;
        }
        t!
          ..['status'] = 'done'
          ..['completed_at'] = _now()
          ..['completed_by'] = _me;
        confirmed++;
      }
      return DemoResponse(200, {
        'success': true,
        'data': const <Object>[],
        'meta': {
          'confirmed': confirmed,
          'skipped': skipped,
          'kpi_counted': confirmed > 0,
          'kpi_reason': null,
        },
      });
    });
    r.post('/tasks/{id}/ap/reopen', (req) {
      final t = _task(req.params['id']);
      if (t == null) return notFound('Không tìm thấy công việc.');
      if (t['status'] != 'done') {
        return unprocessable('Cây chưa được xác nhận nên không cần mở lại.');
      }
      final ap = ((t['ap'] as Map?) ?? {}).cast<String, dynamic>();
      ap['reopen_count'] = ((ap['reopen_count'] as int?) ?? 0) + 1;
      t
        ..['status'] = 'todo'
        ..['ap'] = ap
        ..remove('completed_at')
        ..remove('completed_by');
      return ok({..._present(t), 'ap': _apInfo(t)});
    });
    r.patch('/tasks/{id}/ap', (req) {
      final t = _task(req.params['id']);
      if (t == null) return notFound('Không tìm thấy công việc.');
      t['customer_id'] = _s(req.json['customer_id']);
      t.remove('customer_name');
      return ok({..._present(t), 'ap': _apInfo(t)});
    });
    r.get(
      '/tasks/loose/project',
      (req) => ok(_presentProject(_project(_pLoose)!)),
    );
    r.get('/tasks/loose/summary', (req) => ok(_looseSummary()));
    r.get('/tasks/trashed', (req) {
      final projectId = req.q('project_id');
      return paged(req, [
        for (final t in _trashedTasks.reversed)
          if (projectId == null || t['project_id'] == projectId) _present(t),
      ], defaultPerPage: 50);
    });

    r.get('/tasks', _listTasks);

    r.post('/tasks', (req) {
      final body = req.json;
      final title = _s(body['title']);
      if (title == null) return _invalid('title', 'Tên việc không được trống.');
      final projectId = _s(body['project_id']);
      if (projectId != null && _project(projectId) == null) {
        return _invalid('project_id', 'Kế hoạch không tồn tại.');
      }
      final assignees = <String>[
        for (final raw in _strs(body['assignee_ids'])) ?_userId(raw),
      ];
      final task = _newTask(
        title: title,
        projectId: projectId,
        sectionId: _s(body['section_id']),
        order: body['order'] is num ? (body['order'] as num).toDouble() : null,
        assignees: assignees,
        due: _s(body['due_date']),
        priority: _priority(body['priority']),
        description: _s(body['description']),
      );
      // Việc lẻ (VIEC-4, web `LooseTaskDialog`): loại, chi phí, trạng thái
      // gửi kèm lúc tạo.
      final kind = _s(body['loose_kind']);
      if (kind != null) task['loose_kind'] = kind;
      if (body['cost'] is num) task['cost'] = (body['cost'] as num).toInt();
      final status = _s(body['status']);
      if (status != null && status != 'todo') {
        task['status'] = status;
        if (status == 'done') task['completed_at'] = _now();
      }
      return created(_present(task, detail: true));
    });

    r.get('/tasks/{id}', (req) {
      // Việc Đàn điện (VIEC-3) sống ở ep_demo.
      if (epDemoTaskGet(req.params['id']) case final res?) return res;
      final t = _task(req.params['id']);
      if (t == null) return notFound('Không tìm thấy công việc.');
      // Người mở việc được ghi vào "đã xem", như API.
      final viewers = _maps(t['viewers'])
        ..removeWhere((v) => v['user_id'] == _me)
        ..add({'user_id': _me, 'viewed_at': _now()});
      t['viewers'] = viewers;
      return ok(_present(t, detail: true));
    });

    r.put('/tasks/{id}', (req) {
      if (epDemoTaskPut(req.params['id'], req.json) case final res?) {
        return res;
      }
      final t = _task(req.params['id']);
      if (t == null) return notFound('Không tìm thấy công việc.');
      if (t['locked'] == true) return _locked();
      final error = _applyTaskPatch(t, req.json);
      return error ?? ok(_present(t, detail: true));
    });

    r.patch('/tasks/{id}/status', (req) {
      final t = _task(req.params['id']);
      if (t == null) return notFound('Không tìm thấy công việc.');
      if (t['locked'] == true) return _locked();
      final status = _s(req.json['status']);
      if (status == null) {
        return _invalid('status', 'Trạng thái không hợp lệ.');
      }
      _setStatus(t, status);
      _touch(t);
      return ok(_present(t, detail: true));
    });

    // Điểm KPI riêng (`PUT /tasks/{id}/points`, R4): null = về mặc định;
    // không bị khoá việc chặn.
    r.put('/tasks/{id}/points', (req) {
      final t = _task(req.params['id']);
      if (t == null) return notFound('Không tìm thấy công việc.');
      if (!req.json.containsKey('points')) {
        return _invalid('points', 'Trường điểm là bắt buộc.');
      }
      final raw = req.json['points'];
      if (raw != null && (raw is! num || raw < 0 || raw > 100000)) {
        return _invalid('points', 'Điểm phải là số nguyên từ 0 đến 100.000.');
      }
      t['points'] = raw == null ? null : (raw as num).toInt();
      _touch(t);
      return ok(_present(t, detail: true));
    });

    // Gắn / gỡ cây trong Kho (`PUT /tasks/{id}/subject`). Cây đang có việc
    // tân trang mở ở việc khác → 422 `unit_id` như API.
    r.put('/tasks/{id}/subject', (req) {
      final t = _task(req.params['id']);
      if (t == null) return notFound('Không tìm thấy công việc.');
      if (t['locked'] == true) return _locked();
      final unitId = _s(req.json['unit_id']);
      if (unitId == null) {
        t
          ..['subject'] = null
          ..['unit'] = null;
        _touch(t);
        return ok(_present(t, detail: true));
      }
      final unit = demoKhoUnitSummary(unitId);
      if (unit == null) {
        return _invalid('unit_id', 'Không tìm thấy cây trong Kho.');
      }
      final busy = _tasks.any(
        (o) =>
            o['id'] != t['id'] &&
            o['deleted_at'] == null &&
            o['status'] != 'done' &&
            (o['subject'] as Map?)?['id'] == unitId,
      );
      if (busy) {
        return _invalid('unit_id', 'Cây này đang có việc tân trang chưa xong.');
      }
      t
        ..['subject'] = {'type': 'unit', 'id': unitId, 'role': 'refurbish'}
        ..['unit'] = unit;
      _touch(t);
      return ok(_present(t, detail: true));
    });

    r.delete('/tasks/{id}', (req) {
      if (epDemoTaskDelete(req.params['id']) case final res?) return res;
      final t = _task(req.params['id']);
      if (t == null) return notFound('Không tìm thấy công việc.');
      if (t['locked'] == true) return _locked();
      _tasks.remove(t);
      _reminders.remove(t['id']);
      _trashedTasks.add(
        t
          ..['deleted_at'] = _now()
          ..['deleted_by'] = _me,
      );
      return ok(null);
    });

    r.post('/tasks/{id}/restore', (req) {
      if (epDemoTaskRestore(req.params['id']) case final res?) return res;
      final id = req.params['id'];
      final t = _trashedTasks.where((x) => x['id'] == id).firstOrNull;
      if (t == null) return notFound('Không tìm thấy công việc.');
      _trashedTasks.remove(t);
      t
        ..remove('deleted_at')
        ..remove('deleted_by');
      _tasks.add(t);
      return ok(_present(t, detail: true));
    });

    r.post('/tasks/{id}/claim', (req) {
      final t = _task(req.params['id']);
      if (t == null) return notFound('Không tìm thấy công việc.');
      if (t['locked'] == true) return _locked();
      final ids = _strs(t['assignee_ids']);
      if (!ids.contains(_me)) {
        t['assignee_ids'] = [...ids, _me];
        t['assigned_by'] = _me;
        _log(t, 'assignees');
        _touch(t);
      }
      return ok(_present(t, detail: true));
    });

    r.post('/tasks/{id}/copy', (req) {
      final source = _task(req.params['id']);
      if (source == null) return notFound('Không tìm thấy công việc.');
      final body = req.json;
      final projectId = _s(body['project_id']) ?? _s(source['project_id']);
      if (projectId != null && _project(projectId) == null) {
        return _invalid('project_id', 'Kế hoạch không tồn tại.');
      }
      final sameProject = projectId == source['project_id'];
      final assignees = body.containsKey('assignee_ids')
          ? [for (final raw in _strs(body['assignee_ids'])) ?_userId(raw)]
          : (body['keep_assignees'] == false
                ? <String>[]
                : _strs(source['assignee_ids']));
      final keepChecklist = body['keep_checklist'] != false;
      final keepFields = body.containsKey('keep_custom_fields')
          ? body['keep_custom_fields'] == true
          : sameProject;
      final copy = _newTask(
        title: _s(body['title']) ?? '${source['title']} (bản sao)',
        projectId: projectId,
        sectionId:
            _s(body['section_id']) ??
            (sameProject ? _s(source['section_id']) : null),
        assignees: assignees,
        due: body.containsKey('due_date')
            ? _s(body['due_date'])
            : _s(source['due_date']),
        start: body.containsKey('start_date')
            ? _s(body['start_date'])
            : _s(source['start_date']),
        priority: _priority(source['priority']),
        description: _s(source['description']),
        labels: _strs(source['labels']),
        customerName: _s(source['customer_name']),
        customFields: keepFields
            ? Map<String, dynamic>.from(
                (source['custom_fields'] as Map?) ?? const {},
              )
            : const {},
        checklist: keepChecklist
            ? [
                for (final c in _maps(source['checklist']))
                  {...c, 'id': demoNewId(), 'done': false},
              ]
            : const [],
      );
      return created(_present(copy, detail: true));
    });
  }

  void _registerChecklist(DemoRoutes r) {
    r.post('/tasks/{id}/checklist', (req) {
      final t = _task(req.params['id']);
      if (t == null) return notFound('Không tìm thấy công việc.');
      if (t['locked'] == true) return _locked();
      final body = req.json;
      final title = _s(body['title']);
      if (title == null) {
        return _invalid('title', 'Tên việc con không được trống.');
      }
      final assignee = _s(body['assignee_id']);
      if (assignee != null && _userId(assignee) == null) {
        return _invalid('assignee_id', 'Người làm không thuộc workspace.');
      }
      t['checklist'] = [
        ..._maps(t['checklist']),
        {
          'id': demoNewId(),
          'title': title,
          'done': false,
          'assignee_id': ?_userId(assignee),
          'description': ?_s(body['description']),
          'start_date': ?_s(body['start_date']),
          'due_date': ?_s(body['due_date']),
        },
      ];
      _touch(t);
      return created(_present(t, detail: true));
    });

    r.patch('/tasks/{id}/checklist/{itemId}', (req) {
      final t = _task(req.params['id']);
      if (t == null) return notFound('Không tìm thấy công việc.');
      if (t['locked'] == true) return _locked();
      final items = _maps(t['checklist']);
      final index = items.indexWhere((c) => c['id'] == req.params['itemId']);
      if (index < 0) return notFound('Không tìm thấy việc con.');
      final item = items[index];
      final body = req.json;

      if (body.containsKey('done')) {
        final done = _bool(body['done']);
        if (done && item['done'] != true) {
          _log(t, 'subtask_completed', title: '${item['title']}');
        }
        item['done'] = done;
      }
      if (body.containsKey('title')) {
        final title = _s(body['title']);
        if (title == null) {
          return _invalid('title', 'Tên việc con không được trống.');
        }
        item['title'] = title;
      }
      if (body.containsKey('assignee_id')) {
        final raw = _s(body['assignee_id']);
        final id = _userId(raw);
        if (raw != null && id == null) {
          return _invalid('assignee_id', 'Người làm không thuộc workspace.');
        }
        if (id == null) {
          item.remove('assignee_id');
        } else {
          item['assignee_id'] = id;
          _log(t, 'subtask_assigned', title: '${item['title']}');
        }
      }
      for (final key in const ['due_date', 'start_date', 'description']) {
        if (!body.containsKey(key)) continue;
        final value = _s(body[key]);
        if (value == null) {
          item.remove(key);
        } else {
          item[key] = value;
        }
      }
      items[index] = item;
      t['checklist'] = items;
      _touch(t);
      return ok(_present(t, detail: true));
    });

    r.delete('/tasks/{id}/checklist/{itemId}', (req) {
      final t = _task(req.params['id']);
      if (t == null) return notFound('Không tìm thấy công việc.');
      if (t['locked'] == true) return _locked();
      t['checklist'] = _maps(t['checklist'])
        ..removeWhere((c) => c['id'] == req.params['itemId']);
      _touch(t);
      return ok(_present(t, detail: true));
    });

    r.post('/tasks/{id}/checklist/{itemId}/move', (req) {
      final t = _task(req.params['id']);
      if (t == null) return notFound('Không tìm thấy công việc.');
      if (t['locked'] == true) return _locked();
      final items = _maps(t['checklist']);
      final index = items.indexWhere((c) => c['id'] == req.params['itemId']);
      if (index < 0) return notFound('Không tìm thấy việc con.');
      final moved = items.removeAt(index);
      final after = _s(req.json['after_id']);
      final at = after == null
          ? 0
          : items.indexWhere((c) => c['id'] == after) + 1;
      items.insert(at.clamp(0, items.length), moved);
      t['checklist'] = items;
      _touch(t);
      return ok(_present(t, detail: true));
    });
  }

  void _registerTaskExtras(DemoRoutes r) {
    // ── Bình luận ──
    r.get('/tasks/{id}/comments', (req) {
      final t = _task(req.params['id']);
      if (t == null) return notFound('Không tìm thấy công việc.');
      final newestFirst = _maps(
        t['comments'],
      ).reversed.map(_presentComment).toList();
      return paged(req, newestFirst);
    });

    r.post('/tasks/{id}/comments', (req) {
      final t = _task(req.params['id']);
      if (t == null) return notFound('Không tìm thấy công việc.');
      final body = req.json;
      final text = _s(body['body']) ?? '';
      // Multipart gộp khoá lặp: `files[]` / `mentioned_user_ids[]` chỉ còn
      // giá trị cuối — đủ cho bản demo.
      final files = _strs(body['files[]'] ?? body['files']);
      if (text.isEmpty && files.isEmpty) {
        return _invalid('body', 'Bình luận không được trống.');
      }
      final mentions = [
        for (final raw in _strs(
          body['mentioned_user_ids'] ?? body['mentioned_user_ids[]'],
        ))
          ?_userId(raw),
      ];
      t['comments'] = [
        ..._maps(t['comments']),
        {
          'id': demoNewId(),
          'body': text,
          'user_id': _me,
          'mentioned_user_ids': mentions,
          'created_at': _now(),
          'attachments': [
            for (final name in files)
              {
                'id': demoNewId(),
                'url': '',
                'name': name,
                'type': 'file',
                'user_id': _me,
              },
          ],
        },
      ];
      _touch(t);
      return created(_present(t, detail: true));
    });

    r.delete('/tasks/{id}/comments/{commentId}', (req) {
      final t = _task(req.params['id']);
      if (t == null) return notFound('Không tìm thấy công việc.');
      t['comments'] = _maps(t['comments'])
        ..removeWhere((c) => c['id'] == req.params['commentId']);
      return ok(_present(t, detail: true));
    });

    r.delete('/tasks/{id}/comments/{commentId}/attachments/{fileId}', (req) {
      final t = _task(req.params['id']);
      if (t == null) return notFound('Không tìm thấy công việc.');
      t['comments'] = [
        for (final c in _maps(t['comments']))
          if (c['id'] == req.params['commentId'])
            {
              ...c,
              'attachments': _maps(c['attachments'])
                ..removeWhere((a) => a['id'] == req.params['fileId']),
            }
          else
            c,
      ];
      return ok(_present(t, detail: true));
    });

    // ── Tệp đính kèm: chỉ giữ tên, không có URL ──
    r.post('/tasks/{id}/attachments', (req) {
      if (epDemoTaskAttach(req.params['id']) case final res?) return res;
      final t = _task(req.params['id']);
      if (t == null) return notFound('Không tìm thấy công việc.');
      if (t['locked'] == true) return _locked();
      final name = _s(req.json['file']) ?? 'Tệp đính kèm';
      t['attachments'] = [
        ..._maps(t['attachments']),
        {
          'id': demoNewId(),
          'url': '',
          'name': name,
          'type': 'file',
          'user_id': _me,
          'created_at': _now(),
        },
      ];
      _log(t, 'attachment_added', name: name);
      _touch(t);
      return created(_present(t, detail: true));
    });

    r.delete('/tasks/{id}/attachments/{fileId}', (req) {
      final t = _task(req.params['id']);
      if (t == null) return notFound('Không tìm thấy công việc.');
      if (t['locked'] == true) return _locked();
      t['attachments'] = _maps(t['attachments'])
        ..removeWhere((a) => a['id'] == req.params['fileId']);
      _log(t, 'attachment_removed');
      _touch(t);
      return ok(_present(t, detail: true));
    });

    // ── Thích / ghim / khoá / theo dõi ──
    r.post('/tasks/{id}/like', (req) {
      final t = _task(req.params['id']);
      if (t == null) return notFound('Không tìm thấy công việc.');
      final likes = _strs(t['likes']);
      if (!likes.remove(_me)) likes.add(_me);
      t['likes'] = likes;
      return ok(_present(t, detail: true));
    });

    for (final flag in const ['pin', 'lock', 'follow']) {
      DemoResponse toggle(DemoRequest req, bool on) {
        final t = _task(req.params['id']);
        if (t == null) return notFound('Không tìm thấy công việc.');
        switch (flag) {
          case 'pin':
            if (t['locked'] == true) return _locked();
            t['pinned'] = on;
          case 'lock':
            t['locked'] = on;
          case 'follow':
            final ids = _strs(t['follower_ids'])..remove(_me);
            if (on) ids.add(_me);
            t['follower_ids'] = ids;
        }
        _touch(t);
        return ok(_present(t, detail: true));
      }

      r.post('/tasks/{id}/$flag', (req) => toggle(req, true));
      r.delete('/tasks/{id}/$flag', (req) => toggle(req, false));
    }

    // ── Lời nhắc ──
    r.get('/tasks/{id}/reminders', (req) {
      final t = _task(req.params['id']);
      if (t == null) return notFound('Không tìm thấy công việc.');
      final rows =
          (_reminders[t['id']] ?? const [])
              .where(
                (x) => x['created_by'] == _me || x['audience'] == 'everyone',
              )
              .toList()
            ..sort(
              (a, b) => '${a['remind_at']}'.compareTo('${b['remind_at']}'),
            );
      return ok(rows);
    });

    r.post('/tasks/{id}/reminders', (req) {
      final t = _task(req.params['id']);
      if (t == null) return notFound('Không tìm thấy công việc.');
      final at = DateTime.tryParse(_s(req.json['remind_at']) ?? '');
      if (at == null || !at.isAfter(DateTime.now())) {
        return _invalid('remind_at', 'Giờ nhắc phải sau bây giờ.');
      }
      final list = _reminders.putIfAbsent(t['id'] as String, () => []);
      if (list.where((x) => x['status'] == 'pending').length >= 20) {
        return DemoResponse(422, {
          'success': false,
          'code': 'reminder_limit_reached',
          'message': 'Tối đa 20 lời nhắc đang chờ cho một việc.',
        });
      }
      final reminder = {
        'id': demoNewId(),
        'remind_at': at.toUtc().toIso8601String(),
        'audience': req.json['audience'] == 'everyone' ? 'everyone' : 'me',
        'status': 'pending',
        'sent_at': null,
        'created_by': _me,
        'created_by_name': demoMe.name,
      };
      list.add(reminder);
      return created(reminder);
    });

    r.delete('/tasks/{id}/reminders/{reminderId}', (req) {
      _reminders[req.params['id']]?.removeWhere(
        (x) => x['id'] == req.params['reminderId'],
      );
      return ok(null);
    });
  }

  void _registerProjects(DemoRoutes r) {
    r.get('/projects/trashed', (req) {
      return paged(req, [
        for (final p in _trashedProjects.reversed)
          {
            'id': p['id'],
            'name': p['name'],
            'team_name': ?_s(_team(p['team_id'])?['name']),
            'deleted_at': p['deleted_at'],
          },
      ], defaultPerPage: 50);
    });

    r.get('/projects', (req) {
      final teamId = req.q('team_id');
      final search = req.q('search');
      // `templates=1`: chỉ mẫu; mặc định KHÔNG có mẫu (API lọc `is_template`).
      final templates = req.q('templates') != null;
      final rows = [
        for (final p in _projects)
          if ((p['is_template'] == true) == templates &&
              (teamId == null || p['team_id'] == teamId) &&
              (search == null ||
                  foldDiacritics(
                    '${p['name']}',
                  ).contains(foldDiacritics(search))))
            _presentProject(p),
      ];
      return paged(req, rows, defaultPerPage: 30);
    });

    r.post('/projects', (req) {
      final body = req.json;
      final name = _s(body['name']);
      if (name == null) {
        return _invalid('name', 'Tên kế hoạch không được trống.');
      }
      final teamId = _s(body['team_id']);
      if (teamId != null && _team(teamId) == null) {
        return _invalid('team_id', 'Team không tồn tại.');
      }
      final now = _now();
      final project = <String, dynamic>{
        'id': demoNewId(),
        'name': name,
        'description': _s(body['description']),
        'color': _s(body['color']) ?? '#0A7D76',
        'cover': _s(body['cover']),
        'status': 'active',
        'team_id': teamId,
        'owner_id': _me,
        'sections': _maps(body['sections']),
        'member_ids': [_me],
        'member_roles': <String, dynamic>{},
        'custom_fields': <Map<String, dynamic>>[],
        'is_template': false,
        'default_points': 0,
        'start_date': null,
        'end_date': null,
        'tenant_id': demoTenantId,
        'created_by': _me,
        'created_at': now,
        'updated_at': now,
      };
      // Kế hoạch mới đứng đầu danh sách, như API (mới nhất trước).
      _projects.insert(0, project);
      return created(_presentProject(project));
    });

    r.get('/projects/{id}', (req) {
      final p = _project(req.params['id']);
      if (p == null) return notFound('Không tìm thấy kế hoạch.');
      return ok(_presentProject(p));
    });

    r.put('/projects/{id}', (req) {
      final p = _project(req.params['id']);
      if (p == null) return notFound('Không tìm thấy kế hoạch.');
      final body = req.json;
      if (body.containsKey('name')) {
        final name = _s(body['name']);
        if (name == null) {
          return _invalid('name', 'Tên kế hoạch không được trống.');
        }
        p['name'] = name;
      }
      for (final key in const [
        'description',
        'cover',
        'color',
        'start_date',
        'end_date',
      ]) {
        if (body.containsKey(key)) p[key] = _s(body[key]);
      }
      if (body.containsKey('team_id')) {
        final teamId = _s(body['team_id']);
        if (teamId != null && _team(teamId) == null) {
          return _invalid('team_id', 'Team không tồn tại.');
        }
        p['team_id'] = teamId;
      }
      if (body.containsKey('status')) {
        p['status'] = switch (_s(body['status'])) {
          'done' => 'done',
          'archived' => 'archived',
          _ => 'active',
        };
      }
      if (body.containsKey('member_ids')) {
        p['member_ids'] = [
          for (final raw in _strs(body['member_ids'])) ?_userId(raw),
        ];
      }
      if (body.containsKey('member_roles')) {
        final roles = body['member_roles'];
        p['member_roles'] = roles is Map
            ? {for (final e in roles.entries) ?_userId(e.key): '${e.value}'}
            : <String, dynamic>{};
      }
      if (body.containsKey('custom_fields')) {
        p['custom_fields'] = _maps(body['custom_fields']);
      }
      if (body.containsKey('statuses')) p['statuses'] = _maps(body['statuses']);
      if (body['default_points'] is num) {
        final points = (body['default_points'] as num).toInt();
        if (points < 0 || points > 100000) {
          return _invalid(
            'default_points',
            'Điểm KPI mặc định phải là số nguyên từ 0 đến 100.000',
          );
        }
        p['default_points'] = points;
      }
      if (body.containsKey('sections')) p['sections'] = _maps(body['sections']);
      if (body['board_mode'] case 'free' || 'progress') {
        p['board_mode'] = body['board_mode'];
      }
      p['updated_at'] = _now();
      return ok(_presentProject(p));
    });

    r.delete('/projects/{id}', (req) {
      final p = _project(req.params['id']);
      if (p == null) return notFound('Không tìm thấy kế hoạch.');
      _projects.remove(p);
      _favorites.remove(p['id']);
      // Xoá mềm: dự án và công việc của nó vào thùng rác, khôi phục được.
      p['deleted_at'] = _now();
      p['deleted_tasks'] = [
        for (final t in _tasks)
          if (t['project_id'] == p['id']) t,
      ];
      _tasks.removeWhere((t) => t['project_id'] == p['id']);
      _trashedProjects.add(p);
      return ok(null);
    });

    r.post('/projects/{id}/restore', (req) {
      final id = req.params['id'];
      final p = _trashedProjects.where((x) => x['id'] == id).firstOrNull;
      if (p == null) return notFound('Không tìm thấy kế hoạch.');
      _trashedProjects.remove(p);
      _tasks.addAll(_maps(p.remove('deleted_tasks')));
      p.remove('deleted_at');
      _projects.add(p);
      return ok(_presentProject(p));
    });

    r.post('/projects/{id}/copy', (req) {
      final source = _project(req.params['id']);
      if (source == null) return notFound('Không tìm thấy kế hoạch.');
      final body = req.json;
      // Không gửi tên: server tự đặt (web "Nhân bản dự án" / "Lưu thành mẫu").
      final name =
          _s(body['name']) ??
          (body['as_template'] == true
              ? '${source['name']}'
              : '${source['name']} (bản sao)');
      final now = _now();
      final copy = <String, dynamic>{
        ...source,
        'id': demoNewId(),
        'name': name,
        'owner_id': _me,
        'is_template': body['as_template'] == true,
        'start_date': _s(body['start_date']) ?? source['start_date'],
        'sections': _maps(source['sections']),
        'member_ids': [..._strs(source['member_ids'])],
        'member_roles': Map<String, dynamic>.from(
          (source['member_roles'] as Map?) ?? const {},
        ),
        'custom_fields': _maps(source['custom_fields']),
        'created_by': _me,
        'created_at': now,
        'updated_at': now,
      };
      if (!_strs(copy['member_ids']).contains(_me)) {
        copy['member_ids'] = [..._strs(copy['member_ids']), _me];
      }
      _projects.insert(0, copy);
      if (body['copy_tasks'] != false) {
        final originals = _tasks
            .where(
              (t) => t['project_id'] == source['id'] && t['archived'] != true,
            )
            .toList();
        for (final t in originals) {
          _newTask(
            title: '${t['title']}',
            projectId: copy['id'] as String,
            sectionId: _s(t['section_id']),
            order: (t['order'] as num?)?.toDouble(),
            assignees: _strs(t['assignee_ids']),
            due: _s(t['due_date']),
            start: _s(t['start_date']),
            priority: _priority(t['priority']),
            description: _s(t['description']),
            labels: _strs(t['labels']),
            customerName: _s(t['customer_name']),
            customFields: Map<String, dynamic>.from(
              (t['custom_fields'] as Map?) ?? const {},
            ),
            checklist: [
              for (final c in _maps(t['checklist']))
                {...c, 'id': demoNewId(), 'done': false},
            ],
          );
        }
      }
      return created(_presentProject(copy));
    });

    r.post('/projects/{id}/favorite', (req) {
      final p = _project(req.params['id']);
      if (p == null) return notFound('Không tìm thấy kế hoạch.');
      _favorites.add(p['id'] as String);
      return ok({'is_favorite': true});
    });

    r.delete('/projects/{id}/favorite', (req) {
      final p = _project(req.params['id']);
      if (p == null) return notFound('Không tìm thấy kế hoạch.');
      _favorites.remove(p['id']);
      return ok({'is_favorite': false});
    });

    r.post('/projects/{id}/transfer-owner', (req) {
      final p = _project(req.params['id']);
      if (p == null) return notFound('Không tìm thấy kế hoạch.');
      final newOwner = _userId(req.json['owner_id']);
      if (newOwner == null) {
        return _invalid('owner_id', 'Chủ mới phải là thành viên đang làm.');
      }
      final previous = _s(p['owner_id']);
      final role = switch (_s(req.json['previous_owner_role'])) {
        'member' => 'member',
        'viewer' => 'viewer',
        _ => 'manager',
      };
      final roles = Map<String, dynamic>.from(
        (p['member_roles'] as Map?) ?? const {},
      )..remove(newOwner);
      final members = _strs(p['member_ids']);
      if (!members.contains(newOwner)) members.add(newOwner);
      if (previous != null && previous != newOwner) {
        roles[previous] = role;
        if (!members.contains(previous)) members.add(previous);
      }
      p
        ..['owner_id'] = newOwner
        ..['member_roles'] = roles
        ..['member_ids'] = members
        ..['updated_at'] = _now();
      return ok(_presentProject(p));
    });

    // Ảnh nền: bản demo không lưu ảnh nào — đổi sang một nền gradient có sẵn
    // để người thử vẫn thấy thay đổi.
    r.post('/projects/{id}/cover', (req) {
      final p = _project(req.params['id']);
      if (p == null) return notFound('Không tìm thấy kế hoạch.');
      const covers = ['plum-1', 'moss-1', 'amber-2', 'teal-2', 'indigo-1'];
      p['cover'] = covers[_coverTurn++ % covers.length];
      p['updated_at'] = _now();
      return ok(_presentProject(p));
    });

    r.delete('/projects/{id}/cover', (req) {
      final p = _project(req.params['id']);
      if (p == null) return notFound('Không tìm thấy kế hoạch.');
      p['cover'] = null;
      p['updated_at'] = _now();
      return ok(_presentProject(p));
    });
  }

  void _registerTeams(DemoRoutes r) {
    r.get('/teams', (req) {
      final search = req.q('search');
      final rows = [
        for (final t in _teams)
          if (search == null ||
              foldDiacritics('${t['name']}').contains(foldDiacritics(search)))
            t,
      ];
      return paged(req, rows, defaultPerPage: 30);
    });

    // Cơ cấu tổ chức (`/org-units`, VIEC-6): phòng ban + team (mặt tiền
    // `/teams` dùng chung bản ghi team).
    Map<String, dynamic> unitOfTeam(Map<String, dynamic> t) => {
      'id': t['id'],
      'name': t['name'],
      'type': 'team',
      'parent_id': t['parent_id'],
      'member_ids': t['member_ids'],
      'status': 'active',
      // Cờ của nhóm làm việc nằm trong `metadata` như `OrgUnitDTO` (VIEC-8).
      'metadata': {
        'leader_user_id': t['leader_user_id'],
        'use_sales': t['use_sales'] == true,
        'use_inbox': t['use_inbox'] == true,
        'leader_scope': t['leader_scope'] != false,
      },
    };
    r.get('/org-units', (req) {
      return paged(req, [
        for (final d in _depts)
          {...d, 'type': 'department', 'parent_id': null, 'status': 'active'},
        for (final t in _teams) unitOfTeam(t),
      ], defaultPerPage: 50);
    });
    r.post('/org-units', (req) {
      final body = req.json;
      final name = _s(body['name']);
      if (name == null) return _invalid('name', 'Tên không được trống.');
      final now = _now();
      if (body['type'] == 'team') {
        final team = <String, dynamic>{
          'id': demoNewId(),
          'name': name,
          'description': null,
          'color': '#0E7490',
          'member_ids': [
            for (final raw in _strs(body['member_ids'])) ?_userId(raw),
          ],
          'archived': false,
          'org_unit_type': 'team',
          'parent_id': _s(body['parent_id']),
          'leader_user_id': null,
          'use_sales': false,
          'use_inbox': false,
          'leader_scope': false,
          'created_at': now,
          'updated_at': now,
        };
        _teams.add(team);
        return created(unitOfTeam(team));
      }
      final dept = <String, dynamic>{'id': demoNewId(), 'name': name};
      _depts.add(dept);
      return created({...dept, 'type': 'department', 'parent_id': null});
    });
    r.put('/org-units/{id}', (req) {
      final id = req.params['id'];
      final body = req.json;
      final name = _s(body['name']);
      if (body.containsKey('name') && name == null) {
        return _invalid('name', 'Tên không được trống.');
      }
      final team = _team(id);
      if (team != null) {
        // `UpdateOrgUnitRequest`: chỉ khoá gửi lên; metadata gộp nông; trưởng
        // nhóm phải còn là thành viên sau lượt sửa (VIEC-8).
        final members = body['member_ids'] is List
            ? [for (final raw in _strs(body['member_ids'])) ?_userId(raw)]
            : _strs(team['member_ids']);
        final meta = body['metadata'] is Map
            ? Map<String, dynamic>.from(body['metadata'] as Map)
            : const <String, dynamic>{};
        final leader = meta.containsKey('leader_user_id')
            ? _s(meta['leader_user_id'])
            : _s(team['leader_user_id']);
        if (leader != null && !members.contains(leader)) {
          return _invalid(
            'metadata.leader_user_id',
            'Trưởng nhóm phải là thành viên của nhóm.',
          );
        }
        if (name != null) team['name'] = name;
        team['member_ids'] = members;
        team['leader_user_id'] = leader;
        for (final k in ['use_sales', 'use_inbox', 'leader_scope']) {
          if (meta[k] is bool) team[k] = meta[k];
        }
        team['updated_at'] = _now();
        return ok(unitOfTeam(team));
      }
      if (name == null) return _invalid('name', 'Tên không được trống.');
      final dept = _depts.where((d) => d['id'] == id).firstOrNull;
      if (dept == null) return notFound('Không tìm thấy đơn vị.');
      dept['name'] = name;
      return ok({...dept, 'type': 'department', 'parent_id': null});
    });
    r.delete('/org-units/{id}', (req) {
      final id = req.params['id'];
      // RFC 9457 như API `OrgUnitController::destroy` (409, câu tiếng Việt).
      DemoResponse conflict(String detail) => DemoResponse(409, {
        'success': false,
        'message': detail,
        'type': 'https://api.omnicrm.vn/problems/org-unit-delete-conflict',
        'title': 'Conflict',
        'status': 409,
        'detail': detail,
      });
      if (_team(id) != null) {
        return conflict(
          'Đây là nhóm làm việc: xoá ở mục Nhóm làm việc để kiểm tra các dự '
          'án liên quan trước.',
        );
      }
      final dept = _depts.where((d) => d['id'] == id).firstOrNull;
      if (dept == null) return notFound('Không tìm thấy đơn vị.');
      if (_teams.any((t) => t['parent_id'] == id)) {
        return conflict(
          'Phòng ban còn nhóm làm việc. Chuyển các nhóm sang phòng khác hoặc '
          'xoá nhóm trước rồi xoá phòng ban.',
        );
      }
      _depts.remove(dept);
      return ok(null);
    });

    r.post('/teams', (req) {
      final body = req.json;
      final name = _s(body['name']);
      if (name == null) return _invalid('name', 'Tên team không được trống.');
      final members = <String>[
        for (final raw in _strs(body['member_ids'])) ?_userId(raw),
      ];
      if (!members.contains(_me)) members.insert(0, _me);
      final now = _now();
      final team = <String, dynamic>{
        'id': demoNewId(),
        'name': name,
        'description': _s(body['description']),
        'color': '#0E7490',
        'member_ids': members,
        'archived': false,
        'org_unit_type': 'team',
        'leader_user_id': _me,
        'use_sales': false,
        'use_inbox': false,
        'leader_scope': false,
        'created_at': now,
        'updated_at': now,
      };
      _teams.add(team);
      return created(team);
    });

    r.put('/teams/{id}', (req) {
      final team = _team(req.params['id']);
      if (team == null) return notFound('Không tìm thấy team.');
      final body = req.json;
      if (body.containsKey('name')) {
        final name = _s(body['name']);
        if (name == null) return _invalid('name', 'Tên team không được trống.');
        team['name'] = name;
      }
      if (body.containsKey('description')) {
        team['description'] = _s(body['description']);
      }
      if (body.containsKey('member_ids')) {
        team['member_ids'] = [
          for (final raw in _strs(body['member_ids'])) ?_userId(raw),
        ];
      }
      team['updated_at'] = _now();
      return ok(team);
    });

    r.delete('/teams/{id}', (req) {
      final team = _team(req.params['id']);
      if (team == null) return notFound('Không tìm thấy team.');
      if (_projects.any((p) => p['team_id'] == team['id'])) {
        return const DemoResponse(409, {
          'success': false,
          'message': 'Team còn kế hoạch. Chuyển hoặc xoá các kế hoạch trước.',
        });
      }
      _teams.remove(team);
      return ok(null);
    });
  }

  void _registerPeople(DemoRoutes r) {
    r.get('/memberships', (req) {
      final search = req.q('search');
      final rows = [
        for (final p in demoPeople)
          if (search == null ||
              foldDiacritics(
                '${p.name} ${p.email} ${p.phone}',
              ).contains(foldDiacritics(search)))
            _membership(p),
      ];
      return paged(req, rows);
    });

    r.get('/memberships/{id}', (req) {
      final p = demoPersonById(req.params['id']);
      return p == null ? notFound() : ok(_membership(p));
    });

    r.put('/memberships/{id}', (req) {
      final p = demoPersonById(req.params['id']);
      if (p == null) return notFound('Không tìm thấy thành viên.');
      if (req.json.containsKey('zalo_user_id')) {
        final zalo = _s(req.json['zalo_user_id']);
        if (zalo == null) {
          _zalo.remove(p.membershipId);
        } else {
          _zalo[p.membershipId] = zalo;
        }
      }
      return ok(_membership(p));
    });

    r.get('/identity/users', (req) {
      final ids = _csv(req.q('ids')).toSet();
      final rows = [
        for (final p in demoPeople)
          if (ids.isEmpty || ids.contains(p.id)) _user(p),
      ];
      return paged(req, rows);
    });

    r.get('/identity/users/{id}', (req) {
      final p = demoPersonById(req.params['id']);
      return p == null ? notFound() : ok(_user(p));
    });
  }

  void _registerLabels(DemoRoutes r) {
    // Đường tĩnh trước mọi `/system-options/{id}` (kể cả của module khác).
    r.get(
      '/system-options/task-labels',
      (_) => ok([
        for (final l in _labels)
          if (l['is_active'] == true)
            {
              'code': l['code'],
              'label': l['label'],
              'color': l['color'],
              'sort_order': l['sort_order'],
            },
      ]),
    );

    r.get('/system-options', (req) {
      final group = req.q('group_key');
      if (group == null) {
        return _invalid('group_key', 'Thiếu nhóm danh mục.');
      }
      // Tab tài liệu (VIEC-7) sống ở `work_documents_demo`.
      if (group == 'CRM_DOCUMENT_CATEGORY') {
        return workDocumentsDemo.listOptions(req);
      }
      if (group != 'TASK_LABEL') return ok(const <Object>[]);
      final activeOnly = _bool(req.q('active_only'));
      return ok([
        for (final l in _labels)
          if (!activeOnly || l['is_active'] == true) l,
      ]);
    });

    r.post('/system-options', (req) {
      final body = req.json;
      if (_s(body['group_key']) == 'CRM_DOCUMENT_CATEGORY') {
        return workDocumentsDemo.createOption(req);
      }
      if (_s(body['group_key']) != 'TASK_LABEL') {
        return _invalid('group_key', 'Bản demo chỉ có danh mục nhãn việc.');
      }
      final label = _s(body['label']);
      if (label == null) return _invalid('label', 'Tên nhãn không được trống.');
      final now = _now();
      final row = <String, dynamic>{
        'id': demoNewId(),
        'tenant_id': demoTenantId,
        'group_key': 'TASK_LABEL',
        'code': _s(body['code']) ?? demoNewId(),
        'label': label,
        'color': _s(body['color']),
        'icon': null,
        'sort_order': _labels.length + 1,
        'is_default': false,
        'is_system': false,
        'is_active': true,
        'created_at': now,
        'updated_at': now,
      };
      _labels.add(row);
      return created(row);
    });

    r.put('/system-options/{id}', (req) {
      if (workDocumentsDemo.ownsOption(req.params['id'])) {
        return workDocumentsDemo.updateOption(req);
      }
      Map<String, dynamic>? row;
      for (final l in _labels) {
        if (l['id'] == req.params['id']) row = l;
      }
      if (row == null) return notFound('Không tìm thấy nhãn.');
      final body = req.json;
      if (body.containsKey('label')) {
        final label = _s(body['label']);
        if (label == null) {
          return _invalid('label', 'Tên nhãn không được trống.');
        }
        row['label'] = label;
      }
      if (body.containsKey('color')) row['color'] = _s(body['color']);
      if (body.containsKey('is_active')) {
        row['is_active'] = _bool(body['is_active']);
      }
      row['updated_at'] = _now();
      return ok(row);
    });
  }
}
