import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/inventory_providers.dart';
import '../application/kho_catalog_providers.dart';
import '../application/kho_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_lot_models.dart';
import '../domain/kho_models.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_catalog_ui.dart';
import 'widgets/kho_ui.dart';

// ======================================================= Nhập hàng mới

/// Mở "Nhập hàng mới" (artifact kho-ng-new); [item] = "Nhập thêm" của một
/// model (chọn sẵn Mã có sẵn). Trả mã phiếu NK khi nhập xong.
Future<String?> openKhoNewGoodsForm(BuildContext context, {KhoItem? item}) =>
    Navigator.of(context).push<String>(
      omniPageRoute(
        context: context,
        fullscreenDialog: true,
        builder: (_) => KhoNewGoodsFormPage(item: item),
      ),
    );

/// Nhập hàng mới (web `inbound-dialogs.tsx` `NewGoodsDialog`; `POST
/// /kho/new-goods`, `kho.write`, `idempotency`): Mã có sẵn / Mã mới (loại
/// theo số lượng, hãng, model, màu, giá sỉ, giá lẻ) · Số lượng · Đơn giá nhập
/// (từ 1đ) · Nhà phân phối · Ngày (không sau hôm nay). Nút "Nhập kho · N
/// chiếc" chỉ sáng khi đủ; 422 hiện dưới đúng ô.
class KhoNewGoodsFormPage extends ConsumerStatefulWidget {
  const KhoNewGoodsFormPage({super.key, this.item});

  final KhoItem? item;

  @override
  ConsumerState<KhoNewGoodsFormPage> createState() =>
      _KhoNewGoodsFormPageState();
}

class _KhoNewGoodsFormPageState extends ConsumerState<KhoNewGoodsFormPage> {
  final _brand = TextEditingController();
  final _model = TextEditingController();
  final _color = TextEditingController();
  final _ws = TextEditingController();
  final _rt = TextEditingController();
  final _price = TextEditingController();
  final _supplier = TextEditingController();
  late bool _existing = true;
  late String? _itemId = widget.item?.id;
  String? _kindId;
  int _qty = 1;
  DateTime? _date;
  bool _saving = false;
  Map<String, String> _errors = const {};

  @override
  void initState() {
    super.initState();
    for (final c in [_brand, _model, _color, _ws, _rt, _price, _supplier]) {
      c.addListener(_changed);
    }
  }

