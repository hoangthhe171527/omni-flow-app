import 'package:flutter/foundation.dart';
import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/decimal_input.dart';
import '../../../core/utils/fx_money.dart';

import '../../../core/utils/json.dart';
import '../../../core/utils/text_search.dart';
import '../../inventory/inventory_domain.dart';

/// Phép tính + nhãn của các thao tác trên lô ở app Nhập khẩu (NK-3, artifact
/// nk-receive · nk-close · nk-print · nk-pre-edit · nk-presale ·
/// nk-lot-files, duyệt 07/12/2026). Hàm thuần, theo web
/// `omni-flow/src/modules/kho` (`lot-page.tsx` ReceiveDialog / CloseDialog,
/// `lot-money.ts`, `lot-nk-panels.tsx`, `lot-files.tsx`).

// ---------------------------------------------------------------- nhận hàng

/// Một cây chưa nhận trong màn Nhập kho: tích = nhận, bỏ tích = báo thiếu;
/// model / serial thực tế sửa được (mặc định = list).
@immutable
class NkReceivePick {
  const NkReceivePick({
    required this.on,
    required this.model,
    required this.serial,
  });

  final bool on;
  final String model;
  final String serial;

  NkReceivePick copyWith({bool? on, String? model, String? serial}) =>
      NkReceivePick(
        on: on ?? this.on,
        model: model ?? this.model,
        serial: serial ?? this.serial,
      );
}

/// Một cây thừa ngoài list (web `ExtraRow`): model + giá ¥ thoả thuận ≥ 1 là
/// bắt buộc (API `extras.*.model|yen`).
@immutable
class NkReceiveExtra {
  const NkReceiveExtra({
    this.kindId = '',
    this.brand = '',
    this.model = '',
    this.serial = '',
    this.yen,
    this.note = '',
  });

  final String kindId;
  final String brand;
  final String model;
  final String serial;
  final int? yen;
  final String note;

  bool get modelMissing => model.trim().isEmpty;
  bool get yenMissing => (yen ?? 0) < 1;
  bool get bad => modelMissing || yenMissing;

  String get name =>
      [brand.trim(), model.trim()].where((s) => s.isNotEmpty).join(' ');

  NkReceiveExtra copyWith({
    String? kindId,
    String? brand,
    String? model,
    String? serial,
    int? Function()? yen,
    String? note,
  }) => NkReceiveExtra(
    kindId: kindId ?? this.kindId,
    brand: brand ?? this.brand,
    model: model ?? this.model,
    serial: serial ?? this.serial,
    yen: yen == null ? this.yen : yen(),
    note: note ?? this.note,
  );

  Map<String, Object?> toJson(String fallbackKind) => {
    'kind_id': kindId.isEmpty ? fallbackKind : kindId,
    'brand': brand.trim().isEmpty ? null : brand.trim(),
    'model': model.trim(),
    'serial': serial.trim().isEmpty ? null : serial.trim(),
    // Đa ngành Đợt 4: chỉ khoá chung `fx` (số đơn vị nhỏ).
    'fx': yen ?? 0,
    'note': note.trim().isEmpty ? null : note.trim(),
  };
}

/// "Giá yên thoả thuận" của cây thừa (đa ngành Đợt 4): JPY giữ chữ cũ, mã
/// khác "Giá USD thoả thuận".
String nkAgreedPriceLabel(String? currency) => FxMoney.isLegacy(currency)
    ? 'Giá yên thoả thuận'
    : 'Giá $currency thoả thuận';

/// Như [nkAgreedPriceLabel], viết thường đầu câu: "giá yên thoả thuận".
String nkAgreedPrice(String? currency) => FxMoney.isLegacy(currency)
    ? 'giá yên thoả thuận'
    : 'giá $currency thoả thuận';

/// Cây còn mở để nhận: chưa nhận (chờ về, báo thiếu) — web `open`.
List<KhoLotItem> nkReceiveOpen(KhoLot lot) => [
  for (final i in lot.items)
    if (i.status != KhoLotItemStatus.received) i,
];

