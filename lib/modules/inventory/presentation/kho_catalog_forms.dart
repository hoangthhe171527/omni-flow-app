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
import '../domain/kho_moi_models.dart';
import '../routes.dart';
import 'kho_stock_page.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_catalog_ui.dart';
import 'widgets/kho_kind_settings.dart';
import 'widgets/kho_moi_ui.dart';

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

  /// Thuộc tính mới (không phải trường gốc) đã đổi so với mã đang sửa.
  Map<String, Object?> _attrsPatch(List<KhoAttrDef> defs) => khoAttrPatch(
    defs,
    KhoAttrOn.catalog,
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

  /// Thân `POST` / `PUT`: thuộc tính cũ của loại ở trường gốc như trước
  /// (`size` · `keys` · `pedal`); thuộc tính mới gửi đủ ở `attrs` (Đợt 3c,
  /// chỉ khi loại có).
  Map<String, Object?> _body(String? kindId) {
    final defs = _defs(kindId);
    final extra = [
      for (final d in defs)
        if (!khoAttrIsRoot(KhoAttrOn.catalog, d.key)) d,
    ];
    return {
      'kind_id': kindId,
      'brand': _text(_brand),
      'model': _model.text.trim(),
      'name': _text(_name),
      'rt': khoParseInt(_rt.text),
      'ws': khoParseInt(_ws.text),
      'floor': khoParseInt(_floor.text),
      for (final d in defs)
        if (khoAttrIsRoot(KhoAttrOn.catalog, d.key))
          d.key: d.key == 'keys'
              ? khoParseInt(_attr(d.key).text)
              : _text(_attr(d.key)),
      if (extra.isNotEmpty)
        'attrs': {
          for (final d in extra) d.key: khoAttrInput(d, _attr(d.key).text),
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
      'size': e.size,
      'keys': e.keys,
      'pedal': e.pedal,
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
      final f = khoFieldErrors(e);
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

// ======================================================= Loại hàng

/// Loại hàng (artifact kho-catalog-kinds; thay cây trái của web): loại con
/// thụt vào; số mã (loại cha: số loại con); cách quản lý · quy trình · tồn
/// lâu · bảo hành. Chạm sửa, khay "Thêm loại hàng" (`kho.settings`).
class KhoCatalogKindsPage extends ConsumerWidget {
  const KhoCatalogKindsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(khoSettingsPermProvider);
    final res = ref.watch(khoKindsProvider);
    final kinds = res.valueOrNull;
    final catalog = ref.watch(khoCatalogProvider).valueOrNull;
    final dock = settings
        ? OmniBottomDock(
            key: const ValueKey('kho-kinds-dock'),
            action: FilledButton(
              key: const ValueKey('kho-kinds-add'),
              onPressed: () => showKhoKindSheet(context),
              child: const Text('Thêm loại hàng', maxLines: 1),
            ),
          )
        : null;
    final List<Widget> body;
    if (kinds == null) {
      body = [
        res.hasError
            ? OmniErrorView(
                error: res.error!,
                onRetry: () => ref.invalidate(khoKindsProvider),
              )
            : const InvSkeleton(count: 5, height: 56),
      ];
    } else if (kinds.isEmpty) {
      body = [
        const OmniEmptyState(
          compact: true,
          icon: LucideIcons.listTree,
          title: 'Chưa có loại hàng',
        ),
      ];
    } else {
      body = [
        OmniGroupSection(
          key: const ValueKey('kho-kinds-list'),
          dividerIndent: 16,
          children: [
            for (final n in khoKindTree(kinds))
              () {
                final k = n.kind;
                final children = kinds.where((x) => x.parentId == k.id).length;
                final codes =
                    catalog?.where((c) => c.kindId == k.id).length ?? 0;
                return OmniGroupRow(
                  key: ValueKey('kho-kind-${k.id}'),
                  leading: n.depth == 0
                      ? null
                      : SizedBox(width: OmniSpacing.md * n.depth),
                  title: k.name,
                  subtitle: khoKindSummary(k),
                  value: children > 0
                      ? '$children loại'
                      : catalog == null
                      ? null
                      : '${InventoryFormat.number(codes)} mã',
                  onTap: settings
                      ? () => showKhoKindSheet(context, kind: k)
                      : null,
                );
              }(),
          ],
        ),
      ];
    }
    return Scaffold(
      appBar: OmniAppBar(
        title: 'Loại hàng',
        fallbackBack: () =>
            GoRouter.maybeOf(context)?.goNamed(InventoryRoutes.khoCatalog),
      ),
      body: OmniDockLayer(
        dock: dock,
        body: RefreshIndicator(
          onRefresh: () => ref.refresh(khoKindsProvider.future),
          child: ListView(
            key: const ValueKey('kho-kinds-scroll'),
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              dock == null
                  ? ShellBarInset.coveredBottom(context) + 24
                  : OmniDockLayer.listBottom(context),
            ),
            children: body,
          ),
        ),
      ),
    );
  }
}

/// Thêm / sửa loại hàng (artifact kho-catalog-kind; web `KindDialog`; `POST`
/// / `PUT /kho/kinds`, `kho.settings`): tên · thuộc danh mục cha · cách quản
/// lý · tân trang mặc định + tồn lâu (chỉ theo cây) · bảo hành; đang dùng ở
/// đâu (`/kinds/{id}/usage`); Xoá khi chưa dùng (hỏi lại, kho-confirm-misc).
Future<void> showKhoKindSheet(BuildContext context, {KhoKind? kind}) =>
    showOmniSheet<void>(
      context: context,
      expand: true,
      guardInput: true,
      builder: (_) => _KindSheet(kind: kind),
    );

class _KindSheet extends ConsumerStatefulWidget {
  const _KindSheet({this.kind});
  final KhoKind? kind;

  @override
  ConsumerState<_KindSheet> createState() => _KindSheetState();
}

class _KindSheetState extends ConsumerState<_KindSheet> {
  KhoKind? get _k => widget.kind;
  late final _name = TextEditingController(text: _k?.name ?? '');
  late final _aged = TextEditingController(
    text: _k?.agedDays?.toString() ?? '',
  );
  late final _warranty = TextEditingController(
    text: _k?.warrantyMonths?.toString() ?? '',
  );
  late String? _parent = _k?.parentId;
  late bool _qty = _k?.byQty ?? false;
  late String _tpl = khoTplOrDefault(_k?.refurbTpl);
  bool _saving = false;
  bool _deleting = false;
  Map<String, String> _errors = const {};

  // Gói ngành Đợt 2a + 3c (artifact da-nganh-ui A): màu nhãn, chọn sẵn khi
  // nhập lô, bộ thuộc tính. Chỉ gửi khi đổi — loại không đụng tới giữ đúng
  // thân cũ.
  late int? _tone = _k?.tone;
  late bool _importDefault = _k?.importDefault ?? false;

  /// Bộ khai riêng đang sửa; null = kế thừa (loại cha / gói).
  late List<KhoAttrDef>? _own = _k?.attrsSource == 'own' ? _k?.attrs : null;
  bool _attrsDirty = false;

  /// 0 = Sửa loại · 1 = Thuộc tính · 2 = Một thuộc tính (trong cùng khay).
  int _pane = 0;

  /// Thuộc tính đang mở ở trang 2; null = thêm mới.
  int? _attrIndex;

  @override
  void initState() {
    super.initState();
    _name.addListener(_changed);
  }

  /// Bộ kế thừa khi loại không khai riêng: loại cha đang chọn → bộ của nó;
  /// loại gốc → bộ của gói (chính loại này khi API báo `pack`, không thì loại
  /// gốc khác đang theo gói; gói piano chưa có API mới → bộ dự phòng).
  List<KhoAttrDef> _inherited(List<KhoKind> kinds) {
    if (_parent case final p?) {
      return kinds.where((x) => x.id == p).firstOrNull?.attrs ?? const [];
    }
    final k = _k;
    if (k != null && k.attrsSource == 'pack' && k.parentId == null) {
      return k.attrs ?? const [];
    }
    final pack = kinds
        .where((x) => x.attrsSource == 'pack' && x.parentId == null)
        .firstOrNull;
    return pack?.attrs ?? (Vocab.isPiano ? khoLegacyAttrs : const []);
  }

  String get _inheritText => _parent == null
      ? 'Theo gói ngành ${Vocab.current.pack}.'
      : 'Theo loại cha ${khoKindsOf(ref).where((x) => x.id == _parent).firstOrNull?.name ?? ''}.';

  void _setOwn(List<KhoAttrDef>? v) => setState(() {
    _own = v;
    _attrsDirty = true;
    _errors = {
      for (final e in _errors.entries)
        if (!e.key.startsWith('attrs')) e.key: e.value,
    };
  });

  @override
  void dispose() {
    _name.dispose();
    _aged.dispose();
    _warranty.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _save() async {
    if (_saving || _name.text.trim().isEmpty) return;
    setState(() {
      _saving = true;
      _errors = const {};
    });
    try {
      await ref.read(khoCatalogActionsProvider).saveKind(_k?.id, {
        'name': _name.text.trim(),
        'parent_id': _parent,
        'tracking': _qty ? 'qty' : 'unit',
        if (!_qty) 'refurb_tpl': _tpl,
        'warranty_months': khoParseInt(_warranty.text),
        'aged_days': _qty ? null : khoParseInt(_aged.text),
        if (_tone != _k?.tone) 'tone': _tone,
        if (!_qty && _importDefault != (_k?.importDefault ?? false))
          'import_default': _importDefault,
        if (_attrsDirty)
          'attrs': _own == null ? null : [for (final d in _own!) d.toJson()],
      });
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      showOmniToast(null, 'Đã lưu', messenger: messenger);
    } on ValidationException catch (e) {
      if (!mounted) return;
      final f = khoFieldErrors(e);
      setState(() {
        _saving = false;
        _errors = f;
      });
      const known = {
        'name',
        'parent_id',
        'tracking',
        'refurb_tpl',
        'warranty_months',
        'aged_days',
        'tone',
        'import_default',
      };
      final rest = f.entries.where(
        (x) => !known.contains(x.key) && !x.key.startsWith('attrs'),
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
    final k = _k;
    if (k == null || _deleting) return;
    final ok = await showOmniConfirm(
      context: context,
      title: 'Xoá loại ${k.name}?',
      message: 'Chưa có mã, ${Vocab.unit} hay lô nào dùng loại này.',
      confirmLabel: 'Xoá loại',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _deleting = true);
    try {
      await ref.read(khoCatalogActionsProvider).deleteKind(k.id);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      showOmniToast(null, 'Đã xoá loại hàng ${k.name}.', messenger: messenger);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _deleting = false);
      InvUi.toast(context, InvUi.error(e));
    }
  }

  Future<void> _pickParent(List<KhoKind> kinds) async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Thuộc danh mục cha',
      allLabel: 'Không có',
      options: [
        for (final n in khoKindTree(kinds))
          if (n.kind.id != _k?.id) (n.kind.id, _treeLabel(n)),
      ],
      selected: _parent,
    );
    if (r != null && mounted) {
      setState(() {
        _parent = r.value;
        _errors = {..._errors}..remove('parent_id');
      });
    }
  }

  Future<void> _pickTpl() async {
    final r = await showInvOptions<String>(
      context: context,
      title: '${Vocab.refurbCap} mặc định',
      options: [for (final e in khoRefurbTpls.entries) (e.key, e.value)],
      selected: _tpl,
    );
    if (r?.value != null && mounted) setState(() => _tpl = r!.value!);
  }

  /// Nhóm cài đặt mới (artifact da-nganh-ui A): chỉ khi API có trường mới
  /// (`import_default` / `attrs_source`), không thì khay y như trước.
  Widget? _kindSettings(List<KhoKind> kinds, {required bool busy}) {
    final hasFx = kinds.any((x) => x.importDefault != null);
    final hasAttrs = kinds.any((x) => x.attrsSource != null);
    if (!hasFx && !hasAttrs) return null;
    final k = _k;
    final name = _name.text.trim().isEmpty ? 'Loại mới' : _name.text.trim();
    final self = KhoKind(id: k?.id ?? '', name: _name.text.trim());
    final shown =
        _tone ??
        khoKindTone(self, [
          for (final x in kinds)
            if (x.id != k?.id) x,
          self,
        ]);
    final other = kinds
        .where((x) => x.id != k?.id && x.importDefault == true)
        .firstOrNull;
    final attrs = _own ?? _inherited(kinds);
    return OmniGroupSection(
      key: const ValueKey('kho-kind-settings'),
      dividerIndent: 14,
      children: [
        if (hasFx)
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OmniGroupRow(
                key: const ValueKey('kho-kind-tone'),
                title: 'Màu nhãn',
                error: _errors['tone'],
                chevron: false,
                trailing: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 190),
                  child: KhoKindPill(name: name, tone: shown),
                ),
              ),
              KhoKindToneRow(
                key: const ValueKey('kho-kind-tones'),
                tone: _tone,
                onChanged: busy ? null : (t) => setState(() => _tone = t),
              ),
            ],
          ),
        if (hasFx && !_qty)
          OmniGroupRow(
            key: const ValueKey('kho-kind-import-default'),
            title: 'Chọn sẵn khi nhập lô',
            subtitle: _importDefault && other != null
                ? 'Thay cho ${other.name}'
                : null,
            error: _errors['import_default'],
            chevron: false,
            trailing: Switch.adaptive(
              key: const ValueKey('kho-kind-import-default-switch'),
              value: _importDefault,
              onChanged: busy
                  ? null
                  : (v) => setState(() => _importDefault = v),
            ),
          ),
        if (hasAttrs)
          OmniGroupRow(
            key: const ValueKey('kho-kind-attrs'),
            title: 'Thuộc tính',
            value:
                '${attrs.length} · ${_own != null
                    ? 'khai riêng'
                    : _parent != null
                    ? 'theo loại cha'
                    : 'theo gói'}',
            error: _attrsError,
            onTap: busy ? null : () => setState(() => _pane = 1),
          ),
      ],
    );
  }

  /// Lỗi 422 đầu tiên của `attrs` / `attrs.<i>.<trường>`.
  String? get _attrsError => _errors.entries
      .where((e) => e.key.startsWith('attrs'))
      .firstOrNull
      ?.value;

  Widget _attrsPane(List<KhoKind> kinds, bool identityLocked) {
    final own = _own;
    final name = _name.text.trim().isEmpty ? 'Loại mới' : _name.text.trim();
    if (_pane == 2) {
      final i = _attrIndex;
      final def = own == null || i == null || i >= own.length ? null : own[i];
      return KhoKindAttrPane(
        key: ValueKey('kho-attr-pane-${def?.key ?? 'new'}'),
        kindName: name,
        def: def,
        takenKeys: [for (final d in own ?? const <KhoAttrDef>[]) d.key],
        identityLocked: identityLocked,
        onBack: () => setState(() => _pane = 1),
        onDone: (d) {
          final l = [...?own];
          if (def == null) {
            l.add(d);
          } else {
            l[i!] = d;
          }
          _setOwn(l);
          setState(() => _pane = 1);
        },
        onDelete: def == null || (identityLocked && def.identity)
            ? null
            : () {
                _setOwn([...own!]..removeAt(i!));
                setState(() => _pane = 1);
              },
      );
    }
    return KhoKindAttrsPane(
      kindName: name,
      attrs: own ?? _inherited(kinds),
      own: own != null,
      inheritText: _inheritText,
      error: _attrsError,
      onBack: () => setState(() => _pane = 0),
      onOwn: () => _setOwn([..._inherited(kinds)]),
      onOpen: (i) => setState(() {
        _attrIndex = i;
        _pane = 2;
      }),
      onAdd: () => setState(() {
        _attrIndex = null;
        _pane = 2;
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final k = _k;
    final kinds = khoKindsOf(ref);
    final usage = k == null
        ? null
        : ref.watch(khoKindUsageProvider(k.id)).valueOrNull;
    final busy = _saving || _deleting;
    final parentName = kinds.where((x) => x.id == _parent).firstOrNull?.name;
    if (_pane > 0) return _attrsPane(kinds, (usage?.items ?? 0) > 0);
    final settings = _kindSettings(kinds, busy: busy);
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: k == null ? 'Thêm loại hàng' : 'Sửa loại hàng',
      ),
      footer: FilledButton(
        key: const ValueKey('kho-kind-save'),
        onPressed: _name.text.trim().isEmpty || busy ? null : _save,
        child: Text(_saving ? 'Đang lưu…' : 'Lưu'),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            KhoTextField(
              label: 'Tên loại',
              controller: _name,
              fieldKey: const ValueKey('kho-kind-name'),
              error: _errors['name'],
              maxLength: 60,
              required: true,
              enabled: !busy,
            ),
            OmniGroupRow(
              key: const ValueKey('kho-kind-parent'),
              title: 'Thuộc danh mục cha',
              value: parentName ?? 'Không có',
              error: _errors['parent_id'],
              onTap: busy ? null : () => _pickParent(kinds),
            ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.sheetGap),
        OmniGroupSection(
          key: const ValueKey('kho-kind-tracking'),
          title: 'Cách quản lý',
          children: [
            OmniGroupRow(
              key: const ValueKey('kho-kind-unit'),
              title: 'Hàng cũ · theo từng ${Vocab.unit}',
              selected: !_qty,
              error: _qty ? null : _errors['tracking'],
              onTap: busy ? null : () => setState(() => _qty = false),
            ),
            OmniGroupRow(
              key: const ValueKey('kho-kind-qty'),
              title: 'Hàng mới · theo số lượng',
              selected: _qty,
              error: _qty ? _errors['tracking'] : null,
              onTap: busy ? null : () => setState(() => _qty = true),
            ),
          ],
        ),
        if (settings != null) ...[
          const SizedBox(height: OmniGroupSection.sheetGap),
          settings,
        ],
        const SizedBox(height: OmniGroupSection.sheetGap),
        OmniGroupSection(
          dividerIndent: 14,
          footer: _qty
              ? null
              : 'Để trống tồn lâu: theo loại cha, không có thì 90 ngày. ${Vocab.unitCap} '
                    'quá số ngày này vào tab Tồn lâu.',
          children: [
            if (!_qty)
              OmniGroupRow(
                key: const ValueKey('kho-kind-tpl'),
                title: '${Vocab.refurbCap} mặc định',
                value: khoRefurbTpls[_tpl],
                error: _errors['refurb_tpl'],
                onTap: busy ? null : _pickTpl,
              ),
            if (!_qty)
              KhoTextField(
                label: 'Tồn lâu sau (ngày)',
                controller: _aged,
                fieldKey: const ValueKey('kho-kind-aged'),
                error: _errors['aged_days'],
                digits: true,
                maxLength: 4,
                suffix: 'ngày',
                enabled: !busy,
              ),
            KhoTextField(
              label: 'Bảo hành mặc định (tháng)',
              controller: _warranty,
              fieldKey: const ValueKey('kho-kind-warranty'),
              error: _errors['warranty_months'],
              digits: true,
              maxLength: 3,
              suffix: 'tháng',
              enabled: !busy,
            ),
          ],
        ),
        if (k != null) ...[
          const SizedBox(height: OmniGroupSection.sheetGap),
          OmniGroupSection(
            key: const ValueKey('kho-kind-usage'),
            footer: usage == null
                ? null
                : usage.deletable
                ? usage.text
                : '${usage.text} Loại hàng đang được dùng nên không xoá '
                      'được.',
            children: [
              OmniGroupRow(
                key: const ValueKey('kho-kind-delete'),
                title: _deleting ? 'Đang xoá…' : 'Xoá loại hàng',
                destructive: usage?.deletable ?? false,
                chevron: false,
                onTap: usage?.deletable == true && !busy ? _delete : null,
              ),
            ],
          ),
        ],
      ],
    );
  }
}

