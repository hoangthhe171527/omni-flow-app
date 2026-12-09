import 'package:flutter/foundation.dart';
import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/decimal_input.dart';
import '../../../core/utils/fx_money.dart';

import '../../../core/utils/json.dart';
import '../../../core/utils/text_search.dart';
import 'kho_lot_models.dart';

/// Điều kiện giao hàng (web `INCOS` + `kho.json` `lots.form.incoOpt`; API
/// `SaveSupplierRequest` / `SaveLotRequest` nhận đúng 7 mã này).
const khoIncoterms = <String, String>{
  'EXW': 'EXW · nhận tại kho người bán',
  'FCA': 'FCA · giao cho người chuyên chở',
  'FOB': 'FOB · giao lên tàu ở cảng Nhật',
  'CFR': 'CFR · người bán trả cước biển',
  'CIF': 'CIF · người bán trả cước và bảo hiểm',
  'DAP': 'DAP · giao tại nơi đến, chưa thông quan',
  'DDP': 'DDP · giao tại nơi đến, đã nộp thuế',
};

/// Nhãn điều kiện giao theo nguồn gốc lô: [originJp] false (NCC ghi quốc gia
/// khác Nhật…) → bỏ chữ "Nhật" ("FOB · giao lên tàu ở cảng xuất"); true / null
/// → đúng [khoIncoterms] như cũ. Mã lạ → null.
String? khoIncoLabel(String? code, {bool? originJp}) {
  final label = khoIncoterms[code];
  if (label == null || originJp != false) return label;
  return khoNeutralOrigin(label);
}

/// Cụm gắn Nhật → chữ trung tính (API `ImportRules::ORIGIN_NEUTRAL`, PR #294).
const _originNeutral = <String, String>{
  'Đã xuất cảng Nhật': 'Đã xuất cảng',
  'Xuất cảng Nhật': 'Xuất cảng',
  'tại cảng Nhật': 'tại cảng xuất',
  'ở cảng Nhật': 'ở cảng xuất',
  'nội địa Nhật': 'nội địa nước xuất',
};

/// Như PHP `strtr`: cụm dài nhất thắng, chữ đã thay không thay lại.
final _originNeutralRe = RegExp(
  (_originNeutral.keys.toList()..sort((a, b) => b.length - a.length))
      .map(RegExp.escape)
      .join('|'),
);

/// Bỏ chữ "Nhật" khỏi nhãn (API `ImportRules::neutralOrigin`). Chữ không có
/// cụm gắn Nhật giữ nguyên.
String khoNeutralOrigin(String text) =>
    text.replaceAllMapped(_originNeutralRe, (m) => _originNeutral[m[0]]!);

/// Quốc gia NCC coi là Nhật (API `ImportRules::JAPAN_KEYS`, so không dấu,
/// không khoảng trắng, chữ thường).
const _japanKeys = {
  'nhat',
  'nhatban',
  'japan',
  'jp',
  'jpn',
  'nippon',
  'nihon',
  // Chữ Hán "Nhật Bản" viết bằng mã thoát: chỉ để so khớp, không hiện ra (font app không có glyph CJK).
  '\u65E5\u672C',
};

/// Lô / NCC nhập từ Nhật (API `ImportRules::japanOrigin`): quốc gia NCC ghi
/// Nhật; NCC không ghi quốc gia thì theo ngoại tệ (thiếu / JPY = Nhật).
bool khoOriginJp({String? country, String? currency}) {
  final key = foldDiacritics((country ?? '').trim()).replaceAll(' ', '');
  if (key.isNotEmpty) return _japanKeys.contains(key);
  final c = (currency ?? '').trim().toUpperCase();
  return c.isEmpty || c == FxMoney.legacy;
}

/// Loại NCC (web `suppliers.typeName`).
const khoSupplierTypes = <String, String>{
  'import': 'Nhập khẩu',
  'domestic': 'Trong nước',
};

/// "mua bằng yên" / "mua bằng tiền Việt" (web `suppliers.buyYen|buyVnd`).
/// Đa ngành Đợt 4: ngoại tệ khác "mua bằng USD"; `VND` / mã lạ = tiền Việt.
String khoSupplierBuyText(String currency) {
  if (currency == 'JPY') return 'mua bằng yên';
  final c = FxMoney.lotCode(currency);
  return c == null ? 'mua bằng tiền Việt' : 'mua bằng $c';
}