/// Mặc định: mọi cây mở đều tích, model / serial = list.
Map<String, NkReceivePick> nkReceiveDefaults(KhoLot lot) => {
  for (final i in nkReceiveOpen(lot))
    i.iid: NkReceivePick(on: true, model: i.model, serial: i.serial),
};

/// Lọc cây theo ô tìm (model / serial của list và ô đã sửa, bỏ dấu) và "Chỉ
/// hiện cây chưa xác nhận" (bỏ cây đang tích) — web NK-08.
List<KhoLotItem> nkReceiveShown(
  List<KhoLotItem> open,
  Map<String, NkReceivePick> picked, {
  String q = '',
  bool onlyOpen = false,
}) {
  final term = foldDiacritics(q.trim().toLowerCase());
  return [
    for (final i in open)
      if (!(onlyOpen && (picked[i.iid]?.on ?? false)) &&
          (term.isEmpty ||
              [
                i.brand,
                i.model,
                i.serial,
                picked[i.iid]?.model,
                picked[i.iid]?.serial,
              ].any(
                (x) => foldDiacritics((x ?? '').toLowerCase()).contains(term),
              )))
        i,
  ];
}

/// Thân `POST /kho/lots/{id}/receive` (web `ReceiveDialog.submit`): chỉ cây
/// tích; `model` khi khác list (null = giữ), `serial` chỉ khi khác list; cây
/// thừa khi có. Không gửi `news` → API nhận đủ hàng mới của lô.
Map<String, Object?> nkReceiveBody({
  required KhoLot lot,
  required Map<String, NkReceivePick> picked,
  required String date,
  String? warehouseId,
  List<NkReceiveExtra> extras = const [],
  String fallbackKind = '',
}) {
  final chosen = [
    for (final i in nkReceiveOpen(lot))
      if (picked[i.iid]?.on ?? false) i,
  ];
  return {
    'date': date,
    'warehouse_id': warehouseId,
    'items': [
      for (final i in chosen)
        {
          'iid': i.iid,
          'model': picked[i.iid]!.model != i.model
              ? picked[i.iid]!.model
              : null,
          if (picked[i.iid]!.serial != i.serial)
            'serial': picked[i.iid]!.serial,
        },
    ],
    if (extras.isNotEmpty)
      'extras': [for (final x in extras) x.toJson(fallbackKind)],
  };
}

/// Nhãn nút Nhập kho (web `lots.recv.save` / `saveMissing`): đếm cây tích +
/// cây thừa; còn cây bỏ tích ở lần nhận đầu thì "· báo thiếu N".
String nkReceiveLabel({
  required int count,
  required int missing,
  required bool supplementary,
}) => missing > 0 && !supplementary
    ? 'Nhập kho $count ${Vocab.unit} · báo thiếu $missing'
    : 'Nhập kho $count ${Vocab.unit}';

/// Gửi được: có ngày (không sau hôm nay) và có gì để nhận — lần đầu nhận
/// được cả khi chỉ có hàng mới (web: `chosen + extras > 0 || (!received &&
/// news)`).
bool nkReceiveReady({
  required KhoLot lot,
  required String date,
  required String today,
  required int chosen,
  required int extras,
}) {
  if (date.isEmpty || date.compareTo(today) > 0) return false;
  if (chosen + extras > 0) return true;
  return !lot.arrived && lot.news.isNotEmpty;
}

/// Nhận trước ngày xuất cảng: bất thường (gõ nhầm năm / tháng) — chỉ hỏi lại.
bool nkReceiveBeforeEtd(KhoLot lot, String date) {
  final etd = lot.etd;
  if (etd == null || etd.length < 10 || date.isEmpty) return false;
  return date.compareTo(etd.substring(0, 10)) < 0;
}

/// Ngày [ymd] thuộc tháng đã khoá sổ ([lockedThrough] `YYYY-MM`).
bool nkInLockedMonth(String ymd, String? lockedThrough) =>
    lockedThrough != null &&
    ymd.length >= 7 &&
    ymd.substring(0, 7).compareTo(lockedThrough) <= 0;

