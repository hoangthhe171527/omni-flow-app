import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/error/app_exception.dart';
import '../../../core/nav/shell_bar_inset.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/kho_catalog_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_models.dart';
import '../routes.dart';
import 'kho_stock_page.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_catalog_ui.dart';
import 'widgets/kho_kind_settings.dart';
import 'widgets/kho_ui.dart';

part 'kho_catalog_kinds.dart';
part 'kho_catalog_import.dart';

/// Nhãn loại trong danh sách chọn: loại con thụt bằng gạch ngắn.
String _treeLabel(KhoKindNode n) => '${'– ' * n.depth}${n.kind.name}';

// ======================================================= Mã hàng

/// Mở Mã hàng (artifact kho-catalog-code · kho-catalog-code2). [entry] null
/// = thêm mã mới; [stock] = số cây còn tồn của mã (nút "Xem N cây").
Future<void> openKhoCatalogCode(
  BuildContext context, {
  KhoCatalogEntry? entry,
  int stock = 0,
  String? defaultKind,
}) => Navigator.of(context).push<void>(
  omniPageRoute(
    context: context,
    fullscreenDialog: true,
    builder: (_) => KhoCatalogCodePage(
      entry: entry,
      stock: stock,
      defaultKind: defaultKind,
    ),
  ),
);

/// Mã hàng (web `catalog-page.tsx` `CodeForm`; `POST` / `PUT
/// /kho/catalog`, `kho.settings`): ảnh · hãng · mã hàng · tên hàng · loại
/// hàng; Giá chung lẻ · sỉ · sàn; Thông số cao · số phím · số pedal; Quy
/// trình tân trang mẫu; Mô tả cho khách; Ghi chú nội bộ; "Xem N cây"; "Xoá mã
/// khỏi danh mục" (tồn kho không đổi). Không `kho.settings`: chỉ xem.
class KhoCatalogCodePage extends ConsumerStatefulWidget {
  const KhoCatalogCodePage({
    super.key,
    this.entry,
    this.stock = 0,
    this.defaultKind,
  });

  final KhoCatalogEntry? entry;
  final int stock;
  final String? defaultKind;

  @override
  ConsumerState<KhoCatalogCodePage> createState() => _KhoCatalogCodePageState();
}

class _KhoCatalogCodePageState extends ConsumerState<KhoCatalogCodePage> {
  KhoCatalogEntry? get _e => widget.entry;
  late final _brand = TextEditingController(text: _e?.brand ?? '');
  late final _model = TextEditingController(text: _e?.model ?? '');
  late final _name = TextEditingController(text: _e?.name ?? '');
  late final _rt = TextEditingController(text: khoMoneyText(_e?.rt));
  late final _ws = TextEditingController(text: khoMoneyText(_e?.ws));
  late final _floor = TextEditingController(text: khoMoneyText(_e?.floor));

  /// Ô thuộc tính (Đợt 3c), theo khoá; tạo khi loại cần tới.
  final _attrC = <String, TextEditingController>{};
  late final _desc = TextEditingController(text: _e?.desc ?? '');
  late final _note = TextEditingController(text: _e?.note ?? '');
  late String? _kindId = _e?.kindId;
  late String? _tpl = _e?.refurbTpl;
  late String? _photo = _e?.photo;
  bool _saving = false;
  bool _deleting = false;
  Map<String, String> _errors = const {};