/// Ô chọn "Tiền mua hàng" của NCC (đa ngành Đợt 4): mọi ngoại tệ API nhận
/// (`config/currencies.php`) + `VND`; mã đang lưu mà app chưa biết vẫn có
/// mặt để không bị ghi đè khi lưu.
List<(String, String)> khoSupplierCurrencyOptions([String? current]) => [
  for (final c in FxMoney.supplierCodes) (c, c),
  if (current != null && !FxMoney.supplierCodes.contains(current))
    (current, current),
];

/// "Nhập khẩu · mua bằng yên" (web `typeLine`).
String khoSupplierTypeLine(KhoSupplier s) =>
    '${khoSupplierTypes[s.type] ?? s.type} · ${khoSupplierBuyText(s.currency)}';

/// Tiền hàng ¥ của lô: theo danh sách đặt (`goods_yen`), chưa có thì giá
/// invoice (web `lotYen`). Đa ngành Đợt 4: đơn vị nhỏ của [KhoLot.fxCurrency].
double khoLotYen(KhoLot l) =>
    l.totals.goodsYen ?? l.invoiceYen?.toDouble() ?? 0;

/// Số của một NCC (hoặc mọi NCC) tính từ lô — web `statOf`
/// (`suppliers-page.tsx`). Còn phải trả = tổng phần còn nợ DƯƠNG của từng lô
/// (lô trả dư không bù cho lô còn nợ, như API `costSummary`); trả trước tách
/// riêng.
@immutable
class KhoSupStat {
  const KhoSupStat({
    this.lots = 0,
    this.units = 0,
    this.yen = 0,
    this.due = 0,
    this.prepaid = 0,
    this.transit = 0,
    this.ordered = 0,
    this.yenFx = const {},
    this.dueFx = const {},
    this.prepaidFx = const {},
  });

  factory KhoSupStat.of(Iterable<KhoLot> lots) {
    var n = 0, units = 0, transit = 0, ordered = 0;
    double yen = 0, due = 0, prepaid = 0;
    final yenFx = <String, double>{};
    final dueFx = <String, double>{};
    final prepaidFx = <String, double>{};
    for (final l in lots) {
      n++;
      units += l.totals.units;
      final cur = l.fxCurrency;
      final y = khoLotYen(l);
      yen += y;
      yenFx[cur] = (yenFx[cur] ?? 0.0) + y;
      final d = l.totals.dueYen ?? 0;
      if (d > 0) {
        due += d;
        dueFx[cur] = (dueFx[cur] ?? 0.0) + d;
      }
      if (d < 0) {
        prepaid += -d;
        prepaidFx[cur] = (prepaidFx[cur] ?? 0.0) - d;
      }
      if (l.status == 'in_transit') transit++;
      if (l.status == 'ordered') ordered++;
    }
    return KhoSupStat(
      lots: n,
      units: units,
      yen: yen,
      due: due,
      prepaid: prepaid,
      transit: transit,
      ordered: ordered,
      yenFx: yenFx,
      dueFx: dueFx,
      prepaidFx: prepaidFx,
    );
  }

  final int lots;
  final int units;

  /// Tổng số đơn vị nhỏ của mọi lô — CHỈ để so > 0 (có nợ / có trả trước);
  /// hiện số luôn dùng bản theo mã ([yenFx], [dueFx], [prepaidFx]): không
  /// cộng lẫn hai ngoại tệ (đa ngành Đợt 4). Toàn lô ¥ thì bằng đúng số ¥.
  final double yen;
  final double due;
  final double prepaid;
  final int transit;
  final int ordered;

  /// Tiền hàng / còn phải trả / trả trước theo từng ngoại tệ (mã → đơn vị
  /// nhỏ); [yenFx] có mọi mã của lô, hai map kia chỉ mã có số.
  final Map<String, double> yenFx;
  final Map<String, double> dueFx;
  final Map<String, double> prepaidFx;

