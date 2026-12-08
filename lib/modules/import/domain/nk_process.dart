import '../../../core/domain/industry_vocabulary.dart';
import 'nk_models.dart';

/// Quy trình nhập khẩu (NK-8, artifact nk-process · nk-process-steps ·
/// nk-process-edit · nk-step-edit · nk-proc-reset; web `process-page.tsx`).
///
/// Phần tính toán không phụ thuộc giao diện: tiến độ từng lô (bước hiện tại,
/// việc còn sót, lọc, sắp xếp) và bản nháp quy trình gửi `PUT /nk/settings`.

/// Trần của API (`NkSettingsRequest`): ≤ 30 bước, ≤ 20 việc mỗi bước; độ dài
/// từng ô.
abstract final class NkProcessLimits {
  static const steps = 30;
  static const docs = 20;
  static const name = 120;
  static const who = 120;
  static const desc = 1000;
  static const doc = 200;
  static const days = 365;
}

/// Nhãn chặng của bước — đúng chữ web (`import.json` `stage.*`): `label` của
/// Gói ngành (`industry.catalogs.import_stages`), thiếu thì
/// [_nkStepStageFallback].
Map<NkStage, String> get nkStepStageLabels => {
  for (final MapEntry(:key, :value) in _nkStepStageFallback.entries)
    key: Vocab.catalogs.stageLabel(key.key) ?? value,
};

const _nkStepStageFallback = <NkStage, String>{
  NkStage.ordered: 'Đã đặt hàng',
  NkStage.departed: 'Đã xuất cảng',
  NkStage.onBoard: 'Đang trên tàu',
  NkStage.atPort: 'Đã về cảng',
  NkStage.clearing: 'Đang thông quan',
  NkStage.received: 'Đã về kho',
};

/// "8 bước · khoảng 25 ngày" (web `proc.stepsDays`).
String nkProcessHeadline(int steps, int days) =>
    '$steps bước · khoảng $days ngày';

// ---------------------------------------------------------------- tiến độ

/// Lô đang chạy: chưa về kho (web `running`).
List<NkLot> nkProcRunning(List<NkLot> lots) => [
  for (final l in lots)
    if (l.stage != NkStage.received) l,
];

/// Lô có việc còn sót ở bước trước.
bool nkProcHasMissing(NkLot l) => l.proc.missing.isNotEmpty;

/// Nhãn một việc sót từ khoá `bước|việc`: `tên bước: việc` (web
/// `missLabel`); bước không còn trong quy trình → mã bước.
String nkProcMissLabel(String key, List<NkStep> steps) {
  final parts = key.split('|');
  final sid = parts.first;
  final name = steps.where((s) => s.id == sid).firstOrNull?.name ?? sid;
  return '$name: ${parts.skip(1).join('|')}';
}

/// Câu "Sót: …" của dòng lô: việc sót đầu tiên + "và N việc khác".
String? nkProcMissLine(NkLot l, List<NkStep> steps) {
  final miss = l.proc.missing;
  if (miss.isEmpty) return null;
  final more = miss.length > 1 ? ' và ${miss.length - 1} việc khác' : '';
  return 'Sót: ${nkProcMissLabel(miss.first, steps)}$more';
}

/// Số thứ tự (từ 1) của bước hiện tại của lô trong quy trình; 0 = không rõ.
int nkProcStepNo(NkLot l, List<NkStep> steps) {
  final id = l.proc.currentStep;
  if (id == null) return 0;
  return steps.indexWhere((s) => s.id == id) + 1;
}

/// Lô đang ở bước [stepId].
List<NkLot> nkProcLotsAt(List<NkLot> running, String stepId) => [
  for (final l in running)
    if (l.proc.currentStep == stepId) l,
];

/// Số tổng đầu màn Quy trình.
class NkProcSummary {
  const NkProcSummary({
    required this.steps,
    required this.days,
    required this.running,
    required this.missingLots,
    required this.done,
    required this.total,
  });

  factory NkProcSummary.of(List<NkStep> steps, List<NkLot> running) =>
      NkProcSummary(
        steps: steps.length,
        days: steps.fold(0, (a, s) => a + s.days),
        running: running.length,
        missingLots: running.where(nkProcHasMissing).length,
        done: running.fold(0, (a, l) => a + l.proc.done),
        total: running.fold(0, (a, l) => a + l.proc.total),
      );

  final int steps;
  final int days;
  final int running;
  final int missingLots;
  final int done;
  final int total;
}

