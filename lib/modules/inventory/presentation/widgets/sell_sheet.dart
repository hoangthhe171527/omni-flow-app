import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/domain/industry_vocabulary.dart';
import '../../../../core/error/app_exception.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../../security/session/sales_policy.dart';
import '../../../../security/session/session_controller.dart';
import '../../../quotes/routes.dart';
import '../../application/inventory_providers.dart';
import '../../application/kho_providers.dart';
import '../../domain/inventory_format.dart';
import '../../domain/inventory_models.dart';
import '../../domain/kho_adapters.dart';
import '../../domain/sell_lines.dart';
import '../../domain/sell_money.dart';
import 'extra_line_sheet.dart';
import 'inventory_ui.dart';
import 'kho_ui.dart';
import 'money_keypad_sheet.dart';
import 'sell_errors.dart';
import 'sell_paste_sheet.dart';
import 'sell_unit_sheet.dart';

export 'sell_errors.dart';

part 'sell_sheet_customer.dart';
part 'sell_sheet_actions.dart';
part 'sell_sheet_money.dart';

/// Kiểu bán trong sheet "Bán / Đặt trước": đơn mới (có cọc = Đặt trước) hoặc
/// thêm vào đơn đang mở của khách.
enum SellKind { order, append }

/// Mở sheet "Bán / Đặt trước" dùng chung (Kho mới, artifact Bán hàng Đợt 2 ›
/// App): ô khách tìm tên / SĐT + tạo nhanh khách, kiểu Tạo đơn / Thêm vào đơn
/// đang mở, giá chốt từng cây, Hàng mới (`/kho/items`), cọc đủ (số, ngày,
/// tài khoản, hình thức), giữ đến, hẹn giao, ghi chú. Giữ hàng luôn gắn một
/// đơn như web `SellUnitsDialog` — không giữ rời, không bỏ giữ ở đây (nhả giữ
/// làm ở đơn). Xong thì hiện thông báo; trả true khi đã ghi.
///
/// [products]: dòng Hàng mới có sẵn khi mở (bán một mã từ Tồn kho, `units =
/// []`).
///
/// [presale] (treo C): dòng "Còn mở bán trước" của một lô chưa về — chọn số
/// cây / chiếc mỗi dòng, gửi `lot_lines`. Đơn tạo xong có giá dưới sàn
/// (`price_warnings`) thì toast cảnh báo ở lại tới khi bấm.
///
/// [quote]: soạn báo giá — cùng tấm, không cọc, không giữ hàng, không hẹn giao.
/// Lưu báo giá xong (kể cả từ tấm tạo đơn) thì mở báo giá đó.
Future<bool> openSellSheet(
  BuildContext context, {
  required List<InventoryUnit> units,
  String title = 'Bán / Đặt trước',
  List<InvProduct> products = const [],
  List<PresaleLine> presale = const [],
  bool quote = false,
}) async {
  final done = await showOmniSheet<SellDone>(
    context: context,
    guardInput: true,
    builder: (_) => SellSheet(
      units: units,
      title: title,
      products: products,
      presale: presale,
      quote: quote,
    ),
  );
  if (done == null) return false;
  if (context.mounted) {
    if (done.warning case final w?) {
      showOmniToast(
        context,
        '${done.message} $w',
        actionLabel: 'Đã hiểu',
        persist: true,
      );
    } else {
      InvUi.toast(context, done.message);
    }
    if (done.quoteId case final id? when id.isNotEmpty) {
      GoRouter.maybeOf(
        context,
      )?.pushNamed(QuotesRoutes.detail, pathParameters: {'quoteId': id});
    }
  }
  return true;
}

/// Kết quả tấm bán: câu báo + cảnh báo giá (dưới sàn / dưới vốn) nếu có.
class SellDone {
  const SellDone(this.message, {this.warning, this.quoteId});
  final String message;
  final String? warning;

  /// Báo giá vừa lưu (mở ngay sau khi đóng tấm).
  final String? quoteId;
}

class SellSheet extends ConsumerStatefulWidget {
  const SellSheet({
    super.key,
    required this.units,
    this.title = 'Bán / Đặt trước',
    this.products = const [],
    this.presale = const [],
    this.quote = false,
  });

