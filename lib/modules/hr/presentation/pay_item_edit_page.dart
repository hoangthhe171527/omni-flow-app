import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/pay_items_providers.dart';
import '../domain/hr_format.dart';
import '../domain/pay_items.dart';

/// Thêm / sửa một khoản lương (artifact tách hoa hồng/KPI/phụ cấp, duyệt
/// 10/12/2026 — màn `pc-edit`; web `item-drawer.tsx`). "Giao cho" ba lối:
/// bảng lương, nhóm (bộ phận, gồm bộ phận con), người; mức riêng từng người
/// thắng mức chung. Nút Lưu ghim đáy; rời khi đang sửa thì hỏi.
class PayItemEditPage extends ConsumerStatefulWidget {
  const PayItemEditPage({super.key, this.itemId});

  /// `null` = khoản mới.
  final String? itemId;

  @override
  ConsumerState<PayItemEditPage> createState() => _PayItemEditPageState();
}

class _PayItemEditPageState extends ConsumerState<PayItemEditPage> {
  bool _ready = false;
  PayItem? _item;
  String _name = '';
  String _kind = 'cong';
  String _calc = 'fixed';
  double _value = 0;
  String _cond = 'none';
  double _condN = 0;
  bool _enabled = true;
  List<String> _templates = const [];
  List<String> _units = const [];
  List<AssignPerson> _people = const [];
  int _tab = 0;

  bool _touched = false;
  bool _busy = false;
  bool _saved = false;
  String? _error;
  ({PayPreview now, PayPreview base})? _preview;
  bool _previewing = false;

  bool get _isNew => widget.itemId == null;
  bool get _system => _item?.system ?? false;

  void _init(PayItem? it) {
    _ready = true;
    _item = it;
    if (it == null) return;
    _name = it.name;
    _kind = it.kind;
    _calc = it.calc;
    _value = it.value;
    _cond = it.cond;
    _condN = it.condN;
    _enabled = it.enabled;
    _templates = it.templates;
    _units = it.assign.unitIds;
    _people = it.assign.people;
    _tab = it.templates.isNotEmpty
        ? 0
        : it.assign.unitIds.isNotEmpty
        ? 1
        : it.assign.people.any((p) => p.value == null)
        ? 2
        : 0;
  }

  void _edit(VoidCallback f) => setState(() {
    f();
    _touched = true;
    _preview = null;
  });

  PayAssign get _assign => PayAssign(unitIds: _units, people: _people);

  Map<String, dynamic> _body() => payItemBody(
    name: _name,
    kind: _kind,
    calc: _calc,
    value: _value,
    cond: _cond,
    condN: _condN,
    templates: _templates,
    enabled: _enabled,
    assign: _assign,
  );

  /// Lỗi chặn lưu (như web): thiếu tên, chưa giao cho ai.
  String? _problem() {
    if (_name.trim().isEmpty) return 'Nhập tên khoản.';
    if (_templates.isEmpty && _assign.isEmpty) {
      return 'Chọn ít nhất một bảng lương, nhóm hoặc người.';
    }
    return null;
  }

  // ── Chọn giá trị ─────────────────────────────────────────────────────────

  /// Ô Mức / mức riêng: tiền nhập số nguyên; tỉ lệ, hệ số giữ 2 số lẻ.
  Future<double?> _askValue(String title, double initial) async {
    final rate = isRateCalc(_calc);
    final v = await showOmniMoneyKeypad(
      context: context,
      title: title,
      unit: calcUnit(_calc),
      decimals: rate ? 2 : 0,
      initial: rate ? initial * 100 : initial,
    );
    if (v == null) return null;
    return rate ? v / 100 : v.toDouble();
  }

  Future<void> _pickName() async {
    final v = await showOmniPrompt(
      context: context,
      title: 'Tên khoản',
      confirmLabel: 'Xong',
      hintText: 'Ví dụ: Phụ cấp điện thoại',
      initialValue: _name,
      maxLength: 120,
      fieldKey: const ValueKey('pie-name-input'),
    );
    if (v != null && v.trim().isNotEmpty && mounted) {
      _edit(() => _name = v.trim());
    }
  }

