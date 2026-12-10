import 'package:flutter/foundation.dart';

import 'hr_format.dart';

/// Khoản lương (`/hr/payroll-items`, omni-flow-api `PayrollService`, bản cấu
/// trúc 2 có `assign`) — màn "Phụ cấp & khoản lương" (artifact tách hoa
/// hồng/KPI/phụ cấp, duyệt 10/12/2026; web `items-section.tsx`).

int _i(Object? v) => v is num ? v.round() : int.tryParse('${v ?? ''}') ?? 0;

double _d(Object? v) =>
    v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

String? _s(Object? v) {
  if (v == null) return null;
  final s = v is String ? v : '$v';
  return s.isEmpty ? null : s;
}

List<Map<String, dynamic>> _l(Object? v) => v is List
    ? v.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList()
    : const [];

/// Ba bảng lương (`PayrollService::TEMPLATES`).
const payTemplates = {'nvsx': 'Sản xuất', 'nvbh': 'Bán hàng', 'kt': 'Kế toán'};

/// Cách tính hay dùng (hiện thành nút); còn lại nằm sau "Cách khác".
const commonCalcs = ['fixed', 'per_cong', 'pct_base'];

const calcLabels = {
  'fixed': 'Cố định tháng',
  'per_day': 'Theo ngày đi làm',
  'per_cong': 'Theo công',
  'pct_base': '% lương',
  'ot': 'Theo giờ tăng ca',
  'cont': 'Theo đơn giá bốc cont',
  'k_over': '% lương mỗi buổi nghỉ vượt',
  'per_late': 'Mỗi lần đi muộn',
};

const condLabels = {
  'none': 'Luôn áp dụng',
  'late_max': 'Đủ công, ít đi muộn',
  'flag_lunch': 'Người đăng ký ăn trưa',
  'no_k': 'Không nghỉ không lương',
};

/// Cách tính mà Mức là tỉ lệ / hệ số (giữ số lẻ), không phải tiền.
bool isRateCalc(String calc) =>
    calc == 'pct_base' || calc == 'k_over' || calc == 'ot';

/// Đơn vị của ô Mức theo cách tính.
String calcUnit(String calc) => switch (calc) {
  'fixed' => 'đ/tháng',
  'per_day' => 'đ/ngày',
  'per_cong' => 'đ/công',
  'pct_base' || 'k_over' => '%',
  'ot' => '× lương giờ',
  'per_late' => 'đ/lần',
  _ => '',
};

/// Có ô "Số" đi kèm điều kiện (web `needCondN`).
bool needCondN(String calc, String cond) =>
    cond == 'late_max' || calc == 'k_over';

/// Nhãn ô "Số" (web `condNLabel`).
String condNLabel(String calc, String cond) => calc == 'k_over'
    ? 'Số buổi được nghỉ'
    : cond == 'late_max'
    ? 'Số lần muộn tối đa'
    : 'Số';

/// Một mức đã định dạng theo cách tính ("500.000đ/tháng", "5%", "× 2").
String valueText(String calc, num v) => switch (calc) {
  'pct_base' || 'k_over' => '${HrFormat.decimal(v)}%',
  'ot' => '× ${HrFormat.decimal(v)}',
  'cont' => 'theo đơn giá',
  _ => '${HrFormat.number(v.round())}${calcUnit(calc)}',
};

@immutable
class AssignPerson {
  const AssignPerson(this.membershipId, this.value);

  final String membershipId;

  /// Mức riêng; `null` = theo mức chung.
  final double? value;

  Map<String, dynamic> toJson() => {
    'membership_id': membershipId,
    'value': value,
  };

  @override
  bool operator ==(Object other) =>
      other is AssignPerson &&
      other.membershipId == membershipId &&
      other.value == value;

  @override
  int get hashCode => Object.hash(membershipId, value);
}

