import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import 'work_reports.dart' show ymLabel;

/// Năng suất xưởng (`GET /kho/workshop/productivity`, web
/// `productivity-page.tsx`) và Phân bổ chi phí tân trang (`GET
/// /kho/workshop/allocation`, web `allocation-page.tsx`). Mọi số do server
/// suy ra; app chỉ đọc và định dạng.
///
/// Đợt 3b (`04-QUY-TRINH.md` §3): nhóm = mẫu xử lý có quy trình, khoá nhóm ở
/// cấp gốc như trước (piano `acoustic`, `electric`). Thứ tự và tên nhóm đọc
/// `templates` của phản hồi → `industry.catalogs.templates` → hai nhóm piano
/// ([workshopPianoTemplates]).

/// DỰ PHÒNG — hai nhóm của gói `piano`, đúng chữ trước Đợt 3b. Chỉ dùng khi
/// cả phản hồi lẫn `/apps` không gửi `templates` (API cũ) hoặc gửi hỏng.
const workshopPianoTemplates = [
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
];

/// Nhóm của báo cáo xưởng: `templates` của phản hồi (bỏ mẫu không quy
/// trình) → mẫu có quy trình của gói ([Vocab.catalogs]) → piano.
List<IndustryTemplate> workshopTemplates([Object? fromResponse]) {
  final own = IndustryTemplate.listFromJson(
    fromResponse,
  )?.where((t) => t.key != 'none' && (t.alloc != null || t.workflow != null));
  if (own != null && own.isNotEmpty) return List.unmodifiable(own);
  final cat = Vocab.catalogs.templates?.where((t) => t.workflow != null);
  if (cat != null && cat.isNotEmpty) return List.unmodifiable(cat);
  return workshopPianoTemplates;
}

/// Tên cột / nhóm ("Đàn cơ"): `short`, dự phòng chữ piano, `label`, mã.
String workshopShort(IndustryTemplate t) =>
    t.short ??
    workshopPianoTemplates.where((p) => p.key == t.key).firstOrNull?.short ??
    t.label ??
    t.key;

/// [workshopShort] viết thường đầu ("đàn cơ") — câu "đội đàn cơ".
String workshopShortLower(IndustryTemplate t) {
  final s = workshopShort(t);
  return s.isEmpty ? s : '${s.substring(0, 1).toLowerCase()}${s.substring(1)}';
}

/// Cách chia của nhóm: `points` (theo điểm KPI, khi tháng chọn theo điểm) /
/// `equal`. Thiếu → piano: `acoustic` theo điểm, còn lại chia đều.
bool workshopByPoints(IndustryTemplate t) =>
    (t.alloc ?? (t.key == 'acoustic' ? 'points' : 'equal')) == 'points';

/// Số theo mã nhóm ngoài hai mã piano (`{mã: số}` ở cấp của [j]).
Map<String, T> _extraByKind<T>(
  Map<String, dynamic> j,
  T? Function(Object? v) read,
) => Map.unmodifiable(<String, T>{
  for (final MapEntry(:key, :value) in j.entries)
    if (key != 'acoustic' && key != 'electric')
      if (read(value) case final T v) key: v,
});

// ------------------------------------------------------------- Năng suất

/// Một loại đàn trong một tháng. `avgCost` chỉ có với `kho.cost`.
class ProductivityCell {
  const ProductivityCell({this.done = 0, this.avgDays, this.avgCost});

  factory ProductivityCell.fromJson(Map<String, dynamic> j) => ProductivityCell(
    done: j.intOr('done'),
    avgDays: j['avg_days'] is num ? (j['avg_days'] as num).toDouble() : null,
    avgCost: j['avg_cost'] is num ? (j['avg_cost'] as num).toInt() : null,
  );

  final int done;
  final double? avgDays;
  final int? avgCost;
}