  @override
  void dispose() {
    for (final c in [_brand, _model, _color, _ws, _rt, _price, _supplier]) {
      c.dispose();
    }
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  DateTime get _today {
    final n = ref.read(inventoryTodayProvider);
    return DateTime(n.year, n.month, n.day);
  }

  void _clear(String key) {
    if (_errors.containsKey(key)) {
      setState(() => _errors = {..._errors}..remove(key));
    }
  }

  bool _useExisting(List<KhoItem> items) => _existing && items.isNotEmpty;

  /// Không `kho.cost` (Bản Chính 5B-3): phiếu NK lưu không giá, hàng cộng
  /// vào tồn khi kế toán điền giá.
  bool get _noPrice => !ref.read(khoPermsProvider).cost;

  bool _valid(List<KhoItem> items, String? kindId) {
    final price = khoParseInt(_price.text) ?? 0;
    if (_qty < 1 || (!_noPrice && price < 1)) return false;
    return _useExisting(items)
        ? _itemId != null
        : _model.text.trim().isNotEmpty && kindId != null;
  }

  /// Lỗi API → ô: dòng 0 của `lines`, mã mới tạo trong cùng lượt (`model`,
  /// `kind_id`).
  static String _field(String key) => switch (key) {
    'lines.0.price' => 'price',
    'lines.0.qty' => 'qty',
    'lines.0.item_id' => 'item',
    'lines.0.item.model' || 'model' => 'model',
    'lines.0.item.kind_id' || 'kind_id' => 'kind',
    'lines.0.item.brand' => 'brand',
    'lines.0.item.color' => 'color',
    'lines.0.item.ws' => 'ws',
    'lines.0.item.rt' => 'rt',
    'supplier_name' => 'supplier',
    _ => key,
  };

  static const _known = {
    'price',
    'qty',
    'item',
    'model',
    'kind',
    'brand',
    'color',
    'ws',
    'rt',
    'supplier',
    'date',
  };

  Future<void> _save(List<KhoItem> items, String? kindId) async {
    if (_saving || !_valid(items, kindId)) return;
    final noPrice = _noPrice;
    final price = noPrice ? null : khoParseInt(_price.text);
    final supplier = _supplier.text.trim();
    String? opt(TextEditingController c) =>
        c.text.trim().isEmpty ? null : c.text.trim();
    final body = <String, Object?>{
      'date': InventoryFormat.isoDay(_date ?? _today),
      'supplier_name': supplier.isEmpty ? null : supplier,
      'lines': [
        if (_useExisting(items))
          {'item_id': _itemId, 'qty': _qty, 'price': ?price}
        else
          {
            'item': {
              'kind_id': kindId,
              'brand': opt(_brand),
              'model': _model.text.trim(),
              'color': opt(_color),
              'ws': khoParseInt(_ws.text),
              'rt': khoParseInt(_rt.text),
            },
            'qty': _qty,
            'price': ?price,
          },
      ],
    };
    setState(() {
      _saving = true;
      _errors = const {};
    });
    try {
      final code = await ref
          .read(khoCatalogActionsProvider)
          .receiveNewGoods(body);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop(code ?? '');
      showOmniToast(
        null,
        noPrice
            ? 'Đã gửi ${code ?? 'phiếu'}, chờ kế toán điền giá'
            : code == null
            ? 'Đã nhập kho'
            : 'Đã nhập $code',
        messenger: messenger,
      );
    } on ValidationException catch (e) {
      if (!mounted) return;
      final fields = {
        for (final MapEntry(:key, :value) in khoFieldErrors(e).entries)
          _field(key): value,
      };
      setState(() {
        _saving = false;
        _errors = fields;
      });
      final rest = fields.entries.where((f) => !_known.contains(f.key));
      if (fields.isEmpty || rest.isNotEmpty) {
        InvUi.toast(context, rest.firstOrNull?.value ?? e.message);
      }
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      InvUi.toast(context, InvUi.error(e));
    }
  }

  Future<void> _pickItem(List<KhoItem> items) async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Mã có sẵn',
      options: [
        for (final i in items)
          (
            i.id,
            [
              if (i.code.isNotEmpty) i.code,
              i.fullName,
              'đang tồn ${InventoryFormat.number(i.qty)}',
            ].join(' · '),
          ),
      ],
      selected: _itemId,
    );
    if (r?.value == null || !mounted) return;
    setState(() => _itemId = r!.value);
    _clear('item');
  }

  Future<void> _pickKind(List<KhoKind> kinds) async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Loại hàng',
      options: [for (final k in kinds) (k.id, k.name)],
      selected: _kindId,
    );
    if (r?.value == null || !mounted) return;
    setState(() => _kindId = r!.value);
    _clear('kind');
  }

  Future<void> _pickSupplier() async {
    // Giữ provider sống trong lúc đọc (autoDispose).
    final sub = ref.listenManual(khoSuppliersProvider, (_, _) {});
    List<KhoSupplier> list;
    try {
      list = await ref.read(khoSuppliersProvider.future);
    } on Object {
      list = const [];
    } finally {
      sub.close();
    }
    if (!mounted) return;
    final names = [
      for (final s in list)
        if (!s.off && s.name.trim().isNotEmpty) s.name,
    ];
    if (names.isEmpty) {
      InvUi.toast(context, 'Chưa có nhà cung cấp nào, gõ tên vào ô.');
      return;
    }
    final r = await showInvOptions<String>(
      context: context,
      title: 'Nhà phân phối',
      options: [for (final n in names) (n, n)],
      selected: _supplier.text.trim(),
    );
    if (r?.value != null && mounted) _supplier.text = r!.value!;
  }

  Future<void> _pickDate() async {
    final today = _today;
    final cur = _date ?? today;
    final d = await pickOmniDate(
      context: context,
      initialDate: cur.isAfter(today) ? today : cur,
      firstDate: DateTime(2000),
      lastDate: today,
      helpText: 'Ngày',
    );
    if (d == null || !mounted) return;
    setState(() => _date = DateTime(d.year, d.month, d.day));
    _clear('date');
  }

  @override
  Widget build(BuildContext context) {
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final items = ref.watch(khoItemsProvider).valueOrNull ?? const <KhoItem>[];
    final qtyKinds = [
      for (final n in khoKindTree(meta.kinds, byQty: true)) n.kind,
    ];
    final kindId = _kindId ?? qtyKinds.firstOrNull?.id;
    final existing = _useExisting(items);
    final picked = items.where((i) => i.id == _itemId).firstOrNull;
    final price = khoParseInt(_price.text) ?? 0;
    final noPrice = !ref.watch(khoPermsProvider).cost;
    final valid = _valid(items, kindId);
    final today = _today;
    final date = _date ?? today;
    final dateText = date == today
        ? 'Hôm nay, ${KhoUi.dayMonth(InventoryFormat.isoDay(date))}'
        : InventoryFormat.dmy(InventoryFormat.isoDay(date));

    final dock = OmniBottomDock(
      key: const ValueKey('kho-ngf-dock'),
      action: FilledButton(
        key: const ValueKey('kho-ngf-save'),
        onPressed: valid && !_saving ? () => _save(items, kindId) : null,
        child: Text(
          _saving ? 'Đang nhập…' : 'Nhập kho · ${KhoUi.pieces(_qty)}',
          maxLines: 1,
        ),
      ),
    );

    final sections = <Widget>[
      if (items.isNotEmpty)
        OmniSegmented(
          key: const ValueKey('kho-ngf-mode'),
          labels: const ['Mã có sẵn', 'Mã mới'],
          index: existing ? 0 : 1,
          onChanged: _saving
              ? (_) {}
              : (i) => setState(() {
                  _existing = i == 0;
                  _errors = const {};
                }),
        ),
      if (existing)
        OmniGroupSection(
          key: const ValueKey('kho-ngf-group-item'),
          children: [
            OmniGroupRow(
              key: const ValueKey('kho-ngf-item'),
              title: 'Mã có sẵn',
              value: picked == null ? 'Chọn mã' : picked.fullName,
              subtitle: picked == null
                  ? null
                  : [
                      if (picked.code.isNotEmpty) picked.code,
                      'đang tồn ${InventoryFormat.number(picked.qty)}',
                    ].join(' · '),
              error: _errors['item'],
              onTap: _saving ? null : () => _pickItem(items),
            ),
          ],
        )
      else
        OmniGroupSection(
          key: const ValueKey('kho-ngf-group-new'),
          dividerIndent: 14,
          children: [
            OmniGroupRow(
              key: const ValueKey('kho-ngf-kind'),
              title: 'Loại hàng',
              value: meta.kindName(kindId) ?? 'Chọn loại',
              error: _errors['kind'],
              onTap: _saving || qtyKinds.isEmpty
                  ? null
                  : () => _pickKind(qtyKinds),
            ),
            KhoTextField(
              label: 'Hãng',
              controller: _brand,
              fieldKey: const ValueKey('kho-ngf-brand'),
              error: _errors['brand'],
              maxLength: 60,
              enabled: !_saving,
              onChanged: (_) => _clear('brand'),
            ),
            KhoTextField(
              label: 'Model',
              controller: _model,
              fieldKey: const ValueKey('kho-ngf-model'),
              error: _errors['model'],
              required: true,
              maxLength: 120,
              enabled: !_saving,
              onChanged: (_) => _clear('model'),
            ),
            KhoTextField(
              label: 'Màu',
              controller: _color,
              fieldKey: const ValueKey('kho-ngf-color'),
              error: _errors['color'],
              maxLength: 60,
              enabled: !_saving,
              onChanged: (_) => _clear('color'),
            ),
            KhoTextField(
              label: 'Giá sỉ (₫)',
              controller: _ws,
              fieldKey: const ValueKey('kho-ngf-ws'),
              error: _errors['ws'],
              money: true,
              enabled: !_saving,
            ),
            KhoTextField(
              label: 'Giá lẻ (₫)',
              controller: _rt,
              fieldKey: const ValueKey('kho-ngf-rt'),
              error: _errors['rt'],
              money: true,
              enabled: !_saving,
            ),
          ],
        ),
      OmniGroupSection(
        key: const ValueKey('kho-ngf-group-qty'),
        dividerIndent: 14,
        children: [
          OmniGroupRow(
            key: const ValueKey('kho-ngf-qty'),
            title: 'Số lượng',
            error: _errors['qty'],
            trailing: InvStepper(
              value: _qty,
              min: 1,
              max: 100000,
              onChanged: _saving
                  ? (_) {}
                  : (v) {
                      setState(() => _qty = v);
                      _clear('qty');
                    },
            ),
          ),
          if (!noPrice)
            KhoTextField(
              label: 'Đơn giá nhập',
              controller: _price,
              fieldKey: const ValueKey('kho-ngf-price'),
              error: _errors['price'],
              hint: price >= 1 || _errors['price'] != null
                  ? null
                  : 'Cần nhập đơn giá nhập (từ 1đ)',
              placeholder: '0',
              suffix: 'đ / chiếc',
              money: true,
              required: true,
              enabled: !_saving,
              onChanged: (_) => _clear('price'),
            ),
        ],
      ),
      OmniGroupSection(
        key: const ValueKey('kho-ngf-group-doc'),
        dividerIndent: 14,
        footer: noPrice
            ? 'Không nhập giá: kế toán điền giá sau, khi đó hàng mới cộng vào '
                  'tồn.'
            : 'Nhập xong là cộng ngay vào tồn và bán được ngay. Giá vốn bình '
                  'quân tính lại theo số lượng.',
        children: [
          KhoTextField(
            label: 'Nhà phân phối',
            controller: _supplier,
            fieldKey: const ValueKey('kho-ngf-supplier'),
            error: _errors['supplier'],
            placeholder: 'Không bắt buộc',
            maxLength: 160,
            enabled: !_saving,
            trailing: IconButton(
              key: const ValueKey('kho-ngf-supplier-pick'),
              tooltip: 'Chọn nhà cung cấp',
              onPressed: _saving ? null : _pickSupplier,
              icon: const Icon(LucideIcons.chevronDown, size: OmniIconSize.sm),
            ),
          ),
          OmniGroupRow(
            key: const ValueKey('kho-ngf-date'),
            title: 'Ngày',
            value: dateText,
            error: _errors['date'],
            onTap: _saving ? null : _pickDate,
          ),
        ],
      ),
    ];

    return Scaffold(
      appBar: const OmniAppBar(
        title: 'Nhập hàng mới',
        close: true,
        showAccount: false,
      ),
      body: OmniDockLayer(
        dock: dock,
        body: ListView(
          key: const ValueKey('kho-ngf-list'),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(
            16,
            8,
            16,
            OmniDockLayer.listBottom(context),
          ),
          children: [
            for (var i = 0; i < sections.length; i++) ...[
              if (i > 0) const SizedBox(height: OmniGroupSection.gap),
              sections[i],
            ],
          ],
        ),
      ),
    );
  }
}