/// Sắp xếp bảng "Tiến độ từng lô" — nhãn đúng tên cột web (`proc.col.*`).
/// Không chọn: lô còn sót việc lên đầu, rồi theo ETA (artifact nk-process).
enum NkProcSort {
  lot('Lô'),
  step('Đang ở bước'),
  done('Việc đã xong'),
  eta('ETA');

  const NkProcSort(this.label);

  final String label;
}

/// Bộ lọc của bảng tiến độ.
typedef NkProcFilter = ({
  String? stepId,
  String? supplierId,
  bool missingOnly,
  NkProcSort? sort,
});

const NkProcFilter nkNoProcFilter = (
  stepId: null,
  supplierId: null,
  missingOnly: false,
  sort: null,
);

/// Nhà cung cấp có trong các lô đang chạy (id → tên), theo tên.
Map<String, String> nkProcSuppliers(List<NkLot> running) {
  final out = <String, String>{
    for (final l in running) ?l.supplierId: l.supplierName ?? '',
  };
  final keys = out.keys.toList()..sort((a, b) => out[a]!.compareTo(out[b]!));
  return {for (final k in keys) k: out[k]!};
}

int _byEta(NkLot a, NkLot b) => (a.eta ?? '9999').compareTo(b.eta ?? '9999');

/// Lọc + sắp xếp các lô đang chạy.
List<NkLot> nkProcShown(
  List<NkLot> running,
  List<NkStep> steps,
  NkProcFilter f,
) {
  final rows = [
    for (final l in running)
      if ((f.stepId == null || l.proc.currentStep == f.stepId) &&
          (f.supplierId == null || l.supplierId == f.supplierId) &&
          (!f.missingOnly || nkProcHasMissing(l)))
        l,
  ];
  int stepOf(NkLot l) {
    final n = nkProcStepNo(l, steps);
    return n == 0 ? 1 << 20 : n;
  }

  int then(int c, NkLot a, NkLot b) {
    if (c != 0) return c;
    final e = _byEta(a, b);
    return e != 0 ? e : a.code.compareTo(b.code);
  }

  rows.sort(
    (a, b) => switch (f.sort) {
      NkProcSort.lot => a.code.compareTo(b.code),
      NkProcSort.step => then(stepOf(a).compareTo(stepOf(b)), a, b),
      NkProcSort.done => then(a.proc.done.compareTo(b.proc.done), a, b),
      NkProcSort.eta => then(0, a, b),
      null => then(
        (nkProcHasMissing(a) ? 0 : 1).compareTo(nkProcHasMissing(b) ? 0 : 1),
        a,
        b,
      ),
    },
  );
  return rows;
}

// ---------------------------------------------------------------- sửa

/// Một bước đang sửa (nk-step-edit): 6 ô như web `ProcessDialog`.
class NkStepDraft {
  const NkStepDraft({
    required this.id,
    this.stage = NkStage.ordered,
    this.name = '',
    this.who = '',
    this.days = 0,
    this.desc = '',
    this.docs = const [],
  });

  factory NkStepDraft.of(NkStep s) => NkStepDraft(
    id: s.id,
    stage: s.stage,
    name: s.name,
    who: s.who,
    days: s.days,
    desc: s.desc,
    docs: [...s.docs],
  );

  /// Bước mới như web: chặng "Đã đặt hàng", tên "Bước mới", 1 ngày.
  factory NkStepDraft.added(String id) =>
      NkStepDraft(id: id, name: 'Bước mới', days: 1);

  final String id;
  final NkStage stage;
  final String name;
  final String who;
  final int days;
  final String desc;
  final List<String> docs;

  NkStepDraft copyWith({
    NkStage? stage,
    String? name,
    String? who,
    int? days,
    String? desc,
    List<String>? docs,
  }) => NkStepDraft(
    id: id,
    stage: stage ?? this.stage,
    name: name ?? this.name,
    who: who ?? this.who,
    days: days ?? this.days,
    desc: desc ?? this.desc,
    docs: docs ?? this.docs,
  );

  /// Việc đã bỏ khoảng trắng, bỏ dòng trống (web lọc như vậy khi lưu).
  List<String> get cleanDocs => [
    for (final d in docs)
      if (d.trim().isNotEmpty) d.trim(),
  ];

  /// Một dòng của bước trong danh sách Sửa quy trình: "Đặt hàng · Admin ·
  /// 3 ngày · 3 việc".
  String get summary => [
    stage.short,
    if (who.trim().isNotEmpty) who.trim(),
    '$days ngày',
    '${cleanDocs.length} việc',
  ].join(' · ');

