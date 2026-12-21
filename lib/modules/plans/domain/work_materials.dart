import 'package:intl/intl.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/search/omni_fold.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import 'work_services.dart' show workDayTitle;

/// Vật tư xưởng (VIEC-5, artifact viec-vattu · viec-vattu-sua ·
/// viec-vattu-gan-day · viec-vattu-nhap · viec-vattu-ghi; web
/// `kho/ui/app/materials-page.tsx` + `kho/application/materials.ts`; API
/// `KhoMaterialController`, `KhoMaterials`).
///
/// Tồn và giá vốn bình quân do máy chủ tính theo từng lượt nhập / xuất — app
/// không gửi tồn. Người thiếu `kho.cost` không nhận trường tiền (`avg`,
/// `value`, `price`, `account_id`) nên các trường đó nullable.

final _num = NumberFormat.decimalPattern('vi_VN');

/// Số đủ dấu chấm nghìn ("1.250").
String materialNum(int n) => _num.format(n);

/// "4 cuộn".
String materialQty(int n, String unit) => '${materialNum(n)} $unit';

/// Một loại vật tư (`materials[]`).
class WorkMaterial {
  const WorkMaterial({
    required this.id,
    required this.name,
    this.unit = 'cái',
    this.min = 0,
    this.qty = 0,
    this.avg,
    this.value,
    this.low = false,
  });

  factory WorkMaterial.fromJson(Map<String, dynamic> j) {
    final qty = j.intOr('qty');
    final min = j.intOr('min');
    return WorkMaterial(
      id: j.strOr('id', ''),
      name: j.strOr('name', ''),
      unit: j.strOr('unit', 'cái'),
      min: min,
      qty: qty,
      avg: j['avg'] is num ? j.intOr('avg') : null,
      value: j['value'] is num ? j.intOr('value') : null,
      // API tính `low` = tồn ≤ tối thiểu (`KhoMaterials::index`).
      low: j.flag('low', fallback: qty <= min),
    );
  }

  final String id;
  final String name;
  final String unit;

  /// Tồn tối thiểu (để nhắc); 0 = không nhắc.
  final int min;
  final int qty;

  /// Giá vốn bình quân / đơn vị (`kho.cost`).
  final int? avg;

  /// Giá trị tồn = tồn × giá vốn bình quân (`kho.cost`).
  final int? value;

  /// Sắp hết: tồn ≤ tối thiểu (số đỏ).
  final bool low;

  /// "Tối thiểu 10 · 85.000đ / cuộn" (dòng phụ của danh sách).
  String get detail => [
    'Tối thiểu ${min > 0 ? materialNum(min) : '—'}',
    if (avg != null) '${Formatters.vnd(avg)} / $unit',
  ].join(' · ');

  /// "Nỉ búa Đức · còn 12 tấm" (ô chọn vật tư; web `mat.f.option`).
  String get option => '$name · còn ${materialQty(qty, unit)}';
}

/// Dùng cho (xuất): cây đàn trong kho / phiếu dịch vụ / việc khác của xưởng
/// (`KhoMaterials::USES`). Nhãn ngắn của artifact viec-vattu-ghi.
enum MaterialUse {
  unit('unit'),
  service('service'),
  warranty('warranty'),
  other('other');

  const MaterialUse(this.wire);

  final String wire;

  /// Nhãn — getter vì có từ vựng ngành (Vocab), không để trong đối số hằng.
  String get label => switch (this) {
    unit => Vocab.unitNounCap,
    service => 'Phiếu dịch vụ',
    warranty => 'Bảo hành',
    other => 'Việc khác',
  };

  static MaterialUse? of(String? wire) =>
      values.where((u) => u.wire == wire).firstOrNull;
}

/// Một lượt nhập / xuất (`moves[]`, 40 lượt mới nhất; trả về sau POST).
class MaterialMove {
  const MaterialMove({
    required this.id,
    this.materialId = '',
    this.name = '',
    this.unit,
    this.isIn = true,
    this.qty = 0,
    this.price,
    this.value,
    this.date = '',
    this.place,
    this.use,
    this.unitLabel,
    this.serviceLabel,
    this.note,
    this.byName,
  });

  factory MaterialMove.fromJson(Map<String, dynamic> j) => MaterialMove(
    id: j.strOr('id', ''),
    materialId: j.strOr('material_id', ''),
    name: j.strOr('name', ''),
    unit: j.str('unit'),
    isIn: j.str('kind') != 'out',
    qty: j.intOr('qty'),
    price: j['price'] is num ? j.intOr('price') : null,
    value: j['value'] is num ? j.intOr('value') : null,
    date: j.strOr('date', ''),
    place: j.str('place'),
    use: MaterialUse.of(j.str('use')),
    unitLabel: j.str('unit_label'),
    serviceLabel: j.str('service_label'),
    note: j.str('note'),
    byName: j.str('by_name'),
  );

  final String id;
  final String materialId;
  final String name;
  final String? unit;
  final bool isIn;
  final int qty;
  final int? price;
  final int? value;