  final List<InventoryUnit> units;

  /// Soạn báo giá thay cho tạo đơn.
  final bool quote;

  /// Dòng đặt trước theo lô: mỗi dòng chọn số lượng 0…còn mở.
  final List<PresaleLine> presale;
  final String title;

  /// Dòng Hàng mới có sẵn khi mở (bán một mã từ Tồn kho).
  final List<InvProduct> products;

  @override
  ConsumerState<SellSheet> createState() => _SellSheetState();
}

/// Một dòng Hàng mới trong sheet bán.
class _Item {
  _Item(this.product, this.price);

  final InvProduct product;
  int qty = 1;
  int? price;
}

class _SellSheetState extends ConsumerState<SellSheet> {
  /// Cây trong tấm: thêm bằng serial, gỡ ở sheet "Sửa cây" (Tạo đơn 9).
  late final List<InventoryUnit> _units = [...widget.units];

  /// Id cây Nguyên kiện (giao ngay, không vào xưởng — `intact_units`).
  final Set<String> _intact = {};

  /// Dòng khác (phí, phụ kiện gõ tay — `free_lines`).
  final List<SellExtra> _extras = [];

  late final Map<String, int> _prices = {
    for (final u in widget.units) u.id: u.suggestedPrice.round(),
  };
  InventoryCustomer? _customer;
  String _query = '';
  bool _creating = false;
  InventoryCustomer? _dup;
  final _name = TextEditingController();
  final _phone = TextEditingController();
  SellKind _kind = SellKind.order;
  int _deposit = 0;
  bool _saving = false;

  /// Bậc giá đã điền theo loại khách (Đại lý → sỉ, còn lại → lẻ).
  PriceTierKey? _tier;
  late final List<_Item> _items = [
    for (final p in widget.products)
      _Item(p, p.priceOf(PriceTierKey.retail)?.round()),
  ];
  DateTime? _paidAt;
  String? _account;

  // ---- Cọc đủ + hẹn giao (artifact Bán hàng Đợt 2 › App) ----
  /// Hình thức cọc (`deposit_method`), mặc định Chuyển khoản như web.
  String _method = 'transfer';
  DateTime? _deliverOn;
  String _note = '';

  // ---- Treo C: đặt trước theo lô — chỉ số dòng → số lượng / đơn giá ----
  late final Map<int, int> _lotQty = {
    // Một dòng duy nhất: chọn sẵn 1.
    for (var i = 0; i < widget.presale.length; i++)
      i: widget.presale.length == 1 ? 1 : 0,
  };
  late final Map<int, int?> _lotPrice = {
    for (var i = 0; i < widget.presale.length; i++)
      i: widget.presale[i].priceFor(dealer: false)?.round(),
  };

  int get _lotCount => _lotQty.values.fold(0, (a, b) => a + b);

  // ---- Đợt 5 (câu 37): đơn mới chưa cọc bắt buộc "Giữ đến" ----
  /// Điền sẵn hôm nay + N theo cài đặt công ty (08-GOP-Y §1.2); Không giới
  /// hạn thì null và không bao giờ gửi.
  DateTime? _holdUntil;

  // ---- KHO-2: Hóa đơn VAT của đơn mới (web TC-2) ----
  /// `null` = không xuất · `8` = 8% tiền hàng · `custom` = nhập tay.
  String? _vatMode;
  int? _vatAmount;

  /// Lỗi 422 theo ô của lượt gửi trước ([sellFieldErrors]) — hiện dưới đúng
  /// dòng, không chỉ toast.
  Map<String, String> _errors = const {};

  /// Đã bấm tạo khi còn thiếu "Giữ đến": dòng đỏ.
  bool _tried = false;

  static const _methods = [
    ('cash', 'Tiền mặt'),
    ('transfer', 'Chuyển khoản'),
    ('card', 'Thẻ'),
  ];

  /// Tiền đủ số, ký hiệu "₫" (câu 20).
  String _vnd(num? n) => KhoUi.vnd(n);