/// "Giao cho" nhóm / người. Khớp `PayrollCalculator::appliesTo`: người có tên
/// luôn nhận (mức riêng thắng); còn lại theo bảng lương hoặc bộ phận (gồm
/// bộ phận con).
@immutable
class PayAssign {
  const PayAssign({this.unitIds = const [], this.people = const []});

  factory PayAssign.fromJson(Object? v) {
    if (v is! Map) return const PayAssign();
    final j = v.cast<String, dynamic>();
    return PayAssign(
      unitIds: [for (final u in (j['org_unit_ids'] as List? ?? const [])) '$u'],
      people: [
        for (final p in _l(j['people']))
          if (_s(p['membership_id']) case final id?)
            AssignPerson(id, p['value'] == null ? null : _d(p['value'])),
      ],
    );
  }

  final List<String> unitIds;
  final List<AssignPerson> people;

  bool get isEmpty => unitIds.isEmpty && people.isEmpty;

  Map<String, dynamic> toJson() => {
    'org_unit_ids': unitIds,
    'people': [for (final p in people) p.toJson()],
  };
}

@immutable
class PayItem {
  const PayItem({
    required this.id,
    required this.code,
    required this.name,
    required this.kind,
    required this.calc,
    required this.value,
    this.cond = 'none',
    this.condN = 0,
    this.templates = const [],
    this.enabled = true,
    this.system = false,
    this.assign = const PayAssign(),
  });

  factory PayItem.fromJson(Map<String, dynamic> j) => PayItem(
    id: _s(j['id']) ?? '',
    code: _s(j['code']) ?? '',
    name: _s(j['name']) ?? '',
    kind: _s(j['kind']) == 'tru' ? 'tru' : 'cong',
    calc: _s(j['calc']) ?? 'fixed',
    value: _d(j['value']),
    cond: _s(j['cond']) ?? 'none',
    condN: _d(j['cond_n']),
    templates: [for (final t in (j['templates'] as List? ?? const [])) '$t'],
    enabled: j['enabled'] != false,
    system: j['system'] == true,
    assign: PayAssign.fromJson(j['assign']),
  );

  final String id;
  final String code;
  final String name;

  /// `cong` (cộng) | `tru` (trừ).
  final String kind;
  final String calc;
  final double value;
  final String cond;
  final double condN;
  final List<String> templates;
  final bool enabled;

  /// Khoản có sẵn: khoá Cách tính, Cộng/Trừ, không xoá.
  final bool system;
  final PayAssign assign;

  bool get isDeduction => kind == 'tru';

  bool get hasTarget => templates.isNotEmpty || !assign.isEmpty;
}

/// Thân lưu khoản (`SavePayrollItemRequest`).
Map<String, dynamic> payItemBody({
  required String name,
  required String kind,
  required String calc,
  required double value,
  required String cond,
  required double condN,
  required List<String> templates,
  required bool enabled,
  required PayAssign assign,
}) => {
  'name': name.trim(),
  'kind': kind,
  'calc': calc,
  'value': calc == 'cont' ? 0 : value,
  'cond': cond,
  'cond_n': needCondN(calc, cond) ? condN : 0,
  'templates': [
    for (final t in payTemplates.keys)
      if (templates.contains(t)) t,
  ],
  'enabled': enabled,
  'assign': assign.toJson(),
};

/// Một dòng gửi tính thử (`preview`): khoản đã lưu giữ nguyên.
Map<String, dynamic> previewOf(PayItem it) => {
  'code': it.code,
  'system': it.system,
  ...payItemBody(
    name: it.name,
    kind: it.kind,
    calc: it.calc,
    value: it.value,
    cond: it.cond,
    condN: it.condN,
    templates: it.templates,
    enabled: it.enabled,
    assign: it.assign,
  ),
};