class ProductivityMonth {
  const ProductivityMonth({
    required this.month,
    this.acoustic = const ProductivityCell(),
    this.electric = const ProductivityCell(),
    this.others = const {},
  });

  factory ProductivityMonth.fromJson(Map<String, dynamic> j) =>
      ProductivityMonth(
        month: j.strOr('month', ''),
        acoustic: ProductivityCell.fromJson(j.child('acoustic')),
        electric: ProductivityCell.fromJson(j.child('electric')),
        others: _extraByKind(
          j,
          (v) => v is Map
              ? ProductivityCell.fromJson(v.cast<String, dynamic>())
              : null,
        ),
      );

  final String month;
  final ProductivityCell acoustic;
  final ProductivityCell electric;

  /// Ô của nhóm khác hai mã piano (gói khác: `xu_ly`…).
  final Map<String, ProductivityCell> others;

  /// Ô của nhóm [kind]; vắng → ô rỗng.
  ProductivityCell cell(String kind) => switch (kind) {
    'acoustic' => acoustic,
    'electric' => electric,
    _ => others[kind] ?? const ProductivityCell(),
  };
}

class ProductivityReport {
  const ProductivityReport({
    this.months = const [],
    this.current = const ProductivityMonth(month: ''),
    this.waiting = 0,
    this.templates = workshopPianoTemplates,
  });

  /// Tháng CŨ ở trên, tháng này ở cuối (web: `localeCompare`, kiem-dinh A30).
  factory ProductivityReport.fromJson(Map<String, dynamic> j) =>
      ProductivityReport(
        months: [
          for (final m in j.mapList('months')) ProductivityMonth.fromJson(m),
        ]..sort((a, b) => a.month.compareTo(b.month)),
        current: ProductivityMonth.fromJson(j.child('current')),
        waiting: j.intOr('waiting'),
        templates: workshopTemplates(j['templates']),
      );

  final List<ProductivityMonth> months;
  final ProductivityMonth current;
  final int waiting;

  /// Nhóm theo thứ tự hiển thị ([workshopTemplates]).
  final List<IndustryTemplate> templates;
}

/// Số ngày một số lẻ, dấu phẩy kiểu Việt (`12,5`, `11`).
String formatDays(double n) {
  final r = (n * 10).round() / 10;
  return r == r.roundToDouble()
      ? '${r.toInt()}'
      : r.toStringAsFixed(1).replaceAll('.', ',');
}

/// "Trung bình 11,5 ngày mỗi cây" (web `prod.avgDays`).
String? avgDaysHint(ProductivityCell c) => c.avgDays == null
    ? null
    : 'Trung bình ${formatDays(c.avgDays!)} ngày mỗi ${Vocab.unit}';

/// Tiền trung bình đủ số; chưa có → `—` (web `cost`).
String avgCostText(ProductivityCell c) =>
    (c.avgCost ?? 0) > 0 ? Formatters.vnd(c.avgCost) : '—';

// -------------------------------------------------------------- Phân bổ

/// DỰ PHÒNG — mã hai nhóm piano. Màn đọc [AllocView.templates].
const allocKinds = ['acoustic', 'electric'];

/// Số theo nhóm (piano: hai loại đàn).
class AllocPair {
  const AllocPair({
    this.acoustic = 0,
    this.electric = 0,
    this.others = const {},
  });

  factory AllocPair.fromJson(Map<String, dynamic> j) => AllocPair(
    acoustic: j.intOr('acoustic'),
    electric: j.intOr('electric'),
    others: _extraByKind(j, (v) => v is num ? v.toInt() : null),
  );

  final int acoustic;
  final int electric;

  /// Số của nhóm khác hai mã piano.
  final Map<String, int> others;

  int of(String kind) => switch (kind) {
    'acoustic' => acoustic,
    'electric' => electric,
    _ => others[kind] ?? 0,
  };
}