  @override
  void initState() {
    super.initState();
    final first = widget.units.firstOrNull;
    if (widget.units.length == 1 && first?.customerId != null) {
      _customer = InventoryCustomer(
        id: first!.customerId!,
        name: first.customerName ?? 'Khách',
      );
      _deposit = (first.deposit ?? 0).round();
    }
    _holdUntil = _policy.defaultHoldUntil(_today);
    _initial = jsonEncode(_draft());
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  // ---- Nháp (D16): sheet dài — có tiền ----
  late final String _initial;

  bool _dirty() => jsonEncode(_draft()) != _initial;

  static Map<String, Object?> _productJson(InvProduct p) => {
    'id': p.id,
    'code': p.code,
    'name': p.name,
    'category_id': p.categoryId,
    'category_name': p.categoryName,
    'unit': p.unit,
    'tracking': p.tracking.wire,
    'prices': {for (final e in p.prices.entries) e.key.wire: e.value},
    'fixed_cost': p.fixedCost,
    'on_hand': p.onHand,
    'available': p.available,
  };

  /// VAT theo [goods] (tiền hàng chưa VAT): 8% làm tròn đồng — cùng công thức
  /// server `OrderMoney::vatFor`; nhập tay thì đúng số đã nhập.
  int _vat(int goods) => switch (_vatMode) {
    '8' => (goods < 0 ? 0 : goods * 8 / 100).round(),
    'custom' => _vatAmount ?? 0,
    _ => 0,
  };

  static const _vatModes = [
    ('none', 'Không xuất'),
    ('8', 'Mặc định 8%'),
    // Tạo đơn 9: giá gõ là giá khách trả; máy tách tiền hàng + VAT 8%.
    ('incl', 'Đã gồm VAT'),
    ('custom', 'Tự nhập số tiền'),
  ];

  /// Bỏ lỗi các ô có khoá bắt đầu bằng [prefix].
  Map<String, String> _without(String prefix) => {
    for (final e in _errors.entries)
      if (!e.key.startsWith(prefix)) e.key: e.value,
  };

  List<InventoryUnit> get _chosen => _units;

  /// Khoá lỗi của một dòng cây ([SellLine.key]).
  String _unitKey(InventoryUnit u) => 'unit.${u.id}';

  /// Cây Dành bán lẻ khi khách đang chọn là đại lý (rỗng với khách lẻ).
  List<InventoryUnit> _retailBlocked(List<InventoryUnit> units) =>
      _customer?.isDealer == true
      ? [
          for (final u in units)
            if (u.retailOnly) u,
        ]
      : const [];

  /// Chỉ bán Hàng mới (mở từ một mã Hàng mới của Tồn kho).
  bool get _onlyItems => widget.units.isEmpty && widget.presale.isEmpty;

  /// Hàng chưa về kho không tạo đơn được (API `from-units` đòi `in_stock`).
  bool get _incoming => _chosen.any((u) => u.place != UnitPlace.inStock);

  InventoryApi get _api => ref.read(inventoryApiProvider);

  DateTime get _today => ref.read(inventoryTodayProvider);

  /// Giữ hàng đơn chưa cọc của công ty (`/auth/context` → `sales_policy`).
  SalesPolicy get _policy => ref.read(salesPolicyProvider);

  List<(SellKind, String)> _kinds(List<OpenOrder> open) {
    final perms = ref.watch(inventoryPermsProvider);
    return [
      if (widget.quote || (!_incoming && perms.sell))
        (SellKind.order, 'Tạo đơn mới'),
      if (!widget.quote &&
          !_incoming &&
          perms.sell &&
          _customer != null &&
          open.isNotEmpty)
        (SellKind.append, 'Thêm vào ${open.first.code}'),
    ];
  }

  /// Dòng Hàng mới đi kèm đơn (không đi kèm đặt trước theo lô).
  bool get _canItems => widget.presale.isEmpty && !_incoming;

  @override
  Widget build(BuildContext context) {
    final units = _chosen;
    final open = _customer == null || _incoming
        ? const <OpenOrder>[]
        : ref.watch(openOrdersProvider(_customer!.id)).valueOrNull ??
              const <OpenOrder>[];
    final kinds = _kinds(open);
    final kind = kinds.any((k) => k.$1 == _kind)
        ? _kind
        : (kinds.isEmpty ? SellKind.order : kinds.first.$1);
    final canItems = _canItems;
    final items = canItems ? _items : const <_Item>[];
    // Đơn mới: cọc đủ (số, ngày, tài khoản, hình thức) + hẹn giao + VAT.
    final khoFull = kind == SellKind.order;
    final kho = ref.watch(khoPermsProvider);
    // Vốn, lãi, dưới vốn: chỉ người có `kho.cost` (API vắng `cost` khi thiếu).
    final seeCost = kho.cost;
    // Tổng thanh toán = tiền hàng (chưa VAT) + VAT (chỉ đơn mới, web TC-2);
    // "Đã gồm VAT" thì tổng = đúng tổng giá đã gõ.
    final money = _totals(full: khoFull, seeCost: seeCost);
    final vat = money.vat;
    final grand = money.grand;
    // Hạn mức nợ (mục 3): đọc sẵn để "Tạo đơn" hỏi lại ngay khi cần.
    if (_customer != null && khoFull && !widget.quote) {
      ref.watch(sellCreditProvider(_customer!.id));
    }
    final missingVat = khoFull && _vatMode == 'custom' && _vatAmount == null;
    final khoPaid = khoFull && _deposit > 0;
    final accounts = khoPaid
        ? ref.watch(orderMoneyAccountsProvider).valueOrNull ??
              const <MoneyAccount>[]
        : const <MoneyAccount>[];
    final accountName = accounts
        .where((a) => a.id == _account)
        .map((a) => a.name)
        .firstOrNull;
    // Người không duyệt được đơn: đơn vào Chờ duyệt, hàng vẫn giữ ngay.
    final canApprove = ref.watch(accessProvider).can('orders.approve');
    final orderCount = sellOrderCount(_lines(money));
    final many = orderCount > 1 ? ' $orderCount đơn' : '';
    final label = widget.quote
        ? 'Lưu báo giá'
        : kind == SellKind.append
        ? 'Thêm vào đơn'
        : canApprove
        ? (many.isEmpty ? 'Tạo đơn' : 'Tạo$many')
        : 'Gửi duyệt$many';
    final hasGoods =
        units.isNotEmpty || items.any((i) => i.qty > 0) || _lotCount > 0;
    // Cọc không vượt tổng đơn (như web `badDeposit`).
    final badDeposit = khoFull && _deposit > grand;
    // Đợt 5 (câu 37): đơn mới chưa cọc giữ hàng tới ngày bắt buộc chọn; có
    // cọc thì giữ tới khi giao (không gửi).
    // Công ty chọn "Không giới hạn": không hỏi hạn, nhóm chỉ còn "Giao".
    final policy = ref.watch(salesPolicyProvider);
    final needHold =
        khoFull &&
        !widget.quote &&
        _deposit <= 0 &&
        hasGoods &&
        !policy.unlimited;
    final missingHold = needHold && _holdUntil == null;
    // Kho Đợt 3a KH-11 (như web `retailUnits`): khách đại lý không mua cây
    // Dành bán lẻ — khoá ngay khi chọn khách, không đợi 422 của server.
    final retailBlocked = _retailBlocked(units);
    final ready =
        !_saving &&
        _customer != null &&
        kinds.isNotEmpty &&
        hasGoods &&
        !badDeposit &&
        !missingVat &&
        retailBlocked.isEmpty;
    final count = [
      if (units.isNotEmpty) '${units.length} ${Vocab.unit}',
      if (items.isNotEmpty) '${items.length} dòng',
      if (_extras.isNotEmpty) '${_extras.length} dòng khác',
      if (widget.presale.isNotEmpty)
        {
          for (final l in widget.presale)
            if (l.lotCode.isNotEmpty) l.lotCode,
        }.join(', '),
    ].where((x) => x.isNotEmpty).join(' · ');

    final main = FilledButton(
      key: const ValueKey('inv-sell-save'),
      onPressed: ready
          ? () => widget.quote
                ? _saveQuote()
                : _save(kind, open, needHold: needHold, label: label)
          : null,
      // Nút mang số tiền ("<Việc> · <số tiền>").
      child: Text(
        grand > 0 ? '$label · ${_vnd(grand)}' : label,
        maxLines: 1,
        overflow: TextOverflow.fade,
        softWrap: false,
      ),
    );
    // "Lưu thành báo giá" (mục 5): nút chữ dưới nút chính, chỉ đơn mới — cùng
    // dòng và giá của tấm, không giữ hàng.
    final quote =
        khoFull &&
        !widget.quote &&
        !_incoming &&
        ref.watch(sellQuoteAllowedProvider);
    final Widget footer = quote
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              main,
              TextButton(
                key: const ValueKey('inv-sell-quote'),
                onPressed:
                    !_saving && _customer != null && hasGoods && !missingVat
                    ? _saveQuote
                    : null,
                child: const Text('Lưu thành báo giá'),
              ),
            ],
          )
        : main;