// ======================================================= Sửa model

enum KhoItemEditResult { saved, deleted }

/// Mở "Sửa model hàng mới" (artifact kho-ng-edit). [detail] = số tồn / giữ
/// thật của mọi kho (quyết định nút Xoá model).
Future<KhoItemEditResult?> openKhoItemEdit(
  BuildContext context,
  KhoItem detail,
) => Navigator.of(context).push<KhoItemEditResult>(
  omniPageRoute(
    context: context,
    fullscreenDialog: true,
    builder: (_) => KhoItemEditPage(item: detail),
  ),
);

/// Sửa model hàng mới (web `EditItemDialog`; `PUT /kho/items/{id}`, `DELETE`,
/// `kho.adjust`): ảnh · loại hàng (theo số lượng) · hãng · model / tên hàng ·
/// màu sắc · giá sỉ · giá lẻ. "Xoá model" chỉ khi tồn 0 và không giữ cho
/// đơn (API cùng điều kiện), hỏi lại trước khi xoá.
class KhoItemEditPage extends ConsumerStatefulWidget {
  const KhoItemEditPage({super.key, required this.item});

  final KhoItem item;

  @override
  ConsumerState<KhoItemEditPage> createState() => _KhoItemEditPageState();
}

class _KhoItemEditPageState extends ConsumerState<KhoItemEditPage> {
  KhoItem get _i => widget.item;
  late final _brand = TextEditingController(text: _i.brand);
  late final _model = TextEditingController(text: _i.model);
  late final _color = TextEditingController(text: _i.color);
  late final _ws = TextEditingController(text: khoMoneyText(_i.ws));
  late final _rt = TextEditingController(text: khoMoneyText(_i.rt));
  late final _minQty = TextEditingController(
    text: _i.minQty > 0 ? '${_i.minQty}' : '',
  );
  late String _kindId = _i.kindId;
  late String? _photo = _i.photo;
  bool _saving = false;
  bool _deleting = false;
  Map<String, String> _errors = const {};