  /// `YYYY-MM-DD`.
  final String date;
  final String? place;
  final MaterialUse? use;
  final String? unitLabel;
  final String? serviceLabel;
  final String? note;
  final String? byName;

  /// "Nỉ búa Đức × 6" (web `mat.times`).
  String get title => '$name × ${materialNum(qty)}';

  /// "Nhập · Nhạc cụ Tiến Đạt" / "Xuất · KAWAI KU-2 · 1873320" — nơi mua
  /// hoặc nơi dùng như cột của web (`unit_label ?? service_label ?? (note ||
  /// "Việc khác của xưởng")`), kèm người ghi.
  String get subtitle => [
    if (isIn) ...[
      'Nhập',
      ?place,
    ] else ...[
      'Xuất',
      unitLabel ??
          serviceLabel ??
          ((note ?? '').isEmpty ? 'Việc khác của xưởng' : note!),
    ],
    ?byName,
  ].join(' · ');
}

/// Bốn số đầu màn (`stats`): tiền vắng khi thiếu `kho.cost`.
class MaterialStats {
  const MaterialStats({
    this.count = 0,
    this.value,
    this.low = 0,
    this.usedMonth,
  });

  factory MaterialStats.fromJson(Map<String, dynamic> j) => MaterialStats(
    count: j.intOr('count'),
    value: j['value'] is num ? j.intOr('value') : null,
    low: j.intOr('low'),
    usedMonth: j['used_month'] is num ? j.intOr('used_month') : null,
  );

  final int count;
  final int? value;
  final int low;
  final int? usedMonth;
}

/// Phiếu dịch vụ cho ô "Phiếu dịch vụ" khi xuất (60 phiếu gần nhất; chỉ người
/// có `work.services`): nhãn "PDV-0042 · Lê Thu Hà".
class MaterialServiceOption {
  const MaterialServiceOption(this.id, this.label);

  final String id;
  final String label;
}

/// Một lượt `GET /kho/materials`.
class WorkMaterialsData {
  const WorkMaterialsData({
    this.materials = const [],
    this.moves = const [],
    this.stats = const MaterialStats(),
    this.services = const [],
  });

  factory WorkMaterialsData.fromJson(Map<String, dynamic> j) =>
      WorkMaterialsData(
        materials: j.mapList('materials').map(WorkMaterial.fromJson).toList(),
        moves: j.mapList('moves').map(MaterialMove.fromJson).toList(),
        stats: MaterialStats.fromJson(j.child('stats')),
        services: [
          for (final s in j.mapList('services'))
            MaterialServiceOption(s.strOr('id', ''), s.strOr('label', '')),
        ],
      );

  final List<WorkMaterial> materials;
  final List<MaterialMove> moves;
  final MaterialStats stats;
  final List<MaterialServiceOption> services;

  /// Vật tư còn tồn — chọn được khi xuất (web `inStock`).
  List<WorkMaterial> get inStock => [
    for (final m in materials)
      if (m.qty > 0) m,
  ];

  WorkMaterial? byId(String? id) =>
      id == null ? null : materials.where((m) => m.id == id).firstOrNull;
}

/// Ba phân đoạn đầu danh sách (artifact viec-vattu): Tất cả · Sắp hết · Gần
/// đây (lượt nhập, xuất).
enum MaterialsTab {
  all('Tất cả'),
  low('Sắp hết'),
  recent('Gần đây');

  const MaterialsTab(this.label);

  final String label;
}

/// Sắp xếp danh sách (thay ▾ của bảng web, `SheetTable`). Mặc định giữ thứ
/// tự máy chủ.
enum MaterialSort {
  standard('Mặc định'),
  nameAsc('Tên A – Z'),
  qtyAsc('Tồn ít trước'),
  qtyDesc('Tồn nhiều trước'),
  valueDesc('Giá trị tồn cao trước');

  const MaterialSort(this.label);

  final String label;

  /// Sắp theo tiền chỉ khi thấy tiền (`kho.cost`).
  bool get money => this == valueDesc;
}

