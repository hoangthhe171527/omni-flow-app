import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/inventory_providers.dart';
import '../application/kho_moi_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_moi_models.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_moi_ui.dart';

/// Mở màn Sửa thông tin cây; trả `true` khi đã lưu.
Future<bool> openKhoUnitEdit(BuildContext context, KhoUnit unit) async =>
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => KhoUnitEditPage(unit: unit),
      ),
    ) ??
    false;

/// Sửa thông tin cây (treo D #50–#52, artifact "Việc treo Kho D" › App › Sửa
/// cây): nhóm iOS chữ HOA đầu nhóm — Thông tin (hãng, model, serial, màu,
/// cao, pedal, ngày về kho — KH-32) · Giá bán (giá lẻ, giá sỉ, dành bán lẻ —
/// khoá khi cây đang giữ cho đơn, KH-22; giá sàn chỉ xem) ·
/// Giá vốn (chỉ khi có `kho.cost`; khoá khi lô còn tạm tính) · Ghi chú.
/// Cây đã giao khoá hãng, model, serial. "Lưu" ghim đáy, chỉ gửi trường đổi
/// (`PUT /kho/units/{id}`); lỗi của máy chủ hiện dưới đúng ô.
class KhoUnitEditPage extends ConsumerStatefulWidget {
  const KhoUnitEditPage({super.key, required this.unit});

  final KhoUnit unit;

  @override
  ConsumerState<KhoUnitEditPage> createState() => _KhoUnitEditPageState();
}

class _KhoUnitEditPageState extends ConsumerState<KhoUnitEditPage> {
  late final _brand = TextEditingController(text: _u.brand);
  late final _model = TextEditingController(text: _u.model);
  late final _serial = TextEditingController(text: _u.serial);
  late final _color = TextEditingController(text: _u.color ?? '');
  late final _size = TextEditingController(text: _u.size ?? '');
  late final _pedal = TextEditingController(text: _u.pedal ?? '');
  late final _rt = TextEditingController(text: _money(_u.rt));
  late final _ws = TextEditingController(text: _money(_u.ws));
  late final _cost = TextEditingController(text: _money(_u.cost));
  late final _costNote = TextEditingController();
  late final _note = TextEditingController(text: _u.note ?? '');
  late bool _retail = _u.retailOnly;
  late DateTime? _received = _receivedOf(_u);

  bool _saving = false;
  Map<String, String> _errors = const {};

  KhoUnit get _u => widget.unit;

  static String _money(double? v) =>
      v == null ? '' : InventoryFormat.number(v.round());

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