/// Câu khoá sổ như API (`kho.period_locked`): "Sổ đã khóa đến hết tháng
/// 10/2026. …".
String nkLockedText(String lockedThrough) {
  final p = lockedThrough.split('-');
  final month = p.length == 2 ? '${p[1]}/${p[0]}' : lockedThrough;
  return 'Sổ đã khóa đến hết tháng $month. Nhờ admin mở khóa ở Tài chính › '
      'Khóa sổ nếu cần sửa.';
}

/// Kết quả `POST …/receive`: lô mới, mã phiếu nhận, serial bị bỏ qua vì đã
/// có trong kho.
typedef NkReceiveResult = ({KhoLot lot, String? docCode, List<String> skipped});

// ---------------------------------------------------------------- chốt giá vốn

/// ¥ hàng đã nhận (web `receivedYen`): API gửi `totals.received_yen`; bản cũ
/// thì cộng cây đã nhận + hàng mới đã nhận.
double nkReceivedYen(KhoLot l) {
  if (l.totals.receivedYen case final y?) return y;
  var sum = 0.0;
  for (final i in l.items) {
    if (i.status == KhoLotItemStatus.received) sum += i.yen ?? 0;
  }
  for (final n in l.news) {
    sum += n.receivedQty * (n.yen ?? 0);
  }
  return sum;
}

/// Phép tính của hộp Chốt giá vốn (web `CloseDialog` + `closingTotal`, cùng
/// công thức API `LotCosting::closingCosts`).
@immutable
class NkCloseCalc {
  const NkCloseCalc({
    required this.recYen,
    required this.basis,
    required this.perUnit,
    required this.applied,
    required this.provisional,
    required this.next,
    required this.suggested,
  });

  /// ¥ hàng đã nhận.
  final double recYen;

  /// Chi phí vào giá vốn (₫) và phần chia đều theo cây.
  final double basis;
  final double perUnit;

  /// Tỉ lệ tạm đang áp.
  final double applied;

  /// Giá vốn tạm đang ghi = round(¥ nhận × tạm) + chia đều.
  final int provisional;

  /// Giá vốn sẽ ghi khi chốt ở tỉ lệ đang nhập.
  final int next;

  /// Tỉ lệ gợi ý của lô (`totals.suggested_rate`).
  final double? suggested;

  /// Chênh ghi sổ hôm nay.
  int get diff => next - provisional;
}

/// Đa ngành Đợt 4: số ngoại tệ là đơn vị nhỏ của lô, tỉ lệ ₫ / đơn vị lớn —
/// ₫ = round(fx × tỉ lệ ÷ 10^exponent) như API `LotCosting` (`$exponent`);
/// lô JPY (exponent 0) đúng biểu thức cũ.
NkCloseCalc nkCloseCalc(KhoLot l, double rate) {
  final exp = l.fxExponent;
  final recYen = nkReceivedYen(l);
  final perUnit = l.totals.perUnitVnd ?? 0;
  final basis = l.totals.costBasisVnd ?? 0;
  final applied = l.appliedRate ?? l.rate ?? 0;
  final received = [
    for (final i in l.items)
      if (i.status == KhoLotItemStatus.received) i,
  ];
  final news = [
    for (final n in l.news)
      if (n.receivedQty > 0) n,
  ];
  final count =
      received.length + news.fold<int>(0, (s, n) => s + n.receivedQty);
  final share = count > 0 ? perUnit / count : 0.0;
  final newsCost = news.fold<int>(
    0,
    (s, n) =>
        s +
        n.receivedQty * (FxMoney.vndRaw(n.yen ?? 0, rate, exp) + share).round(),
  );
  final int next;
  // Thiếu cả cây lẫn hàng mới (chỉ có tổng): tính theo tỉ lệ, không ra 0 →
  // "chênh" âm bằng cả lô.
  if (recYen <= 0 || (received.isEmpty && news.isNotEmpty)) {
    next = newsCost;
  } else {
    final byYen = basis - perUnit;
    final atClose = byYen > 0
        ? (FxMoney.perMajor(byYen, recYen, exponent: exp) * 100).round() / 100
        : null;
    next = atClose != null && (atClose - rate).abs() < 0.005
        ? basis.round()
        : FxMoney.vndRaw(recYen, rate, exp).round() + perUnit.round();
  }
  return NkCloseCalc(
    recYen: recYen,
    basis: basis,
    perUnit: perUnit,
    applied: applied,
    provisional: FxMoney.vndRaw(recYen, applied, exp).round() + perUnit.round(),
    next: next,
    suggested: l.totals.suggestedRate,
  );
}