  List<TextEditingController> get _all => [
    _brand,
    _model,
    _color,
    _ws,
    _rt,
    _minQty,
  ];

  @override
  void initState() {
    super.initState();
    for (final c in _all) {
      c.addListener(_changed);
    }
  }

  @override
  void dispose() {
    for (final c in _all) {
      c.dispose();
    }
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  bool get _dirty =>
      _kindId != _i.kindId ||
      _brand.text.trim() != _i.brand ||
      _model.text.trim() != _i.model ||
      _color.text.trim() != _i.color ||
      khoParseInt(_ws.text) != _i.ws?.round() ||
      khoParseInt(_rt.text) != _i.rt?.round() ||
      (khoParseInt(_minQty.text) ?? 0) != _i.minQty ||
      (_photo ?? '') != (_i.photo ?? '');

  bool get _canDelete => _i.qty == 0 && _i.held == 0;

  Future<void> _save() async {
    if (_saving || !_dirty) return;
    if (_model.text.trim().isEmpty) {
      setState(() => _errors = {'model': 'Nhập model / tên hàng.'});
      return;
    }
    setState(() {
      _saving = true;
      _errors = const {};
    });
    try {
      await ref.read(khoCatalogActionsProvider).updateItem(_i.id, {
        'kind_id': _kindId,
        'brand': _brand.text.trim(),
        'model': _model.text.trim(),
        'color': _color.text.trim(),
        'ws': khoParseInt(_ws.text),
        'rt': khoParseInt(_rt.text),
        'min_qty': khoParseInt(_minQty.text) ?? 0,
        'photo': _photo,
      });
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop(KhoItemEditResult.saved);
      showOmniToast(null, 'Đã lưu', messenger: messenger);
    } on ValidationException catch (e) {
      if (!mounted) return;
      final f = khoFieldErrors(e);
      setState(() {
        _saving = false;
        _errors = f;
      });
      const known = {
        'kind_id',
        'brand',
        'model',
        'color',
        'ws',
        'rt',
        'min_qty',
        'photo',
      };
      final rest = f.entries.where((x) => !known.contains(x.key));
      if (f.isEmpty || rest.isNotEmpty) {
        InvUi.toast(context, rest.firstOrNull?.value ?? e.message);
      }
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      InvUi.toast(context, InvUi.error(e));
    }
  }

  Future<void> _delete() async {
    if (_deleting || _saving || !_canDelete) return;
    final ok = await showOmniConfirm(
      context: context,
      title: 'Xoá model ${_i.fullName}?',
      message: 'Không khôi phục được.',
      confirmLabel: 'Xoá model',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _deleting = true);
    try {
      await ref.read(khoCatalogActionsProvider).deleteItem(_i.id);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop(KhoItemEditResult.deleted);
      showOmniToast(null, 'Đã xoá model ${_i.fullName}', messenger: messenger);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _deleting = false);
      InvUi.toast(context, InvUi.error(e));
    }
  }