    // "Thêm nhiều cây bằng serial" (mục 7): người đọc được Kho, đơn không
    // đặt trước theo lô.
    final canPaste = kho.read && widget.presale.isEmpty && !_incoming;
    final unitsProfit = seeCost && units.any((u) => u.cost != null)
        ? units.fold<int>(
            0,
            (a, u) => a + (_prices[u.id] ?? 0) - (u.cost ?? 0).round(),
          )
        : null;
    final Widget? priceGroup = units.isNotEmpty || canPaste
        ? OmniGroupSection(
            key: const ValueKey('inv-sell-units'),
            title: units.isEmpty
                ? Vocab.unitCap
                : '${Vocab.unitCap} · ${units.length}',
            trailingTitle: unitsProfit == null
                ? null
                : _SellSum('lãi ${sellSigned(unitsProfit)}'),
            children: [
              for (final (n, u) in units.indexed)
                if (_flagOf(u, seeCost: seeCost) case final flag)
                  OmniGroupRow(
                    error:
                        _errors[_unitKey(u)] ??
                        (n == 0 ? _errors['units'] : null) ??
                        (flag == null ? null : _flagText(u, flag)),
                    key: ValueKey('inv-sell-price-${u.id}'),
                    title: u.name,
                    subtitle: [
                      u.serial ??
                          (u.lineNo > 0 ? '#${u.lineNo}' : 'chưa có serial'),
                      if (seeCost && u.cost != null)
                        'vốn ${_vnd(u.cost)} · lãi '
                            '${sellSigned((_prices[u.id] ?? 0) - u.cost!.round())}',
                      if (_intact.contains(u.id)) 'Nguyên kiện',
                      if (retailBlocked.contains(u))
                        'Dành bán lẻ, khách đại lý không mua được'
                      else if (u.retailOnly)
                        'Dành bán lẻ',
                    ].join(' · '),
                    destructive: retailBlocked.contains(u),
                    value: _vnd(_prices[u.id]),
                    onTap: () =>
                        _editUnit(u, seeCost: seeCost, canIntact: kho.write),
                  ),
              if (canPaste)
                OmniGroupRow.add(
                  key: const ValueKey('inv-sell-paste'),
                  title: 'Thêm nhiều ${Vocab.unit} bằng serial',
                  icon: LucideIcons.clipboardList,
                  onTap: _pasteUnits,
                ),
            ],
          )
        : null;
    // Dòng khác (mục 4): phí, phụ kiện gõ tay — không chạm kho.
    final extrasTotal = _extras.fold<int>(0, (a, x) => a + x.amount);
    final Widget? extrasGroup = _incoming
        ? null
        : OmniGroupSection(
            key: const ValueKey('inv-sell-extras'),
            title: _extras.isEmpty
                ? 'Dòng khác'
                : 'Dòng khác · ${_extras.length}',
            trailingTitle: _extras.isEmpty ? null : _SellSum(_vnd(extrasTotal)),
            children: [
              for (final (i, x) in _extras.indexed)
                OmniGroupRow(
                  key: ValueKey('inv-sell-extra-$i'),
                  title: x.name,
                  error: _errors['extra.$i'],
                  subtitle: extraLineSubtitle(x),
                  value: _vnd(x.amount),
                  onTap: () => _editExtra(i, seeCost: seeCost),
                ),
              OmniGroupRow.add(
                key: const ValueKey('inv-sell-add-extra'),
                title: 'Thêm dòng khác',
                onTap: () => _addExtra(seeCost: seeCost),
              ),
            ],
          );
    final Widget? itemsGroup = canItems
        ? OmniGroupSection(
            key: const ValueKey('inv-sell-items'),
            title: 'Hàng mới',
            children: [
              for (final i in _items)
                OmniGroupRow(
                  key: ValueKey('inv-sell-item-${i.product.id}'),
                  title: i.product.name,
                  error: _errors['item.${_items.indexOf(i)}'],
                  subtitle:
                      '${_vnd(i.price)} / ${i.product.unitLabel} · '
                      'còn ${i.product.onHand}',
                  chevron: false,
                  onTap: () => _editItemPrice(i),
                  trailing: InvStepper(
                    value: i.qty,
                    // Về 0 là bỏ dòng.
                    min: 0,
                    max: 100000,
                    onChanged: (v) => setState(() {
                      if (v <= 0) {
                        _items.remove(i);
                      } else {
                        i.qty = v;
                      }
                    }),
                  ),
                ),
              OmniGroupRow.add(
                key: const ValueKey('inv-sell-add-item'),
                title: 'Thêm hàng mới',
                onTap: _addItem,
              ),
            ],
          )
        : null;
    // Đặt trước theo lô (treo C, như web #190): mỗi dòng lô · dự kiến · còn
    // mở, số lượng 0…còn mở, đơn giá theo loại khách (chạm để sửa).
    final Widget? lotGroup = widget.presale.isEmpty
        ? null
        : OmniGroupSection(
            key: const ValueKey('inv-sell-lots'),
            title: 'Đặt trước theo lô',
            children: [
              for (final (i, l) in widget.presale.indexed)
                OmniGroupRow(
                  key: ValueKey('inv-sell-lot-$i'),
                  title: l.label,
                  error: _errors['lot.$i'],
                  subtitle: [
                    if (l.lotCode.isNotEmpty) l.lotCode,
                    if (l.eta != null) 'dự kiến ${KhoUi.dayMonth(l.eta)}',
                    'còn ${l.open}',
                    _vnd(_lotPrice[i]),
                  ].join(' · '),
                  chevron: false,
                  onTap: () => _editLotPrice(i),
                  trailing: InvStepper(
                    value: _lotQty[i] ?? 0,
                    min: 0,
                    max: l.open,
                    onChanged: (v) => setState(() => _lotQty[i] = v),
                  ),
                ),
            ],
          );
    final Widget? kindSeg = kinds.length > 1
        ? OmniSegmented(
            labels: [for (final k in kinds) k.$2],
            index: kinds.indexWhere((k) => k.$1 == kind),
            onChanged: (i) => setState(() => _kind = kinds[i].$1),
          )
        : null;

