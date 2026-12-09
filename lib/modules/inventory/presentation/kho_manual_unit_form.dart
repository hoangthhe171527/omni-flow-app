part of 'kho_purchase_forms.dart';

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