class AllocItem {
  const AllocItem({
    required this.unitId,
    this.name = '',
    this.serial = '',
    this.finishedAt,
    this.points,
    this.share = 0,
    this.cost = 0,
  });

  factory AllocItem.fromJson(Map<String, dynamic> j) => AllocItem(
    unitId: j.strOr('unit_id', ''),
    name: j.strOr('name', ''),
    serial: j.strOr('serial', ''),
    finishedAt: DateTime.tryParse(j.strOr('finished_at', '')),
    points: j['points'] is num ? (j['points'] as num).toInt() : null,
    share: j.intOr('share'),
    cost: j.intOr('cost'),
  );

  final String unitId;
  final String name;
  final String serial;
  final DateTime? finishedAt;

  /// Điểm KPI của cây (chỉ đàn cơ).
  final int? points;

  /// Phần chia của tháng.
  final int share;

  /// Chi phí tân trang sau chia.
  final int cost;

  /// "YAMAHA U1 · 2210457".
  String get title => [
    if (name.isNotEmpty) name,
    if (serial.isNotEmpty) serial,
  ].join(' · ').ifEmpty('—');
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

class AllocSide {
  const AllocSide({this.n = 0, this.pool = 0, this.avg, this.items = const []});

  factory AllocSide.fromJson(Map<String, dynamic> j) => AllocSide(
    n: j.intOr('n'),
    pool: j.intOr('pool'),
    avg: j['avg'] is num ? (j['avg'] as num).toInt() : null,
    items: [for (final i in j.mapList('items')) AllocItem.fromJson(i)],
  );

  final int n;
  final int pool;
  final int? avg;
  final List<AllocItem> items;
}

/// Cách chia: đàn cơ `pts` (theo điểm) / `eq` (đều); nhóm Sổ chi phí.
class AllocOptions {
  const AllocOptions({this.co = 'pts', this.cats = const []});

  factory AllocOptions.fromJson(Map<String, dynamic> j) => AllocOptions(
    co: j.str('co') == 'eq' ? 'eq' : 'pts',
    cats: j.strList('cats'),
  );

  final String co;
  final List<String> cats;

  Map<String, Object?> toJson() => {'co': co, 'cats': cats};
}

class AllocWarning {
  const AllocWarning({required this.code, this.kind, this.amount});

  final String code;
  final String? kind;
  final int? amount;
}

class AllocLock {
  const AllocLock({this.at, this.byName});

  final DateTime? at;
  final String? byName;
}

class AllocView {
  const AllocView({
    required this.month,
    this.locked,
    this.opt = const AllocOptions(),
    this.groups = const [],
    this.labor = const AllocPair(),
    this.mat = const AllocPair(),
    this.exp = const AllocPair(),
    this.people = const AllocPair(),
    this.total = 0,
    this.acoustic = const AllocSide(),
    this.electric = const AllocSide(),
    this.others = const {},
    this.warnings = const [],
    this.templates = workshopPianoTemplates,
  });

  factory AllocView.fromJson(Map<String, dynamic> j) {
    final lock = j['locked'];
    final pool = j.child('pool');
    final templates = workshopTemplates(j['templates']);
    return AllocView(
      month: j.strOr('month', ''),
      locked: lock is Map
          ? AllocLock(
              at: DateTime.tryParse('${lock['at'] ?? ''}'),
              byName: lock['by_name'] is String
                  ? lock['by_name'] as String
                  : null,
            )
          : null,
      opt: AllocOptions.fromJson(j.child('opt')),
      groups: [
        for (final g in j.mapList('groups'))
          (id: g.strOr('id', ''), name: g.strOr('name', '')),
      ],
      labor: AllocPair.fromJson(pool.child('labor')),
      mat: AllocPair.fromJson(pool.child('mat')),
      exp: AllocPair.fromJson(pool.child('exp')),
      people: AllocPair.fromJson(pool.child('people')),
      total: j.intOr('total'),
      acoustic: AllocSide.fromJson(j.child('acoustic')),
      electric: AllocSide.fromJson(j.child('electric')),
      others: Map.unmodifiable(<String, AllocSide>{
        for (final t in templates)
          if (t.key != 'acoustic' && t.key != 'electric')
            t.key: AllocSide.fromJson(j.child(t.key)),
      }),
      templates: templates,
      warnings: [
        for (final w in j.mapList('warnings'))
          AllocWarning(
            code: w.strOr('code', ''),
            kind: w.str('kind'),
            amount: w['amount'] is num ? (w['amount'] as num).toInt() : null,
          ),
      ],
    );
  }