  Future<void> _pickValue() async {
    final v = await _askValue('Mức', _value);
    if (v != null && mounted) _edit(() => _value = v);
  }

  Future<void> _pickCondN() async {
    final v = await showOmniMoneyKeypad(
      context: context,
      title: condNLabel(_calc, _cond),
      unit: '',
      initial: _condN,
    );
    if (v != null && mounted) _edit(() => _condN = v.toDouble());
  }

  Future<String?> _pickFrom(
    String title,
    Map<String, String> options, {
    String? current,
    Map<String, String> subtitles = const {},
  }) => showOmniSheet<String>(
    context: context,
    builder: (sheet) => OmniSheetBody(
      header: OmniSheetHeader(title: title),
      children: [
        OmniGroupSection(
          children: [
            for (final e in options.entries)
              OmniGroupRow(
                key: ValueKey('pie-opt-${e.key}'),
                title: e.value,
                subtitle: subtitles[e.key],
                selected: e.key == current,
                chevron: false,
                onTap: () => Navigator.of(sheet).pop(e.key),
              ),
          ],
        ),
      ],
    ),
  );

  Future<void> _pickCalc() async {
    final v = await _pickFrom('Cách tính', calcLabels, current: _calc);
    if (v != null && mounted) _edit(() => _calc = v);
  }

  Future<void> _pickCond() async {
    final v = await _pickFrom('Điều kiện', condLabels, current: _cond);
    if (v != null && mounted) _edit(() => _cond = v);
  }

  Future<void> _addUnit(List<PayUnit> units, Map<String, int> heads) async {
    final v = await _pickFrom(
      'Thêm nhóm',
      {
        for (final u in units)
          if (!_units.contains(u.id)) u.id: u.name,
      },
      subtitles: {for (final u in units) u.id: '${heads[u.id] ?? 0} người'},
    );
    if (v != null && mounted) _edit(() => _units = [..._units, v]);
  }

  Future<void> _addPerson(List<PayPerson> people, {required bool own}) async {
    final taken = {for (final p in _people) p.membershipId};
    final id = await _pickFrom(
      own ? 'Thêm mức riêng' : 'Thêm người',
      {
        for (final p in people)
          if (!taken.contains(p.membershipId)) p.membershipId: p.name,
      },
      subtitles: {
        for (final p in people)
          if (p.unitName != null) p.membershipId: p.unitName!,
      },
    );
    if (id == null || !mounted) return;
    if (!own) {
      _edit(() => _people = [..._people, AssignPerson(id, null)]);
      return;
    }
    final v = await _askValue('Mức riêng', _value);
    if (v != null && mounted) {
      _edit(() => _people = [..._people, AssignPerson(id, v)]);
    }
  }

  Future<void> _editOwn(AssignPerson p, String name) async {
    final v = await _askValue('Mức riêng · $name', p.value ?? _value);
    if (v == null || !mounted) return;
    _edit(
      () => _people = [
        for (final x in _people)
          x.membershipId == p.membershipId
              ? AssignPerson(x.membershipId, v)
              : x,
      ],
    );
  }

  void _removePerson(String id) => _edit(
    () => _people = _people.where((p) => p.membershipId != id).toList(),
  );

  // ── Lưu / xoá / tính thử ─────────────────────────────────────────────────

