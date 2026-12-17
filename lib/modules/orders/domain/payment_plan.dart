import '../../../core/utils/json.dart';

/// Trạng thái một đợt thu, máy chủ suy từ tiền đã thu và hạn.
enum PlanState {
  paid('Đã thu'),
  overdue('Quá hạn'),
  dueToday('Hôm nay'),
  upcoming('Sắp tới');

  const PlanState(this.label);
  final String label;

  static PlanState parse(Object? raw) => switch (raw) {
    'paid' => paid,
    'overdue' => overdue,
    'due_today' => dueToday,
    _ => upcoming,
  };
}

/// Một đợt của lịch thu (`payment_plan[]`, Bản Chính đợt 3). [paid], [due],
/// [state] do máy chủ rót tiền đã thu vào các đợt theo hạn.
class PlanItem {
  const PlanItem({
    required this.id,
    required this.name,
    required this.amount,
    this.dueOn,
    this.paid = 0,
    this.due = 0,
    this.state = PlanState.upcoming,
  });

  factory PlanItem.fromJson(Map<String, dynamic> j) => PlanItem(
    id: j.strOr('id', ''),
    name: j.strOr('name', ''),
    amount: j.intOr('amount'),
    dueOn: j.day('due_on'),
    paid: j.intOr('paid'),
    due: j.intOr('due'),
    state: PlanState.parse(j['state']),
  );

  final String id;
  final String name;
  final int amount;
  final DateTime? dueOn;
  final int paid;
  final int due;
  final PlanState state;
}

/// Một đợt đang soạn.
class PlanRow {
  const PlanRow({
    required this.key,
    required this.name,
    required this.amount,
    this.dueOn,
  });

  final int key;
  final String name;
  final int amount;
  final DateTime? dueOn;

  PlanRow copyWith({String? name, int? amount, DateTime? dueOn}) => PlanRow(
    key: key,
    name: name ?? this.name,
    amount: amount ?? this.amount,
    dueOn: dueOn ?? this.dueOn,
  );
}

/// Mẫu lịch thu.
enum PlanTemplate {
  depositDelivery('30% cọc, 70% khi giao'),
  threeSteps('30%, 60%, 10%'),
  threeMonths('Ba tháng đều nhau');

  const PlanTemplate(this.label);
  final String label;
}

/// Lịch thu đang soạn, cùng luật với web (`payment-plan.ts`) và máy chủ.
class PlanDraft {
  const PlanDraft(this.rows, {required this.total, required this.today});

  /// Mở lịch đang có; đơn chưa có lịch thì bắt đầu trống.
  factory PlanDraft.of(
    List<PlanItem> plan, {
    required int total,
    required DateTime today,
  }) => PlanDraft(
    [
      for (final (i, p) in plan.indexed)
        PlanRow(key: i, name: p.name, amount: p.amount, dueOn: p.dueOn),
    ],
    total: total,
    today: _day(today),
  );

  static const max = 12;
  static const nameMax = 60;

  final List<PlanRow> rows;

  /// Tổng khách phải trả, gồm VAT.
  final int total;
  final DateTime today;

  int get planned => rows.fold(0, (s, r) => s + r.amount);
  int get left => total - planned;

