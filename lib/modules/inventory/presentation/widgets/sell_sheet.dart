import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/domain/industry_vocabulary.dart';
import '../../../../core/error/app_exception.dart';
import '../../../../design/components/components.dart';
import '../../../../security/session/sales_policy.dart';
import '../../application/inventory_providers.dart';
import '../../application/kho_moi_providers.dart';
import '../../domain/inventory_format.dart';
import '../../domain/inventory_models.dart';
import '../../domain/kho_moi_adapters.dart';
import 'inventory_ui.dart';
import 'kho_moi_ui.dart';
import 'money_keypad_sheet.dart';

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
Future<bool> openSellSheet(
  BuildContext context, {
  required List<InventoryUnit> units,
  String title = 'Bán / Đặt trước',
  List<InvProduct> products = const [],
  List<PresaleLine> presale = const [],
}) async {
  final done = await showOmniSheet<SellDone>(
    context: context,
    guardInput: true,
    builder: (_) => SellSheet(
      units: units,
      title: title,
      products: products,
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

/// Câu lỗi khi tạo / thêm vào đơn. 422 của khách đại lý (Kho Đợt 3a KH-11,
/// thiết kế D:605/636): cây dành bán lẻ (`unit_ids`, một câu mỗi cây) và
/// hàng mới vượt phần đại lý (`items.N.qty`) — ghép đủ mọi câu, không chỉ
/// câu đầu ("… (and 1 more error)" của Laravel). Lỗi khác: câu của server.
String sellErrorText(Object e) {
  if (e is ValidationException) {
    final keys = e.errors.keys.where(
      (k) => k == 'unit_ids' || RegExp(r'^items\.\d+\.qty$').hasMatch(k),
    );
    final msgs = [
      for (final k in keys) ...?e.errors[k],
    ].where((m) => m.trim().isNotEmpty).toSet();
    if (msgs.isNotEmpty) return msgs.join('\n');
  }
  return InvUi.error(e);
}

/// Lỗi 422 của `POST /orders/from-units` gắn về dòng của sheet (như web
/// `SellUnitsDialog`): `units` (cây — `unit_ids`, `unit_ids.N`, `prices.*`),
/// `item.N` (dòng hàng mới — `items.N.*`), `lot.N` (dòng đặt trước — qua
/// [lotIndex] của `lot_lines.N.*`), `vat` (`vat_amount` / `vat_mode`),
/// `deposit` (`deposit*`), `hold` (`hold_until`), `deliver` (`deliver_on`).
/// Khoá lạ thì không gắn — chỗ gọi báo bằng toast.
Map<String, String> sellFieldErrors(
  ValidationException e, {
  required int items,
  List<int> lotIndex = const [],
}) {
  final out = <String, String>{};
  void put(String key, List<String>? msgs) {
    final m = msgs?.where((x) => x.trim().isNotEmpty).firstOrNull;
    if (m != null) out.putIfAbsent(key, () => m);
  }

  for (final MapEntry(:key, :value) in e.errors.entries) {
    if (key == 'unit_ids' ||
        key.startsWith('unit_ids.') ||
        key.startsWith('prices')) {
      put('units', value);
    } else if (RegExp(r'^items\.(\d+)').firstMatch(key) case final m?) {
      final i = int.parse(m.group(1)!);
      if (i < items) put('item.$i', value);
    } else if (RegExp(r'^lot_lines\.(\d+)').firstMatch(key) case final m?) {
      final n = int.parse(m.group(1)!);
      if (n < lotIndex.length) put('lot.${lotIndex[n]}', value);
    } else if (key == 'vat_amount' || key == 'vat_mode') {
      put('vat', value);
    } else if (key.startsWith('deposit')) {
      put('deposit', value);
    } else if (key == 'hold_until') {
      put('hold', value);
    } else if (key == 'deliver_on') {
      put('deliver', value);
    }
  }
  return out;
}

class SellSheet extends ConsumerStatefulWidget {
  const SellSheet({
    super.key,
    required this.units,
    this.title = 'Bán / Đặt trước',
    this.products = const [],
    this.presale = const [],
  });

  final List<InventoryUnit> units;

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

  int get _lotTotal => [
    for (final e in _lotQty.entries) e.value * (_lotPrice[e.key] ?? 0),
  ].fold(0, (a, b) => a + b);

  int get _lotCount => _lotQty.values.fold(0, (a, b) => a + b);

  // ---- Đợt 5 (câu 37): đơn mới chưa cọc bắt buộc "Giữ đến" ----
  /// Điền sẵn hôm nay + N theo cài đặt công ty (08-GOP-Y §1.2); Không giới
  /// hạn thì null và không bao giờ gửi.
  DateTime? _holdUntil;

  // ---- KHO-2: Hóa đơn VAT của đơn mới (web TC-2) ----
  /// `null` = không xuất · `8` = 8% tiền hàng · `custom` = nhập tay.
  String? _vatMode;
  int? _vatAmount;

  /// Lỗi 422 theo ô của lượt gửi trước (`unit_ids`, `items.N.qty`,
  /// `lot_lines.N.*`, `vat_*`, `deposit*`, `hold_until`, `deliver_on`) —
  /// hiện dưới đúng dòng, không chỉ toast.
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

  Map<String, Object?> _draft() => {
    'prices': {..._prices},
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
    'tier': _tier?.wire,
    'items': [
      for (final i in _items)
        {'product': _productJson(i.product), 'qty': i.qty, 'price': i.price},
    ],
    'paidAt': _paidAt?.toIso8601String(),
    'account': _account,
    'method': _method,
    'deliverOn': _deliverOn?.toIso8601String(),
    'note': _note,
    'holdUntil': _holdUntil?.toIso8601String(),
    'vatMode': _vatMode,
    'vatAmount': _vatAmount,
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
      _method = d['method'] as String? ?? _method;
      _deliverOn = DateTime.tryParse('${d['deliverOn']}');
      _note = d['note'] as String? ?? '';
      _holdUntil = DateTime.tryParse('${d['holdUntil']}');
      _vatMode = d['vatMode'] as String?;
      _vatAmount = (d['vatAmount'] as num?)?.round();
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

  /// Chọn / bỏ khách. Đợt 5 (câu 39): giá điền theo loại khách —
  /// Đại lý → giá sỉ (thiếu sỉ thì lẻ), còn lại → giá lẻ; vẫn sửa tay được.
  /// App luôn gửi giá đã điền nên phải tự chọn bậc ở đây (API chỉ tự lấy
  /// giá sỉ khi giá bỏ trống).
  void _setCustomer(InventoryCustomer? c) {
    _customer = c;
    if (c == null) return;
    _setTier(c.isDealer ? PriceTierKey.wholesale : PriceTierKey.retail);
  }

  /// "Giá theo · Giá lẻ / Giá sỉ" (web `setTier`): điền lại giá mọi dòng theo
  /// bậc; dòng thiếu giá bậc đó giữ giá đang có.
  void _setTier(PriceTierKey k) {
    _tier = k;
    final dealer = k == PriceTierKey.wholesale;
    for (final u in widget.units) {
      final p = u.tierPrice(k) ?? (dealer ? null : u.listPrice);
      if (p != null) _prices[u.id] = p.round();
    }
    for (final i in _items) {
      final p = i.product.priceOf(k) ?? i.product.priceOf(PriceTierKey.retail);
      if (p != null) i.price = p.round();
    }
    _setLotPrices(dealer: dealer);
  }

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
    ('custom', 'Tự nhập số tiền'),
  ];

  Future<void> _pickVat() async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Xuất hóa đơn VAT',
      options: _vatModes,
      selected: _vatMode ?? 'none',
    );
    final v = r?.value;
    if (v == null || !mounted) return;
    if (v == 'custom') {
      final amt = await showMoneyKeypad(
        context: context,
        title: 'Số tiền VAT (đ)',
        initial: _vatAmount,
      );
      if (amt == null || !mounted) return;
      setState(() {
        _vatMode = 'custom';
        _vatAmount = amt;
        _errors = _without('vat');
      });
      return;
    }
    setState(() {
      _vatMode = v == 'none' ? null : v;
      _errors = _without('vat');
    });
  }

  /// Bỏ lỗi các ô có khoá bắt đầu bằng [prefix].
  Map<String, String> _without(String prefix) => {
    for (final e in _errors.entries)
      if (!e.key.startsWith(prefix)) e.key: e.value,
  };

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
      if (total > 0) _vnd(total + _vat(total)),
      if (_deposit > 0) 'cọc ${_vnd(_deposit)}',
    ].join(' · ');
  }

  List<InventoryUnit> get _chosen => widget.units;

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
      if (!_incoming && perms.sell) (SellKind.order, 'Tạo đơn mới'),
      if (!_incoming && perms.sell && _customer != null && open.isNotEmpty)
        (SellKind.append, 'Thêm vào ${open.first.code}'),
    ];
  }

  /// Dòng Hàng mới đi kèm đơn (không đi kèm đặt trước theo lô).
  bool get _canItems => widget.presale.isEmpty && !_incoming;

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
    // Mã còn bán của `/kho/items` (hết còn bán thì không chọn được). Giữ
    // provider tự huỷ sống trong lúc chờ.
    final sub = ref.listenManual(khoItemsProvider, (_, _) {});
    final items = await ref
        .read(khoItemsProvider.future)
        .catchError((_) => <KhoItem>[]);
    sub.close();
    final list = [
      for (final i in items)
        if (!i.soldOut) khoItemAsProduct(i),
    ];
    if (!mounted) return;
    final taken = {for (final i in _items) i.product.id};
    final r = await showInvOptions<String>(
      context: context,
      title: 'Thêm hàng mới',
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
    final policy = _policy;
    // Chế độ N ngày: lịch dừng ở hôm nay + N (máy chủ chặn ngày xa hơn).
    final d = await pickOmniDate(
      context: context,
      initialDate: policy.clampHold(
        _holdUntil ??
            policy.defaultHoldUntil(_today) ??
            _today.add(const Duration(days: SalesPolicy.defaultHoldDays)),
        _today,
      ),
      firstDate: _today,
      lastDate: policy.holdLastDate(_today),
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
      title: 'Tài khoản',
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
    final items = _canItems
        ? [
            for (final i in _items)
              if (i.qty > 0)
                SellItem(productId: i.product.id, qty: i.qty, price: i.price),
          ]
        : const <SellItem>[];
    // `lotIndex[N]` = dòng hộp của `lot_lines.N` (gắn lỗi 422 về đúng dòng).
    final lotIndex = <int>[];
    final lotLines = <Map<String, Object?>>[];
    for (final e in _lotQty.entries) {
      if (e.value <= 0) continue;
      final rows = widget.presale[e.key].toPayload(
        e.value,
        price: _lotPrice[e.key],
      );
      lotLines.addAll(rows);
      lotIndex.addAll(List.filled(rows.length, e.key));
    }
    setState(() {
      _saving = true;
      _errors = const {};
    });
    try {
      final appendTo = kind == SellKind.append ? open.first : null;
      // Đơn mới: cọc thành đợt thu "Cọc" (ngày, hình thức, tài khoản) + hẹn
      // giao + ghi chú, như web `SellUnitsDialog`.
      final full = appendTo == null;
      final paid = full && _deposit > 0;
      final order = await _api.sell(
        customerId: _customer!.id,
        unitIds: ids,
        prices: prices,
        orderId: appendTo?.id,
        items: items,
        // Cọc đi kèm đơn mới (Đặt trước = đơn có cọc, như web).
        deposit: full ? _deposit : null,
        depositPaidAt: paid ? InventoryFormat.isoDay(_paidAt ?? _today) : null,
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
        vatMode: full ? _vatMode : null,
        vatAmount: full && _vatMode == 'custom' ? _vatAmount : null,
      );
      final warning = priceWarningText(order.warnings, _vnd);
      final what = n > 0
          ? '$n ${Vocab.unit}'
          : lotLines.isNotEmpty
          ? '$_lotCount ${_lotCount == 1 ? 'dòng' : 'món'} đặt trước'
          : '${items.length} dòng';
      final msg = appendTo != null
          ? 'Đã thêm $what vào đơn ${appendTo.code}.'
          : 'Đã tạo đơn ${order.code} cho ${_customer!.name}.';
      bumpInventory(ref);
      if (mounted) Navigator.of(context).pop(SellDone(msg, warning: warning));
    } catch (e) {
      if (!mounted) return;
      // Cây vừa bị người khác giữ (API 409): báo rõ, đóng sheet, Kho đọc lại.
      if (e is RequestRejectedException && e.code == '409') {
        bumpInventory(ref);
        Navigator.of(context).pop();
        InvUi.toast(
          context,
          'Có ${Vocab.unit} vừa được giữ cho đơn khác. Danh sách đã tải lại, chọn lại '
          '${Vocab.unit} còn bán.',
        );
        return;
      }
      final mapped = e is ValidationException
          ? sellFieldErrors(e, items: _items.length, lotIndex: lotIndex)
          : const <String, String>{};
      setState(() {
        _saving = false;
        _errors = mapped;
      });
      if (mapped.isEmpty) InvUi.toast(context, sellErrorText(e));
    }
  }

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
    final total =
        units.fold<int>(0, (s, u) => s + (_prices[u.id] ?? 0)) +
        items.fold<int>(0, (s, i) => s + i.qty * (i.price ?? 0)) +
        _lotTotal;
    // Đơn mới: cọc đủ (số, ngày, tài khoản, hình thức) + hẹn giao + VAT.
    final khoFull = kind == SellKind.order;
    // Tổng thanh toán = tiền hàng (chưa VAT) + VAT (chỉ đơn mới, web TC-2).
    final vat = khoFull ? _vat(total) : 0;
    final grand = total + vat;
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
    final label = switch (kind) {
      SellKind.order => 'Tạo đơn',
      SellKind.append => 'Thêm vào đơn',
    };
    final hasGoods =
        units.isNotEmpty || items.any((i) => i.qty > 0) || _lotCount > 0;
    // Cọc không vượt tổng đơn (như web `badDeposit`).
    final badDeposit = khoFull && _deposit > grand;
    // Đợt 5 (câu 37): đơn mới chưa cọc giữ hàng tới ngày bắt buộc chọn; có
    // cọc thì giữ tới khi giao (không gửi).
    // Công ty chọn "Không giới hạn": không hỏi hạn, nhóm chỉ còn "Giao".
    final policy = ref.watch(salesPolicyProvider);
    final needHold = khoFull && _deposit <= 0 && hasGoods && !policy.unlimited;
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
      if (widget.presale.isNotEmpty)
        {
          for (final l in widget.presale)
            if (l.lotCode.isNotEmpty) l.lotCode,
        }.join(', '),
    ].where((x) => x.isNotEmpty).join(' · ');

    final main = FilledButton(
      key: const ValueKey('inv-sell-save'),
      onPressed: ready ? () => _save(kind, open, needHold: needHold) : null,
      // Nút mang số tiền ("<Việc> · <số tiền>").
      child: Text(
        grand > 0 ? '$label · ${_vnd(grand)}' : label,
        maxLines: 1,
        overflow: TextOverflow.fade,
        softWrap: false,
      ),
    );

    final Widget? priceGroup = units.isNotEmpty
        ? OmniGroupSection(
            title: Vocab.unitCap,
            children: [
              for (final (n, u) in units.indexed)
                OmniGroupRow(
                  error: n == 0 ? _errors['units'] : null,
                  key: ValueKey('inv-sell-price-${u.id}'),
                  title: u.name,
                  subtitle: [
                    u.serial ??
                        (u.lineNo > 0 ? '#${u.lineNo}' : 'chưa có serial'),
                    if (retailBlocked.contains(u))
                      'Dành bán lẻ, khách đại lý không mua được'
                    else if (u.retailOnly)
                      'Dành bán lẻ',
                  ].join(' · '),
                  destructive: retailBlocked.contains(u),
                  value: _vnd(_prices[u.id]),
                  onTap: retailBlocked.contains(u) ? null : () => _editPrice(u),
                ),
            ],
          )
        : null;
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
          subtitle: _vatMode == null
              ? null
              : 'Đơn giá đã nhập là giá chưa VAT. Tổng thanh toán = tiền hàng '
                    '+ VAT.',
          value: switch (_vatMode) {
            '8' => 'Mặc định 8% · ${_vnd(vat)}',
            'custom' => 'Tự nhập · ${_vnd(_vatAmount ?? 0)}',
            _ => 'Không xuất',
          },
          error: _errors['vat'] ?? (missingVat ? 'Nhập số tiền VAT.' : null),
          onTap: _saving ? null : _pickVat,
        ),
      ],
    );

    final List<Widget> children = [
      ..._customerSection(),
      ?kindSeg,
      if (kind == SellKind.append)
        Text(
          'Thêm vào đơn có sẵn: ghi cọc ở trang đơn.',
          key: const ValueKey('inv-sell-append-hint'),
          style: invMuted(context),
        ),
      if (units.isNotEmpty || items.isNotEmpty || widget.presale.isNotEmpty)
        tierRow,
      ?priceGroup,
      ?lotGroup,
      ?itemsGroup,
      if (khoFull) ...[
        vatGroup,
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
        footer: OmniTintedButtons(child: main),
        children: children,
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
                if (c.isDealer) 'Đại lý · giá sỉ',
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