  List<TextEditingController> get _all => [
    _brand,
    _model,
    _name,
    _rt,
    _ws,
    _floor,
    _desc,
    _note,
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
    for (final c in [..._all, ..._attrC.values]) {
      c.dispose();
    }
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  /// Ô của thuộc tính [key], chữ ban đầu = giá trị của mã.
  TextEditingController _attr(String key) => _attrC.putIfAbsent(
    key,
    () =>
        TextEditingController(text: khoAttrText(_e?.attr(key)))
          ..addListener(_changed),
  );

  /// Thuộc tính mã hàng của loại [kindId] (piano / API cũ: cao, số phím, số
  /// pedal).
  List<KhoAttrDef> _defs(String? kindId) => khoAttrsFor(
    _kinds.where((k) => k.id == kindId).firstOrNull?.attrs,
    KhoAttrOn.catalog,
  );

  /// Loại hàng lần dựng gần nhất (đọc trong lúc lưu, không `watch`).
  List<KhoKind> _kinds = const [];

  /// Thuộc tính đã đổi so với mã đang sửa.
  Map<String, Object?> _attrsPatch(List<KhoAttrDef> defs) => khoAttrPatch(
    defs,
    {for (final d in defs) d.key: _attr(d.key).text},
    (k) => _e?.attr(k),
  );

  /// Loại mặc định của mã mới: loại đang lọc nếu theo cây, không thì loại
  /// theo cây đầu tiên (web `CodeForm`).
  String? _kindOf(List<KhoKind> kinds) {
    if (_kindId != null) return _kindId;
    final unit = khoKindTree(kinds, byQty: false).map((n) => n.kind.id);
    if (unit.contains(widget.defaultKind)) return widget.defaultKind;
    return unit.firstOrNull ?? kinds.firstOrNull?.id;
  }

  static String? _text(TextEditingController c) {
    final v = c.text.trim();
    return v.isEmpty ? null : v;
  }

  /// Thân `POST` / `PUT`: mọi thuộc tính của loại gửi đủ ở `attrs`, cả
  /// thuộc tính cũ `size` · `keys` · `pedal` (Đợt 3c §3 — API ghi vào trường
  /// gốc); không gửi trường gốc.
  Map<String, Object?> _body(String? kindId) {
    final defs = _defs(kindId);
    return {
      'kind_id': kindId,
      'brand': _text(_brand),
      'model': _model.text.trim(),
      'name': _text(_name),
      'rt': khoParseInt(_rt.text),
      'ws': khoParseInt(_ws.text),
      'floor': khoParseInt(_floor.text),
      if (defs.isNotEmpty)
        'attrs': {
          for (final d in defs)
            d.key: d.key == 'keys'
                ? khoParseInt(_attr(d.key).text)
                : khoAttrInput(d, _attr(d.key).text),
        },
      'refurb_tpl': _tpl,
      'desc': _text(_desc),
      'note': _text(_note),
      'photo': _photo,
    };
  }

  bool _dirty(String? kindId) {
    final e = _e;
    if (e == null) return true;
    final b = _body(kindId)..remove('attrs');
    if (_attrsPatch(_defs(kindId)).isNotEmpty) return true;
    final was = <String, Object?>{
      'kind_id': e.kindId,
      'brand': e.brand.isEmpty ? null : e.brand,
      'model': e.model,
      'name': e.name.isEmpty ? null : e.name,
      'rt': e.rt,
      'ws': e.ws,
      'floor': e.floor,
      'refurb_tpl': e.refurbTpl,
      'desc': e.desc,
      'note': e.note,
      'photo': e.photo,
    };
    return b.entries.any((x) => (x.value ?? '') != (was[x.key] ?? ''));
  }

  static const _known = {
    'kind_id',
    'brand',
    'model',
    'name',
    'rt',
    'ws',
    'floor',
    'size',
    'keys',
    'pedal',
    'refurb_tpl',
    'desc',
    'note',
    'photo',
  };

  Future<void> _save(String? kindId) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _errors = const {};
    });
    try {
      await ref
          .read(khoCatalogActionsProvider)
          .saveCatalog(_e?.id, _body(kindId));
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      showOmniToast(null, 'Đã lưu', messenger: messenger);
    } on ValidationException catch (e) {
      if (!mounted) return;
      final f = khoAttrRootErrors(KhoAttrOn.catalog, khoFieldErrors(e));
      setState(() {
        _saving = false;
        _errors = f;
      });
      final rest = f.entries.where(
        (x) => !_known.contains(x.key) && !x.key.startsWith('attrs.'),
      );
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
    final e = _e;
    if (e == null || _deleting || _saving) return;
    final ok = await showOmniConfirm(
      context: context,
      title: 'Xoá mã ${e.label} khỏi danh mục?',
      message: 'Tồn kho không đổi.',
      confirmLabel: 'Xoá mã',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _deleting = true);
    try {
      await ref.read(khoCatalogActionsProvider).deleteCatalog(e.id);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      showOmniToast(null, 'Đã xoá mã ${e.label}', messenger: messenger);
    } on Object catch (err) {
      if (!mounted) return;
      setState(() => _deleting = false);
      InvUi.toast(context, InvUi.error(err));
    }
  }

  Future<void> _pickKind(List<KhoKind> kinds, String? current) async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Loại hàng',
      options: [for (final n in khoKindTree(kinds)) (n.kind.id, _treeLabel(n))],
      selected: current,
    );
    if (r?.value == null || !mounted) return;
    setState(() {
      _kindId = r!.value;
      _errors = {..._errors}..remove('kind_id');
    });
  }

  Future<void> _pickTpl() async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Quy trình ${Vocab.refurb} mẫu',
      allLabel: 'Theo loại hàng',
      options: [for (final e in khoRefurbTpls.entries) (e.key, e.value)],
      selected: _tpl,
    );
    if (r != null && mounted) setState(() => _tpl = r.value);
  }

  /// Nhãn, độ dài của ô cũ (gói piano).
  static const _specLabels = {
    'size': 'Cao (cm)',
    'keys': 'Số phím',
    'pedal': 'Số pedal',
  };
  static const _specMax = {'size': 20, 'keys': 3, 'pedal': 10};

  /// Thuộc tính `select` (Đợt 3c): dòng chọn trong các lựa chọn của loại.
  Widget _selectRow(KhoAttrDef d, bool on) {
    final key = 'attrs.${d.key}';
    final c = _attr(d.key);
    return OmniGroupRow(
      key: ValueKey('kho-code-$key'),
      title: d.label,
      value: c.text.isEmpty ? 'Chọn' : c.text,
      error: _errors[key],
      onTap: on
          ? () async {
              final r = await showInvOptions<String>(
                context: context,
                title: d.label,
                options: [for (final o in d.options) (o, o)],
                selected: c.text.isEmpty ? null : c.text,
                allLabel: 'Để trống',
              );
              if (r == null || !mounted) return;
              c.text = r.value ?? '';
              setState(() => _errors = {..._errors}..remove(key));
            }
          : null,
    );
  }

  /// "Xem N cây": Tồn kho tìm sẵn theo mã hàng (web `/kho/stock?q=`).
  void _viewUnits() {
    final e = _e;
    if (e == null) return;
    Navigator.of(context).push<void>(
      omniPageRoute(
        context: context,
        builder: (_) => KhoStockPage(q: e.model, allTabs: true),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = ref.watch(khoSettingsPermProvider);
    final kinds = _kinds = khoKindsOf(ref);
    final kindId = _kindOf(kinds);
    final kindName = kinds.where((k) => k.id == kindId).firstOrNull?.name;
    final busy = _saving || _deleting;
    final e = _e;
    final valid = _model.text.trim().isNotEmpty && kindId != null;
    final on = canEdit && !busy;

    KhoTextField field(
      String key,
      String label,
      TextEditingController c, {
      bool money = false,
      bool digits = false,
      bool decimal = false,
      String? suffix,
      int? max,
      int lines = 1,
      String? placeholder,
      bool required = false,
    }) => KhoTextField(
      label: label,
      controller: c,
      fieldKey: ValueKey('kho-code-$key'),
      error: _errors[key],
      money: money,
      digits: digits,
      decimal: decimal,
      suffix: suffix,
      maxLength: max,
      maxLines: lines,
      placeholder: placeholder,
      required: required,
      enabled: on,
      onChanged: (_) {
        if (_errors.containsKey(key)) {
          setState(() => _errors = {..._errors}..remove(key));
        }
      },
    );

    // Thông số = thuộc tính mã hàng của loại (Đợt 3c); piano: cao, số
    // phím, số pedal như trước.
    final specs = <Widget>[
      for (final d in _defs(kindId))
        switch (khoAttrIsRoot(KhoAttrOn.catalog, d.key)) {
          true => field(
            d.key,
            khoAttrLabel(d, _specLabels),
            _attr(d.key),
            digits: d.key == 'keys',
            max: _specMax[d.key],
          ),
          false when d.isSelect => _selectRow(d, on),
          false => field(
            'attrs.${d.key}',
            d.label,
            _attr(d.key),
            decimal: d.isNumber,
            suffix: d.unit,
            max: d.isNumber ? null : 120,
          ),
        },
    ];

    final dock = canEdit
        ? OmniBottomDock(
            key: const ValueKey('kho-code-dock'),
            action: FilledButton(
              key: const ValueKey('kho-code-save'),
              onPressed: valid && _dirty(kindId) && !busy
                  ? () => _save(kindId)
                  : null,
              child: Text(_saving ? 'Đang lưu…' : 'Lưu'),
            ),
          )
        : null;

    final sections = <Widget>[
      OmniGroupSection(
        key: const ValueKey('kho-code-group-info'),
        dividerIndent: 14,
        children: [
          KhoPhotoRow(
            label: 'Ảnh mã hàng',
            url: _photo,
            error: _errors['photo'],
            enabled: on,
            onChanged: (u) => setState(() => _photo = u),
          ),
          field('brand', 'Hãng', _brand, max: 60),
          field('model', 'Mã hàng', _model, max: 120, required: true),
          field('name', 'Tên hàng', _name, max: 160),
          OmniGroupRow(
            key: const ValueKey('kho-code-kind'),
            title: 'Loại hàng',
            value: kindName ?? 'Chọn loại',
            error: _errors['kind_id'],
            onTap: on && kinds.isNotEmpty
                ? () => _pickKind(kinds, kindId)
                : null,
          ),
        ],
      ),
      OmniGroupSection(
        key: const ValueKey('kho-code-group-price'),
        title: 'Giá chung',
        dividerIndent: 14,
        footer:
            'Giá chung cho mọi ${Vocab.unit}; ${Vocab.unit} khác giá thì đặt riêng ở trang ${Vocab.unit}.',
        children: [
          field('rt', 'Giá lẻ (₫)', _rt, money: true),
          field('ws', 'Giá sỉ (₫)', _ws, money: true),
          field('floor', 'Giá sàn (₫)', _floor, money: true),
        ],
      ),
      if (specs.isNotEmpty)
        OmniGroupSection(
          key: const ValueKey('kho-code-group-spec'),
          title: 'Thông số',
          dividerIndent: 14,
          children: specs,
        ),
      OmniGroupSection(
        key: const ValueKey('kho-code-group-tpl'),
        title: Vocab.refurbCap,
        children: [
          OmniGroupRow(
            key: const ValueKey('kho-code-tpl'),
            title: 'Quy trình ${Vocab.refurb} mẫu',
            value: _tpl == null ? 'Theo loại hàng' : khoRefurbTpls[_tpl],
            error: _errors['refurb_tpl'],
            onTap: on ? _pickTpl : null,
          ),
        ],
      ),
      OmniGroupSection(
        key: const ValueKey('kho-code-group-desc'),
        dividerIndent: 14,
        children: [
          field(
            'desc',
            'Mô tả trên bảng hàng cho khách',
            _desc,
            max: 2000,
            lines: 4,
          ),
          field(
            'note',
            'Ghi chú nội bộ',
            _note,
            max: 2000,
            lines: 3,
            placeholder: 'Không bắt buộc',
          ),
        ],
      ),
      if (e != null && (widget.stock > 0 || canEdit))
        OmniGroupSection(
          key: const ValueKey('kho-code-group-actions'),
          children: [
            if (widget.stock > 0)
              OmniGroupRow(
                key: const ValueKey('kho-code-units'),
                title:
                    'Xem ${InventoryFormat.number(widget.stock)} ${Vocab.unit}',
                accent: true,
                chevron: true,
                onTap: _viewUnits,
              ),
            if (canEdit)
              OmniGroupRow(
                key: const ValueKey('kho-code-delete'),
                title: _deleting ? 'Đang xoá…' : 'Xoá mã khỏi danh mục',
                destructive: true,
                onTap: busy ? null : _delete,
              ),
          ],
        ),
    ];

    return Scaffold(
      appBar: OmniAppBar(
        title: e == null ? 'Mã hàng mới' : 'Mã hàng',
        subtitle: e == null
            ? null
            : '${e.label} · tồn ${InventoryFormat.number(widget.stock)}',
        close: true,
        showAccount: false,
      ),
      body: OmniDockLayer(
        dock: dock,
        body: ListView(
          key: const ValueKey('kho-code-list'),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(
            16,
            8,
            16,
            dock == null
                ? ShellBarInset.coveredBottom(context) + 24
                : OmniDockLayer.listBottom(context),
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
