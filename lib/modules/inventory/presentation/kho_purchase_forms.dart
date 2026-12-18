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
import '../application/kho_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/inventory_models.dart' show MoneyAccount;
import '../domain/kho_models.dart';
import '../routes.dart';
import 'kho_new_goods_forms.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_catalog_ui.dart';
import 'widgets/kho_ui.dart';
import 'widgets/money_keypad_sheet.dart';

part 'kho_purchase_sheets.dart';
part 'kho_manual_unit_form.dart';
part 'kho_purchase_actions.dart';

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

  /// Người lập không có `kho.cost` (Bản Chính 5B-3): phiếu lưu không giá,
  /// không phí, không trả tiền; kế toán điền giá sau. Thu cũ đổi mới vẫn
  /// cần giá (trừ vào đơn).
  bool get _noPrice =>
      widget.order == null && !ref.read(khoInboundPermsProvider).cost;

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
    final priced = !_noPrice;
    if (!_lines.every((l) => l.ready(defaultKind, priced: priced))) {
      return false;
    }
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
    final noPrice = o == null && !ref.watch(khoInboundPermsProvider).cost;
    final unpriced =
        !noPrice && _lines.any((l) => l.model.trim().isNotEmpty && l.price < 1);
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
        : noPrice
        ? 'Lưu phiếu, chờ giá'
        : 'Lưu phiếu · ${KhoUi.vnd(_total)}';

    Widget lineRow(int i) {
      final l = _lines[i];
      final err = _errors['lines.$i'];
      return OmniMoneyRow(
        key: ValueKey('kho-pf-line-$i'),
        title: l.name.isEmpty ? '(Chưa có model)' : l.name,
        amount: !noPrice && l.price >= 1 ? KhoUi.vnd(l.price) : null,
        status: noPrice || l.price >= 1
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
        title: o == null && _buyback && !noPrice ? 'Trả tiền' : null,
        dividerIndent: 14,
        footer: noPrice
            ? 'Không nhập giá: kế toán điền giá sau; tới lúc đó ${Vocab.unit} đã '
                  'vào tồn nhưng chưa bán được.'
            : 'Phí chia đều vào giá vốn từng ${Vocab.unit}; ${Vocab.unit} cuối '
                  'nhận phần dư',
        children: [
          if (!noPrice)
            OmniGroupRow(
              key: const ValueKey('kho-pf-fee'),
              title: o == null ? 'Phí vận chuyển, bốc xếp' : 'Phí vận chuyển',
              value: KhoUi.vnd(_fee),
              error: _errors['fee'],
              onTap: _busy ? null : _pickFee,
            ),
          if (o == null) ...[
            if (!noPrice)
              OmniGroupRow(
                key: const ValueKey('kho-pf-paynow'),
                title: 'Trả ngay',
                value: KhoUi.vnd(_payNow),
                error: _payNow > _total
                    ? 'Không quá tổng phiếu ${KhoUi.vnd(_total)}'
                    : null,
                onTap: _busy ? null : _pickPayNow,
              ),
            if (_payNow > 0 && !noPrice) ...[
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

  /// Cho extension ở file part gọi setState (thành viên @protected của State).
  void _setState(VoidCallback fn) => setState(fn);
}