    // Artifact Bán hàng Đợt 2 › App › Bán / Đặt trước: Khách → kiểu → Cây →
    // Cọc (số, ngày nhận, tài khoản + hình thức) → Giữ và giao (hẹn giao, ghi
    // chú). Nút ghi tổng tiền nên không lặp dòng Tổng.
    final tier = _tier ?? PriceTierKey.retail;
    // "Giá theo · Giá lẻ / Giá sỉ" (web `setTier`): một chạm điền lại giá.
    final Widget tierRow = OmniGroupSection(
      key: const ValueKey('inv-sell-tier'),
      children: [
        OmniGroupRow(
          title: 'Giá theo',
          chevron: false,
          trailing: Wrap(
            spacing: 6,
            children: [
              for (final (k, name) in const [
                (PriceTierKey.retail, 'Giá lẻ'),
                (PriceTierKey.wholesale, 'Giá sỉ'),
              ])
                OmniChoicePill(
                  key: ValueKey('inv-sell-tier-${k.wire}'),
                  label: name,
                  selected: tier == k,
                  onTap: _saving ? null : () => setState(() => _setTier(k)),
                ),
            ],
          ),
        ),
      ],
    );
    // Hóa đơn VAT (chỉ Tạo đơn mới — thêm vào đơn có sẵn ghi ở trang đơn).
    final Widget vatGroup = OmniGroupSection(
      key: const ValueKey('inv-sell-vat-group'),
      children: [
        OmniGroupRow(
          key: const ValueKey('inv-sell-vat'),
          title: 'Xuất hóa đơn VAT',
          subtitle: _vatMode == null || _vatMode == 'incl'
              ? null
              : 'Đơn giá đã nhập là giá chưa VAT. Tổng thanh toán = tiền hàng '
                    '+ VAT.',
          value: switch (_vatMode) {
            '8' => 'Mặc định 8% · ${_vnd(vat)}',
            'incl' => 'Đã gồm VAT',
            'custom' => 'Tự nhập · ${_vnd(_vatAmount ?? 0)}',
            _ => 'Không xuất',
          },
          error: _errors['vat'] ?? (missingVat ? 'Nhập số tiền VAT.' : null),
          onTap: _saving ? null : _pickVat,
        ),
        // "Đã gồm VAT" (mục 8): máy tách tiền hàng + VAT 8%, tổng giữ nguyên.
        if (money.split case final split?) ...[
          OmniGroupRow(
            key: const ValueKey('inv-sell-vat-goods'),
            title: 'Tiền hàng chưa VAT',
            value: _vnd(split.goods),
            chevron: false,
          ),
          OmniGroupRow(
            key: const ValueKey('inv-sell-vat-amount'),
            title: 'VAT ${SellMoney.vatInclRate}%',
            value: _vnd(split.vat),
            chevron: false,
          ),
        ],
      ],
    );
    // Tổng (mục 2): tổng thanh toán + lợi nhuận dự kiến (gồm VAT) — chỉ người
    // xem được vốn; người khác đọc tổng trên nút.
    final profit = money.profit;
    final Widget? totalGroup = profit != null && hasGoods && !widget.quote
        ? OmniGroupSection(
            key: const ValueKey('inv-sell-total'),
            title: 'Tổng',
            children: [
              OmniGroupRow(
                key: const ValueKey('inv-sell-grand'),
                title: 'Tổng thanh toán',
                value: _vnd(grand),
                chevron: false,
              ),
              OmniGroupRow(
                key: const ValueKey('inv-sell-profit'),
                title: 'Lợi nhuận dự kiến',
                chevron: false,
                trailing: Text(
                  sellSigned(profit),
                  style: OmniType.body.copyWith(
                    color: profit >= 0
                        ? OmniColors.successTextOf(context)
                        : OmniColors.dangerTextOf(context),
                    fontFeatures: OmniType.tabular,
                  ),
                ),
              ),
            ],
          )
        : null;