/// Tỉ lệ điền sẵn của hộp chốt: gợi ý → tạm đang áp → tỉ lệ lô.
double? nkCloseDefaultRate(KhoLot l) =>
    l.totals.suggestedRate ?? l.appliedRate ?? l.rate;

/// Lý do chặn chốt (API `KhoLots::close` blockers): còn nợ NCC, khoản chưa
/// trả, khoản ¥ đã trả chưa ghi ₫. Rỗng = chốt được.
bool nkCloseBlocked(KhoLot l) =>
    (l.totals.dueYen ?? 0) > 0 ||
    l.totals.plannedCosts > 0 ||
    l.totals.yenWithoutVnd > 0;

/// Đọc tỉ lệ người dùng gõ → số; sai → null (luật chung [parseDecimalInput]).
double? nkParseRate(String raw) => parseDecimalInput(raw);

// ---------------------------------------------------------------- đặt trước

/// Một dòng chờ của đơn (`pending_lines[]`) — chỉ phần màn Sửa đặt trước cần.
typedef NkPendingLine = ({
  String lineId,
  String kind,
  String? lotId,
  String? iid,
});

/// Đơn của một cây đặt trước (`GET /orders/{id}`, rút gọn): mã, khách, sale,
/// trạng thái, dòng chờ.
@immutable
class NkPreOrder {
  const NkPreOrder({
    required this.id,
    required this.code,
    this.customerName = '',
    this.ownerName,
    this.status = '',
    this.lines = const [],
  });

  factory NkPreOrder.fromJson(Map<String, dynamic> o) => NkPreOrder(
    id: o.strOr('id', ''),
    code: o.str('code') ?? o.strOr('id', ''),
    customerName: o.strOr('customer_name', ''),
    ownerName: o.str('owner_name'),
    status: o.strOr('status', ''),
    lines: [
      for (final l in o.mapList('pending_lines'))
        if (l.str('line_id') case final id?)
          (
            lineId: id,
            kind: l.strOr('kind', ''),
            lotId: l.str('lot_id'),
            iid: l.str('iid'),
          ),
    ],
  );

  final String id;
  final String code;
  final String customerName;
  final String? ownerName;
  final String status;
  final List<NkPendingLine> lines;

  bool get cancelled => status == 'cancelled';

  /// Dòng chờ của đúng cây [iid] trong lô [lotId] (web `pendingLines.find`).
  NkPendingLine? lineOf(String lotId, String iid) => lines
      .where((l) => l.kind == 'lot' && l.lotId == lotId && l.iid == iid)
      .firstOrNull;
}

/// Giá vốn tạm ước của một cây (web `estimateCost`): ¥ × tỉ lệ đang dùng +
/// phần chia đều.
int? nkEstimateCost(KhoLot l, double? yen) {
  final r = l.rateInUse;
  if (yen == null || r == null) return null;
  return (FxMoney.vndRaw(yen, r, l.fxExponent) + (l.totals.perUnitShare ?? 0))
      .round();
}

// ---------------------------------------------------------------- mở bán trước