  final String month;
  final AllocLock? locked;
  final AllocOptions opt;
  final List<({String id, String name})> groups;
  final AllocPair labor;
  final AllocPair mat;
  final AllocPair exp;
  final AllocPair people;
  final int total;
  final AllocSide acoustic;
  final AllocSide electric;

  /// Nhóm khác hai mã piano (cấp gốc của phản hồi, khoá = mã mẫu).
  final Map<String, AllocSide> others;
  final List<AllocWarning> warnings;

  /// Nhóm theo thứ tự hiển thị ([workshopTemplates]).
  final List<IndustryTemplate> templates;

  bool get isLocked => locked != null;

  /// Số cây xong của tháng (mọi nhóm) — 0 thì không chốt được (web).
  int get doneUnits => templates.fold(0, (s, t) => s + side(t.key).n);

  /// Tổng chi phí cần chia của một loại (lương + vật tư + chi xưởng).
  int poolOf(String kind) => labor.of(kind) + mat.of(kind) + exp.of(kind);

  AllocSide side(String kind) => switch (kind) {
    'acoustic' => acoustic,
    'electric' => electric,
    _ => others[kind] ?? const AllocSide(),
  };
}

/// Câu cảnh báo đúng chữ web (`kho.json` `alloc.warn.*`). Tên đội của
/// `unassigned` theo nhóm ([templates], `short` viết thường); thiếu → chữ
/// piano cũ.
String allocWarningText(
  AllocWarning w,
  String month, {
  List<IndustryTemplate> templates = workshopPianoTemplates,
}) => switch (w.code) {
  'payroll_draft' =>
    'Bảng lương tháng ${ymLabel(month)} chưa duyệt nên tiền lương đang là số '
        'tạm tính. Nên duyệt bảng lương rồi mới chốt.',
  'payroll_off' => 'Công ty chưa bật Kỳ lương nên chưa có tiền lương để chia.',
  'unassigned' =>
    'Đội ${_teamOf(w.kind, templates)} có chi phí '
        '${Formatters.vnd(w.amount ?? 0)} nhưng chưa có ${Vocab.unit} nào xong trong '
        'tháng, phần này chưa chia được.',
  _ => w.code,
};

String _teamOf(String? kind, List<IndustryTemplate> templates) =>
    switch (templates.where((t) => t.key == kind).firstOrNull) {
      final IndustryTemplate t => workshopShortLower(t),
      null => kind == 'electric' ? 'đàn điện' : 'đàn cơ',
    };

/// `dd/MM/yyyy` theo giờ VN.
String vnDateText(DateTime? at) => at == null ? '—' : Formatters.date(at);

/// Nhóm theo bộ máy bảng việc (piano: đàn cơ — nghiệm thu đạt) hay checklist
/// (admin xác nhận xong). Tra quy trình của mẫu trong `/apps`; không biết →
/// piano: chỉ `acoustic` là bảng việc.
bool workshopIsBoard(IndustryTemplate t) {
  final cat = Vocab.catalogs;
  final wfKey = t.workflow ?? cat.template(t.key)?.workflow;
  final flow = cat.workflows?.where((w) => w.key == wfKey).firstOrNull?.flow;
  return flow != null ? flow == IndustryFlow.board : t.key == 'acoustic';
}
