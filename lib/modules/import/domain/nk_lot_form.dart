import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/fx_money.dart';
import '../../inventory/domain/kho_lot_models.dart';
import '../../inventory/domain/kho_suppliers.dart'
    show khoIncoLabel, khoIncoterms, khoOriginJp;
import 'nk_lot_grid.dart';

/// Form Lô hàng mới / Sửa chi tiết lô — phần thuần (web `LotFormDialog`,
/// `lot-page.tsx`; API `SaveLotRequest`, `KhoLots::create|update`).

/// Bảy điều kiện giao API nhận (`in:EXW,…,DDP`) + nhãn web
/// `lots.form.incoOpt` — dùng chung với form NCC của Kho.
const nkIncoterms = khoIncoterms;

/// Nhãn điều kiện giao của form lô: lô không nhập từ Nhật (quốc gia NCC
/// [supplier] khác Nhật, hoặc NCC không ghi quốc gia và [currency] khác JPY —
/// luật API `origin_jp`) bỏ chữ "cảng Nhật"; còn lại như [nkIncoterms].
String? nkIncoLabel(String? code, {KhoSupplier? supplier, String? currency}) =>
    khoIncoLabel(
      code,
      originJp: khoOriginJp(country: supplier?.country, currency: currency),
    );

/// Nhóm người mua tự trả cước biển → kiểm tờ khai cộng cước + bảo hiểm.
const _incoAddFreight = {'EXW', 'FCA', 'FOB', 'CFR'};

/// Gợi ý dưới ô Địa điểm giao (web `lots.form.placeAdd` / `placeIncl`).
String? nkIncoHint(String? inco) => inco == null
    ? null
    : _incoAddFreight.contains(inco)
    ? '$inco: kiểm tờ khai cộng cước biển + bảo hiểm'
    : '$inco: trị giá tờ khai đã gồm cước';

/// Mở bán trước (`presale_mode`) + nhãn web `lots.presale.mode`.
const nkPresaleModes = <String, String>{
  'none': 'Không mở',
  'admin': 'Chỉ admin',
  'sales': 'Admin và sale',
};

/// Số tối đa API nhận (`items` ≤ 500, `news` ≤ 200).
const nkMaxItems = 500;
const nkMaxNews = 200;

/// Bản nháp của một lô (đầu lô + hàng). Bất biến; màn giữ một bản và thay.
class NkLotDraft {
  const NkLotDraft({
    this.code = '',
    this.supplierId,
    this.invoice = '',
    this.invoiceYen,
    this.orderedAt,
    this.deliveredAt,
    this.eta,
    this.rate,
    this.inco,
    this.incoPlace = '',
    this.container = '',
    this.seal = '',
    this.vatOn = false,
    this.vatDirty = false,
    this.presaleMode = 'none',
    this.items = const [],
    this.news = const [],
    this.fxCurrency = FxMoney.legacy,
  });

  /// Lô mới: ngày đặt hôm nay (web `ordered_at: today()`).
  factory NkLotDraft.fresh(String today) => NkLotDraft(orderedAt: today);

  factory NkLotDraft.of(KhoLot l) => NkLotDraft(
    code: l.code,
    supplierId: l.supplierId,
    invoice: l.invoice ?? '',
    invoiceYen: l.invoiceYen,
    orderedAt: _day(l.orderedAt),
    deliveredAt: _day(l.deliveredAt),
    eta: _day(l.eta),
    rate: l.rate,
    inco: nkIncoterms.containsKey(l.inco) ? l.inco : null,
    incoPlace: l.incoPlace ?? '',
    container: l.container ?? '',
    seal: l.seal ?? '',
    vatOn: l.vatIntoCost == true,
    presaleMode: nkPresaleModes.containsKey(l.presaleMode)
        ? l.presaleMode!
        : 'none',
    items: [for (final i in l.items) NkItemRow.of(i)],
    news: [for (final n in l.news) NkNewsRow.of(n)],
    fxCurrency: l.fxCurrency,
  );

  final String code;
  final String? supplierId;
  final String invoice;
  final int? invoiceYen;
  final String? orderedAt;
  final String? deliveredAt;
  final String? eta;
  final double? rate;
  final String? inco;
  final String incoPlace;
  final String container;
  final String seal;

  /// VAT NK không được khấu trừ. Chỉ gửi khi người dùng bật / tắt
  /// ([vatDirty]): null = theo công ty, không xoá lặng cài đặt riêng.
  final bool vatOn;
  final bool vatDirty;
  final String presaleMode;
  final List<NkItemRow> items;
  final List<NkNewsRow> news;

  /// Ngoại tệ của lô (đa ngành Đợt 4): mọi giá ngoại tệ của bản nháp
  /// ([invoiceYen], [NkItemRow.yen]…) là đơn vị nhỏ của mã này. Lô mới lấy
  /// theo NCC, thiếu thì JPY.
  final String fxCurrency;

  int get fxExponent => FxMoney.exponent(fxCurrency);