// ======================================================= Nhập danh mục

/// Mở màn xem trước nhập danh mục (artifact kho-catalog-import).
Future<void> openKhoCatalogImport(
  BuildContext context, {
  required String source,
  required KhoCatalogImport parsed,
}) => Navigator.of(context).push<void>(
  omniPageRoute(
    context: context,
    fullscreenDialog: true,
    builder: (_) => KhoCatalogImportPage(source: source, parsed: parsed),
  ),
);

/// Kiểm rồi nhập danh mục (web `CatalogImportDialog`): Sẽ nhập N mã · Thêm
/// mới · Cập nhật · Bỏ qua (thiếu Mã hàng, loại không có — KHÔNG tự tạo —,
/// trùng mã dòng trên); nhập từng mã (`POST` / `PUT /kho/catalog`, không có
/// endpoint hàng loạt), tiến độ trên nút.
class KhoCatalogImportPage extends ConsumerStatefulWidget {
  const KhoCatalogImportPage({
    super.key,
    required this.source,
    required this.parsed,
  });

  final String source;
  final KhoCatalogImport parsed;

  @override
  ConsumerState<KhoCatalogImportPage> createState() =>
      _KhoCatalogImportPageState();
}

class _KhoCatalogImportPageState extends ConsumerState<KhoCatalogImportPage> {
  bool _busy = false;
  int _done = 0;

