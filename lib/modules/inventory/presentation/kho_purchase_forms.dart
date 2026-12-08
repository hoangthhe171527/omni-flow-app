import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/kho_catalog_providers.dart';
import '../application/kho_inbound_providers.dart';
import '../application/kho_moi_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/inventory_models.dart' show MoneyAccount;
import '../domain/kho_moi_models.dart';
import '../routes.dart';
import 'kho_new_goods_forms.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_catalog_ui.dart';
import 'widgets/kho_moi_ui.dart';
import 'widgets/money_keypad_sheet.dart';

// ============================================================ menu Nhập hàng

/// Menu "Nhập hàng" (artifact kho-in; web `InboundPage` `addMenu`): Nhận lô
/// hàng · Mua trong nước · Thu mua của khách (`kho.write`) · Nhập lẻ 1 cây
/// (`kho.adjust`) · Nhập hàng mới (`kho.write`). Mở từ khay Nhập kho và nút
/// + của Tồn kho. [anchor] là vùng của nút; [page] là context của MÀN.
Future<void> showKhoInboundMenu(
  Rect anchor,
  BuildContext page,
  KhoInboundPerms perms,
) async {
  final pick = await showKhoMenuAt(
    page,
    anchor,
    [
      if (perms.write) ...[
        khoMenuEntry('lot', LucideIcons.package, 'Nhận lô hàng'),
        khoMenuEntry('domestic', LucideIcons.shoppingBag, 'Mua trong nước'),
        khoMenuEntry('buyback', LucideIcons.users, 'Thu mua của khách'),
      ],
      if (perms.adjust)
        khoMenuEntry('manual', LucideIcons.fileText, 'Nhập lẻ 1 ${Vocab.unit}'),
      if (perms.write) khoMenuEntry('new', LucideIcons.plus, 'Nhập hàng mới'),
    ],
    menuKey: const Key('kho-inbound-menu'),
    label: 'Nhập gì',
  );
  if (pick == null || !page.mounted) return;
  switch (pick) {
    case 'lot':
      await GoRouter.maybeOf(page)?.pushNamed(InventoryRoutes.khoLots);
    case 'domestic' || 'buyback':
      await openKhoPurchaseForm(page, buyback: pick == 'buyback');
    case 'manual':
      await openKhoManualUnitForm(page);
    case 'new':
      await openKhoNewGoodsForm(page);
  }
}

// ============================================================ phiếu mua

/// Đơn của phiếu thu đàn cũ đổi mới (web `TradeIn` `order`): [due] = phần
/// đơn còn phải thu — trần số trừ vào đơn.
typedef KhoTradeInOrder = ({String id, String code, int due});

/// Mở "Phiếu mua của nhà cung cấp" / "Phiếu thu mua của khách" (artifact
/// kho-purchase-dom · kho-purchase-new); [order] = thu đàn cũ đổi mới
/// (kho-tradein). Trả phiếu đã lập.
Future<KhoPurchase?> openKhoPurchaseForm(
  BuildContext context, {
  bool buyback = false,
  KhoTradeInOrder? order,
  String? sellerName,
}) => Navigator.of(context).push<KhoPurchase>(
  omniPageRoute(
    context: context,
    fullscreenDialog: true,
    builder: (_) => KhoPurchaseFormPage(
      buyback: buyback || order != null,
      order: order,
      sellerName: sellerName,
    ),
  ),
);

/// Thu đàn cũ đổi mới từ trang đơn (artifact kho-tradein; web `TradeIn`):
/// phiếu thu mua của khách gắn đơn, tiền hàng trừ vào đơn (≤ [due] còn phải
/// thu). `true` khi đã lập phiếu (đơn có thêm đợt thu "Thu cũ đổi mới").
Future<bool> openKhoTradeIn(
  BuildContext context, {
  required String orderId,
  required String orderCode,
  required int due,
  String? sellerName,
}) async =>
    await openKhoPurchaseForm(
      context,
      order: (id: orderId, code: orderCode, due: due),
      sellerName: sellerName,
    ) !=
    null;

/// Phiếu mua trong nước / thu mua của khách (web `PurchaseDialog`; `POST
/// /kho/purchases`, `kho.write`, `idempotency`): bên bán, hàng (≥ 1 cây, giá
/// mua ≥ 1đ), phí chia đều, trả ngay + hình thức + tài khoản, ngày (không sau
/// hôm nay, tháng chưa khoá sổ), ghi chú. Thu mua trả tiền mặt ≥ 5.000.000đ
/// → cảnh báo thuế. [order]: tiền hàng trừ vào đơn (≤ còn phải thu), phí
/// ghi nợ trên phiếu, không ô trả tiền. 422 → lỗi dưới đúng ô.
class KhoPurchaseFormPage extends ConsumerStatefulWidget {
  const KhoPurchaseFormPage({
    super.key,
    this.buyback = false,
    this.order,
    this.sellerName,
  });

  final bool buyback;
  final KhoTradeInOrder? order;
  final String? sellerName;

  @override
  ConsumerState<KhoPurchaseFormPage> createState() =>
      _KhoPurchaseFormPageState();
}

