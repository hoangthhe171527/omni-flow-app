import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import 'work_reports.dart' show ymLabel;

/// Năng suất xưởng (`GET /kho/workshop/productivity`, web
/// `productivity-page.tsx`) và Phân bổ chi phí tân trang (`GET
/// /kho/workshop/allocation`, web `allocation-page.tsx`). Mọi số do server
/// suy ra; app chỉ đọc và định dạng.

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
  });

  factory ProductivityMonth.fromJson(Map<String, dynamic> j) =>
      ProductivityMonth(
        month: j.strOr('month', ''),
        acoustic: ProductivityCell.fromJson(j.child('acoustic')),
        electric: ProductivityCell.fromJson(j.child('electric')),
      );

  final String month;
  final ProductivityCell acoustic;
  final ProductivityCell electric;
}

class ProductivityReport {
  const ProductivityReport({
    this.months = const [],
    this.current = const ProductivityMonth(month: ''),
    this.waiting = 0,
  });

  /// Tháng CŨ ở trên, tháng này ở cuối (web: `localeCompare`, kiem-dinh A30).
  factory ProductivityReport.fromJson(Map<String, dynamic> j) =>
      ProductivityReport(
        months: [
          for (final m in j.mapList('months')) ProductivityMonth.fromJson(m),
        ]..sort((a, b) => a.month.compareTo(b.month)),
        current: ProductivityMonth.fromJson(j.child('current')),
        waiting: j.intOr('waiting'),
      );

  final List<ProductivityMonth> months;
  final ProductivityMonth current;
  final int waiting;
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

const allocKinds = ['acoustic', 'electric'];

/// Hai số theo loại đàn.
class AllocPair {
  const AllocPair({this.acoustic = 0, this.electric = 0});

  factory AllocPair.fromJson(Map<String, dynamic> j) =>
      AllocPair(acoustic: j.intOr('acoustic'), electric: j.intOr('electric'));

  final int acoustic;
  final int electric;

  int of(String kind) => kind == 'electric' ? electric : acoustic;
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
    this.warnings = const [],
  });

  factory AllocView.fromJson(Map<String, dynamic> j) {
    final lock = j['locked'];
    final pool = j.child('pool');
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
  final List<AllocWarning> warnings;

  bool get isLocked => locked != null;

  /// Số cây xong của tháng (cả hai loại) — 0 thì không chốt được (web).
  int get doneUnits => acoustic.n + electric.n;

  /// Tổng chi phí cần chia của một loại (lương + vật tư + chi xưởng).
  int poolOf(String kind) => labor.of(kind) + mat.of(kind) + exp.of(kind);

  AllocSide side(String kind) => kind == 'electric' ? electric : acoustic;
}

/// Câu cảnh báo đúng chữ web (`kho.json` `alloc.warn.*`).
String allocWarningText(AllocWarning w, String month) => switch (w.code) {
  'payroll_draft' =>
    'Bảng lương tháng ${ymLabel(month)} chưa duyệt nên tiền lương đang là số '
        'tạm tính. Nên duyệt bảng lương rồi mới chốt.',
  'payroll_off' => 'Công ty chưa bật Kỳ lương nên chưa có tiền lương để chia.',
  'unassigned' =>
    'Đội ${w.kind == 'electric' ? 'đàn điện' : 'đàn cơ'} có chi phí '
        '${Formatters.vnd(w.amount ?? 0)} nhưng chưa có ${Vocab.unit} nào xong trong '
        'tháng, phần này chưa chia được.',
  _ => w.code,
};

/// `dd/MM/yyyy` theo giờ VN.
String vnDateText(DateTime? at) => at == null ? '—' : Formatters.date(at);
