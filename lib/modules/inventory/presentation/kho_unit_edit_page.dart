import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/error/app_exception.dart';
import '../../../core/utils/fx_money.dart';
import '../../../core/utils/thousands_input_formatter.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/inventory_providers.dart';
import '../application/kho_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_models.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_ui.dart';

/// Kết quả màn Sửa thông tin cây.
enum KhoUnitEditResult { saved, deleted }

/// Mở màn Sửa thông tin cây; [deletable] = hiện "Xoá cây" cuối form (KH-21,
/// [KhoUnitDetail.deletable]). Trả null khi đóng không đổi gì.
Future<KhoUnitEditResult?> openKhoUnitEdit(
  BuildContext context,
  KhoUnit unit, {
  bool deletable = false,
}) => Navigator.of(context).push<KhoUnitEditResult>(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => KhoUnitEditPage(unit: unit, deletable: deletable),
  ),
);

/// Sửa thông tin cây (KHO-2, artifact kho-unit-edit · kho-unit-edit2; web
/// `unit-page.tsx` `EditUnitDialog`): nhóm iOS — Thông tin (loại hàng, hãng,
/// model, serial, màu, cao, pedal) · Giá bán (giá sỉ, giá lẻ, dành bán lẻ —
/// khoá khi cây đang giữ cho đơn, KH-22; giá sàn chỉ xem) · Giá vốn (chỉ khi
/// có `kho.cost`: giá Yên thực tế, giá Invoice, chi phí tân trang, giá vốn +
/// lý do sửa → phiếu SV; khoá khi lô còn tạm tính) · Ngày về kho, Ghi chú ·
/// "Xoá cây" chữ đỏ cuối form (cây nhập lẻ chưa qua phiếu khác). Cây đã giao
/// khoá hãng, model, serial. "Lưu" ghim đáy, chỉ gửi trường đổi (`PUT
/// /kho/units/{id}`, `kho.adjust`); 422 hiện dưới đúng ô.
class KhoUnitEditPage extends ConsumerStatefulWidget {
  const KhoUnitEditPage({
    super.key,
    required this.unit,
    this.deletable = false,
  });

  final KhoUnit unit;

  /// Hiện "Xoá cây" cuối form.
  final bool deletable;

  @override
  ConsumerState<KhoUnitEditPage> createState() => _KhoUnitEditPageState();
}

class _KhoUnitEditPageState extends ConsumerState<KhoUnitEditPage> {
  late final _brand = TextEditingController(text: _u.brand);
  late final _model = TextEditingController(text: _u.model);
  late final _serial = TextEditingController(text: _u.serial);

  /// Ô thuộc tính (Đợt 3c), theo khoá; tạo khi loại cần tới.
  final _attrC = <String, TextEditingController>{};
  late final _rt = TextEditingController(text: _money(_u.rt));
  late final _ws = TextEditingController(text: _money(_u.ws));
  late final _yen = TextEditingController(text: _fxText(_u.yen));
  late final _invoiceYen = TextEditingController(text: _fxText(_u.invoiceYen));
  late final _refurbCost = TextEditingController(text: _money(_u.refurbCost));
  late final _cost = TextEditingController(text: _money(_u.cost));
  late final _costNote = TextEditingController();
  late final _note = TextEditingController(text: _u.note ?? '');
  late bool _retail = _u.retailOnly;
  late DateTime? _received = _receivedOf(_u);
  late String _kindId = _u.kindId;

  bool _saving = false;
  bool _deleting = false;
  bool _forceIdentityEdit = false;
  Map<String, String> _errors = const {};

  KhoUnit get _u => widget.unit;

  static String _money(double? v) =>
      v == null ? '' : InventoryFormat.number(v.round());

  /// Ngoại tệ của giá cây (đa ngành Đợt 4): `fx_currency`; thiếu = ¥ (API coi
  /// cây không mã là JPY). Exponent 0 → ô y như cũ (số nguyên, dấu chấm).
  String get _fxCur => FxMoney.code(_u.fxCurrency);
  int get _fxExp => FxMoney.exponent(_fxCur);