/// Bật / tắt một sale ở mức "Admin và sale" (web `togglePresaleSale`): rỗng =
/// mọi sale; tích hết lại = rỗng; bỏ người cuối bị chặn ở màn.
List<String> nkTogglePresaleSale(
  List<String> picked,
  List<String> all,
  String id,
  bool on,
) {
  final current = picked.isEmpty ? [...all] : [...picked];
  final next = on
      ? [...current.where((x) => x != id), id]
      : current.where((x) => x != id).toList();
  final everyone = all.every(next.contains);
  return everyone
      ? const []
      : [
          for (final x in all)
            if (next.contains(x)) x,
        ];
}

/// Sale đang được tích (rỗng = mọi sale).
bool nkPresaleChecked(List<String> picked, String id) =>
    picked.isEmpty || picked.contains(id);

// ---------------------------------------------------------------- tệp của lô

/// Nhãn loại tệp của lô như web `lotFiles.types` (Contract, Invoice, Packing
/// List, Bill of Lading, Khác).
String nkLotFileTypeLabel(KhoLotFileType? t) => switch (t) {
  KhoLotFileType.contract => 'Contract',
  KhoLotFileType.invoice => 'Invoice',
  KhoLotFileType.packingList => 'Packing List',
  KhoLotFileType.billOfLading => 'Bill of Lading',
  _ => 'Khác',
};

/// Trần tệp của một lô (API `files` max:20) và cỡ một tệp (`POST /kho/files`).
const nkLotFileMax = 20;

// ---------------------------------------------------------------- bản in

/// Bản in của lô (web `LotPrintDialog`): Biên bản kiểm đếm (cột Kết quả + chỗ
/// ký) hoặc Danh sách gốc (packing list lúc đặt).
enum NkPrintMode { count, list }

/// Kết quả một cây trên biên bản: Đã nhận / Báo thiếu (+ "Khác list: model
/// serial" khi nhận khác list).
String nkPrintResult(KhoLotItem i) => [
  i.status == KhoLotItemStatus.received ? 'Đã nhận' : 'Báo thiếu',
  if (i.differs)
    'Khác list: ${[i.actualModel ?? i.model, i.actualSerial ?? i.serial].where((x) => x.isNotEmpty).join(' ')}',
].join(' · ');

/// "Nhận 25 / 26 cây · báo thiếu 1" (web `lotNk.printSum`).
String nkPrintSum(KhoLot l) {
  final got = l.items
      .where((i) => i.status == KhoLotItemStatus.received)
      .length;
  final missing = l.items
      .where((i) => i.status == KhoLotItemStatus.missing)
      .length;
  return 'Nhận $got / ${l.items.length} ${Vocab.unit} · báo thiếu $missing';
}

/// Bảng ô của bản in (dòng đầu là tiêu đề) — dùng cho Excel; cột như web.
List<List<Object?>> nkPrintTable(
  KhoLot l,
  NkPrintMode mode,
  String Function(String kindId) kindName,
) => [
  [
    'STT',
    'Loại hàng',
    'Hãng',
    'Model',
    'Serial',
    'Màu sắc',
    if (mode == NkPrintMode.count) 'Kết quả',
  ],
  for (final (n, i) in l.items.indexed)
    [
      n + 1,
      kindName(i.kindId),
      i.brand,
      i.model,
      i.serial,
      i.color ?? '',
      if (mode == NkPrintMode.count) nkPrintResult(i),
    ],
];

/// Tiêu đề bản in (web `lotNk.printCountTitle` / `printListTitle`).
String nkPrintTitle(KhoLot l, NkPrintMode mode) => mode == NkPrintMode.count
    ? 'Biên bản kiểm đếm · lô ${l.code}'
    : 'Danh sách gốc · lô ${l.code}';

/// Dòng phụ "NCC · invoice … · nhận ngày dd/mm/yyyy" (web `lotNk.printMeta`).
String nkPrintMeta(KhoLot l, String Function(String? ymd) date) =>
    '${l.supplierName ?? ''} · invoice ${(l.invoice ?? '').isEmpty ? '—' : l.invoice} · '
    'nhận ngày ${date(l.receivedAt)}';