class _KhoPurchaseFormPageState extends ConsumerState<KhoPurchaseFormPage> {
  late bool _buyback = widget.buyback || widget.order != null;
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _addr = TextEditingController();
  final _invoice = TextEditingController();
  final _note = TextEditingController();
  KhoSeller _id = const KhoSeller();
  String? _supplierId;
  List<KhoPurchaseDraftLine> _lines = const [];
  int _fee = 0;
  int _payNow = 0;
  String _method = 'bank';
  List<MoneyAccount>? _accounts;
  MoneyAccount? _account;
  late DateTime _today;
  late DateTime _date;
  bool _busy = false;
  bool _tried = false;
  Map<String, String> _errors = const {};
  String? _formError;

  bool get _tradeIn => widget.order != null;

  @override
  void initState() {
    super.initState();
    _name.text = widget.sellerName ?? '';
    for (final c in [_name, _phone, _addr, _invoice, _note]) {
      c.addListener(_changed);
    }
    final t = DateTime.tryParse(ref.read(khoTodayProvider)) ?? DateTime.now();
    _today = DateTime(t.year, t.month, t.day);
    _date = _today;
    if (!_tradeIn) {
      khoMoneyAccounts(ref).then((list) {
        if (!mounted) return;
        setState(() {
          _accounts = list;
          // Công ty chỉ có một tài khoản → chọn sẵn (web `soleAccount`).
          if (list.length == 1) _account = list.single;
        });
      });
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _addr, _invoice, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _clear(String key) {
    if (_errors.containsKey(key)) {
      setState(() => _errors = {..._errors}..remove(key));
    }
  }

  String get _ymd => InventoryFormat.isoDay(_date);

  String get _dateText {
    final d = KhoUi.dayMonth(_ymd);
    return _date == _today ? 'Hôm nay, $d' : InventoryFormat.dmy(_ymd);
  }

  int get _goods => _lines.fold(0, (a, l) => a + l.price);
  int get _total => _goods + _fee;

  KhoSeller get _seller =>
      _id.copyWith(name: _name.text, phone: _phone.text, addr: _addr.text);

  bool get _needAccount =>
      !_tradeIn &&
      _payNow > 0 &&
      (_accounts?.isNotEmpty ?? false) &&
      _account == null;

  String? _lockedError(String? locked) =>
      khoMonthLocked(_ymd, locked) ? khoPeriodLockedText(locked!) : null;

  bool _valid(String? defaultKind, String? locked) {
    if (_lines.isEmpty) return false;
    if (!_lines.every((l) => l.ready(defaultKind))) return false;
    if (_buyback ? _name.text.trim().isEmpty : _supplierId == null) {
      return false;
    }
    if (_tradeIn) {
      final due = widget.order!.due;
      if (_goods < 1 || _goods > due) return false;
    } else if (_payNow > _total) {
      return false;
    }
    return _lockedError(locked) == null;
  }

  /// Lỗi API → ô.
  static String _field(String key) => switch (key) {
    'pays.0.date' => 'date',
    'seller.name' => 'name',
    'seller.phone' => 'phone',
    'seller.addr' => 'addr',
    'seller.id_no' || 'seller.id_date' || 'seller.id_place' => 'id',
    'pays.0.account_id' || 'pays' || 'pays.0.amount' => 'pay',
    'invoice_no' => 'invoice',
    _ => key.startsWith('lines.') ? 'lines.${key.split('.')[1]}' : key,
  };

  static const _known = {
    'date',
    'name',
    'phone',
    'addr',
    'id',
    'pay',
    'invoice',
    'supplier_id',
    'fee',
    'note',
  };

  Future<void> _save(String? defaultKind, String? locked) async {
    setState(() => _tried = true);
    if (_busy || _needAccount || !_valid(defaultKind, locked)) return;
    final o = widget.order;
    final body = khoPurchaseBody(
      buyback: _buyback,
      date: _ymd,
      lines: _lines,
      defaultKind: defaultKind,
      supplierId: _supplierId,
      seller: _seller,
      invoiceNo: _invoice.text,
      fee: _fee,
      note: _note.text,
      payNow: _tradeIn ? 0 : _payNow,
      method: _method,
      accountId: _account?.id,
      orderId: o?.id,
    );
    setState(() {
      _busy = true;
      _errors = const {};
      _formError = null;
    });
    try {
      final doc = await ref
          .read(khoInboundActionsProvider)
          .createPurchase(body);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop(doc);
      showOmniToast(
        null,
        o != null
            ? 'Đã nhập kho phiếu ${doc.code} · trừ vào đơn ${o.code}'
            : 'Đã lập ${doc.code}',
        messenger: messenger,
      );
    } on ValidationException catch (e) {
      if (!mounted) return;
      final fields = {
        for (final MapEntry(:key, :value) in khoFieldErrors(e).entries)
          _field(key): value,
      };
      final rest = fields.entries.where(
        (f) => !_known.contains(f.key) && !f.key.startsWith('lines.'),
      );
      setState(() {
        _busy = false;
        _errors = fields;
        _formError = fields.isEmpty ? e.message : rest.firstOrNull?.value;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _formError = InvUi.error(e);
      });
    }
  }

  Future<void> _pickSupplier(List<({String id, String name})> list) async {
    if (list.isEmpty) return;
    final r = await showInvOptions<String>(
      context: context,
      title: 'Nhà cung cấp trong nước',
      options: [for (final s in list) (s.id, s.name)],
      selected: _supplierId,
    );
    if (r?.value == null || !mounted) return;
    setState(() => _supplierId = r!.value);
    _clear('supplier_id');
  }

  Future<void> _pickDate() async {
    final d = await pickOmniDate(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      // Ngày phiếu không sau hôm nay (API `KhoRules::pastDate`).
      lastDate: _today,
      helpText: 'Ngày',
    );
    if (d == null || !mounted) return;
    setState(() => _date = DateTime(d.year, d.month, d.day));
    _clear('date');
  }

  Future<void> _pickFee() async {
    final v = await showMoneyKeypad(
      context: context,
      title: _tradeIn ? 'Phí vận chuyển' : 'Phí vận chuyển, bốc xếp',
      subtitle: 'Chia đều vào giá vốn từng ${Vocab.unit}',
      initial: _fee,
    );
    if (v != null && mounted) setState(() => _fee = v);
  }

  Future<void> _pickPayNow() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Trả ngay',
      subtitle: 'Tổng phiếu ${KhoUi.vnd(_total)}',
      initial: _payNow,
    );
    if (v == null || !mounted) return;
    setState(() => _payNow = v);
    _clear('pay');
  }