  static String? _day(String? v) =>
      v == null || v.length < 10 ? v : v.substring(0, 10);

  NkLotDraft copyWith({
    String? code,
    String? supplierId,
    String? invoice,
    int? Function()? invoiceYen,
    String? Function()? orderedAt,
    String? Function()? deliveredAt,
    String? Function()? eta,
    double? Function()? rate,
    String? Function()? inco,
    String? incoPlace,
    String? container,
    String? seal,
    bool? vatOn,
    bool? vatDirty,
    String? presaleMode,
    List<NkItemRow>? items,
    List<NkNewsRow>? news,
    String? fxCurrency,
  }) => NkLotDraft(
    code: code ?? this.code,
    supplierId: supplierId ?? this.supplierId,
    invoice: invoice ?? this.invoice,
    invoiceYen: invoiceYen == null ? this.invoiceYen : invoiceYen(),
    orderedAt: orderedAt == null ? this.orderedAt : orderedAt(),
    deliveredAt: deliveredAt == null ? this.deliveredAt : deliveredAt(),
    eta: eta == null ? this.eta : eta(),
    rate: rate == null ? this.rate : rate(),
    inco: inco == null ? this.inco : inco(),
    incoPlace: incoPlace ?? this.incoPlace,
    container: container ?? this.container,
    seal: seal ?? this.seal,
    vatOn: vatOn ?? this.vatOn,
    vatDirty: vatDirty ?? this.vatDirty,
    presaleMode: presaleMode ?? this.presaleMode,
    items: items ?? this.items,
    news: news ?? this.news,
    fxCurrency: fxCurrency ?? this.fxCurrency,
  );

  /// Chọn NCC cho lô MỚI: điền sẵn tỉ lệ, điều kiện giao, địa điểm của NCC
  /// (thiết kế D:157 `rate0`, `inco0`, `iplace0`); NCC không có mặc định thì
  /// giữ chữ đã gõ. Sửa lô cũ chỉ đổi NCC (web `withSupplier`).
  ///
  /// Đa ngành Đợt 4 (API `LotRecords::create`): lô mới lấy ngoại tệ của NCC
  /// (NCC tiền Việt giữ mã đang chọn); tỉ lệ mặc định `rate0` chỉ dùng khi
  /// cùng ngoại tệ (JPY giữ luật cũ). Đổi NCC của lô cũ không đổi ngoại tệ.
  NkLotDraft withSupplier(KhoSupplier s, {required bool isNew}) {
    if (!isNew) return copyWith(supplierId: s.id);
    final supCur = FxMoney.lotCode(s.currency);
    final cur = supCur ?? fxCurrency;
    final useRate0 = cur == FxMoney.legacy || supCur == cur;
    // Đổi sang ngoại tệ khác theo NCC: tỉ lệ cũ (₫ / mã cũ) vô nghĩa — lấy
    // `rate0` của NCC, không có thì để trống cho người dùng nhập (artifact
    // da-nganh-ui B; API 422 `errors.rate` khi lô ngoại tệ thiếu tỉ lệ).
    final keepRate = cur == fxCurrency ? rate : null;
    return NkLotDraft(
      code: code,
      supplierId: s.id,
      invoice: invoice,
      invoiceYen: invoiceYen,
      orderedAt: orderedAt,
      deliveredAt: deliveredAt,
      eta: eta,
      rate: useRate0 ? (s.rate0 ?? keepRate) : keepRate,
      inco: nkIncoterms.containsKey(s.inco0) ? s.inco0 : inco,
      incoPlace: s.iplace0 ?? incoPlace,
      container: container,
      seal: seal,
      vatOn: vatOn,
      vatDirty: vatDirty,
      presaleMode: presaleMode,
      items: items,
      news: news,
      fxCurrency: cur,
    );
  }

  /// Cây còn giữ khi lưu (có Model).
  List<NkItemRow> get keptItems => [
    for (final i in items)
      if (i.model.trim().isNotEmpty) i,
  ];

  List<NkNewsRow> get keptNews => [
    for (final n in news)
      if (n.model.trim().isNotEmpty && n.qty > 0) n,
  ];

  /// Tổng ¥ của lưới (web `sumYen`): giá Yên mọi cây + SL × giá hàng mới.
  int get sumYen =>
      items.fold<int>(0, (s, i) => s + (i.yen ?? 0)) +
      news.fold<int>(0, (s, n) => s + n.qty * (n.yen ?? 0));

  /// Đủ để bấm Lưu (web: mã + NCC).
  bool get ready => code.trim().isNotEmpty && (supplierId ?? '').isNotEmpty;
}