  List<KhoCatalogImportRow> get _rows => widget.parsed.rows;

  Future<void> _run(List<KhoCatalogImportRow> ready) async {
    if (_busy || ready.isEmpty) return;
    setState(() {
      _busy = true;
      _done = 0;
    });
    final r = await ref
        .read(khoCatalogActionsProvider)
        .importCatalog(
          ready,
          onProgress: (n) {
            if (mounted) setState(() => _done = n);
          },
          describe: InvUi.error,
        );
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    Navigator.of(context).pop();
    showOmniToast(
      null,
      r.failed.isEmpty
          ? 'Đã nhập ${InventoryFormat.number(r.ok)} mã vào danh mục.'
          : 'Đã nhập ${InventoryFormat.number(r.ok)} mã. '
                '${r.failed.take(3).join(' · ')}',
      messenger: messenger,
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    final skipped = [
      for (final r in rows)
        if (r.skip != null) r,
    ];
    final ready = [
      for (final r in rows)
        if (r.skip == null) r,
    ];
    final created = ready.where((r) => r.isCreate).length;
    final updated = ready.where((r) => r.isUpdate).length;
    final dock = OmniBottomDock(
      key: const ValueKey('kho-cimp-dock'),
      action: FilledButton(
        key: const ValueKey('kho-cimp-run'),
        onPressed: ready.isEmpty || _busy ? null : () => _run(ready),
        child: Text(
          _busy
              ? 'Đang nhập $_done/${ready.length}…'
              : 'Nhập ${InventoryFormat.number(ready.length)} mã',
          maxLines: 1,
        ),
      ),
    );
    final danger = OmniColors.dangerTextOf(context);

    Widget line(KhoCatalogImportRow r, {required bool skip}) {
      final rt = r.body?['rt'];
      final ws = r.body?['ws'];
      final sub = skip
          ? (r.kindText.isEmpty
                ? 'Dòng ${r.line}'
                : 'Dòng ${r.line} · Loại: ${r.kindText}')
          : [
              if (rt is int) 'lẻ ${KhoUi.vnd(rt)}',
              if (ws is int) 'sỉ ${KhoUi.vnd(ws)}',
              if (rt is! int && ws is! int) 'Dòng ${r.line}',
            ].join(' · ');
      return OmniMoneyRow(
        key: ValueKey('kho-cimp-${r.line}'),
        title: r.name.isEmpty ? '${r.brand} · trống'.trim() : r.name,
        subtitle: Text(sub),
        subtitleMaxLines: 2,
        status: skip
            ? OmniStatusLabel(
                label: r.skipLabel,
                tone: r.skip == KhoCatalogSkip.duplicate
                    ? OmniTone.neutral
                    : OmniTone.danger,
              )
            : OmniStatusLabel(
                label: r.isUpdate ? 'Cập nhật' : 'Thêm mới',
                tone: r.isUpdate ? OmniTone.info : OmniTone.neutral,
              ),
      );
    }

    return Scaffold(
      appBar: OmniAppBar(
        title: 'Nhập danh mục',
        subtitle: widget.source,
        close: true,
        showAccount: false,
      ),
      body: OmniDockLayer(
        dock: dock,
        body: CustomScrollView(
          key: const ValueKey('kho-cimp-scroll'),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                16,
                8,
                16,
                OmniDockLayer.listBottom(context),
              ),
              sliver: SliverMainAxisGroup(
                slivers: [
                  SliverToBoxAdapter(
                    child: OmniTotalCard(
                      key: const ValueKey('kho-cimp-hero'),
                      label: 'Sẽ nhập',
                      trailingLabel:
                          '${InventoryFormat.number(rows.length)} dòng đọc '
                          'được',
                      amount: '${InventoryFormat.number(ready.length)} mã',
                      stats: [
                        OmniTotalStat(
                          value: '${InventoryFormat.number(created)} mã',
                          label: 'Thêm mới',
                        ),
                        OmniTotalStat(
                          value: '${InventoryFormat.number(updated)} mã',
                          label: 'Cập nhật',
                        ),
                        OmniTotalStat(
                          value:
                              '${InventoryFormat.number(skipped.length)} dòng',
                          label: 'Bỏ qua',
                          warning: skipped.isNotEmpty,
                        ),
                      ],
                    ),
                  ),
                  if (rows.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(
                          top: OmniGroupSection.gap,
                        ),
                        child: Text(
                          'Tệp không có dòng nào dưới tiêu đề.',
                          style: OmniType.body.copyWith(color: danger),
                        ),
                      ),
                    ),
                  if (skipped.isNotEmpty) ...[
                    const SliverToBoxAdapter(
                      child: SizedBox(height: OmniGroupSection.gap),
                    ),
                    OmniSliverGroup(
                      key: const ValueKey('kho-cimp-skipped'),
                      title: 'Bỏ qua · ${skipped.length}',
                      dividerIndent: 16,
                      itemCount: skipped.length,
                      itemBuilder: (_, n) => line(skipped[n], skip: true),
                    ),
                  ],
                  if (ready.isNotEmpty) ...[
                    const SliverToBoxAdapter(
                      child: SizedBox(height: OmniGroupSection.gap),
                    ),
                    OmniSliverGroup(
                      key: const ValueKey('kho-cimp-ready'),
                      title: 'Sẽ nhập · ${ready.length}',
                      dividerIndent: 16,
                      itemCount: ready.length,
                      itemBuilder: (_, n) => line(ready[n], skip: false),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