    final List<Widget> children = [
      ..._customerSection(),
      ?kindSeg,
      if (kind == SellKind.append)
        Text(
          'Thêm vào đơn có sẵn: ghi cọc ở trang đơn.',
          key: const ValueKey('inv-sell-append-hint'),
          style: invMuted(context),
        ),
      if (khoFull && !widget.quote && (orderCount > 1 || !canApprove))
        Text(
          [
            if (orderCount > 1)
              'Hàng của nhiều lô tách thành $orderCount đơn, mỗi lô một đơn.',
            if (!canApprove) 'Đơn chờ quản lý duyệt. Hàng được giữ ngay.',
          ].join(' '),
          key: const ValueKey('inv-sell-order-hint'),
          style: invMuted(context),
        ),
      if (units.isNotEmpty || items.isNotEmpty || widget.presale.isNotEmpty)
        tierRow,
      ?priceGroup,
      ?lotGroup,
      ?itemsGroup,
      ?extrasGroup,
      if (khoFull) vatGroup,
      ?totalGroup,
      if (widget.quote)
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('inv-sell-note'),
              title: 'Ghi chú',
              subtitle: _note.isEmpty ? null : _note,
              value: _note.isEmpty ? 'Thêm' : null,
              onTap: _editNote,
            ),
          ],
        ),
      if (khoFull && !widget.quote) ...[
        OmniGroupSection(
          key: const ValueKey('inv-sell-deposit-group'),
          title: 'Cọc',
          children: [
            OmniGroupRow(
              key: const ValueKey('inv-sell-deposit'),
              title: 'Số tiền',
              subtitle: badDeposit ? 'Lớn hơn tổng đơn' : null,
              error: _errors['deposit'],
              value: _vnd(_deposit),
              onTap: _editDeposit,
            ),
            if (khoPaid) ...[
              OmniGroupRow(
                key: const ValueKey('inv-sell-paid-at'),
                title: 'Ngày nhận',
                value: _paidAt == null || _paidAt == _today
                    ? 'Hôm nay, ${InventoryFormat.dmy(InventoryFormat.isoDay(_today)).substring(0, 5)}'
                    : InventoryFormat.dmy(InventoryFormat.isoDay(_paidAt!)),
                onTap: _pickPaidAt,
              ),
              OmniGroupRow(
                key: const ValueKey('inv-sell-account'),
                title: 'Tài khoản',
                value: accountName ?? 'Chọn',
                onTap: () => _pickAccount(accounts),
              ),
            ],
          ],
        ),
        if (khoPaid)
          // Ô chọn theo chữ, tự xuống dòng (như Ghi thu): "Chuyển khoản"
          // không vừa một phần ba hàng ở chữ lớn.
          Wrap(
            key: const ValueKey('inv-sell-method'),
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (wire, name) in _methods)
                OmniChoicePill(
                  key: ValueKey('inv-sell-method-$wire'),
                  label: name,
                  selected: _method == wire,
                  onTap: () => setState(() => _method = wire),
                ),
            ],
          ),
        OmniGroupSection(
          key: const ValueKey('inv-sell-deliver-group'),
          title: needHold ? 'Giữ và giao' : 'Giao',
          footer: needHold ? policy.capHint : null,
          children: [
            if (needHold)
              OmniGroupRow(
                key: const ValueKey('inv-sell-hold-until'),
                title: 'Giữ đến',
                subtitle: _tried && missingHold
                    ? 'Chưa cọc: chọn ngày giữ hàng'
                    : null,
                destructive: _tried && missingHold,
                error: _errors['hold'],
                value: _holdUntil == null
                    ? 'Chọn'
                    : InventoryFormat.dmy(InventoryFormat.isoDay(_holdUntil!)),
                onTap: _pickHoldUntil,
              ),
            OmniGroupRow(
              key: const ValueKey('inv-sell-deliver-on'),
              title: 'Hẹn giao',
              error: _errors['deliver'],
              value: _deliverOn == null
                  ? 'Chọn'
                  : InventoryFormat.dmy(InventoryFormat.isoDay(_deliverOn!)),
              onTap: _pickDeliverOn,
            ),
            OmniGroupRow(
              key: const ValueKey('inv-sell-note'),
              title: 'Ghi chú',
              subtitle: _note.isEmpty ? null : _note,
              value: _note.isEmpty ? 'Thêm' : null,
              onTap: _editNote,
            ),
          ],
        ),
      ],
    ];

    return OmniSheetGuard(
      draftKind: widget.quote ? 'inventory.quote' : 'inventory.sell',
      draftScope: [
        for (final u in widget.units) u.id,
        for (final p in widget.products) p.id,
        for (final l in widget.presale) '${l.lotId}:${l.nid ?? l.label}',
      ].join(','),
      listenable: Listenable.merge([_name, _phone]),
      isDirty: _dirty,
      toDraft: _draft,
      onRestore: _restore,
      summary: _summary,
      child: OmniSheetBody(
        header: OmniSheetHeader(
          title: _onlyItems && widget.title == 'Bán / Đặt trước'
              ? 'Bán hàng'
              : widget.title,
          subtitle: count.isEmpty ? null : count,
        ),
        footer: OmniTintedButtons(child: footer),
        children: children,
      ),
    );
  }

  /// Cho extension ở file part gọi setState (thành viên @protected của State).
  void _setState(VoidCallback fn) => setState(fn);
}