  Future<void> _save() async {
    final p = _problem();
    if (p != null) {
      setState(() => _error = p);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(payItemsActionsProvider).save(widget.itemId, _body());
      if (!mounted) return;
      setState(() => _saved = true);
      showOmniToast(context, 'Đã lưu khoản "${_name.trim()}".');
      Navigator.of(context).pop();
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is ValidationException && e.errors.isNotEmpty
            ? e.errors.values.first.first
            : e.message;
      });
    }
  }

  Future<void> _delete() async {
    final ok = await showOmniConfirm(
      context: context,
      title: 'Xoá khoản "${_item!.name}"?',
      message: 'Kỳ lương đã chốt giữ nguyên; kỳ sau không tính khoản này.',
      confirmLabel: 'Xoá',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(payItemsActionsProvider).delete(_item!.id);
      if (!mounted) return;
      setState(() => _saved = true);
      showOmniToast(context, 'Đã xoá khoản.');
      Navigator.of(context).pop();
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  Future<void> _runPreview(List<PayItem> all) async {
    setState(() => _previewing = true);
    try {
      final list = previewSet(
        all,
        id: widget.itemId,
        code: _item?.code ?? '',
        system: _system,
        body: _body(),
      );
      final r = await ref.read(payItemsActionsProvider).preview(list);
      if (mounted) setState(() => _preview = r);
    } on AppException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _previewing = false);
    }
  }

  Future<void> _confirmLeave() async {
    final ok = await showOmniConfirm(
      context: context,
      title: 'Rời trang?',
      message: 'Các thay đổi chưa lưu sẽ mất.',
      confirmLabel: 'Rời trang',
      destructive: true,
    );
    if (ok && mounted) {
      setState(() => _saved = true);
      Navigator.of(context).pop();
    }
  }

  // ── Giao diện ────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final title = _isNew ? 'Thêm khoản lương' : 'Sửa khoản lương';
    if (!ref.watch(payItemsAccessProvider)) {
      return Scaffold(
        appBar: OmniAppBar(title: title),
        body: const OmniEmptyState(
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền cài khoản lương',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    final items = ref.watch(payItemsProvider);
    if (!_ready && items.hasValue) {
      final it = _isNew
          ? null
          : items.value!.where((x) => x.id == widget.itemId).firstOrNull;
      if (_isNew || it != null) _init(it);
    }
    if (!_ready) {
      final missing = items.hasValue;
      return Scaffold(
        appBar: OmniAppBar(title: title),
        body: items.hasError
            ? OmniEmptyState(
                icon: LucideIcons.circleAlert,
                tone: OmniEmptyTone.neutral,
                title: 'Không tải được khoản lương',
                message: 'Máy chủ đang bận hoặc mất kết nối.',
                actionLabel: 'Thử lại',
                onAction: () => ref.invalidate(payItemsProvider),
              )
            : missing
            ? OmniEmptyState(
                icon: LucideIcons.searchX,
                tone: OmniEmptyTone.neutral,
                title: 'Không tìm thấy khoản này',
                message: 'Khoản có thể đã bị xoá.',
                actionLabel: 'Quay lại',
                onAction: () => Navigator.of(context).maybePop(),
              )
            : const OmniSkeletonList(count: 6, height: 56),
      );
    }
    return PopScope(
      canPop: _saved || !_touched || _busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: OmniAppBar(title: title),
        body: _form(context, items.valueOrNull ?? const []),
      ),
    );
  }

  Widget _form(BuildContext context, List<PayItem> all) {
    final people = ref.watch(payPeopleProvider).valueOrNull ?? const [];
    final units = ref.watch(payUnitsProvider).valueOrNull ?? const [];
    final names = {for (final p in people) p.membershipId: p.name};
    final unitNames = {for (final u in units) u.id: u.name};
    final heads = headcountByUnit(units.map((u) => u.id), people, units);
    final plain = [
      for (final p in _people)
        if (p.value == null) p,
    ];
    final own = [
      for (final p in _people)
        if (p.value != null) p,
    ];
    final sys = _system;
    final common = commonCalcs.contains(_calc);

    OmniGroupRow removable(
      String key,
      String title,
      String? sub,
      VoidCallback onRemove, {
      String? value,
      VoidCallback? onTap,
    }) => OmniGroupRow(
      key: ValueKey(key),
      title: title,
      subtitle: sub,
      value: value,
      onTap: _busy ? null : onTap,
      chevron: false,
      trailing: IconButton(
        tooltip: 'Gỡ $title',
        icon: const Icon(LucideIcons.x, size: 18),
        onPressed: _busy ? null : onRemove,
      ),
    );

    final assignChildren = switch (_tab) {
      0 => [
        for (final t in payTemplates.entries)
          OmniGroupRow(
            key: ValueKey('pie-tpl-${t.key}'),
            title: t.value,
            selected: _templates.contains(t.key),
            chevron: false,
            onTap: _busy
                ? null
                : () => _edit(
                    () => _templates = _templates.contains(t.key)
                        ? _templates.where((x) => x != t.key).toList()
                        : [..._templates, t.key],
                  ),
          ),
      ],
      1 => [
        for (final id in _units)
          removable(
            'pie-unit-$id',
            unitNames[id] ?? 'Nhóm không rõ',
            '${heads[id] ?? 0} người',
            () => _edit(() => _units = _units.where((x) => x != id).toList()),
          ),
        OmniGroupRow.add(
          key: const ValueKey('pie-add-unit'),
          title: 'Thêm nhóm',
          onTap: () => _addUnit(units, heads),
        ),
      ],
      _ => [
        for (final p in plain)
          removable(
            'pie-person-${p.membershipId}',
            names[p.membershipId] ?? 'Không rõ',
            null,
            () => _removePerson(p.membershipId),
          ),
        OmniGroupRow.add(
          key: const ValueKey('pie-add-person'),
          title: 'Thêm người',
          onTap: () => _addPerson(people, own: false),
        ),
      ],
    };

    final preview = _preview;
    final delta = preview == null ? 0 : preview.now.total - preview.base.total;

    return OmniDockLayer(
      dock: OmniBottomDock(
        action: FilledButton(
          key: const ValueKey('pie-save'),
          onPressed: _busy ? null : _save,
          child: Text(_busy ? 'Đang lưu…' : 'Lưu', maxLines: 1),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          OmniDockLayer.listBottom(context),
        ),
        children: [
          if (_error case final e?) ...[
            OmniBanner(
              key: const ValueKey('pie-error'),
              tone: OmniBannerTone.danger,
              title: 'Chưa lưu được',
              message: e,
            ),
            const SizedBox(height: OmniSpacing.md),
          ],
          OmniGroupSection(
            key: const ValueKey('pie-main'),
            dividerIndent: 14,
            children: [
              OmniGroupRow(
                key: const ValueKey('pie-name'),
                title: 'Tên',
                value: _name.isEmpty ? 'Nhập tên' : _name,
                onTap: _busy ? null : _pickName,
              ),
              OmniGroupRow(
                key: const ValueKey('pie-enabled'),
                title: 'Đang dùng',
                chevron: false,
                trailing: Switch.adaptive(
                  value: _enabled,
                  onChanged: _busy ? null : (v) => _edit(() => _enabled = v),
                ),
              ),
            ],
          ),
          const SizedBox(height: OmniGroupSection.gap),
          if (!sys) ...[
            OmniSegmented(
              key: const ValueKey('pie-kind'),
              labels: const ['Khoản cộng', 'Khoản trừ'],
              index: _kind == 'tru' ? 1 : 0,
              onChanged: (i) => _edit(() => _kind = i == 1 ? 'tru' : 'cong'),
            ),
            const SizedBox(height: OmniSpacing.md),
          ],
          OmniGroupSection(
            key: const ValueKey('pie-calc'),
            title: 'Cách tính',
            dividerIndent: 14,
            children: [
              if (sys)
                OmniGroupRow(
                  key: const ValueKey('pie-calc-locked'),
                  title: calcLabels[_calc] ?? _calc,
                  subtitle: 'Khoản có sẵn · không đổi cách tính, không xoá',
                  chevron: false,
                )
              else ...[
                for (final c in commonCalcs)
                  OmniGroupRow(
                    key: ValueKey('pie-calc-$c'),
                    title: calcLabels[c]!,
                    selected: _calc == c,
                    chevron: false,
                    onTap: _busy ? null : () => _edit(() => _calc = c),
                  ),
                OmniGroupRow(
                  key: const ValueKey('pie-calc-other'),
                  title: 'Cách khác',
                  value: common ? null : calcLabels[_calc],
                  selected: !common,
                  onTap: _busy ? null : _pickCalc,
                ),
              ],
            ],
          ),
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupSection(
            key: const ValueKey('pie-rule'),
            dividerIndent: 14,
            children: [
              if (_calc != 'cont')
                OmniGroupRow(
                  key: const ValueKey('pie-value'),
                  title: 'Mức',
                  value: valueText(_calc, _value),
                  onTap: _busy ? null : _pickValue,
                ),
              OmniGroupRow(
                key: const ValueKey('pie-cond'),
                title: 'Điều kiện',
                value: condLabels[_cond] ?? _cond,
                onTap: _busy ? null : _pickCond,
              ),
              if (needCondN(_calc, _cond))
                OmniGroupRow(
                  key: const ValueKey('pie-cond-n'),
                  title: condNLabel(_calc, _cond),
                  value: HrFormat.decimal(_condN),
                  onTap: _busy ? null : _pickCondN,
                ),
            ],
          ),
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupHeader(title: 'Giao cho'),
          OmniSegmented(
            key: const ValueKey('pie-assign-tab'),
            labels: const ['Bảng lương', 'Nhóm', 'Người'],
            counts: [_templates.length, _units.length, plain.length],
            index: _tab,
            onChanged: (i) => setState(() => _tab = i),
          ),
          const SizedBox(height: OmniSpacing.sm),
          OmniGroupSection(
            key: ValueKey('pie-assign-$_tab'),
            dividerIndent: 14,
            children: assignChildren,
          ),
          if (_calc != 'cont') ...[
            const SizedBox(height: OmniGroupSection.gap),
            OmniGroupSection(
              key: const ValueKey('pie-own'),
              title: 'Mức riêng',
              dividerIndent: 14,
              children: [
                for (final p in own)
                  removable(
                    'pie-own-${p.membershipId}',
                    names[p.membershipId] ?? 'Không rõ',
                    null,
                    () => _removePerson(p.membershipId),
                    value: valueText(_calc, p.value!),
                    onTap: () =>
                        _editOwn(p, names[p.membershipId] ?? 'Không rõ'),
                  ),
                OmniGroupRow.add(
                  key: const ValueKey('pie-add-own'),
                  title: 'Thêm mức riêng',
                  onTap: () => _addPerson(people, own: true),
                ),
              ],
            ),
          ],
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupSection(
            key: const ValueKey('pie-preview'),
            title: 'Tính thử tháng',
            dividerIndent: 14,
            children: [
              if (preview != null)
                OmniGroupRow(
                  key: const ValueKey('pie-preview-result'),
                  title:
                      '${preview.now.people} người · '
                      '${HrFormat.number(preview.now.total)}đ',
                  subtitle:
                      '${delta < 0 ? '−' : '+'}'
                      '${HrFormat.number(delta.abs())}đ so với bộ khoản đang dùng',
                  chevron: false,
                ),
              OmniGroupRow(
                key: const ValueKey('pie-preview-run'),
                title: _previewing ? 'Đang tính…' : 'Tính thử',
                accent: true,
                chevron: false,
                onTap: _previewing || _busy ? null : () => _runPreview(all),
              ),
            ],
          ),
          if (!_isNew && !sys) ...[
            const SizedBox(height: OmniGroupSection.gap),
            OmniGroupSection(
              children: [
                OmniGroupRow(
                  key: const ValueKey('pie-delete'),
                  title: 'Xoá khoản',
                  destructive: true,
                  chevron: false,
                  onTap: _busy ? null : _delete,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