  /// "2 đang về · 1 đã chốt đơn" (web `openText`, nối bằng " · "); rỗng khi
  /// không có lô đang mở.
  String get openText => [
    if (transit > 0) '$transit đang về',
    if (ordered > 0) '$ordered đã chốt đơn',
  ].join(' · ');
}

/// Lô theo NCC (`supplier_id`).
Map<String, List<KhoLot>> khoLotsBySupplier(Iterable<KhoLot> lots) {
  final m = <String, List<KhoLot>>{};
  for (final l in lots) {
    final id = l.supplierId;
    if (id == null) continue;
    (m[id] ??= []).add(l);
  }
  return m;
}

/// Lô đã chốt có tỉ lệ (web `SupplierCard` › "Tỉ lệ chốt các lô đã về").
List<KhoLot> khoClosedRateLots(Iterable<KhoLot> lots) => [
  for (final l in lots)
    if (l.closed && l.closedRate != null) l,
];

/// Tên tệp "Xuất Excel" (web `exportRowsToExcel(…, "nha-cung-cap")`).
const khoSuppliersExportFile = 'nha-cung-cap.xlsx';

/// Dòng "Xuất Excel" (web thiết kế part-8 `x-sup`): Mã NCC | Tên | Loại |
/// Quốc gia | Tiền mua | Người liên hệ | Điện thoại | Email | Địa chỉ | Tài
/// khoản nhận tiền (các tài khoản nối " · ") | Ghi chú.
List<Map<String, Object?>> khoSuppliersExportRows(List<KhoSupplier> rows) => [
  for (final s in rows)
    {
      'Mã NCC': s.code,
      'Tên': s.name,
      'Loại': khoSupplierTypes[s.type] ?? s.type,
      'Quốc gia': s.country ?? '',
      'Tiền mua': s.currency,
      'Người liên hệ': s.contact ?? '',
      'Điện thoại': s.phone ?? '',
      'Email': s.email ?? '',
      'Địa chỉ': s.address ?? '',
      'Tài khoản nhận tiền': [
        for (final a in s.accounts)
          [
            a.bank,
            a.no,
            a.owner,
          ].where((x) => x != null && x.isNotEmpty).join(' '),
      ].join(' · '),
      'Ghi chú': s.note ?? '',
    },
];

// ---------------- form Thêm / Sửa (nk-supplier-form) ----------------

/// Trần của API (`SaveSupplierRequest`, `BankAccounts::rules`).
abstract final class KhoSupplierLimits {
  static const name = 160;
  static const code = 20;
  static const country = 60;
  static const iplace = 120;
  static const contact = 120;
  static const phone = 40;
  static const fax = 40;
  static const email = 160;
  static const address = 300;
  static const note = 2000;
  static const accts = 10;
  static const acctNo = 60;
  static const acctOwner = 120;
  static const acctBank = 160;
  static const acctSwift = 20;
}

/// Một tài khoản đang sửa (web `BankAccountRow`).
@immutable
class KhoAcctDraft {
  const KhoAcctDraft({
    this.kind = 'company',
    this.no = '',
    this.owner = '',
    this.bank = '',
    this.swift = '',
  });

  factory KhoAcctDraft.of(KhoSupplierAccount a) => KhoAcctDraft(
    kind: a.kind == 'personal' ? 'personal' : 'company',
    no: a.no,
    owner: a.owner ?? '',
    bank: a.bank ?? '',
    swift: a.swift ?? '',
  );

  /// `company` · `personal`.
  final String kind;
  final String no;
  final String owner;
  final String bank;
  final String swift;
}

/// Quốc gia gợi ý / mặc định của NCC mới: gói `piano` "Nhật Bản" (như cũ),
/// gói khác rỗng.
String get khoSupplierDefaultCountry => Vocab.isPiano ? 'Nhật Bản' : '';

/// Bản nháp form NCC — đủ ô web `SupplierDialog`; [body] dựng thân
/// `POST|PUT /kho/suppliers` như web (ô trống → null, tài khoản thiếu số bị
/// bỏ — web `bankAccountsBody`).
@immutable
class KhoSupplierDraft {
  const KhoSupplierDraft({
    this.code = '',
    this.name = '',
    this.type = 'import',
    this.currency = 'JPY',
    this.country = '',
    this.rate0 = '',
    this.inco0,
    this.iplace0 = '',
    this.contact = '',
    this.phone = '',
    this.fax = '',
    this.email = '',
    this.address = '',
    this.note = '',
    this.accts = const [KhoAcctDraft()],
  });

