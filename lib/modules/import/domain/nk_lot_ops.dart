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

/// Một cây còn mở trong màn Nhập kho (Bản Chính đợt 5, artifact A5-5): đã
/// xác nhận hay chưa; model / serial thực tế sửa được (mặc định = list).
@immutable
class NkReceivePick {
  const NkReceivePick({
    required this.on,
    required this.model,
    required this.serial,
  });

  /// Đã xác nhận cây này có trong container.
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

/// Cây còn mở để nhận: chưa nhận (chờ về, lô cũ còn báo thiếu) — web `open`.
List<KhoLotItem> nkReceiveOpen(KhoLot lot) => [
  for (final i in lot.items)
    if (i.status != KhoLotItemStatus.received) i,
];

/// Mặc định: chưa cây nào được xác nhận, model / serial = list.
Map<String, NkReceivePick> nkReceiveDefaults(KhoLot lot) => {
  for (final i in nkReceiveOpen(lot))
    i.iid: NkReceivePick(on: false, model: i.model, serial: i.serial),
};

/// Serial (viết hoa, đã cắt khoảng trắng) xuất hiện ở hơn một cây còn mở.
Set<String> nkReceiveDups(Map<String, NkReceivePick> picked) {
  final seen = <String, int>{};
  for (final p in picked.values) {
    final k = p.serial.trim().toUpperCase();
    if (k.isNotEmpty) seen[k] = (seen[k] ?? 0) + 1;
  }
  return {
    for (final e in seen.entries)
      if (e.value > 1) e.key,
  };
}

/// Lý do cây chưa xác nhận được: thiếu model, thiếu serial, trùng serial.
String? nkReceiveProblem(NkReceivePick p, Set<String> dups) {
  final serial = p.serial.trim();
  if (p.model.trim().isEmpty) return 'Thiếu model';
  if (serial.isEmpty) return 'Thiếu serial';
  if (dups.contains(serial.toUpperCase())) return 'Trùng $serial';
  return null;
}

/// Lọc cây theo ô tìm (model / serial của list và ô đã sửa, bỏ dấu) và "Chưa
/// xác nhận" (bỏ cây đã xác nhận) — web NK-08.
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

/// Thân `POST /kho/lots/{id}/receive` (web `LotReceivePage`): nhập đủ cả lô.
/// Có sửa model / serial thì gửi đủ mọi cây còn mở (API đòi đủ dòng); không
/// sửa thì bỏ `items` → API nhận mọi cây còn mở và hàng mới của lô.
Map<String, Object?> nkReceiveBody({
  required KhoLot lot,
  required Map<String, NkReceivePick> picked,
  required String date,
  String? warehouseId,
}) {
  final open = nkReceiveOpen(lot);
  NkReceivePick of(KhoLotItem i) =>
      picked[i.iid] ??
      NkReceivePick(on: true, model: i.model, serial: i.serial);
  final edited = open.any(
    (i) => of(i).model.trim() != i.model || of(i).serial.trim() != i.serial,
  );
  return {
    'date': date,
    'warehouse_id': warehouseId,
    if (edited)
      'items': [
        for (final i in open)
          {
            'iid': i.iid,
            'model': of(i).model.trim(),
            'serial': of(i).serial.trim(),
          },
      ],
  };
}

/// Nhãn nút đáy (artifact A5-5): còn cây chưa xác nhận thì nói số còn lại.
String nkReceiveLabel({required int left, required int count}) => left > 0
    ? 'Còn $left ${Vocab.unit} chưa xác nhận'
    : count > 0
    ? 'Nhập kho $count ${Vocab.unit}'
    : 'Nhập kho';

/// Gửi được: có ngày (không sau hôm nay), mọi cây mở đã xác nhận và không
/// còn lỗi, lô có gì để nhận.
bool nkReceiveReady({
  required KhoLot lot,
  required Map<String, NkReceivePick> picked,
  required String date,
  required String today,
}) {
  if (date.isEmpty || date.compareTo(today) > 0) return false;
  final open = nkReceiveOpen(lot);
  final newsLeft = !lot.arrived && lot.news.any((n) => n.receivedQty < n.qty);
  if (open.isEmpty && !newsLeft) return false;
  final dups = nkReceiveDups(picked);
  return open.every((i) {
    final p = picked[i.iid];
    return p != null && p.on && nkReceiveProblem(p, dups) == null;
  });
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

/// Một điều kiện chốt (`conditions[]` của xem trước): còn nợ NCC, khoản chưa
/// trả, khoản ngoại tệ chưa ghi ₫.
@immutable
class NkCloseCond {
  const NkCloseCond({required this.key, required this.ok, required this.text});

  factory NkCloseCond.fromJson(Map<String, dynamic> j) => NkCloseCond(
    key: j.strOr('key', ''),
    ok: j.flag('ok'),
    text: j.strOr('text', ''),
  );

  final String key;
  final bool ok;
  final String text;
}

/// Một đơn đã bán đổi lãi khi chốt (`orders[]` của xem trước).
@immutable
class NkCloseOrder {
  const NkCloseOrder({
    required this.id,
    required this.code,
    this.customerName,
    this.profitBefore,
    this.profitAfter,
    this.lockedMonths = const [],
  });

  factory NkCloseOrder.fromJson(Map<String, dynamic> j) => NkCloseOrder(
    id: j.strOr('id', ''),
    code: j.strOr('code', ''),
    customerName: j.str('customer_name'),
    profitBefore: j['profit_before'] is num
        ? (j['profit_before'] as num).round()
        : null,
    profitAfter: j['profit_after'] is num
        ? (j['profit_after'] as num).round()
        : null,
    lockedMonths: j.strList('locked_months'),
  );

  final String id;
  final String code;
  final String? customerName;
  final int? profitBefore;
  final int? profitAfter;

  /// Tháng lương đã khoá: lãi của đơn giữ nguyên.
  final List<String> lockedMonths;

  int? get diff => profitBefore == null || profitAfter == null
      ? null
      : profitAfter! - profitBefore!;
}

/// Xem trước chốt giá vốn (`GET /kho/lots/{id}/close-preview`, Bản Chính đợt
/// 5): tỉ lệ đang dùng, lệch %, cần xác nhận khi lệch ≥ 5%, điều kiện, tổng
/// giá vốn trước / sau, đơn đổi lãi.
@immutable
class NkClosePreview {
  const NkClosePreview({
    required this.rate,
    this.suggestedRate,
    this.baseRate,
    this.changePct,
    this.needsConfirm = false,
    this.conditions = const [],
    this.costVnd,
    this.totalBefore = 0,
    this.totalAfter = 0,
    this.orders = const [],
  });

  factory NkClosePreview.fromJson(Map<String, dynamic> j) => NkClosePreview(
    rate: j.dbl('rate') ?? 0,
    suggestedRate: j.dbl('suggested_rate'),
    baseRate: j.dbl('base_rate'),
    changePct: j.dbl('rate_change_pct'),
    needsConfirm: j.flag('needs_confirm'),
    conditions: j.mapList('conditions').map(NkCloseCond.fromJson).toList(),
    costVnd: j['cost_vnd'] is num ? (j['cost_vnd'] as num).round() : null,
    totalBefore: j.intOr('total_before'),
    totalAfter: j.intOr('total_after'),
    orders: j.mapList('orders').map(NkCloseOrder.fromJson).toList(),
  );

  final double rate;
  final double? suggestedRate;

  /// Tỉ lệ đang dùng: đã chốt trước (chốt lại) hoặc tạm của lô.
  final double? baseRate;
  final double? changePct;
  final bool needsConfirm;
  final List<NkCloseCond> conditions;
  final int? costVnd;
  final int totalBefore;
  final int totalAfter;
  final List<NkCloseOrder> orders;

  List<NkCloseCond> get missing => [
    for (final c in conditions)
      if (!c.ok) c,
  ];
}

/// Lý do mở chốt (API `KhoLots::RECLOSE_REASONS`, web `reclose.pick.*`).
const nkReopenReasons = <String, String>{
  'cost': 'Khoản chi của lô đổi',
  'deposit': 'Hoàn cược vỏ container thiếu',
  'bill': 'Bảng kê đại lý đổi',
  'split': 'Khoản chia nhiều lô đổi',
  'receive': 'Sửa hàng đã nhập kho',
  'regroup': 'Xếp lại nhóm khoản chi',
  'manual': 'Lý do khác',
};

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