  Future<void> _pickMethod() async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Hình thức',
      options: const [('bank', 'Chuyển khoản'), ('cash', 'Tiền mặt')],
      selected: _method,
    );
    if (r?.value != null && mounted) setState(() => _method = r!.value!);
  }

  Future<void> _pickAccount() async {
    final list = _accounts ?? const <MoneyAccount>[];
    if (list.isEmpty) return;
    final r = await showInvOptions<String>(
      context: context,
      title: 'Tài khoản trả',
      options: [for (final a in list) (a.id, a.name)],
      selected: _account?.id,
    );
    final id = r?.value;
    if (id == null || !mounted) return;
    setState(() => _account = list.firstWhere((a) => a.id == id));
    _clear('pay');
  }

  Future<void> _editId() async {
    final r = await showKhoSellerIdSheet(context, _seller);
    if (r == null || !mounted) return;
    setState(() {
      _id = r;
      if (r.name.trim().isNotEmpty && _name.text.trim().isEmpty) {
        _name.text = r.name;
      }
      if (r.addr.trim().isNotEmpty && _addr.text.trim().isEmpty) {
        _addr.text = r.addr;
      }
    });
    _clear('id');
  }

  Future<void> _editLine(List<KhoKind> kinds, int? index) async {
    final r = await showKhoPurchaseLineSheet(
      context,
      kinds: kinds,
      line: index == null ? null : _lines[index],
      canDelete: index != null,
    );
    if (r == null || !mounted) return;
    setState(() {
      final next = [..._lines];
      if (r.delete) {
        next.removeAt(index!);
      } else if (index == null) {
        next.add(r.line!);
      } else {
        next[index] = r.line!;
      }
      _lines = next;
      _errors = {
        for (final e in _errors.entries)
          if (!e.key.startsWith('lines.')) e.key: e.value,
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final kinds = [
      for (final n in khoKindTree(meta.kinds, byQty: false)) n.kind,
    ];
    final defaultKind = kinds.firstOrNull?.id;
    final locked = meta.lockedThrough;
    final suppliers =
        ref.watch(khoDomesticSuppliersProvider).valueOrNull ??
        const <({String id, String name})>[];
    final supplier = suppliers.where((s) => s.id == _supplierId).firstOrNull;
    final o = widget.order;
    final valid = _valid(defaultKind, locked);
    final cashOver = khoCashOver(
      buyback: _buyback,
      method: _method,
      amount: _payNow,
    );
    final unpriced = _lines.any(
      (l) => l.model.trim().isNotEmpty && l.price < 1,
    );
    final orderOver = o != null && _goods > o.due;
    final dateError = _errors['date'] ?? _lockedError(locked);
    final accountError =
        _errors['pay'] ?? (_tried && _needAccount ? 'Chọn tài khoản' : null);

    final title = _buyback
        ? 'Phiếu thu mua của khách'
        : 'Phiếu mua của nhà cung cấp';
    final label = _busy
        ? 'Đang lưu…'
        : o != null
        ? 'Lưu và trừ vào đơn'
        : 'Lưu phiếu · ${KhoUi.vnd(_total)}';

    Widget lineRow(int i) {
      final l = _lines[i];
      final err = _errors['lines.$i'];
      return OmniMoneyRow(
        key: ValueKey('kho-pf-line-$i'),
        title: l.name.isEmpty ? '(Chưa có model)' : l.name,
        amount: l.price >= 1 ? KhoUi.vnd(l.price) : null,
        status: l.price >= 1
            ? null
            : const OmniStatusLabel(label: 'Giá mua', tone: OmniTone.danger),
        subtitle: Text(
          err ??
              [
                meta.kindName(l.kindId ?? defaultKind) ?? '',
                if (l.serial.trim().isNotEmpty) l.serial.trim(),
              ].where((s) => s.isNotEmpty).join(' · '),
          maxLines: 2,
          style: err == null
              ? null
              : TextStyle(color: OmniColors.dangerTextOf(context)),
        ),
        subtitleMaxLines: 2,
        onTap: _busy ? null : () => _editLine(kinds, i),
      );
    }

    final sections = <Widget>[
      if (_formError case final e?)
        OmniBanner(
          key: const ValueKey('kho-pf-error'),
          tone: OmniBannerTone.danger,
          title: 'Chưa lưu được',
          message: e,
        ),
      if (o == null)
        OmniSegmented(
          key: const ValueKey('kho-pf-source'),
          labels: const ['Nhà cung cấp', 'Thu mua của khách'],
          index: _buyback ? 1 : 0,
          onChanged: _busy
              ? (_) {}
              : (i) => setState(() {
                  _buyback = i == 1;
                  _errors = const {};
                  _formError = null;
                }),
        ),
      if (_buyback)
        OmniGroupSection(
          key: const ValueKey('kho-pf-seller'),
          title: 'Người bán',
          dividerIndent: 14,
          children: [
            KhoTextField(
              label: 'Họ tên người bán',
              controller: _name,
              fieldKey: const ValueKey('kho-pf-name'),
              error: _errors['name'],
              required: true,
              maxLength: 120,
              enabled: !_busy,
              onChanged: (_) => _clear('name'),
            ),
            KhoTextField(
              label: 'Điện thoại',
              controller: _phone,
              fieldKey: const ValueKey('kho-pf-phone'),
              error: _errors['phone'],
              maxLength: 40,
              digits: true,
              enabled: !_busy,
            ),
            OmniGroupRow(
              key: const ValueKey('kho-pf-id'),
              title: 'Số CCCD · ngày cấp · nơi cấp',
              subtitle: _id.idLine.isEmpty ? null : _id.idLine,
              value: _id.idLine.isEmpty ? 'Quét CCCD' : null,
              trailing: _id.idLine.isEmpty
                  ? Icon(
                      LucideIcons.camera,
                      size: OmniIconSize.sm,
                      color: Theme.of(context).colorScheme.primary,
                    )
                  : null,
              error: _errors['id'],
              onTap: _busy ? null : _editId,
            ),
            KhoTextField(
              label: 'Địa chỉ',
              controller: _addr,
              fieldKey: const ValueKey('kho-pf-addr'),
              error: _errors['addr'],
              maxLength: 300,
              enabled: !_busy,
            ),
          ],
        )
      else
        OmniGroupSection(
          key: const ValueKey('kho-pf-supplier-group'),
          dividerIndent: 14,
          footer: suppliers.isEmpty ? 'Chưa có nhà cung cấp trong nước' : null,
          children: [
            OmniGroupRow(
              key: const ValueKey('kho-pf-supplier'),
              title: 'Nhà cung cấp trong nước',
              value: supplier?.name ?? 'Chọn',
              error: _errors['supplier_id'],
              onTap: _busy || suppliers.isEmpty
                  ? null
                  : () => _pickSupplier(suppliers),
            ),
            KhoTextField(
              label: 'Số hoá đơn mua vào',
              controller: _invoice,
              fieldKey: const ValueKey('kho-pf-invoice'),
              error: _errors['invoice'],
              maxLength: 60,
              enabled: !_busy,
            ),
            OmniGroupRow(
              key: const ValueKey('kho-pf-date'),
              title: 'Ngày',
              value: _dateText,
              error: dateError,
              onTap: _busy ? null : _pickDate,
            ),
          ],
        ),
      OmniGroupSection(
        key: const ValueKey('kho-pf-lines'),
        title: 'Hàng · ${KhoUi.units(_lines.length)}',
        trailingTitle: TextButton(
          key: const ValueKey('kho-pf-line-add'),
          onPressed: _busy || _lines.length >= 100
              ? null
              : () => _editLine(kinds, null),
          child: Text(_buyback ? '+ Thêm ${Vocab.unit}' : '+ Thêm dòng'),
        ),
        footer: unpriced ? 'Nhập giá mua của từng ${Vocab.unit} (từ 1đ)' : null,
        dividerIndent: 16,
        children: [
          for (var i = 0; i < _lines.length; i++) lineRow(i),
          if (_lines.isEmpty)
            OmniGroupRow.add(
              key: const ValueKey('kho-pf-line-first'),
              title: 'Thêm ${Vocab.unit}',
              onTap: () => _editLine(kinds, null),
            ),
        ],
      ),
      OmniGroupSection(
        key: const ValueKey('kho-pf-pay'),
        title: o == null && _buyback ? 'Trả tiền' : null,
        dividerIndent: 14,
        footer:
            'Phí chia đều vào giá vốn từng ${Vocab.unit}; ${Vocab.unit} cuối nhận phần dư',
        children: [
          OmniGroupRow(
            key: const ValueKey('kho-pf-fee'),
            title: o == null ? 'Phí vận chuyển, bốc xếp' : 'Phí vận chuyển',
            value: KhoUi.vnd(_fee),
            error: _errors['fee'],
            onTap: _busy ? null : _pickFee,
          ),
          if (o == null) ...[
            OmniGroupRow(
              key: const ValueKey('kho-pf-paynow'),
              title: 'Trả ngay',
              value: KhoUi.vnd(_payNow),
              error: _payNow > _total
                  ? 'Không quá tổng phiếu ${KhoUi.vnd(_total)}'
                  : null,
              onTap: _busy ? null : _pickPayNow,
            ),
            if (_payNow > 0) ...[
              OmniGroupRow(
                key: const ValueKey('kho-pf-method'),
                title: 'Hình thức',
                value: khoPayMethodLabel(_method),
                onTap: _busy ? null : _pickMethod,
              ),
              if (_accounts?.isNotEmpty ?? false)
                OmniGroupRow(
                  key: const ValueKey('kho-pf-account'),
                  title: 'Tài khoản trả',
                  value: _account?.name ?? 'Chọn tài khoản',
                  error: accountError,
                  onTap: _busy ? null : _pickAccount,
                ),
            ],
            if (_buyback)
              OmniGroupRow(
                key: const ValueKey('kho-pf-date'),
                title: 'Ngày',
                value: _dateText,
                error: dateError,
                onTap: _busy ? null : _pickDate,
              ),
          ] else
            OmniGroupRow(
              key: const ValueKey('kho-pf-date'),
              title: 'Ngày',
              value: _dateText,
              error: dateError,
              onTap: _busy ? null : _pickDate,
            ),
          KhoTextField(
            label: 'Ghi chú',
            controller: _note,
            fieldKey: const ValueKey('kho-pf-note'),
            placeholder: 'Không bắt buộc',
            maxLength: 2000,
            maxLines: 3,
            enabled: !_busy,
          ),
        ],
      ),
      if (o != null)
        OmniBanner(
          key: const ValueKey('kho-pf-tradein'),
          tone: orderOver ? OmniBannerTone.danger : OmniBannerTone.info,
          icon: orderOver ? LucideIcons.triangleAlert : LucideIcons.info,
          message: orderOver
              ? 'Trừ vào đơn tối đa ${KhoUi.vnd(o.due)} (phần đơn còn phải '
                    'thu). Giảm giá mua hoặc ghi thu phần còn lại theo cách '
                    'khác.'
              : [
                  'Trừ ${KhoUi.vnd(_goods)} vào số tiền khách phải trả của '
                      'đơn ${o.code}',
                  if (_fee > 0)
                    'chi phí vận chuyển ${KhoUi.vnd(_fee)} ghi nợ trên phiếu',
                ].join(' · '),
        ),
      if (cashOver)
        const OmniBanner(
          key: ValueKey('kho-pf-cash'),
          tone: OmniBannerTone.danger,
          icon: LucideIcons.triangleAlert,
          message:
              'Trả tiền mặt từ 5.000.000đ trở lên thì khoản mua này không '
              'được tính vào chi phí được trừ khi tính thuế. Nên chuyển khoản.',
        ),
    ];

    return Scaffold(
      appBar: OmniAppBar(
        title: title,
        subtitle: o == null
            ? null
            : 'Thu ${Vocab.goods} cũ đổi mới · đơn ${o.code}',
        close: true,
        showAccount: false,
      ),
      body: OmniDockLayer(
        dock: OmniBottomDock(
          key: const ValueKey('kho-pf-dock'),
          action: FilledButton(
            key: const ValueKey('kho-pf-save'),
            onPressed: valid && !_busy
                ? () => _save(defaultKind, locked)
                : null,
            child: Text(label, maxLines: 1),
          ),
        ),
        body: ListView(
          key: const ValueKey('kho-pf-list'),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(
            OmniSpacing.lg,
            OmniSpacing.sm,
            OmniSpacing.lg,
            OmniDockLayer.listBottom(context),
          ),
          children: [
            for (var i = 0; i < sections.length; i++) ...[
              if (i > 0) const SizedBox(height: OmniGroupSection.gap),
              sections[i],
            ],
            if (o != null) ...[
              const SizedBox(height: OmniSpacing.sm),
              Text(
                'Trừ tối đa ${KhoUi.vnd(o.due)} (phần đơn còn phải thu)',
                style: OmniType.caption.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Sửa / thêm một cây của phiếu mua: Loại hàng (theo từng cây) · Hãng ·
/// Model · Serial (quét được) · Giá mua. Trả dòng mới, `delete` = xoá dòng,
/// null = đóng.
Future<({KhoPurchaseDraftLine? line, bool delete})?> showKhoPurchaseLineSheet(
  BuildContext context, {
  required List<KhoKind> kinds,
  KhoPurchaseDraftLine? line,
  bool canDelete = false,
}) => showOmniSheet<({KhoPurchaseDraftLine? line, bool delete})>(
  context: context,
  builder: (_) =>
      _PurchaseLineSheet(kinds: kinds, line: line, canDelete: canDelete),
);

class _PurchaseLineSheet extends StatefulWidget {
  const _PurchaseLineSheet({
    required this.kinds,
    this.line,
    this.canDelete = false,
  });

  final List<KhoKind> kinds;
  final KhoPurchaseDraftLine? line;
  final bool canDelete;

  @override
  State<_PurchaseLineSheet> createState() => _PurchaseLineSheetState();
}

class _PurchaseLineSheetState extends State<_PurchaseLineSheet> {
  late String? _kindId = widget.line?.kindId ?? widget.kinds.firstOrNull?.id;
  late final _brand = TextEditingController(text: widget.line?.brand ?? '');
  late final _model = TextEditingController(text: widget.line?.model ?? '');
  late final _serial = TextEditingController(text: widget.line?.serial ?? '');
  late final _price = TextEditingController(
    text: khoMoneyText(
      (widget.line?.price ?? 0) > 0 ? widget.line!.price : null,
    ),
  );

  @override
  void initState() {
    super.initState();
    for (final c in [_model, _price]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [_brand, _model, _serial, _price]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickKind() async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Loại hàng',
      options: [for (final k in widget.kinds) (k.id, k.name)],
      selected: _kindId,
    );
    if (r?.value != null && mounted) setState(() => _kindId = r!.value);
  }

  Future<void> _scan() async {
    final code = await showOmniBarcodeScanner(
      context,
      title: 'Quét serial',
      manualTitle: 'Nhập serial',
    );
    if (code != null && code.trim().isNotEmpty && mounted) {
      _serial.text = code.trim();
    }
  }

  @override
  Widget build(BuildContext context) {
    final price = khoParseInt(_price.text) ?? 0;
    final ok = _model.text.trim().isNotEmpty && price >= 1 && _kindId != null;
    final kind = widget.kinds.where((k) => k.id == _kindId).firstOrNull;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: widget.line == null ? 'Thêm ${Vocab.unit}' : 'Sửa ${Vocab.unit}',
      ),
      footer: Row(
        children: [
          if (widget.canDelete) ...[
            Expanded(
              child: OutlinedButton(
                key: const ValueKey('kho-pf-line-delete'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: OmniColors.dangerTextOf(context),
                ),
                onPressed: () =>
                    Navigator.of(context).pop((line: null, delete: true)),
                child: const Text('Xoá dòng', maxLines: 1),
              ),
            ),
            const SizedBox(width: OmniSpacing.sm),
          ],
          Expanded(
            child: FilledButton(
              key: const ValueKey('kho-pf-line-save'),
              onPressed: ok
                  ? () => Navigator.of(context).pop((
                      line: KhoPurchaseDraftLine(
                        kindId: _kindId,
                        brand: _brand.text.trim(),
                        model: _model.text.trim(),
                        serial: _serial.text.trim(),
                        price: price,
                      ),
                      delete: false,
                    ))
                  : null,
              child: const Text('Xong', maxLines: 1),
            ),
          ),
        ],
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupRow(
              key: const ValueKey('kho-pf-line-kind'),
              title: 'Loại hàng',
              value: kind?.name ?? 'Chọn loại',
              onTap: widget.kinds.isEmpty ? null : _pickKind,
            ),
            KhoTextField(
              label: 'Hãng',
              controller: _brand,
              fieldKey: const ValueKey('kho-pf-line-brand'),
              maxLength: 60,
            ),
            KhoTextField(
              label: 'Model',
              controller: _model,
              fieldKey: const ValueKey('kho-pf-line-model'),
              required: true,
              maxLength: 120,
            ),
            KhoTextField(
              label: 'Serial',
              controller: _serial,
              fieldKey: const ValueKey('kho-pf-line-serial'),
              maxLength: 60,
              trailing: IconButton(
                key: const ValueKey('kho-pf-line-scan'),
                tooltip: 'Quét serial',
                onPressed: _scan,
                icon: const Icon(
                  LucideIcons.scanBarcode,
                  size: OmniIconSize.sm,
                ),
              ),
            ),
            KhoTextField(
              label: 'Giá mua',
              controller: _price,
              fieldKey: const ValueKey('kho-pf-line-price'),
              required: true,
              money: true,
              placeholder: '0',
              suffix: 'đ',
              hint: price >= 1 ? null : 'Từ 1đ',
            ),
          ],
        ),
      ],
    );
  }
}

/// Số CCCD · ngày cấp · nơi cấp của người bán; "Quét CCCD" đọc mã QR trên
/// căn cước gắn chip (số, họ tên, địa chỉ, ngày cấp). Trả người bán đã sửa.
Future<KhoSeller?> showKhoSellerIdSheet(
  BuildContext context,
  KhoSeller seller,
) => showOmniSheet<KhoSeller>(
  context: context,
  builder: (_) => _SellerIdSheet(seller: seller),
);

class _SellerIdSheet extends ConsumerStatefulWidget {
  const _SellerIdSheet({required this.seller});
  final KhoSeller seller;

  @override
  ConsumerState<_SellerIdSheet> createState() => _SellerIdSheetState();
}

class _SellerIdSheetState extends ConsumerState<_SellerIdSheet> {
  late KhoSeller _s = widget.seller;
  late final _no = TextEditingController(text: widget.seller.idNo);
  late final _place = TextEditingController(text: widget.seller.idPlace);
  String? _scanError;

  @override
  void dispose() {
    _no.dispose();
    _place.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    final code = await showOmniBarcodeScanner(
      context,
      title: 'Quét mã QR trên CCCD',
      manualTitle: 'Nhập số CCCD',
      manualHint: 'Số CCCD',
    );
    if (code == null || !mounted) return;
    final parsed = khoParseCccdQr(code, base: _s);
    setState(() {
      if (parsed != null) {
        _s = parsed;
        _no.text = parsed.idNo;
        _scanError = null;
      } else if (RegExp(r'^\d{9,12}$').hasMatch(code.trim())) {
        _no.text = code.trim();
        _scanError = null;
      } else {
        _scanError = 'Mã vừa quét không phải mã QR của căn cước.';
      }
    });
  }

  Future<void> _pickDate() async {
    final now = DateTime.tryParse(ref.read(khoTodayProvider)) ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = await pickOmniDate(
      context: context,
      initialDate: DateTime.tryParse(_s.idDate ?? '') ?? today,
      firstDate: DateTime(1970),
      lastDate: today,
      helpText: 'Ngày cấp',
    );
    if (d != null && mounted) {
      setState(() => _s = _s.copyWith(idDate: InventoryFormat.isoDay(d)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final date = _s.idDate;
    return OmniSheetBody(
      header: const OmniSheetHeader(title: 'CCCD người bán'),
      footer: FilledButton(
        key: const ValueKey('kho-pf-id-save'),
        onPressed: () => Navigator.of(
          context,
        ).pop(_s.copyWith(idNo: _no.text.trim(), idPlace: _place.text.trim())),
        child: const Text('Xong', maxLines: 1),
      ),
      children: [
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('kho-pf-id-scan'),
              icon: LucideIcons.camera,
              title: 'Quét CCCD',
              subtitle: 'Đọc mã QR: số, họ tên, địa chỉ, ngày cấp',
              accent: true,
              chevron: false,
              error: _scanError,
              onTap: _scan,
            ),
          ],
        ),
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            KhoTextField(
              label: 'Số CCCD',
              controller: _no,
              fieldKey: const ValueKey('kho-pf-id-no'),
              digits: true,
              maxLength: 20,
            ),
            OmniGroupRow(
              key: const ValueKey('kho-pf-id-date'),
              title: 'Ngày cấp',
              value: date == null ? 'Chọn' : InventoryFormat.dmy(date),
              onTap: _pickDate,
            ),
            KhoTextField(
              label: 'Nơi cấp',
              controller: _place,
              fieldKey: const ValueKey('kho-pf-id-place'),
              maxLength: 160,
            ),
          ],
        ),
      ],
    );
  }
}

// ============================================================ nhập lẻ

/// Mở "Nhập lẻ 1 cây" (artifact kho-manual). Trả cây vừa nhập.
Future<KhoUnit?> openKhoManualUnitForm(BuildContext context) =>
    Navigator.of(context).push<KhoUnit>(
      omniPageRoute(
        context: context,
        fullscreenDialog: true,
        builder: (_) => const KhoManualUnitPage(),
      ),
    );

/// Nhập lẻ một cây (web `ManualUnitDialog`; `POST /kho/units`, `kho.adjust`,
/// `idempotency`): loại hàng · hãng · model · serial (quét) · màu · giá vốn
/// (chỉ `kho.cost` — không quyền thì không gửi) · ngày về kho (không sau hôm
/// nay; 422 `received_at`).
class KhoManualUnitPage extends ConsumerStatefulWidget {
  const KhoManualUnitPage({super.key});

  @override
  ConsumerState<KhoManualUnitPage> createState() => _KhoManualUnitPageState();
}

class _KhoManualUnitPageState extends ConsumerState<KhoManualUnitPage> {
  final _brand = TextEditingController();
  final _model = TextEditingController();
  final _serial = TextEditingController();
  final _color = TextEditingController();
  final _cost = TextEditingController();
  String? _kindId;
  late DateTime _today;
  late DateTime _date;
  bool _busy = false;
  Map<String, String> _errors = const {};
  String? _formError;

  @override
  void initState() {
    super.initState();
    _model.addListener(() => setState(() {}));
    final t = DateTime.tryParse(ref.read(khoTodayProvider)) ?? DateTime.now();
    _today = DateTime(t.year, t.month, t.day);
    _date = _today;
  }

  @override
  void dispose() {
    for (final c in [_brand, _model, _serial, _color, _cost]) {
      c.dispose();
    }
    super.dispose();
  }

  void _clear(String key) {
    if (_errors.containsKey(key)) {
      setState(() => _errors = {..._errors}..remove(key));
    }
  }

  Future<void> _pickKind(List<KhoKind> kinds) async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Loại hàng',
      options: [for (final k in kinds) (k.id, k.name)],
      selected: _kindId ?? kinds.firstOrNull?.id,
    );
    if (r?.value != null && mounted) setState(() => _kindId = r!.value);
    _clear('kind_id');
  }

  Future<void> _pickDate() async {
    final d = await pickOmniDate(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: _today,
      helpText: 'Ngày về kho',
    );
    if (d == null || !mounted) return;
    setState(() => _date = DateTime(d.year, d.month, d.day));
    _clear('received_at');
  }

  Future<void> _scan() async {
    final code = await showOmniBarcodeScanner(
      context,
      title: 'Quét serial',
      manualTitle: 'Nhập serial',
    );
    if (code != null && code.trim().isNotEmpty && mounted) {
      _serial.text = code.trim();
      _clear('serial');
    }
  }

  Future<void> _save(String? kindId, bool cost) async {
    if (_busy || _model.text.trim().isEmpty || kindId == null) return;
    final body = <String, Object?>{
      'kind_id': kindId,
      'brand': _brand.text.trim(),
      'model': _model.text.trim(),
      'serial': _serial.text.trim(),
      'color': _color.text.trim(),
      if (cost) 'cost': khoParseInt(_cost.text) ?? 0,
      'received_at': InventoryFormat.isoDay(_date),
    };
    setState(() {
      _busy = true;
      _errors = const {};
      _formError = null;
    });
    try {
      final unit = await ref.read(khoInboundActionsProvider).createUnit(body);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop(unit);
      showOmniToast(
        null,
        'Đã nhập ${Vocab.unit} vào kho',
        messenger: messenger,
      );
    } on ValidationException catch (e) {
      if (!mounted) return;
      final f = khoFieldErrors(e);
      const known = {
        'kind_id',
        'brand',
        'model',
        'serial',
        'color',
        'cost',
        'received_at',
      };
      setState(() {
        _busy = false;
        _errors = f;
        _formError = f.isEmpty
            ? e.message
            : f.entries.where((x) => !known.contains(x.key)).firstOrNull?.value;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _formError = InvUi.error(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final perms = ref.watch(khoInboundPermsProvider);
    final kinds = [
      for (final n in khoKindTree(meta.kinds, byQty: false)) n.kind,
    ];
    final kindId = _kindId ?? kinds.firstOrNull?.id;
    final ymd = InventoryFormat.isoDay(_date);
    final dateText = _date == _today
        ? 'Hôm nay, ${KhoUi.dayMonth(ymd)}'
        : InventoryFormat.dmy(ymd);
    final ok = _model.text.trim().isNotEmpty && kindId != null && !_busy;
    if (!perms.adjust) {
      return Scaffold(
        appBar: OmniAppBar(
          title: 'Nhập lẻ 1 ${Vocab.unit}',
          close: true,
          showAccount: false,
        ),
        body: const OmniEmptyState(
          key: ValueKey('kho-manual-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền nhập lẻ',
          message:
              'Cần quyền Điều chỉnh kho. Quản trị cấp ở Cài đặt › Vai trò.',
        ),
      );
    }
    return Scaffold(
      appBar: OmniAppBar(
        title: 'Nhập lẻ 1 ${Vocab.unit}',
        close: true,
        showAccount: false,
      ),
      body: OmniDockLayer(
        dock: OmniBottomDock(
          key: const ValueKey('kho-manual-dock'),
          action: FilledButton(
            key: const ValueKey('kho-manual-save'),
            onPressed: ok ? () => _save(kindId, perms.cost) : null,
            child: Text(_busy ? 'Đang nhập…' : 'Nhập kho', maxLines: 1),
          ),
        ),
        body: ListView(
          key: const ValueKey('kho-manual-list'),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(
            OmniSpacing.lg,
            OmniSpacing.sm,
            OmniSpacing.lg,
            OmniDockLayer.listBottom(context),
          ),
          children: [
            if (_formError case final e?) ...[
              OmniBanner(
                key: const ValueKey('kho-manual-error'),
                tone: OmniBannerTone.danger,
                title: 'Chưa lưu được',
                message: e,
              ),
              const SizedBox(height: OmniGroupSection.gap),
            ],
            OmniGroupSection(
              dividerIndent: 14,
              children: [
                OmniGroupRow(
                  key: const ValueKey('kho-manual-kind'),
                  title: 'Loại hàng',
                  value: meta.kindName(kindId) ?? 'Chọn loại',
                  error: _errors['kind_id'],
                  onTap: _busy || kinds.isEmpty ? null : () => _pickKind(kinds),
                ),
                KhoTextField(
                  label: 'Hãng',
                  controller: _brand,
                  fieldKey: const ValueKey('kho-manual-brand'),
                  error: _errors['brand'],
                  maxLength: 60,
                  enabled: !_busy,
                ),
                KhoTextField(
                  label: 'Model',
                  controller: _model,
                  fieldKey: const ValueKey('kho-manual-model'),
                  error: _errors['model'],
                  required: true,
                  maxLength: 120,
                  enabled: !_busy,
                  onChanged: (_) => _clear('model'),
                ),
                KhoTextField(
                  label: 'Serial',
                  controller: _serial,
                  fieldKey: const ValueKey('kho-manual-serial'),
                  error: _errors['serial'],
                  maxLength: 60,
                  enabled: !_busy,
                  onChanged: (_) => _clear('serial'),
                  trailing: IconButton(
                    key: const ValueKey('kho-manual-scan'),
                    tooltip: 'Quét serial',
                    onPressed: _busy ? null : _scan,
                    icon: Icon(
                      LucideIcons.camera,
                      size: OmniIconSize.sm,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
                KhoTextField(
                  label: 'Màu',
                  controller: _color,
                  fieldKey: const ValueKey('kho-manual-color'),
                  error: _errors['color'],
                  maxLength: 60,
                  enabled: !_busy,
                ),
              ],
            ),
            const SizedBox(height: OmniGroupSection.gap),
            OmniGroupSection(
              dividerIndent: 14,
              footer: perms.cost
                  ? null
                  : 'Giá vốn chỉ hiện với người xem được giá vốn',
              children: [
                if (perms.cost)
                  KhoTextField(
                    label: 'Giá vốn',
                    controller: _cost,
                    fieldKey: const ValueKey('kho-manual-cost'),
                    error: _errors['cost'],
                    money: true,
                    placeholder: '0',
                    suffix: 'đ',
                    enabled: !_busy,
                  ),
                OmniGroupRow(
                  key: const ValueKey('kho-manual-date'),
                  title: 'Ngày về kho',
                  value: dateText,
                  error: _errors['received_at'],
                  onTap: _busy ? null : _pickDate,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