  List<TextEditingController> get _all => [
    _brand,
    _model,
    _serial,
    _color,
    _size,
    _pedal,
    _rt,
    _ws,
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
    for (final c in _all) {
      c.dispose();
    }
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  bool get _showCost => ref.read(khoMoiPermsProvider).cost;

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

    if (!_u.identityLocked) {
      text('brand', _brand, _u.brand);
      text('model', _model, _u.model);
      text('serial', _serial, _u.serial);
    }
    text('color', _color, _u.color);
    text('size', _size, _u.size);
    text('pedal', _pedal, _u.pedal);
    if (_received case final d? when d != _receivedOf(_u)) {
      m['received_at'] = InventoryFormat.isoDay(d);
    }
    money('rt', _rt, _u.rt);
    money('ws', _ws, _u.ws);
    if (!_retailLocked && _retail != _u.retailOnly) {
      m['retail_only'] = _retail;
    }
    text('note', _note, _u.note);
    if (_showCost && !_u.costFromLot) {
      final cost = _parse(_cost.text);
      if (cost != null && cost != _u.cost?.round()) {
        m['cost'] = cost;
        final why = _costNote.text.trim();
        if (why.isNotEmpty) m['cost_note'] = why;
      }
    }
    return m;
  }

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
      if (mounted) Navigator.of(context).pop(true);
    } on ValidationException catch (e) {
      if (!mounted) return;
      final fields = <String, String>{
        for (final MapEntry(:key, :value) in e.errors.entries)
          if (value.isNotEmpty) key: value.first,
      };
      const known = {
        'brand',
        'model',
        'serial',
        'color',
        'size',
        'pedal',
        'rt',
        'ws',
        'cost',
        'cost_note',
        'note',
        'received_at',
      };
      setState(() {
        _saving = false;
        _errors = fields;
      });
      final rest = fields.entries.where((f) => !known.contains(f.key));
      if (fields.isEmpty || rest.isNotEmpty) {
        InvUi.toast(context, rest.firstOrNull?.value ?? e.message);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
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
        keyboardType: money ? TextInputType.number : keyboard,
        inputFormatters: money ? [_ThousandsFormatter()] : null,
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
    final lock = u.identityLocked;
    final showCost = ref.watch(khoMoiPermsProvider).cost;
    final dirty = _changes.isNotEmpty;
    final dock = OmniBottomDock(
      key: const ValueKey('kho-edit-dock'),
      action: FilledButton(
        key: const ValueKey('kho-edit-save'),
        onPressed: dirty && !_saving ? _save : null,
        child: Text(_saving ? 'Đang lưu…' : 'Lưu'),
      ),
    );

    final sections = <Widget>[
      OmniGroupSection(
        key: const ValueKey('kho-edit-group-info'),
        title: 'Thông tin',
        dividerIndent: 14,
        footer: lock ? 'Đã giao: không sửa hãng, model, serial.' : null,
        children: [
          _field('brand', 'Hãng', _brand, locked: lock),
          _field('model', 'Model', _model, locked: lock),
          _field('serial', 'Serial', _serial, locked: lock),
          _field('color', 'Màu', _color),
          _field('size', 'Cao (cm)', _size, keyboard: TextInputType.number),
          _field('pedal', 'Số pedal', _pedal, keyboard: TextInputType.number),
          _receivedField(),
        ],
      ),
      OmniGroupSection(
        key: const ValueKey('kho-edit-group-price'),
        title: 'Giá bán',
        dividerIndent: 14,
        footer: u.floor == null
            ? null
            : 'Giá sàn ${KhoUi.vnd(u.floor)} theo Danh mục hàng.',
        children: [
          _field('rt', 'Giá lẻ (₫)', _rt, money: true),
          _field('ws', 'Giá sỉ (₫)', _ws, money: true),
          OmniGroupRow(
            key: const ValueKey('kho-edit-retail'),
            title: 'Dành bán lẻ',
            subtitle: _retailLocked ? 'Đang giữ cho đơn, chưa đổi được' : null,
            trailing: Switch.adaptive(
              key: const ValueKey('kho-edit-retail-switch'),
              value: _retail,
              onChanged: _saving || _retailLocked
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
              : 'Đổi giá vốn ghi phiếu Sửa giá vốn.',
          children: [
            _field(
              'cost',
              'Giá vốn (₫)',
              _cost,
              money: true,
              locked: u.costFromLot,
            ),
            if (!u.costFromLot)
              _field(
                'cost_note',
                'Ghi chú giá vốn',
                _costNote,
                hint: 'Lý do sửa',
              ),
          ],
        ),
      OmniGroupSection(
        key: const ValueKey('kho-edit-group-note'),
        title: 'Ghi chú',
        dividerIndent: 14,
        children: [_field('note', 'Ghi chú', _note, maxLines: 4)],
      ),
    ];

    return Scaffold(
      appBar: OmniAppBar(
        title: 'Sửa thông tin',
        subtitle: u.name,
        close: true,
        showAccount: false,
      ),
      body: OmniDockLayer(
        dock: dock,
        body: ListView(
          key: const ValueKey('kho-edit-list'),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          // Nhóm cuối cuộn lên khỏi khay "Lưu" (artifact: Giá vốn nằm dưới
          // nút đáy).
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

/// `38500000` → `38.500.000` khi gõ.
class _ThousandsFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return const TextEditingValue();
    final text = InventoryFormat.number(int.parse(digits));
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