  /// NCC mới: Nhập khẩu, JPY, một tài khoản công ty trống (web). Quốc gia
  /// theo gói: `piano` "Nhật Bản" (như cũ), gói khác để trống.
  factory KhoSupplierDraft.fresh() =>
      KhoSupplierDraft(country: khoSupplierDefaultCountry);

  factory KhoSupplierDraft.of(KhoSupplier s) => KhoSupplierDraft(
    code: s.code,
    name: s.name,
    type: s.type == 'domestic' ? 'domestic' : 'import',
    // Đa ngành Đợt 4: giữ nguyên mã của NCC (USD, CNY…). Trước đây mọi mã
    // khác VND bị ép thành JPY → sửa NCC USD trên app ghi lặng thành JPY.
    currency: FxMoney.iso(s.currency) ?? 'JPY',
    country: s.country ?? '',
    rate0: s.rate0 == null ? '' : khoRateInput(s.rate0!),
    inco0: khoIncoterms.containsKey(s.inco0) ? s.inco0 : null,
    iplace0: s.iplace0 ?? '',
    contact: s.contact ?? '',
    phone: s.phone ?? '',
    fax: s.fax ?? '',
    email: s.email ?? '',
    address: s.address ?? '',
    note: s.note ?? '',
    accts: s.accounts.isEmpty
        ? const [KhoAcctDraft()]
        : [for (final a in s.accounts) KhoAcctDraft.of(a)],
  );

  final String code;
  final String name;

  /// `import` · `domestic`.
  final String type;

  /// Mã ISO API nhận: ngoại tệ (`JPY`, `USD`, `CNY`…) hoặc `VND`.
  final String currency;
  final String country;

  /// Tỉ lệ tạm tính cho lô mới (đ/¥) như người dùng gõ (`205,5`).
  final String rate0;
  final String? inco0;
  final String iplace0;
  final String contact;
  final String phone;
  final String fax;
  final String email;
  final String address;
  final String note;
  final List<KhoAcctDraft> accts;

  /// Đổi loại → tiền mặc định (web: Nhập khẩu → JPY, Trong nước → VND).
  /// Đa ngành Đợt 4: sang Nhập khẩu mà đang là ngoại tệ (USD…) thì giữ.
  KhoSupplierDraft withType(String t) => copyWith(
    type: t,
    currency: t == 'import' ? (FxMoney.lotCode(currency) ?? 'JPY') : 'VND',
  );

  KhoSupplierDraft copyWith({
    String? code,
    String? name,
    String? type,
    String? currency,
    String? country,
    String? rate0,
    String? Function()? inco0,
    String? iplace0,
    String? contact,
    String? phone,
    String? fax,
    String? email,
    String? address,
    String? note,
    List<KhoAcctDraft>? accts,
  }) => KhoSupplierDraft(
    code: code ?? this.code,
    name: name ?? this.name,
    type: type ?? this.type,
    currency: currency ?? this.currency,
    country: country ?? this.country,
    rate0: rate0 ?? this.rate0,
    inco0: inco0 == null ? this.inco0 : inco0(),
    iplace0: iplace0 ?? this.iplace0,
    contact: contact ?? this.contact,
    phone: phone ?? this.phone,
    fax: fax ?? this.fax,
    email: email ?? this.email,
    address: address ?? this.address,
    note: note ?? this.note,
    accts: accts ?? this.accts,
  );

  /// Tỉ lệ đã đọc; null khi trống hoặc không phải số.
  double? get rateValue => khoParseRate(rate0);

  static final _codeRe = RegExp(r'^[A-Za-z0-9._\-]+$');
  static final _emailRe = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  /// Kiểm như API (`SaveSupplierRequest`) trước khi gửi: khoá = tên trường
  /// của 422 (`name`, `code`, `rate0`, `email`) để lỗi nằm dưới đúng ô.
  Map<String, String> validate() => {
    if (name.trim().isEmpty) 'name': 'Nhập tên nhà cung cấp.',
    if (code.trim().isNotEmpty && !_codeRe.hasMatch(code.trim()))
      'code': 'Mã chỉ gồm chữ không dấu, số và dấu . _ -',
    if (rate0.trim().isNotEmpty && ((rateValue ?? 0) <= 0))
      'rate0': 'Nhập tỉ lệ lớn hơn 0.',
    if (email.trim().isNotEmpty && !_emailRe.hasMatch(email.trim()))
      'email': 'Email không hợp lệ.',
  };