/// Kiểm như web trước khi gửi (`submit` của `LotFormDialog`); trả câu lỗi đầu
/// tiên (nhãn `lotNk.*`) hoặc null. [withItems] = lô chưa về kho.
String? nkValidateLot(NkLotDraft d, {required bool withItems}) {
  if (d.code.trim().isEmpty) return 'Cần nhập mã lô.';
  if (!withItems) return null;
  final noModel = d.items.indexWhere((i) => i.model.trim().isEmpty && i.filled);
  if (noModel >= 0) {
    return 'Mỗi ${Vocab.unit} cần có Model (dòng ${noModel + 1}).';
  }
  final dups = nkDuplicateSerialRows(d.items).toList()..sort();
  if (dups.isNotEmpty) {
    final byKey = <String, String>{};
    for (final n in dups) {
      byKey.putIfAbsent(
        nkSerialKey(d.items[n].serial),
        () => d.items[n].serial ?? '',
      );
    }
    final list = byKey.values.toList();
    return 'Chưa lưu được: ${list.length} serial bị trùng '
        '(${list.take(5).join(', ')}). Sửa các ô tô đỏ rồi lưu lại.';
  }
  if (d.news.any((n) => n.model.trim().isNotEmpty && n.qty < 1)) {
    return 'Dòng hàng mới cần có model và số lượng.';
  }
  final dupNew = nkDuplicateNews(d.news);
  if (dupNew != null) {
    return 'Hàng mới $dupNew bị trùng dòng, gộp số lượng vào một dòng.';
  }
  if (d.keptItems.length > nkMaxItems) {
    return 'Một lô tối đa $nkMaxItems ${Vocab.unit}.';
  }
  if (d.keptNews.length > nkMaxNews) {
    return 'Một lô tối đa $nkMaxNews dòng hàng mới.';
  }
  return null;
}

String? _blankNull(String s) => s.trim().isEmpty ? null : s.trim();

/// Thân `POST /kho/lots` / `PUT /kho/lots/{id}` như web: đầu lô đủ ô;
/// `presale_mode` chỉ khi đổi; `vat_into_cost` chỉ khi bật / tắt;
/// `invoice_yen` chỉ khi [withInvoiceYen] (`nk.dot4` + `kho.cost`); `items` +
/// `news` chỉ khi [withItems] (lô chưa về kho, có quyền giá vốn — API ghi lại
/// `yen` của mọi cây). Đa ngành Đợt 4: `fx_currency` khi tạo lô hoặc khi đổi
/// so với [origCurrency]; giá ngoại tệ gửi cả khoá chung lẫn khoá ¥, cùng số.
Map<String, Object?> nkLotBody(
  NkLotDraft d, {
  String? origPresale,
  String? origCurrency,
  required bool withItems,
  required bool withInvoiceYen,
  required String unitKind,
  required String qtyKind,
}) => {
  'code': d.code.trim(),
  'supplier_id': d.supplierId,
  'invoice': _blankNull(d.invoice),
  'ordered_at': d.orderedAt,
  'delivered_at': d.deliveredAt,
  'eta': d.eta,
  'rate': ?d.rate,
  'inco': d.inco,
  'inco_place': _blankNull(d.incoPlace),
  'container': _blankNull(d.container),
  'seal': _blankNull(d.seal),
  if (d.presaleMode != (origPresale ?? 'none')) 'presale_mode': d.presaleMode,
  if (d.vatDirty) 'vat_into_cost': d.vatOn ? true : null,
  if (origCurrency == null || d.fxCurrency != origCurrency)
    'fx_currency': d.fxCurrency,
  if (withInvoiceYen) ...{
    'invoice_yen': d.invoiceYen,
    'invoice_fx': d.invoiceYen,
  },
  if (withItems) ...{
    'items': [for (final i in d.keptItems) i.toJson(unitKind)],
    'news': [for (final n in d.keptNews) n.toJson(qtyKind)],
  },
};

/// Thân chỉ hàng của lô (`PUT /kho/lots/{id}` từ màn Hàng của lô).
Map<String, Object?> nkItemsBody(
  NkLotDraft d, {
  required String unitKind,
  required String qtyKind,
}) => {
  'items': [for (final i in d.keptItems) i.toJson(unitKind)],
  'news': [for (final n in d.keptNews) n.toJson(qtyKind)],
};

/// 422 `items.N.serial` (N đếm theo dòng đã gửi = [NkLotDraft.keptItems]) →
/// khoá serial để tô đỏ (web `fail` của `LotFormDialog`).
Set<String> nkServerDupKeys(NkLotDraft d, Map<String, String> errors) {
  final sent = d.keptItems;
  final re = RegExp(r'^items\.(\d+)\.serial$');
  return {
    for (final f in errors.keys)
      if (re.firstMatch(f) case final m?)
        if (int.parse(m.group(1)!) case final n when n < sent.length)
          if (nkSerialKey(sent[n].serial) case final k when k.isNotEmpty) k,
  };
}

/// Lý do chưa xoá được lô: 422 `errors.id` là danh sách (API
/// `KhoLots::deleteBlockers`; web `deleteReasons`).
List<String> nkDeleteReasons(Map<String, List<String>> errors) =>
    errors['id'] ?? const [];