  String _fxText(double? v) =>
      _fxExp == 0 ? _money(v) : (v == null ? '' : FxMoney.input(v, _fxCur));

  int? _fxParse(String s) => _fxExp == 0 ? _parse(s) : FxMoney.parse(s, _fxCur);

  static int? _parse(String s) {
    final digits = s.replaceAll(RegExp(r'[^0-9]'), '');
    return digits.isEmpty ? null : int.parse(digits);
  }

  /// Ngày về kho của cây (`received_at`, `Y-m-d` hoặc ISO), chỉ phần ngày.
  static DateTime? _receivedOf(KhoUnit u) {
    final raw = u.receivedAt;
    if (raw == null || raw.length < 10) return null;
    return DateTime.tryParse(raw.substring(0, 10));
  }

  /// Cây đang giữ cho đơn: nút gạt "Dành bán lẻ" khoá (KH-22, D:282 · D:1369;
  /// API 422 `retail_only`).
  bool get _retailLocked => _u.sale == KhoSale.reserved;

  /// Danh tính bị khoá tuyệt đối (cây đã giao) hoặc khoá theo lô (khi chưa mở khoá).
  bool get _identityLocked =>
      _u.identityLocked || (_u.lotIdentityLocked && !_forceIdentityEdit);

  Future<void> _toggleForceIdentity(bool enable) async {
    if (!enable) {
      setState(() {
        _forceIdentityEdit = false;
        _brand.text = _u.brand;
        _model.text = _u.model;
        _serial.text = _u.serial;
      });
      return;
    }
    final ok = await showOmniConfirm(
      context: context,
      title: 'Mở khoá sửa danh tính theo lô?',
      message:
          'Cây nhập từ lô${_u.lotText == null ? '' : ' ${_u.lotText}'}. '
          'Chỉ sửa hãng / model / serial khi thực sự nhập sai lúc nhận lô.',
      confirmLabel: 'Mở khoá',
    );
    if (ok && mounted) {
      setState(() => _forceIdentityEdit = true);
    }
  }