  /// Thân gửi API — như web `save()`.
  Map<String, Object?> body() {
    String? nul(String v) => v.trim().isEmpty ? null : v.trim();
    return {
      'code': nul(code),
      'name': name.trim(),
      'type': type,
      'currency': currency,
      'country': nul(country),
      'rate0': rateValue,
      'inco0': inco0,
      'iplace0': nul(iplace0),
      'contact': nul(contact),
      'phone': nul(phone),
      'fax': nul(fax),
      'email': nul(email),
      'address': nul(address),
      'note': nul(note),
      'accts': [
        for (final a in accts)
          if (a.no.trim().isNotEmpty)
            {
              'kind': a.kind,
              'no': a.no.trim(),
              'owner': nul(a.owner),
              'bank': nul(a.bank),
              'swift': nul(a.swift),
            },
      ],
    };
  }
}

/// `205,5` / `205.5` → 205.5; trống / sai → null.
double? khoParseRate(String text) => parseDecimalInput(text);

/// 210.0 → `210`; 205.5 → `205,5` (ô nhập, dấu phẩy thập phân).
String khoRateInput(double v) {
  if (v == v.roundToDouble()) return v.round().toString();
  return v.toString().replaceAll('.', ',');
}

// ---------------- lịch sử sửa (nhật ký hệ thống) ----------------

/// Một dòng nhật ký hệ thống của NCC (`GET /audit/logs?target_type=
/// kho_supplier`, API #245 — chỉ ghi khi có trường đổi).
@immutable
class KhoAuditEntry {
  const KhoAuditEntry({
    required this.id,
    required this.action,
    required this.at,
    this.fields = const [],
  });

  factory KhoAuditEntry.fromJson(Map<String, dynamic> j) => KhoAuditEntry(
    id: j.strOr('id', ''),
    action: j.strOr('action', ''),
    at: j.strOr('created_at', ''),
    fields: j.child('payload').child('fields').keys.toList(),
  );

  final String id;
  final String action;

  /// ISO có giờ (UTC).
  final String at;
  final List<String> fields;
}

/// Tên trường trong "Sửa …" — chữ của form web (`suppliers.form.<f>`, bỏ
/// dấu "*"), `off` = Ngừng giao dịch (web `SupplierHistory` `FIELD_KEY`).
const khoSupplierFieldLabels = <String, String>{
  'code': 'Mã nhà cung cấp',
  'name': 'Tên nhà cung cấp',
  'type': 'Loại',
  'currency': 'Tiền mua hàng',
  'country': 'Quốc gia',
  'rate0': 'Tỉ lệ tạm tính cho lô mới (đ/¥)',
  'inco0': 'Điều kiện giao hàng thường dùng',
  'iplace0': 'Địa điểm giao thường dùng',
  'contact': 'Người liên hệ',
  'phone': 'Điện thoại',
  'fax': 'FAX',
  'email': 'Email',
  'address': 'Địa chỉ',
  'note': 'Ghi chú',
  'accts': 'Số tài khoản nhà cung cấp',
  'off': 'Ngừng giao dịch',
};

/// "Sửa Điện thoại, Ghi chú" (web `supplierHistory.edited`). [currency] =
/// tiền mua hàng của nhà cung cấp: nhãn `rate0` theo ngoại tệ đó như form
/// ("(đ/USD)"); JPY / thiếu / VND giữ chữ cũ "(đ/¥)".
String khoSupplierAuditText(KhoAuditEntry e, {String? currency}) {
  String label(String f) => f == 'rate0'
      ? 'Tỉ lệ tạm tính cho lô mới '
            '(${FxMoney.rateUnitD(FxMoney.lotCode(currency))})'
      : khoSupplierFieldLabels[f] ?? f;
  return 'Sửa ${e.fields.map(label).join(', ')}';
}