  /// Thân một bước của `PUT /nk/settings` (tên khoá `NkSettingsRequest`).
  Map<String, Object?> toJson() => {
    'id': id,
    'stage': stage.key,
    'name': name.trim(),
    'who': who.trim(),
    'days': days,
    'desc': desc.trim(),
    'docs': cleanDocs,
  };
}

/// Bản nháp cả quy trình (nk-process-edit).
class NkProcessDraft {
  const NkProcessDraft({required this.vat, required this.steps});

  factory NkProcessDraft.of(List<NkStep> steps, {required bool vat}) =>
      NkProcessDraft(
        vat: vat,
        steps: [for (final s in steps) NkStepDraft.of(s)],
      );

  final bool vat;
  final List<NkStepDraft> steps;

  int get days => steps.fold(0, (a, s) => a + s.days);

  bool get canAdd => steps.length < NkProcessLimits.steps;

  NkProcessDraft copyWith({bool? vat, List<NkStepDraft>? steps}) =>
      NkProcessDraft(vat: vat ?? this.vat, steps: steps ?? this.steps);

  NkProcessDraft replaced(int i, NkStepDraft s) =>
      copyWith(steps: [...steps]..[i] = s);

  /// Đổi chỗ bước [i] lên (`by` = -1) / xuống (`by` = 1); ngoài biên giữ nguyên.
  NkProcessDraft moved(int i, int by) {
    final j = i + by;
    if (i < 0 || i >= steps.length || j < 0 || j >= steps.length) return this;
    final n = [...steps];
    final x = n.removeAt(i);
    n.insert(j, x);
    return copyWith(steps: n);
  }

  NkProcessDraft removed(int i) => copyWith(steps: [...steps]..removeAt(i));

  /// Thêm bước mới ở cuối (web "Thêm bước"); đã đủ 30 bước → giữ nguyên.
  NkProcessDraft added(DateTime now) {
    if (!canAdd) return this;
    final taken = {for (final s in steps) s.id};
    var id = 's${now.millisecondsSinceEpoch.toRadixString(36)}';
    for (var n = 2; taken.contains(id); n++) {
      id = 's${now.millisecondsSinceEpoch.toRadixString(36)}$n';
    }
    return copyWith(steps: [...steps, NkStepDraft.added(id)]);
  }

  /// Kiểm như API trước khi gửi; khoá lỗi đúng khoá 422 của API
  /// (`process`, `process.N.name|days|docs`).
  Map<String, String> validate() => {
    if (steps.isEmpty) 'process': 'Quy trình cần ít nhất một bước.',
    if (steps.length > NkProcessLimits.steps)
      'process': 'Tối đa ${NkProcessLimits.steps} bước.',
    for (final (i, s) in steps.indexed) ...{
      if (s.name.trim().isEmpty) 'process.$i.name': 'Mỗi bước cần có tên.',
      if (s.days > NkProcessLimits.days)
        'process.$i.days': 'Tối đa ${NkProcessLimits.days} ngày.',
      if (s.cleanDocs.length > NkProcessLimits.docs)
        'process.$i.docs': 'Tối đa ${NkProcessLimits.docs} giấy tờ mỗi bước.',
    },
  };

  /// Thân `PUT /nk/settings`: đúng hai khoá web gửi (`vat_into_cost`,
  /// `process`) — các cài đặt khác của công ty máy chủ giữ nguyên.
  Map<String, Object?> body() => {
    'vat_into_cost': vat,
    'process': [for (final s in steps) s.toJson()],
  };

  /// "Về quy trình mẫu": `process: null` (API bỏ quy trình riêng).
  Map<String, Object?> resetBody() => {'vat_into_cost': vat, 'process': null};
}

/// Lỗi (422 hoặc kiểm tại chỗ) của bước [i]: khoá `process.i.*` → ô (`name`,
/// `who`, `stage`, `days`, `desc`, `docs`; `docs.M` gộp vào `docs`).
Map<String, String> nkStepErrors(Map<String, String> errors, int i) {
  final prefix = 'process.$i.';
  final out = <String, String>{};
  for (final e in errors.entries) {
    if (!e.key.startsWith(prefix)) continue;
    final field = e.key.substring(prefix.length).split('.').first;
    out.putIfAbsent(field, () => e.value);
  }
  return out;
}