  /// Số tiền từng đợt làm tròn nghìn đồng; đợt cuối nhận phần lẻ nên tổng luôn
  /// bằng tổng đơn.
  PlanDraft apply(PlanTemplate t, {DateTime? deliverOn}) {
    int part(double ratio) => (total * ratio / 1000).round() * 1000;
    DateTime after(DateTime d, int days) =>
        DateTime(d.year, d.month, d.day + days);
    final delivery = deliverOn != null && _day(deliverOn).isAfter(today)
        ? _day(deliverOn)
        : after(today, 7);
    final List<(String, int?, DateTime)> steps = switch (t) {
      PlanTemplate.depositDelivery => [
        ('Cọc 30%', part(.3), today),
        ('Khi giao hàng', null, delivery),
      ],
      PlanTemplate.threeSteps => [
        ('Cọc 30%', part(.3), today),
        ('Khi giao hàng', part(.6), delivery),
        ('Sau giao 30 ngày', null, after(delivery, 30)),
      ],
      PlanTemplate.threeMonths => [
        ('Tháng 1', part(1 / 3), today),
        ('Tháng 2', part(1 / 3), after(today, 30)),
        ('Tháng 3', null, after(today, 60)),
      ],
    };
    final fixed = steps.fold<int>(0, (s, x) => s + (x.$2 ?? 0));
    return _with([
      for (final (i, (name, amount, due)) in steps.indexed)
        PlanRow(
          key: i,
          name: name,
          amount: amount ?? total - fixed,
          dueOn: due,
        ),
    ]);
  }

  bool get canAdd => rows.length < max;

  /// Đợt mới nhận phần chưa xếp, hẹn sau đợt cuối 30 ngày.
  PlanDraft add() {
    final last = rows.lastOrNull?.dueOn;
    return _with([
      ...rows,
      PlanRow(
        key: rows.fold(-1, (m, r) => r.key > m ? r.key : m) + 1,
        name: 'Đợt ${rows.length + 1}',
        amount: left > 0 ? left : 0,
        dueOn: last == null
            ? today
            : DateTime(last.year, last.month, last.day + 30),
      ),
    ]);
  }

  PlanDraft remove(int key) => _with([
    for (final r in rows)
      if (r.key != key) r,
  ]);

  PlanDraft edit(int key, {String? name, int? amount, DateTime? dueOn}) =>
      _with([
        for (final r in rows)
          r.key == key
              ? r.copyWith(name: name, amount: amount, dueOn: dueOn)
              : r,
      ]);

  /// Vì sao chưa lưu được; null = lưu được.
  String? get error => rows.isEmpty
      ? 'Chọn một mẫu hoặc thêm từng đợt.'
      : rows.any(
          (r) => r.name.trim().isEmpty || r.dueOn == null || r.amount <= 0,
        )
      ? 'Điền đủ tên, hạn và số tiền từng đợt.'
      : left < 0
      ? 'Tổng các đợt vượt tổng đơn.'
      : null;

  /// Thân `PUT /orders/{id}/payment-plan`.
  List<Map<String, Object?>> get body => [
    for (final r in rows)
      {
        'name': r.name.trim(),
        'amount': r.amount,
        'due_on': r.dueOn == null ? null : _iso(r.dueOn!),
      },
  ];

  PlanDraft _with(List<PlanRow> next) =>
      PlanDraft(next, total: total, today: today);

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  static String _iso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

/// Số tiền hay thu của đơn: đợt thu kế tiếp, đợt giao kế tiếp, thu đủ. [note]
/// điền sẵn vào ghi chú lần thu.
typedef PaySuggestion = ({String key, String label, int amount, String note});

/// Bỏ số trùng và số vượt phần còn phải thu; số đầu là số điền sẵn.
List<PaySuggestion> paySuggestions({
  required List<PlanItem> plan,
  required ({int no, int due})? batch,
  required int remaining,
}) {
  final next = plan.where((p) => p.due > 0).firstOrNull;
  final out = <PaySuggestion>[];
  for (final s in <PaySuggestion>[
    if (next != null)
      (key: 'plan', label: next.name, amount: next.due, note: next.name),
    if (batch != null)
      (
        key: 'batch',
        label: 'Đợt giao ${batch.no}',
        amount: batch.due,
        note: '',
      ),
    (key: 'full', label: 'Thu đủ', amount: remaining, note: ''),
  ]) {
    if (s.amount > 0 &&
        s.amount <= remaining &&
        !out.any((x) => x.amount == s.amount)) {
      out.add(s);
    }
  }
  return out;
}