  List<TextEditingController> get _all => [
    _brand,
    _model,
    _serial,
    _rt,
    _ws,
    _yen,
    _invoiceYen,
    _refurbCost,
    _cost,
    _costNote,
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

  /// Ô của thuộc tính [key], chữ ban đầu = giá trị của cây.
  TextEditingController _attr(String key) => _attrC.putIfAbsent(
    key,
    () =>
        TextEditingController(text: khoAttrText(_u.attr(key)))
          ..addListener(_changed),
  );

  /// Thuộc tính cây của loại đang chọn (piano / API cũ: màu, cao, pedal).
  List<KhoAttrDef> get _defs =>
      (ref.read(khoMetaProvider).valueOrNull ?? const KhoMeta()).attrsOf(
        _kindId,
        KhoAttrOn.unit,
      );

  void _changed() {
    if (mounted) setState(() {});
  }

  bool get _showCost => ref.read(khoPermsProvider).cost;

  /// Giá vốn đã đổi (chỉ khi có `kho.cost` và lô không còn tạm tính).
  bool get _costChanged {
    if (!_showCost || _u.costFromLot) return false;
    final cost = _parse(_cost.text);
    return cost != null && cost != _u.cost?.round();
  }

  /// Chỉ trường đổi so với cây đang có (thân `PUT`).
  Map<String, Object?> get _changes {
    final m = <String, Object?>{};
    void text(String key, TextEditingController c, String? was) {
      final v = c.text.trim();
      if (v != (was ?? '').trim()) m[key] = v.isEmpty ? null : v;
    }

    void money(String key, TextEditingController c, double? was) {
      final v = _parse(c.text);
      if (v != was?.round()) m[key] = v;
    }

    if (_kindId.isNotEmpty && _kindId != _u.kindId) m['kind_id'] = _kindId;
    if (!_identityLocked) {
      text('brand', _brand, _u.brand);
      text('model', _model, _u.model);
      text('serial', _serial, _u.serial);
      if (_u.lotIdentityLocked &&
          _forceIdentityEdit &&
          (m.containsKey('brand') ||
              m.containsKey('model') ||
              m.containsKey('serial'))) {
        m['force_identity_edit'] = true;
      }
    }
    // Mọi thuộc tính (cả màu · cao · pedal) gửi qua `attrs` (Đợt 3c §3).
    final defs = _defs;
    final attrs = khoAttrPatch(defs, {
      for (final d in defs) d.key: _attr(d.key).text,
    }, _u.attr);
    if (attrs.isNotEmpty) m['attrs'] = attrs;
    if (_received case final d? when d != _receivedOf(_u)) {
      m['received_at'] = InventoryFormat.isoDay(d);
    }
    money('ws', _ws, _u.ws);
    money('rt', _rt, _u.rt);
    if (!_retailLocked && _retail != _u.retailOnly) {
      m['retail_only'] = _retail;
    }
    text('note', _note, _u.note);
    if (_showCost) {
      // Đa ngành Đợt 4: giá ngoại tệ chỉ gửi khoá chung (số đơn vị nhỏ).
      void fx(String key, TextEditingController c, double? was) {
        final v = _fxParse(c.text);
        if (v != was?.round()) m[key] = v;
      }

      fx('fx', _yen, _u.yen);
      fx('invoice_fx', _invoiceYen, _u.invoiceYen);
      money('refurb_cost', _refurbCost, _u.refurbCost);
      if (_costChanged) {
        m['cost'] = _parse(_cost.text);
        final why = _costNote.text.trim();
        if (why.isNotEmpty) m['cost_note'] = why;
      }
    }
    return m;
  }

  /// Ô hiện được lỗi dưới ô; lỗi trường khác báo bằng toast.
  static const _known = {
    'kind_id',
    'brand',
    'model',
    'serial',
    'color',
    'size',
    'pedal',
    'rt',
    'ws',
    'retail_only',
    'fx',
    'invoice_fx',
    'refurb_cost',
    'cost',
    'cost_note',
    'note',
    'received_at',
  };

  Future<void> _save() async {
    final changes = _changes;
    if (changes.isEmpty || _saving) return;
    if (changes.containsKey('model') && changes['model'] == null) {
      setState(() => _errors = {'model': 'Nhập model.'});
      return;
    }
    setState(() {
      _saving = true;
      _errors = const {};
    });
    try {
      await updateKhoUnit(ref, _u.id, changes);
      if (mounted) Navigator.of(context).pop(KhoUnitEditResult.saved);
    } on ValidationException catch (e) {
      if (!mounted) return;
      final fields = khoAttrRootErrors(KhoAttrOn.unit, {
        for (final MapEntry(:key, :value) in e.errors.entries)
          if (value.isNotEmpty) key: value.first,
      });
      // Lỗi của khoá chung (đa ngành Đợt 4) hiện dưới ô giá ngoại tệ (ô giữ
      // mã `yen` / `invoice_yen`).
      for (final (fx, cell) in const [
        ('fx', 'yen'),
        ('invoice_fx', 'invoice_yen'),
      ]) {
        if (fields[fx] case final v?) fields[cell] = v;
      }
      setState(() {
        _saving = false;
        _errors = fields;
      });
      final rest = fields.entries.where(
        (f) => !_known.contains(f.key) && !f.key.startsWith('attrs.'),
      );
      if (fields.isEmpty || rest.isNotEmpty) {
        InvUi.toast(context, rest.firstOrNull?.value ?? e.message);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      InvUi.toast(context, InvUi.error(e));
    }
  }

  /// "Xoá cây" (KH-21, artifact kho-confirm-del): hỏi lại nêu cây và hệ quả,
  /// xoá rồi đóng màn. 422 / 403 hiện câu của server, ở lại màn.
  Future<void> _delete() async {
    if (_deleting || _saving) return;
    final u = _u;
    final label = u.serial.isEmpty ? u.name : '${u.name} ${u.serial}';
    final ok = await showOmniConfirm(
      context: context,
      title: 'Xoá ${Vocab.unit} $label?',
      message:
          '${Vocab.unitCap} bị xoá khỏi tồn kho cùng phiếu nhập lẻ, không khôi phục được.',
      confirmLabel: 'Xoá ${Vocab.unit}',
      destructive: true,
    );
    if (!ok || !mounted || _deleting) return;
    setState(() => _deleting = true);
    try {
      await deleteKhoUnit(ref, u.id);
      if (mounted) Navigator.of(context).pop(KhoUnitEditResult.deleted);
    } catch (e) {
      if (!mounted) return;
      setState(() => _deleting = false);
      InvUi.toast(context, InvUi.error(e));
    }
  }

  Widget _field(
    String key,
    String label,
    TextEditingController c, {
    bool locked = false,
    bool money = false,
    TextInputType? keyboard,
    int maxLines = 1,
    String? hint,
    int decimals = 0,
  }) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return OmniGroupField(
      key: ValueKey('kho-edit-$key'),
      label: label,
      error: _errors[key],
      child: TextField(
        key: ValueKey('kho-edit-$key-input'),
        controller: c,
        readOnly: locked || _saving,
        enabled: !locked,
        maxLines: maxLines,
        minLines: 1,
        maxLength: key == 'cost_note' ? 500 : null,
        keyboardType: money
            ? (decimals > 0
                  ? const TextInputType.numberWithOptions(decimal: true)
                  : TextInputType.number)
            : keyboard,
        // Ngoại tệ có số lẻ (USD…): gõ theo đơn vị lớn `1.234,56`.
        inputFormatters: money
            ? (decimals > 0
                  ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))]
                  : [const ThousandsInputFormatter()])
            : null,
        textInputAction: maxLines > 1
            ? TextInputAction.newline
            : TextInputAction.next,
        onChanged: (_) {
          if (_errors.containsKey(key)) {
            setState(() => _errors = {..._errors}..remove(key));
          }
        },
        style: OmniType.body.copyWith(
          color: locked ? muted : null,
          fontFeatures: money ? OmniType.tabular : null,
        ),
        decoration: omniBareDecoration(
          InputDecoration(
            hintText: hint,
            counterText: '',
            suffixIcon: locked
                ? Icon(LucideIcons.lock, size: OmniIconSize.sm, color: muted)
                : null,
            suffixIconConstraints: const BoxConstraints(
              minWidth: 24,
              minHeight: 24,
            ),
          ),
        ),
      ),
    );
  }

  /// Nhãn riêng của màn cho thuộc tính cũ (gói piano).
  static const _attrLabels = {
    'color': 'Màu',
    'size': 'Cao (cm)',
    'pedal': 'Số pedal',
  };

  /// Ô một thuộc tính (Đợt 3c): thuộc tính cũ giữ khoá lỗi, nhãn, bàn phím
  /// cũ; thuộc tính mới khoá lỗi `attrs.<khoá>`; `select` = dòng chọn.
  Widget _attrField(KhoAttrDef d, bool busy) {
    final root = khoAttrIsRoot(KhoAttrOn.unit, d.key);
    final key = root ? d.key : 'attrs.${d.key}';
    final label = khoAttrLabel(d, _attrLabels);
    final c = _attr(d.key);
    if (d.isSelect) {
      return OmniGroupRow(
        key: ValueKey('kho-edit-$key'),
        title: label,
        value: c.text.isEmpty ? '—' : c.text,
        error: _errors[key],
        onTap: busy
            ? null
            : () async {
                final r = await showInvOptions<String>(
                  context: context,
                  title: label,
                  options: [for (final o in d.options) (o, o)],
                  selected: c.text.isEmpty ? null : c.text,
                  allLabel: 'Để trống',
                );
                if (r == null || !mounted) return;
                c.text = r.value ?? '';
                setState(() => _errors = {..._errors}..remove(key));
              },
      );
    }
    // Cao, pedal của gói piano: bàn phím số như trước.
    final number =
        d.isNumber || (d.key != 'color' && root && label == _attrLabels[d.key]);
    return _field(
      key,
      label,
      c,
      keyboard: number ? TextInputType.number : null,
    );
  }

  /// Loại hàng (web: chỉ loại theo từng cây).
  Future<void> _pickKind(List<KhoKind> kinds) async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Loại hàng',
      options: [for (final k in kinds) (k.id, k.name)],
      selected: _kindId,
    );
    final id = r?.value;
    if (id == null || !mounted) return;
    setState(() {
      _kindId = id;
      _errors = {..._errors}..remove('kind_id');
    });
  }

  /// Lịch chọn Ngày về kho: không cho ngày sau hôm nay (KH-32; API 422
  /// `received_at` — tháng đã khoá sổ, ngày tương lai — hiện dưới ô).
  Future<void> _pickReceived() async {
    final now = ref.read(inventoryTodayProvider);
    final today = DateTime(now.year, now.month, now.day);
    final cur = _received;
    final initial = cur == null || cur.isAfter(today) ? today : cur;
    final first = DateTime(2000);
    final d = await pickOmniDate(
      context: context,
      initialDate: initial,
      firstDate: initial.isBefore(first) ? initial : first,
      lastDate: today,
      helpText: 'Ngày về kho',
    );
    if (d == null || !mounted) return;
    setState(() {
      _received = DateTime(d.year, d.month, d.day);
      _errors = {..._errors}..remove('received_at');
    });
  }

  /// Ô ngày cùng kiểu ô chữ (nhãn trên, giá trị dưới); chạm cả ô mở lịch.
  Widget _receivedField() {
    final d = _received;
    final text = d == null
        ? 'Chọn ngày'
        : InventoryFormat.dmy(InventoryFormat.isoDay(d));
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Semantics(
      button: true,
      label: 'Ngày về kho $text, chạm để đổi',
      excludeSemantics: true,
      child: InkWell(
        key: const ValueKey('kho-edit-received_at-input'),
        onTap: _saving ? null : _pickReceived,
        child: OmniGroupField(
          key: const ValueKey('kho-edit-received_at'),
          label: 'Ngày về kho',
          error: _errors['received_at'],
          child: Row(
            children: [
              Expanded(
                child: Text(
                  text,
                  style: OmniType.body.copyWith(
                    color: d == null ? muted : null,
                    fontFeatures: OmniType.tabular,
                  ),
                ),
              ),
              Icon(
                LucideIcons.calendarDays,
                size: OmniIconSize.sm,
                color: muted,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final u = _u;
    final perms = ref.watch(khoPermsProvider);
    final lock = _identityLocked;
    final showCost = perms.cost;
    final canForce = u.lotIdentityLocked && perms.close;
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final unitKinds = [
      for (final k in meta.kinds)
        if (!k.byQty) k,
    ];
    final dirty = _changes.isNotEmpty;
    final busy = _saving || _deleting;
    final dock = OmniBottomDock(
      key: const ValueKey('kho-edit-dock'),
      action: FilledButton(
        key: const ValueKey('kho-edit-save'),
        onPressed: dirty && !busy ? _save : null,
        child: Text(_saving ? 'Đang lưu…' : 'Lưu'),
      ),
    );

    final sections = <Widget>[
      OmniGroupSection(
        key: const ValueKey('kho-edit-group-info'),
        title: 'Thông tin',
        dividerIndent: 14,
        footer: u.identityLocked
            ? 'Đã giao: không sửa hãng, model, serial.'
            : u.lotIdentityLocked && !_forceIdentityEdit
            ? canForce
                  ? 'Cây nhập theo lô — bật mở khoá để sửa hãng, model, serial.'
                  : 'Cây nhập theo lô — chỉ quản trị viên có quyền chốt lô mới sửa được hãng, model, serial.'
            : null,
        children: [
          OmniGroupRow(
            key: const ValueKey('kho-edit-kind'),
            title: 'Loại hàng',
            value: meta.kindName(_kindId) ?? '—',
            error: _errors['kind_id'],
            onTap: busy || unitKinds.isEmpty
                ? null
                : () => _pickKind(unitKinds),
          ),
          if (canForce)
            OmniGroupRow(
              key: const ValueKey('kho-edit-force-identity'),
              title: 'Mở khoá sửa hãng / model / serial',
              subtitle: 'Ghi nhận điều chỉnh danh tính cây theo lô',
              trailing: Switch.adaptive(
                key: const ValueKey('kho-edit-force-identity-switch'),
                value: _forceIdentityEdit,
                onChanged: busy ? null : _toggleForceIdentity,
              ),
            ),
          _field('brand', 'Hãng', _brand, locked: lock),
          _field('model', 'Model', _model, locked: lock),
          _field('serial', 'Serial', _serial, locked: lock),
          for (final d in meta.attrsOf(_kindId, KhoAttrOn.unit))
            _attrField(d, busy),
        ],
      ),
      OmniGroupSection(
        key: const ValueKey('kho-edit-group-price'),
        title: 'Giá bán',
        dividerIndent: 14,
        footer: u.floor == null
            ? 'Giá sàn đặt ở Danh mục hàng.'
            : 'Giá sàn ${KhoUi.vnd(u.floor)} theo Danh mục hàng.',
        children: [
          _field('ws', 'Giá sỉ (₫)', _ws, money: true),
          _field('rt', 'Giá lẻ (₫)', _rt, money: true),
          OmniGroupRow(
            key: const ValueKey('kho-edit-retail'),
            title: 'Dành bán lẻ',
            subtitle: _retailLocked ? 'Đang giữ cho đơn, chưa đổi được' : null,
            error: _errors['retail_only'],
            trailing: Switch.adaptive(
              key: const ValueKey('kho-edit-retail-switch'),
              value: _retail,
              onChanged: busy || _retailLocked
                  ? null
                  : (v) => setState(() => _retail = v),
            ),
          ),
        ],
      ),
      if (showCost)
        OmniGroupSection(
          key: const ValueKey('kho-edit-group-cost'),
          title: 'Giá vốn',
          dividerIndent: 14,
          footer: u.costFromLot
              ? 'Tạm tính theo lô${u.lotText == null ? '' : ' ${u.lotText}'}. '
                    'Chốt giá vốn ở Lô hàng.'
              : 'Đổi giá vốn ghi phiếu Sửa giá vốn. Việc lẻ, vật tư, phân bổ '
                    'tự cộng thêm.',
          children: [
            _field(
              'yen',
              FxMoney.isLegacy(_fxCur)
                  ? 'Giá Yên thực tế (¥)'
                  : 'Giá thực tế ($_fxCur)',
              _yen,
              money: true,
              decimals: _fxExp,
            ),
            _field(
              'invoice_yen',
              'Giá Invoice (${FxMoney.symbol(_fxCur)})',
              _invoiceYen,
              money: true,
              decimals: _fxExp,
            ),
            _field(
              'refurb_cost',
              'Chi phí ${Vocab.refurb} (đ)',
              _refurbCost,
              money: true,
            ),
            _field(
              'cost',
              'Giá vốn (₫)',
              _cost,
              money: true,
              locked: u.costFromLot,
            ),
            if (_costChanged)
              _field(
                'cost_note',
                'Lý do sửa giá vốn',
                _costNote,
                hint: 'Thiếu phí bốc xếp',
              ),
          ],
        ),
      OmniGroupSection(
        key: const ValueKey('kho-edit-group-note'),
        dividerIndent: 14,
        footer: 'Ngày tồn tính từ ngày này.',
        children: [
          _receivedField(),
          _field('note', 'Ghi chú', _note, maxLines: 4),
        ],
      ),
      if (widget.deletable)
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('kho-edit-delete'),
              title: _deleting ? 'Đang xoá…' : 'Xoá ${Vocab.unit}',
              destructive: true,
              onTap: busy ? null : _delete,
            ),
          ],
        ),
    ];

    return Scaffold(
      appBar: OmniAppBar(
        title: 'Sửa thông tin ${Vocab.unit}',
        subtitle: [
          u.name,
          if (u.source.isNotEmpty) khoSourceLabel(u.source),
        ].join(' · '),
        close: true,
        showAccount: false,
      ),
      body: OmniDockLayer(
        dock: dock,
        body: ListView(
          key: const ValueKey('kho-edit-list'),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          // Nhóm cuối cuộn lên khỏi khay "Lưu".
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
