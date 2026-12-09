part of 'kho_catalog_forms.dart';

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