/// Lọc theo ô tìm (tên, đơn vị; bỏ dấu) + phân đoạn Sắp hết, rồi sắp xếp
/// (ổn định).
List<WorkMaterial> filterMaterials(
  List<WorkMaterial> rows, {
  String q = '',
  bool lowOnly = false,
  MaterialSort sort = MaterialSort.standard,
}) {
  final needle = q.trim();
  final kept = [
    for (final m in rows)
      if ((!lowOnly || m.low) &&
          (needle.isEmpty || omniMatchesAny([m.name, m.unit], needle)))
        m,
  ];
  if (sort == MaterialSort.standard) return kept;
  int key(WorkMaterial a, WorkMaterial b) => switch (sort) {
    MaterialSort.nameAsc => omniFold(a.name).compareTo(omniFold(b.name)),
    MaterialSort.qtyAsc => a.qty.compareTo(b.qty),
    MaterialSort.qtyDesc => b.qty.compareTo(a.qty),
    MaterialSort.valueDesc => (b.value ?? 0).compareTo(a.value ?? 0),
    MaterialSort.standard => 0,
  };
  final indexed = [for (var i = 0; i < kept.length; i++) (i, kept[i])]
    ..sort((a, b) {
      final c = key(a.$2, b.$2);
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
  return [for (final e in indexed) e.$2];
}

/// Lượt nhập / xuất theo ngày ("Hôm nay · 08/12", "Thứ Bảy · 05/12"), giữ
/// thứ tự máy chủ (mới nhất trước); ô tìm lọc tên vật tư.
List<({String title, List<MaterialMove> moves})> groupMaterialMoves(
  List<MaterialMove> moves,
  String today, {
  String q = '',
}) {
  final needle = q.trim();
  final out = <({String title, List<MaterialMove> moves})>[];
  String? last;
  for (final m in moves) {
    if (needle.isNotEmpty && !omniMatches(m.name, needle)) continue;
    if (m.date != last) {
      last = m.date;
      out.add((
        title: m.date.length >= 10 ? workDayTitle(m.date, today) : m.date,
        moves: <MaterialMove>[],
      ));
    }
    out.last.moves.add(m);
  }
  return out;
}

// ── Ghi (POST /kho/materials/in · /out, PUT /kho/materials/{id}) ─────────

/// Lỗi tại máy trước khi gửi phiếu nhập (web `MaterialInDialog.submit`):
/// vật tư mới phải có tên; số lượng > 0. Khoá = tên ô API.
Map<String, String> materialInErrors({
  required bool isNew,
  required String name,
  required int qty,
}) => {
  if (isNew && name.trim().isEmpty) 'name': 'Ghi tên vật tư.',
  if (qty <= 0) 'qty': 'Nhập số lượng.',
};

/// Thân `POST /kho/materials/in` đúng tập ô web gửi: vật tư có sẵn
/// (`material_id`) hoặc mới (`name`, `unit` — trống thì "cái", `min`); tiền và
/// tài khoản trả chỉ khi có `kho.cost` (API cấm khi thiếu).
Map<String, Object?> materialInBody({
  String? materialId,
  String name = '',
  String unit = '',
  int min = 0,
  required int qty,
  required String date,
  String place = '',
  String note = '',
  required bool money,
  int price = 0,
  String? accountId,
}) => {
  if (materialId == null) ...{
    'name': name.trim(),
    'unit': unit.trim().isEmpty ? 'cái' : unit.trim(),
    'min': min,
  } else
    'material_id': materialId,
  'qty': qty,
  'date': date,
  'place': place.trim().isEmpty ? null : place.trim(),
  'note': note.trim().isEmpty ? null : note.trim(),
  if (money) ...{'price': price, 'account_id': accountId},
};

/// Lỗi tại máy trước khi gửi phiếu xuất (web `MaterialOutDialog.submit`):
/// số lượng > 0 và không quá tồn; dùng cho cây thì phải chọn cây, cho phiếu
/// thì phải chọn phiếu.
Map<String, String> materialOutErrors({
  required WorkMaterial? material,
  required int qty,
  required MaterialUse use,
  String? unitId,
  String? serviceId,
  String? warrantyClaimId,
}) => {
  if (material == null) 'material_id': 'Chọn vật tư.',
  if (qty <= 0)
    'qty': 'Nhập số lượng.'
  else if (material != null && qty > material.qty)
    'qty':
        '${material.name} chỉ còn ${materialNum(material.qty)} '
        '${material.unit}.',
  if (use == MaterialUse.unit && unitId == null)
    'unit_id': 'Chọn ${Vocab.unitNoun} trong kho.',
  if (use == MaterialUse.service && serviceId == null)
    'service_id': 'Chọn phiếu dịch vụ.',
  if (use == MaterialUse.warranty && warrantyClaimId == null)
    'warranty_claim_id': 'Chọn yêu cầu bảo hành.',
};

/// Thân `POST /kho/materials/out`.
Map<String, Object?> materialOutBody({
  required String materialId,
  required int qty,
  required String date,
  required MaterialUse use,
  String? unitId,
  String? serviceId,
  String? warrantyClaimId,
  String note = '',
}) => {
  'material_id': materialId,
  'qty': qty,
  'date': date,
  'use': use.wire,
  'unit_id': use == MaterialUse.unit ? unitId : null,
  'service_id': use == MaterialUse.service ? serviceId : null,
  'warranty_claim_id': use == MaterialUse.warranty ? warrantyClaimId : null,
  'note': note.trim().isEmpty ? null : note.trim(),
};

/// Giá trị ước tính của lượt xuất theo giá vốn bình quân hiện tại (máy chủ
/// tính lại lúc ghi); null khi không thấy tiền.
int? materialOutValue(WorkMaterial? m, int qty) =>
    m?.avg == null || qty <= 0 ? null : m!.avg! * qty;

/// Thân `PUT /kho/materials/{id}` (web `MaterialEditDialog`): tên bắt buộc,
/// đơn vị trống thì "cái".
Map<String, Object?> materialInfoBody({
  required String name,
  required String unit,
  required int min,
}) => {
  'name': name.trim(),
  'unit': unit.trim().isEmpty ? 'cái' : unit.trim(),
  'min': min,
};
