import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/components/components.dart';
import '../../application/inventory_providers.dart';
import '../../application/kho_moi_providers.dart';
import '../../domain/inventory_format.dart';
import '../../domain/inventory_models.dart';
import '../../domain/kho_moi_adapters.dart';
import 'inventory_ui.dart';
import 'kho_moi_ui.dart';
import 'money_keypad_sheet.dart';

/// Kiểu bán trong sheet "Bán / Đặt trước".
enum SellKind { hold, order, append }

/// Mở sheet "Bán / Đặt trước" dùng chung (artifact app bản 7): giá chốt từng
/// cây, ô khách tìm tên / SĐT + tạo nhanh khách, kiểu Đặt trước / Tạo đơn ngay
/// / Thêm vào đơn đang mở, cọc. Xong thì hiện thông báo; trả true khi đã ghi.
///
/// [pickCount] khác null: nhóm model trong lô — chọn số cây (lấy [pickCount]
/// cây đầu của [units]). [allowRetail]: có công tắc "Để bán lẻ" (lô sắp về).
///
/// Đợt B (theo capability): chọn bậc giá (điền giá từng cây và từng dòng),
/// thêm dòng hàng số lượng khi tạo đơn (`items[]`), giữ hàng có ngày nhận cọc,
/// nguồn tiền, hạn giữ. [products]: mở từ Danh mục hàng với `units = []` để
/// bán riêng hàng số lượng.
///
/// [presale] (Kho mới, treo C): dòng "Còn mở bán trước" của một lô chưa về —
/// chọn số cây / chiếc mỗi dòng, gửi `lot_lines`. Đơn tạo xong có giá dưới
/// sàn (`price_warnings`) thì toast cảnh báo ở lại tới khi bấm.
Future<bool> openSellSheet(
  BuildContext context, {
  required List<InventoryUnit> units,
  String title = 'Bán / Đặt trước',
  bool allowRetail = false,
  int? pickCount,
  List<InvProduct> products = const [],
  bool khoMoi = false,
  List<PresaleLine> presale = const [],
}) async {
  final done = await showOmniSheet<SellDone>(
    context: context,
    guardInput: true,
    builder: (_) => SellSheet(
      units: units,
      title: title,
      allowRetail: allowRetail,
      pickCount: pickCount,
      products: products,
      khoMoi: khoMoi,
      presale: presale,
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
  }
  return true;
}

/// Kết quả tấm bán: câu báo + cảnh báo giá (dưới sàn / dưới vốn) nếu có.
class SellDone {
  const SellDone(this.message, {this.warning});
  final String message;
  final String? warning;
}

/// Câu cảnh báo giá sau khi tạo đơn (câu 39 + 41) — null khi không có dòng
/// nào dưới sàn / dưới vốn. Tiền đủ số.
String? priceWarningText(List<PriceWarning> ws, String Function(num?) vnd) {
  if (ws.isEmpty) return null;
  final parts = [
    for (final w in ws)
      w.belowFloor && w.floorPrice != null
          ? '${w.name} ${vnd(w.unitPrice)} (sàn ${vnd(w.floorPrice)})'
          : '${w.name} ${vnd(w.unitPrice)} (dưới giá vốn)',
  ];
  final floor = ws.any((w) => w.belowFloor);
  return '${floor ? 'Dưới giá sàn' : 'Dưới giá vốn'}: ${parts.join('; ')}.';
}

class SellSheet extends ConsumerStatefulWidget {
  const SellSheet({
    super.key,
    required this.units,
    this.title = 'Bán / Đặt trước',
    this.allowRetail = false,
    this.pickCount,
    this.products = const [],
    this.khoMoi = false,
    this.presale = const [],
  });

  final List<InventoryUnit> units;

  /// Dòng đặt trước theo lô (Kho mới): mỗi dòng chọn số lượng 0…còn mở.
  final List<PresaleLine> presale;

  /// Kho mới (`kho_moi`, rà soát 01/12/2026): giữ hàng luôn gắn một đơn như
  /// web `SellUnitsDialog` — chỉ Tạo đơn (có cọc = Đặt trước) / Thêm vào đơn
  /// đang mở; hàng mới chọn từ `/kho/items`. Không giữ hàng rời, không để bán
  /// lẻ, không bỏ giữ ở đây (nhả giữ làm ở đơn).
  final bool khoMoi;
  final String title;
  final bool allowRetail;
  final int? pickCount;

  /// Dòng hàng số lượng có sẵn khi mở (bán từ Danh mục hàng).
  final List<InvProduct> products;

  @override
  ConsumerState<SellSheet> createState() => _SellSheetState();
}

/// Một dòng hàng số lượng trong sheet bán.
class _Item {
  _Item(this.product, this.price);

  final InvProduct product;
  int qty = 1;
  int? price;
}

class _SellSheetState extends ConsumerState<SellSheet> {
  late final Map<String, int> _prices = {
    for (final u in widget.units) u.id: u.suggestedPrice.round(),
  };
  late int? _qty = widget.pickCount;
  InventoryCustomer? _customer;
  String _query = '';
  bool _creating = false;
  InventoryCustomer? _dup;
  final _name = TextEditingController();
  final _phone = TextEditingController();
  SellKind _kind = SellKind.hold;
  int _deposit = 0;
  late bool _retail = widget.units.length == 1 && widget.units.first.retailHold;
  bool _saving = false;

  // ---- Đợt B ----
  PriceTierKey? _tier;
  late final List<_Item> _items = [
    for (final p in widget.products)
      _Item(p, p.priceOf(PriceTierKey.retail)?.round()),
  ];
  DateTime? _paidAt;
  String? _account;
  DateTime? _expires;

  // ---- Kho mới: cọc đủ + hẹn giao (artifact Bán hàng Đợt 2 › App) ----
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

  int get _lotTotal => [
    for (final e in _lotQty.entries) e.value * (_lotPrice[e.key] ?? 0),
  ].fold(0, (a, b) => a + b);

  int get _lotCount => _lotQty.values.fold(0, (a, b) => a + b);

  // ---- Đợt 5 (câu 37): đơn mới chưa cọc bắt buộc "Giữ đến" ----
  DateTime? _holdUntil;

  /// Đã bấm tạo khi còn thiếu "Giữ đến": dòng đỏ.
  bool _tried = false;

  static const _methods = [
    ('cash', 'Tiền mặt'),
    ('transfer', 'Chuyển khoản'),
    ('card', 'Thẻ'),
  ];

  /// Tiền đủ số; Kho mới ký hiệu "₫" (câu 20), luồng cũ giữ "đ".
  String _vnd(num? n) => widget.khoMoi ? KhoUi.vnd(n) : InvUi.vnd(n);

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

  Map<String, Object?> _draft() => {
    'prices': {..._prices},
    'qty': _qty,
    'customer': _customer == null
        ? null
        : {
            'id': _customer!.id,
            'name': _customer!.name,
            'phone': _customer!.phone,
            'tier': _customer!.priceTier,
          },
    'creating': _creating,
    'name': _name.text,
    'phone': _phone.text,
    'kind': _kind.name,
    'deposit': _deposit,
    'retail': _retail,
    'tier': _tier?.wire,
    'items': [
      for (final i in _items)
        {'product': _productJson(i.product), 'qty': i.qty, 'price': i.price},
    ],
    'paidAt': _paidAt?.toIso8601String(),
    'account': _account,
    'expires': _expires?.toIso8601String(),
    'method': _method,
    'deliverOn': _deliverOn?.toIso8601String(),
    'note': _note,
    'holdUntil': _holdUntil?.toIso8601String(),
    'lotQty': {for (final e in _lotQty.entries) '${e.key}': e.value},
    'lotPrice': {for (final e in _lotPrice.entries) '${e.key}': e.value},
  };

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

  void _restore(Map<String, Object?> d) {
    final prices = d['prices'];
    final customer = d['customer'];
    final items = d['items'];
    _name.text = d['name'] as String? ?? '';
    _phone.text = d['phone'] as String? ?? '';
    setState(() {
      if (prices is Map) {
        for (final e in prices.entries) {
          if (_prices.containsKey(e.key) && e.value is num) {
            _prices[e.key as String] = (e.value as num).round();
          }
        }
      }
      if (widget.pickCount != null && d['qty'] is num) {
        _qty = (d['qty'] as num).toInt();
      }
      _customer = customer is Map
          ? InventoryCustomer(
              id: '${customer['id']}',
              name: '${customer['name']}',
              phone: customer['phone'] as String? ?? '',
              priceTier: customer['tier'] as String?,
            )
          : null;
      _creating = d['creating'] == true;
      _kind =
          SellKind.values.where((k) => k.name == d['kind']).firstOrNull ??
          _kind;
      _deposit = (d['deposit'] as num?)?.round() ?? 0;
      _retail = d['retail'] == true;
      _tier = PriceTierKey.parse(d['tier'] as String?);
      if (items is List) {
        _items
          ..clear()
          ..addAll([
            for (final i in items.whereType<Map<String, dynamic>>())
              if (i['product'] case final Map<String, dynamic> p)
                _Item(InvProduct.fromJson(p), (i['price'] as num?)?.round())
                  ..qty = (i['qty'] as num?)?.toInt() ?? 1,
          ]);
      }
      _paidAt = DateTime.tryParse('${d['paidAt']}');
      _account = d['account'] as String?;
      _expires = DateTime.tryParse('${d['expires']}');
      _method = d['method'] as String? ?? _method;
      _deliverOn = DateTime.tryParse('${d['deliverOn']}');
      _note = d['note'] as String? ?? '';
      _holdUntil = DateTime.tryParse('${d['holdUntil']}');
      if (d['lotQty'] case final Map<String, dynamic> q) {
        for (final e in q.entries) {
          final i = int.tryParse(e.key);
          if (i != null && _lotQty.containsKey(i) && e.value is num) {
            _lotQty[i] = (e.value as num).toInt();
          }
        }
      }
      if (d['lotPrice'] case final Map<String, dynamic> q) {
        for (final e in q.entries) {
          final i = int.tryParse(e.key);
          if (i != null && _lotPrice.containsKey(i)) {
            _lotPrice[i] = (e.value as num?)?.round();
          }
        }
      }
    });
  }

  /// Chọn / bỏ khách. Kho mới (Đợt 5, câu 39): giá điền theo loại khách —
  /// Đại lý → giá sỉ (thiếu sỉ thì lẻ), còn lại → giá lẻ; vẫn sửa tay được.
  /// App luôn gửi giá đã điền nên phải tự chọn bậc ở đây (API chỉ tự lấy
  /// giá sỉ khi giá bỏ trống).
  void _setCustomer(InventoryCustomer? c) {
    _customer = c;
    if (c == null || !widget.khoMoi) return;
    final k = c.isDealer ? PriceTierKey.wholesale : PriceTierKey.retail;
    _tier = k;
    for (final u in widget.units) {
      final p = u.tierPrice(k) ?? u.listPrice;
      if (p != null) _prices[u.id] = p.round();
    }
    for (final i in _items) {
      final p = i.product.priceOf(k) ?? i.product.priceOf(PriceTierKey.retail);
      if (p != null) i.price = p.round();
    }
    _setLotPrices(dealer: c.isDealer);
  }

  /// Đơn giá dòng đặt trước theo loại khách (như web: đổi lẻ ↔ sỉ thì giá
  /// đổi theo).
  void _setLotPrices({required bool dealer}) {
    for (var i = 0; i < widget.presale.length; i++) {
      final p = widget.presale[i].priceFor(dealer: dealer);
      if (p != null) _lotPrice[i] = p.round();
    }
  }

  String _summary() {
    final total =
        _chosen.fold<int>(0, (s, u) => s + (_prices[u.id] ?? 0)) +
        _items.fold<int>(0, (s, i) => s + i.qty * (i.price ?? 0)) +
        _lotTotal;
    return [
      ?_customer?.name,
      if (total > 0) _vnd(total),
      if (_deposit > 0) 'cọc ${_vnd(_deposit)}',
    ].join(' · ');
  }

  List<InventoryUnit> get _chosen => _qty == null
      ? widget.units
      : widget.units.take(_qty!.clamp(1, widget.units.length)).toList();

  /// Chỉ bán hàng số lượng (mở từ Danh mục hàng): không giữ được.
  bool get _onlyItems => widget.units.isEmpty && widget.presale.isEmpty;

  /// Hàng chưa về kho chỉ đặt trước được (API `from-units` đòi `in_stock`).
  bool get _incoming => _chosen.any((u) => u.place != UnitPlace.inStock);

  bool get _alreadyHeld =>
      widget.units.length == 1 &&
      widget.units.first.sale == UnitSale.reserved &&
      widget.pickCount == null;

  InventoryApi get _api => ref.read(inventoryApiProvider);

  DateTime get _today => ref.read(inventoryTodayProvider);

  List<(SellKind, String)> _kinds(List<OpenOrder> open) {
    final perms = ref.watch(inventoryPermsProvider);
    return [
      if (perms.reserve && !_onlyItems && !widget.khoMoi)
        (SellKind.hold, 'Đặt trước'),
      if (!_incoming && perms.sell)
        (SellKind.order, widget.khoMoi ? 'Tạo đơn' : 'Tạo đơn ngay'),
      if (!_incoming && perms.sell && _customer != null && open.isNotEmpty)
        (SellKind.append, 'Thêm vào ${open.first.code}'),
    ];
  }

  /// Dòng hàng số lượng chỉ đi kèm đơn (giữ hàng chỉ giữ cây).
  bool _canItems(SellKind kind) =>
      widget.presale.isEmpty &&
      (widget.khoMoi || ref.watch(inventoryPermsProvider).stockQty) &&
      !_incoming &&
      !_retail &&
      kind != SellKind.hold;

  void _pickTier(PriceTierKey k) {
    setState(() {
      _tier = k;
      for (final u in widget.units) {
        final p = u.tierPrice(k);
        if (p != null) _prices[u.id] = p.round();
      }
      for (final i in _items) {
        final p = i.product.priceOf(k);
        if (p != null) i.price = p.round();
      }
      _setLotPrices(dealer: k == PriceTierKey.wholesale);
    });
  }

  Future<void> _editLotPrice(int i) async {
    final l = widget.presale[i];
    final v = await showMoneyKeypad(
      context: context,
      title: 'Đơn giá',
      subtitle: l.label,
      initial: _lotPrice[i],
    );
    if (v != null && mounted) setState(() => _lotPrice[i] = v);
  }

  Future<void> _addItem() async {
    // Giữ provider tự huỷ sống trong lúc chờ (như `_pickLot` ở Tồn kho).
    final List<InvProduct> list;
    if (widget.khoMoi) {
      // Kho mới: mã còn bán của `/kho/items` (hết còn bán thì không chọn được).
      final sub = ref.listenManual(khoItemsProvider, (_, _) {});
      final items = await ref
          .read(khoItemsProvider.future)
          .catchError((_) => <KhoItem>[]);
      sub.close();
      list = [
        for (final i in items)
          if (!i.soldOut) khoItemAsProduct(i),
      ];
    } else {
      final sub = ref.listenManual(qtyProductsProvider, (_, _) {});
      list = await ref
          .read(qtyProductsProvider.future)
          .catchError((_) => <InvProduct>[]);
      sub.close();
    }
    if (!mounted) return;
    final taken = {for (final i in _items) i.product.id};
    final r = await showInvOptions<String>(
      context: context,
      title: 'Thêm hàng số lượng',
      options: [
        for (final p in list)
          if (!taken.contains(p.id))
            (p.id, '${p.code} · ${p.name} · ${p.onHand} ${p.unitLabel}'),
      ],
    );
    final p = list.where((x) => x.id == r?.value).firstOrNull;
    if (p == null || !mounted) return;
    final price = p.priceOf(_tier ?? PriceTierKey.retail);
    setState(() => _items.add(_Item(p, price?.round())));
  }

  Future<void> _editItemPrice(_Item i) async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Giá bán',
      subtitle: i.product.name,
      initial: i.price,
    );
    if (v != null && mounted) setState(() => i.price = v);
  }

  Future<void> _editPrice(InventoryUnit u) async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Giá chốt',
      subtitle: u.name,
      initial: _prices[u.id],
    );
    if (v != null) setState(() => _prices[u.id] = v);
  }

  Future<void> _editDeposit() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Cọc',
      initial: _deposit,
    );
    if (v != null) setState(() => _deposit = v);
  }

  Future<void> _pickPaidAt() async {
    final d = await pickOmniDate(
      context: context,
      initialDate: _paidAt ?? _today,
      firstDate: DateTime(2020),
      lastDate: _today,
      helpText: 'Ngày nhận cọc',
    );
    if (d != null && mounted) setState(() => _paidAt = d);
  }

  Future<void> _pickExpires() async {
    final d = await pickOmniDate(
      context: context,
      initialDate: _expires ?? _today.add(const Duration(days: 7)),
      firstDate: _today,
      lastDate: _today.add(const Duration(days: 365)),
      helpText: 'Hạn giữ',
    );
    if (d != null && mounted) setState(() => _expires = d);
  }

  Future<void> _pickDeliverOn() async {
    final d = await pickOmniDate(
      context: context,
      initialDate: _deliverOn ?? _today,
      firstDate: _today,
      lastDate: _today.add(const Duration(days: 365)),
      helpText: 'Hẹn giao',
    );
    if (d != null && mounted) setState(() => _deliverOn = d);
  }

  Future<void> _pickHoldUntil() async {
    final d = await pickOmniDate(
      context: context,
      initialDate: _holdUntil ?? _today.add(const Duration(days: 7)),
      firstDate: _today,
      lastDate: _today.add(const Duration(days: 365)),
      helpText: 'Giữ đến',
    );
    if (d != null && mounted) setState(() => _holdUntil = d);
  }

  Future<void> _editNote() async {
    final v = await showOmniPrompt(
      context: context,
      title: 'Ghi chú',
      confirmLabel: 'Xong',
      initialValue: _note,
      maxLength: 1000,
    );
    if (v != null && mounted) setState(() => _note = v.trim());
  }

  Future<void> _pickAccount(List<MoneyAccount> accounts) async {
    final r = await showInvOptions<String>(
      context: context,
      title: widget.khoMoi ? 'Tài khoản' : 'Nguồn tiền',
      options: [for (final a in accounts) (a.id, a.name)],
      selected: _account,
      allLabel: 'Chưa ghi nguồn',
    );
    if (r != null && mounted) setState(() => _account = r.value);
  }

  void _startCreate() {
    final q = _query.trim();
    final phone = InventoryFormat.looksLikePhone(q);
    _name.text = phone ? '' : q;
    _phone.text = phone ? q : '';
    setState(() {
      _creating = true;
      _dup = null;
    });
  }

  Future<void> _createCustomer({bool force = false}) async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      InvUi.toast(context, 'Nhập tên khách.');
      return;
    }
    setState(() => _saving = true);
    try {
      if (!force && _phone.text.trim().isNotEmpty) {
        final dup = await _api.customerByPhone(_phone.text);
        if (dup != null) {
          setState(() => _dup = dup);
          return;
        }
      }
      final c = await _api.createCustomer(name: name, phone: _phone.text);
      setState(() {
        _setCustomer(c);
        _creating = false;
        _dup = null;
      });
    } catch (e) {
      if (mounted) InvUi.toast(context, InvUi.error(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _release() async {
    setState(() => _saving = true);
    try {
      await _api.release([for (final u in widget.units) u.id]);
      bumpInventory(ref);
      if (mounted) Navigator.of(context).pop(const SellDone('Đã bỏ giữ.'));
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        InvUi.toast(context, InvUi.error(e));
      }
    }
  }

  Future<void> _save(
    SellKind kind,
    List<OpenOrder> open, {
    bool needHold = false,
  }) async {
    // Chưa cọc mà chưa có "Giữ đến": mở chọn ngày ngay, chọn xong thì tạo.
    if (needHold && _holdUntil == null) {
      setState(() => _tried = true);
      await _pickHoldUntil();
      if (_holdUntil == null || !mounted) return;
    }
    final units = _chosen;
    final ids = [for (final u in units) u.id];
    final prices = {for (final u in units) u.id: _prices[u.id] ?? 0};
    final n = units.length;
    final items = _canItems(kind)
        ? [
            for (final i in _items)
              if (i.qty > 0)
                SellItem(productId: i.product.id, qty: i.qty, price: i.price),
          ]
        : const <SellItem>[];
    final perms = ref.read(inventoryPermsProvider);
    final lotLines = [
      for (final e in _lotQty.entries)
        if (e.value > 0)
          ...widget.presale[e.key].toPayload(e.value, price: _lotPrice[e.key]),
    ];
    setState(() => _saving = true);
    try {
      String msg;
      String? warning;
      if (_retail) {
        await _api.reserve(unitIds: ids, retail: true);
        msg = 'Đã để bán lẻ $n cây.';
      } else if (kind == SellKind.hold) {
        final paid = _deposit > 0;
        await _api.reserve(
          unitIds: ids,
          customerId: _customer!.id,
          prices: prices,
          deposit: _deposit,
          // Đợt B: chỉ gửi khi API có phiếu giữ hàng.
          depositPaidAt: perms.reservations && paid
              ? InventoryFormat.isoDay(_paidAt ?? _today)
              : null,
          moneyAccountId: perms.reservations && paid ? _account : null,
          expiresAt: perms.reservations && _expires != null
              ? InventoryFormat.isoDay(_expires!)
              : null,
        );
        msg = 'Đã giữ $n cây cho ${_customer!.name}.';
      } else {
        final appendTo = kind == SellKind.append ? open.first : null;
        // Kho mới, đơn mới: cọc thành đợt thu "Cọc" (ngày, hình thức, tài
        // khoản) + hẹn giao + ghi chú, như web `SellUnitsDialog`.
        final full = widget.khoMoi && appendTo == null;
        final paid = full && _deposit > 0;
        final order = await _api.sell(
          customerId: _customer!.id,
          unitIds: ids,
          prices: prices,
          orderId: appendTo?.id,
          items: items,
          // Kho mới: cọc đi kèm đơn mới (Đặt trước = đơn có cọc, như web).
          deposit: full ? _deposit : null,
          depositPaidAt: paid
              ? InventoryFormat.isoDay(_paidAt ?? _today)
              : null,
          depositMethod: paid ? _method : null,
          depositAccountId: paid ? _account : null,
          deliverOn: full && _deliverOn != null
              ? InventoryFormat.isoDay(_deliverOn!)
              : null,
          note: full ? _note : null,
          holdUntil: needHold && _holdUntil != null
              ? InventoryFormat.isoDay(_holdUntil!)
              : null,
          lotLines: lotLines,
        );
        warning = priceWarningText(order.warnings, _vnd);
        final what = n > 0
            ? '$n cây'
            : lotLines.isNotEmpty
            ? '$_lotCount ${_lotCount == 1 ? 'dòng' : 'món'} đặt trước'
            : '${items.length} dòng';
        msg = appendTo != null
            ? 'Đã thêm $what vào đơn ${appendTo.code}.'
            : 'Đã tạo đơn ${order.code} cho ${_customer!.name}.';
      }
      bumpInventory(ref);
      if (mounted) Navigator.of(context).pop(SellDone(msg, warning: warning));
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        InvUi.toast(context, InvUi.error(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(inventoryPermsProvider);
    final units = _chosen;
    final open = _customer == null || _incoming
        ? const <OpenOrder>[]
        : ref.watch(openOrdersProvider(_customer!.id)).valueOrNull ??
              const <OpenOrder>[];
    final kinds = _kinds(open);
    final kind = kinds.any((k) => k.$1 == _kind)
        ? _kind
        : (kinds.isEmpty ? SellKind.hold : kinds.first.$1);
    final canItems = _canItems(kind);
    final items = canItems ? _items : const <_Item>[];
    final total =
        units.fold<int>(0, (s, u) => s + (_prices[u.id] ?? 0)) +
        items.fold<int>(0, (s, i) => s + i.qty * (i.price ?? 0)) +
        _lotTotal;
    final tiers = perms.products
        ? ref.watch(priceTiersProvider).valueOrNull ?? const <PriceTier>[]
        : const <PriceTier>[];
    final holdExtras = !_retail && kind == SellKind.hold && perms.reservations;
    // Kho mới, đơn mới: cọc đủ (số, ngày, tài khoản, hình thức) + hẹn giao.
    final khoFull = widget.khoMoi && kind == SellKind.order;
    final khoPaid = khoFull && _deposit > 0;
    final accounts = khoPaid
        ? ref.watch(orderMoneyAccountsProvider).valueOrNull ??
              const <MoneyAccount>[]
        : holdExtras && _deposit > 0 && perms.pay
        ? ref.watch(moneyAccountsProvider).valueOrNull ?? const <MoneyAccount>[]
        : const <MoneyAccount>[];
    final accountName = accounts
        .where((a) => a.id == _account)
        .map((a) => a.name)
        .firstOrNull;
    final label = _retail
        ? 'Để bán lẻ'
        : switch (kind) {
            SellKind.order => 'Tạo đơn',
            SellKind.append => 'Thêm vào đơn',
            SellKind.hold => 'Đặt trước',
          };
    final hasGoods =
        units.isNotEmpty || items.any((i) => i.qty > 0) || _lotCount > 0;
    // Cọc không vượt tổng đơn (như web `badDeposit`).
    final badDeposit = khoFull && _deposit > total;
    // Đợt 5 (câu 37): đơn mới chưa cọc giữ hàng tới ngày bắt buộc chọn; có
    // cọc thì giữ tới khi giao (không gửi).
    final needHold = khoFull && _deposit <= 0 && hasGoods;
    final missingHold = needHold && _holdUntil == null;
    final ready =
        !_saving &&
        (_retail || _customer != null) &&
        kinds.isNotEmpty &&
        hasGoods &&
        !badDeposit;
    final count = [
      if (units.isNotEmpty) '${units.length} cây',
      if (items.isNotEmpty) '${items.length} dòng',
      if (widget.presale.isNotEmpty)
        {
          for (final l in widget.presale)
            if (l.lotCode.isNotEmpty) l.lotCode,
        }.join(', '),
    ].where((x) => x.isNotEmpty).join(' · ');

    final main = FilledButton(
      key: const ValueKey('inv-sell-save'),
      onPressed: ready ? () => _save(kind, open, needHold: needHold) : null,
      // Nút mang số tiền ("<Việc> · <số tiền>"); để bán lẻ không có tiền.
      child: Text(!_retail && total > 0 ? '$label · ${_vnd(total)}' : label),
    );

    final Widget? qtyGroup = _qty != null && widget.units.length > 1
        ? OmniGroupSection(
            children: [
              OmniGroupRow(
                title: 'Số cây',
                trailing: InvStepper(
                  value: _qty!,
                  min: 1,
                  max: widget.units.length,
                  suffix: '/${widget.units.length}',
                  onChanged: (v) => setState(() => _qty = v),
                ),
              ),
            ],
          )
        : null;
    final Widget? tierPills = tiers.isNotEmpty && !_retail
        ? Wrap(
            key: const ValueKey('inv-sell-tiers'),
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final t in tiers)
                OmniChoicePill(
                  key: ValueKey('inv-sell-tier-${t.key.wire}'),
                  label: t.name!,
                  selected: _tier == t.key,
                  onTap: () => _pickTier(t.key),
                ),
            ],
          )
        : null;
    final Widget? priceGroup = units.isNotEmpty
        ? OmniGroupSection(
            title: widget.khoMoi ? 'Cây' : 'Giá chốt',
            children: [
              for (final u in units)
                OmniGroupRow(
                  key: ValueKey('inv-sell-price-${u.id}'),
                  title: u.name,
                  subtitle:
                      u.serial ??
                      (u.lineNo > 0 ? '#${u.lineNo}' : 'chưa có serial'),
                  value: _vnd(_prices[u.id]),
                  onTap: () => _editPrice(u),
                ),
            ],
          )
        : null;
    final Widget? itemsGroup = canItems
        ? OmniGroupSection(
            key: const ValueKey('inv-sell-items'),
            title: widget.khoMoi ? 'Hàng mới' : 'Hàng số lượng',
            children: [
              for (final i in _items)
                OmniGroupRow(
                  key: ValueKey('inv-sell-item-${i.product.id}'),
                  title: i.product.name,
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
                title: widget.khoMoi ? 'Thêm hàng mới' : 'Thêm hàng số lượng',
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
    final Widget? kindSeg = !_retail && kinds.length > 1
        ? OmniSegmented(
            labels: [for (final k in kinds) k.$2],
            index: kinds.indexWhere((k) => k.$1 == kind),
            onChanged: (i) => setState(() => _kind = kinds[i].$1),
          )
        : null;

    // Kho mới (artifact Bán hàng Đợt 2 › App › Bán / Đặt trước): Khách → kiểu
    // → Cây → Cọc (số, ngày nhận, tài khoản + hình thức) → Giữ và giao (hẹn
    // giao, ghi chú). Nút ghi tổng tiền nên không lặp dòng Tổng.
    final List<Widget> khoChildren = [
      ?qtyGroup,
      ..._customerSection(),
      ?kindSeg,
      ?tierPills,
      ?priceGroup,
      ?lotGroup,
      ?itemsGroup,
      if (khoFull) ...[
        OmniGroupSection(
          key: const ValueKey('inv-sell-deposit-group'),
          title: 'Cọc',
          children: [
            OmniGroupRow(
              key: const ValueKey('inv-sell-deposit'),
              title: 'Số tiền',
              subtitle: badDeposit ? 'Lớn hơn tổng đơn' : null,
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
          children: [
            if (needHold)
              OmniGroupRow(
                key: const ValueKey('inv-sell-hold-until'),
                title: 'Giữ đến',
                subtitle: _tried && missingHold
                    ? 'Chưa cọc: chọn ngày giữ hàng'
                    : null,
                destructive: _tried && missingHold,
                value: _holdUntil == null
                    ? 'Chọn'
                    : InventoryFormat.dmy(InventoryFormat.isoDay(_holdUntil!)),
                onTap: _pickHoldUntil,
              ),
            OmniGroupRow(
              key: const ValueKey('inv-sell-deliver-on'),
              title: 'Hẹn giao',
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
      draftKind: 'inventory.sell',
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
        footer: OmniTintedButtons(
          child: _alreadyHeld && perms.reserve && !widget.khoMoi
              ? Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        key: const ValueKey('inv-sell-release'),
                        onPressed: _saving ? null : _release,
                        child: const Text('Bỏ giữ'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: main),
                  ],
                )
              : main,
        ),
        children: widget.khoMoi
            ? khoChildren
            : [
                ?qtyGroup,
                ?tierPills,
                ?priceGroup,
                ?itemsGroup,
                if (widget.allowRetail && perms.reserve)
                  OmniGroupSection(
                    children: [
                      OmniGroupRow(
                        title: 'Để bán lẻ',
                        trailing: Switch.adaptive(
                          key: const ValueKey('inv-sell-retail'),
                          value: _retail,
                          onChanged: (v) => setState(() => _retail = v),
                        ),
                      ),
                    ],
                  ),
                if (!_retail) ..._customerSection(),
                ?kindSeg,
                if (!_retail && kind == SellKind.hold)
                  OmniGroupSection(
                    children: [
                      OmniGroupRow(
                        key: const ValueKey('inv-sell-deposit'),
                        title: 'Cọc',
                        value: InvUi.vnd(_deposit),
                        onTap: _editDeposit,
                      ),
                      if (holdExtras && _deposit > 0)
                        OmniGroupRow(
                          key: const ValueKey('inv-sell-paid-at'),
                          title: 'Ngày nhận cọc',
                          value: InventoryFormat.dmy(
                            InventoryFormat.isoDay(_paidAt ?? _today),
                          ),
                          onTap: _pickPaidAt,
                        ),
                      if (holdExtras && _deposit > 0 && perms.pay)
                        OmniGroupRow(
                          key: const ValueKey('inv-sell-account'),
                          title: 'Nguồn tiền',
                          value: accountName ?? 'Chọn',
                          onTap: () => _pickAccount(accounts),
                        ),
                      if (holdExtras)
                        OmniGroupRow(
                          key: const ValueKey('inv-sell-expires'),
                          title: 'Hạn giữ',
                          value: _expires == null
                              ? 'Chọn'
                              : InventoryFormat.dmy(
                                  InventoryFormat.isoDay(_expires!),
                                ),
                          onTap: _pickExpires,
                        ),
                    ],
                  ),
                OmniGroupSection(
                  children: [
                    OmniGroupRow(
                      key: const ValueKey('inv-sell-total'),
                      title: units.isNotEmpty && items.isEmpty
                          ? 'Tổng ${units.length} cây'
                          : 'Tổng',
                      trailing: InvValue(InvUi.vnd(total)),
                    ),
                  ],
                ),
              ],
      ),
    );
  }

  List<Widget> _customerSection() {
    final c = _customer;
    if (c != null) {
      return [
        OmniGroupSection(
          title: 'Khách',
          children: [
            OmniGroupRow(
              key: const ValueKey('inv-sell-customer'),
              icon: LucideIcons.user,
              title: c.name,
              subtitle: [
                c.phone.isEmpty ? 'chưa có SĐT' : c.phone,
                // Giá đã điền theo loại khách (câu 39).
                if (widget.khoMoi && c.isDealer) 'Đại lý · giá sỉ',
              ].join(' · '),
              value: 'Đổi',
              chevron: false,
              onTap: () => setState(() {
                _customer = null;
                _query = '';
              }),
            ),
          ],
        ),
      ];
    }
    if (_creating) {
      final dup = _dup;
      return [
        OmniGroupSection(
          title: 'Khách mới',
          children: [
            InvInputRow(
              label: 'Tên khách',
              controller: _name,
              fieldKey: const ValueKey('inv-new-name'),
              hint: 'Anh Bình',
            ),
            InvInputRow(
              label: 'Số điện thoại',
              controller: _phone,
              fieldKey: const ValueKey('inv-new-phone'),
              hint: '0909 …',
              phone: true,
              onChanged: (_) {
                if (_dup != null) setState(() => _dup = null);
              },
            ),
            if (dup != null) ...[
              OmniGroupRow(
                title: 'SĐT đã thuộc ${dup.name}',
                destructive: true,
                chevron: false,
              ),
              OmniGroupRow(
                icon: LucideIcons.user,
                title: 'Chọn khách này',
                onTap: () => setState(() {
                  _setCustomer(dup);
                  _creating = false;
                  _dup = null;
                }),
              ),
              OmniGroupRow.add(
                title: 'Vẫn tạo mới',
                onTap: _saving ? () {} : () => _createCustomer(force: true),
              ),
            ] else
              OmniGroupRow.add(
                key: const ValueKey('inv-new-save'),
                title: 'Tạo khách',
                onTap: _saving ? () {} : _createCustomer,
              ),
          ],
        ),
      ];
    }
    final results = ref.watch(customerSearchProvider(_query.trim()));
    final q = _query.trim();
    return [
      // Ô tìm nền xám đặc bo 10, không kính (spec §3.4).
      DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.onSurface.withValues(
            alpha: Theme.of(context).brightness == Brightness.dark ? .12 : .06,
          ),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: OmniSearchField(
            key: const ValueKey('inv-sell-customer-search'),
            hint: 'Tên hoặc SĐT khách',
            flat: true,
            dense: true,
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
      ),
      OmniGroupSection(
        children: [
          ...switch (results) {
            AsyncData(:final value) => [
              for (final c in value.take(4))
                OmniGroupRow(
                  key: ValueKey('inv-cust-${c.id}'),
                  icon: LucideIcons.user,
                  title: c.name,
                  subtitle: c.phone.isEmpty ? null : c.phone,
                  chevron: false,
                  onTap: () => setState(() => _setCustomer(c)),
                ),
              if (value.isEmpty && q.isEmpty)
                const OmniGroupRow(title: 'Không có khách khớp'),
            ],
            AsyncError() => [const OmniGroupRow(title: 'Không tải được khách')],
            _ => [const OmniGroupRow(title: 'Đang tìm…')],
          },
          OmniGroupRow.add(
            key: const ValueKey('inv-sell-new-customer'),
            title: q.isEmpty ? 'Tạo khách' : 'Tạo khách: $q',
            onTap: _startCreate,
          ),
        ],
      ),
    ];
  }
}