  Future<void> _pickKind(List<KhoKind> kinds) async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Loại hàng',
      options: [for (final k in kinds) (k.id, k.name)],
      selected: _kindId,
    );
    if (r?.value == null || !mounted) return;
    setState(() {
      _kindId = r!.value!;
      _errors = {..._errors}..remove('kind_id');
    });
  }

  @override
  Widget build(BuildContext context) {
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final qtyKinds = [
      for (final n in khoKindTree(meta.kinds, byQty: true)) n.kind,
    ];
    final busy = _saving || _deleting;
    final dock = OmniBottomDock(
      key: const ValueKey('kho-ie-dock'),
      action: FilledButton(
        key: const ValueKey('kho-ie-save'),
        onPressed: _dirty && !busy ? _save : null,
        child: Text(_saving ? 'Đang lưu…' : 'Lưu'),
      ),
    );
    final sections = <Widget>[
      OmniGroupSection(
        key: const ValueKey('kho-ie-group-info'),
        dividerIndent: 14,
        children: [
          KhoPhotoRow(
            label: 'Ảnh',
            url: _photo,
            error: _errors['photo'],
            enabled: !busy,
            onChanged: (u) => setState(() => _photo = u),
          ),
          OmniGroupRow(
            key: const ValueKey('kho-ie-kind'),
            title: 'Loại hàng',
            value: meta.kindName(_kindId) ?? '—',
            error: _errors['kind_id'],
            onTap: busy || qtyKinds.isEmpty ? null : () => _pickKind(qtyKinds),
          ),
          KhoTextField(
            label: 'Hãng',
            controller: _brand,
            fieldKey: const ValueKey('kho-ie-brand'),
            error: _errors['brand'],
            maxLength: 60,
            enabled: !busy,
          ),
          KhoTextField(
            label: 'Model / tên hàng',
            controller: _model,
            fieldKey: const ValueKey('kho-ie-model'),
            error: _errors['model'],
            required: true,
            maxLength: 120,
            enabled: !busy,
          ),
          KhoTextField(
            label: 'Màu sắc',
            controller: _color,
            fieldKey: const ValueKey('kho-ie-color'),
            error: _errors['color'],
            maxLength: 60,
            enabled: !busy,
          ),
        ],
      ),
      OmniGroupSection(
        key: const ValueKey('kho-ie-group-price'),
        dividerIndent: 14,
        children: [
          KhoTextField(
            label: 'Giá sỉ (₫)',
            controller: _ws,
            fieldKey: const ValueKey('kho-ie-ws'),
            error: _errors['ws'],
            money: true,
            enabled: !busy,
          ),
          KhoTextField(
            label: 'Giá lẻ (₫)',
            controller: _rt,
            fieldKey: const ValueKey('kho-ie-rt'),
            error: _errors['rt'],
            money: true,
            enabled: !busy,
          ),
          KhoTextField(
            label: 'Định mức tối thiểu (cảnh báo sắp hết)',
            controller: _minQty,
            fieldKey: const ValueKey('kho-ie-min-qty'),
            error: _errors['min_qty'],
            money: true,
            enabled: !busy,
          ),
        ],
      ),
      OmniGroupSection(
        key: const ValueKey('kho-ie-group-delete'),
        footer: _canDelete
            ? null
            : 'Còn tồn hoặc đang giữ cho đơn, không xoá được',
        children: [
          OmniGroupRow(
            key: const ValueKey('kho-ie-delete'),
            title: _deleting ? 'Đang xoá…' : 'Xoá model',
            destructive: _canDelete,
            chevron: false,
            onTap: _canDelete && !busy ? _delete : null,
          ),
        ],
      ),
    ];
    return Scaffold(
      appBar: OmniAppBar(
        title: 'Sửa model hàng mới',
        subtitle:
            'tồn ${InventoryFormat.number(_i.qty)} · giữ '
            '${InventoryFormat.number(_i.held)}',
        close: true,
        showAccount: false,
      ),
      body: OmniDockLayer(
        dock: dock,
        body: ListView(
          key: const ValueKey('kho-ie-list'),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(
            16,
            8,
            16,
            OmniDockLayer.listBottom(context),
          ),
          children: [
            for (var i = 0; i < sections.length; i++) ...[
              if (i > 0) const SizedBox(height: OmniGroupSection.gap),
              sections[i],
            ],
          ],
        ),
      ),
    );
  }
}