/// Bộ khoản gửi tính thử: khoản đang sửa ([id], `null` = khoản mới) thay
/// bằng [body] (web `runPreview`).
List<Map<String, dynamic>> previewSet(
  List<PayItem> all, {
  required String? id,
  required String code,
  required bool system,
  required Map<String, dynamic> body,
}) {
  final mine = {'code': code.isEmpty ? 'new' : code, 'system': system, ...body};
  return [
    for (final it in all) it.id == id ? mine : previewOf(it),
    if (id == null) mine,
  ];
}

/// Một người đang làm, kèm mức riêng trong hồ sơ lương
/// (`GET /hr/payroll-items/allowances`).
@immutable
class PayPerson {
  const PayPerson({
    required this.membershipId,
    required this.name,
    this.unitId,
    this.unitName,
    this.responsibility = 0,
    this.fuel = 0,
  });

  factory PayPerson.fromJson(Map<String, dynamic> j) => PayPerson(
    membershipId: _s(j['membership_id']) ?? '',
    name: _s(j['name']) ?? '',
    unitId: _s(j['org_unit_id']),
    unitName: _s(j['org_unit_name']),
    responsibility: _i(j['responsibility_allowance']),
    fuel: _i(j['fuel_allowance']),
  );

  final String membershipId;
  final String name;
  final String? unitId;
  final String? unitName;
  final int responsibility;
  final int fuel;
}

/// Bộ phận (rút gọn từ `/org-units`) — để chọn nhóm và đếm người.
@immutable
class PayUnit {
  const PayUnit({required this.id, required this.name, this.parentId});

  factory PayUnit.fromJson(Map<String, dynamic> j) => PayUnit(
    id: _s(j['id']) ?? '',
    name: _s(j['name']) ?? '—',
    parentId: _s(j['parent_id']),
  );

  final String id;
  final String name;
  final String? parentId;
}

/// Kết quả tính thử (`POST /hr/payroll-items/preview`).
@immutable
class PayPreview {
  const PayPreview({required this.period, this.people = 0, this.total = 0});

  factory PayPreview.fromJson(Map<String, dynamic> j) => PayPreview(
    period: _s(j['period']) ?? '',
    people: _i(j['people']),
    total: _i(j['total']),
  );

  final String period;
  final int people;
  final int total;
}

/// Bộ phận [unitId] và mọi bộ phận cha (chặn vòng lặp dữ liệu hỏng).
List<String> unitChain(String? unitId, List<PayUnit> units) {
  if (unitId == null) return const [];
  final parent = {for (final u in units) u.id: u.parentId};
  final out = <String>[];
  String? cur = unitId;
  while (cur != null && !out.contains(cur)) {
    out.add(cur);
    cur = parent[cur];
  }
  return out;
}

/// Số người đang làm thuộc từng bộ phận (tính cả người ở bộ phận con).
Map<String, int> headcountByUnit(
  Iterable<String> unitIds,
  List<PayPerson> people,
  List<PayUnit> units,
) {
  final out = {for (final id in unitIds) id: 0};
  for (final p in people) {
    for (final id in unitChain(p.unitId, units)) {
      if (out.containsKey(id)) out[id] = out[id]! + 1;
    }
  }
  return out;
}

/// Dòng phụ "Giao cho" trên danh sách: bảng lương · nhóm · người.
String assignSummary(
  PayItem it, {
  required Map<String, String> unitNames,
  required Map<String, String> personNames,
}) {
  final parts = <String>[
    if (it.templates.length == payTemplates.length)
      'Mọi bảng lương'
    else if (it.templates.isNotEmpty)
      'Bảng lương: ${[for (final t in payTemplates.keys)
        if (it.templates.contains(t)) payTemplates[t]!].join(', ')}',
    for (final u in it.assign.unitIds) 'Nhóm ${unitNames[u] ?? 'không rõ'}',
    for (final p in it.assign.people)
      p.value == null
          ? (personNames[p.membershipId] ?? 'Không rõ')
          : '${personNames[p.membershipId] ?? 'Không rõ'} '
                '${valueText(it.calc, p.value!)}',
  ];
  return parts.join(' · ');
}