// ======================================================= Dành bán lẻ

/// Số chiếc dành bán lẻ của một model (artifact kho-ng-retail; web
/// `RetailQtyDialog`; `PUT /kho/items/{id}/retail-qty`, `kho.write`): bộ
/// đếm 0…tồn, "Bỏ dành bán lẻ" / "Dành hết N chiếc". `true` khi đã lưu.
Future<bool> showKhoItemRetailSheet(BuildContext context, KhoItem item) async =>
    await showOmniSheet<bool>(
      context: context,
      builder: (_) => _RetailSheet(item: item),
    ) ??
    false;

class _RetailSheet extends ConsumerStatefulWidget {
  const _RetailSheet({required this.item});
  final KhoItem item;

  @override
  ConsumerState<_RetailSheet> createState() => _RetailSheetState();
}

class _RetailSheetState extends ConsumerState<_RetailSheet> {
  late int _n = widget.item.retailQty.clamp(0, widget.item.qty);
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(khoCatalogActionsProvider)
          .setRetailQty(widget.item.id, _n);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop(true);
      showOmniToast(
        null,
        _n > 0
            ? 'Đã dành ${InventoryFormat.number(_n)} chiếc bán lẻ.'
            : 'Đã bỏ dành bán lẻ.',
        messenger: messenger,
      );
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.firstFor('retail_qty') ?? e.message;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      InvUi.toast(context, InvUi.error(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final i = widget.item;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Dành bán lẻ',
        subtitle:
            '${i.fullName} · tồn ${InventoryFormat.number(i.qty)} · giữ '
            '${InventoryFormat.number(i.held)}',
      ),
      footer: FilledButton(
        key: const ValueKey('kho-retail-save'),
        onPressed: _saving ? null : _save,
        child: Text(_saving ? 'Đang lưu…' : 'Lưu'),
      ),
      children: [
        Center(
          child: InvStepper(
            key: const ValueKey('kho-retail-stepper'),
            value: _n,
            min: 0,
            max: i.qty,
            onChanged: (v) => setState(() {
              _n = v;
              _error = null;
            }),
          ),
        ),
        const SizedBox(height: OmniSpacing.xs),
        Text(
          '0 = bán mọi kênh · tối đa ${InventoryFormat.number(i.qty)}',
          textAlign: TextAlign.center,
          style: OmniType.caption.copyWith(color: muted),
        ),
        if (_error case final e?) ...[
          const SizedBox(height: OmniSpacing.xs),
          Text(
            e,
            key: const ValueKey('kho-retail-error'),
            textAlign: TextAlign.center,
            style: OmniType.caption.copyWith(
              color: OmniColors.dangerTextOf(context),
            ),
          ),
        ],
        const SizedBox(height: OmniSpacing.md),
        // Chọn nhanh: hai nút xuống dòng khi chữ lớn (không cắt số).
        Wrap(
          alignment: WrapAlignment.center,
          spacing: OmniSpacing.sm,
          runSpacing: OmniSpacing.sm,
          children: [
            OutlinedButton(
              key: const ValueKey('kho-retail-none'),
              onPressed: () => setState(() => _n = 0),
              child: const Text('Bỏ dành bán lẻ'),
            ),
            OutlinedButton(
              key: const ValueKey('kho-retail-all'),
              onPressed: () => setState(() => _n = i.qty),
              child: Text('Dành hết ${InventoryFormat.number(i.qty)} chiếc'),
            ),
          ],
        ),
        const SizedBox(height: OmniSpacing.sm),
        Text(
          'Số dành bán lẻ không bán cho khách đại lý',
          textAlign: TextAlign.center,
          style: OmniType.caption.copyWith(color: muted),
        ),
      ],
    );
  }
}
