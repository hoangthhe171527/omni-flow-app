import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/nk_actions.dart';
import '../application/nk_providers.dart';
import '../data/nk_api.dart';
import '../domain/nk_models.dart';
import '../domain/nk_process.dart';
import 'widgets/nk_fields.dart';

/// Sửa quy trình nhập khẩu (artifact nk-process-edit · nk-step-edit ·
/// nk-proc-reset, duyệt 07/12/2026; web `ProcessDialog`), quyền `nk.settings`.
///
/// "VAT nhập khẩu tính vào giá vốn lô"; danh sách bước (số, tên, "chặng ·
/// người · N ngày · N việc", lỗi dưới dòng); chạm bước mở sheet Sửa bước (tên,
/// người, chặng, số ngày, mô tả, việc: thêm / sửa / lên / xuống / xoá; Lên /
/// Xuống / Xóa bước thay kéo thả). "Thêm bước" khoá ở 30 bước, "Thêm việc" ở
/// 20 việc như API. "Về quy trình mẫu" HỎI LẠI rồi gửi `process: null`.
/// Lưu `PUT /nk/settings` (chỉ `vat_into_cost` + `process`); 422 dưới đúng
/// bước / ô.
class NkProcessEditPage extends ConsumerWidget {
  const NkProcessEditPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(nkPermsProvider);
    final settings = ref.watch(nkSettingsProvider);
    final loaded = settings.valueOrNull;
    if (perms.read && perms.processEdit && loaded != null) {
      return _ProcessEditor(initial: loaded);
    }
    return Scaffold(
      appBar: const OmniAppBar(
        title: 'Sửa quy trình',
        showAccount: false,
        close: true,
      ),
      body: !perms.read || !perms.processEdit
          ? const OmniEmptyState(
              icon: LucideIcons.lock,
              tone: OmniEmptyTone.neutral,
              title: 'Chưa có quyền sửa quy trình',
              message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
            )
          : OmniAsyncView<NkSettings>(
              value: settings,
              onRetry: () => ref.invalidate(nkSettingsProvider),
              loading: const OmniSkeletonList(count: 8, height: 60),
              data: (_) => const SizedBox.shrink(),
            ),
    );
  }
}

class _ProcessEditor extends ConsumerStatefulWidget {
  const _ProcessEditor({required this.initial});

  final NkSettings initial;

  @override
  ConsumerState<_ProcessEditor> createState() => _ProcessEditorState();
}

class _ProcessEditorState extends ConsumerState<_ProcessEditor> {
  late NkProcessDraft _d = NkProcessDraft.of(
    widget.initial.steps,
    vat: widget.initial.vatIntoCost ?? false,
  );
  late final String _orig = jsonEncode(_d.body());

  bool _busy = false;
  bool _done = false;

  /// Lỗi 422 của lần lưu trước (khoá API); sửa ô nào bỏ lỗi ô đó.
  Map<String, String> _server = const {};
  String? _formError;

  bool get _dirty => jsonEncode(_d.body()) != _orig;

  /// Lỗi đang hiện: kiểm tại chỗ trước, rồi lỗi máy chủ.
  Map<String, String> get _errors => {..._server, ..._d.validate()};

  /// Khoá 422 có chỗ hiện (dòng bước / sheet); khoá khác lên băng lỗi.
  static final _shown = RegExp(r'^process(\.\d+\..+)?$');

  void _set(NkProcessDraft d, {String? clearPrefix}) {
    setState(() {
      _d = d;
      if (clearPrefix != null) {
        _server = {
          for (final e in _server.entries)
            if (!e.key.startsWith(clearPrefix)) e.key: e.value,
        };
      }
    });
  }

  /// Bước đổi chỗ / xoá: lỗi theo chỉ số cũ không còn đúng chỗ — bỏ hết.
  void _reshape(NkProcessDraft d) => setState(() {
    _d = d;
    _server = const {};
  });

  Future<void> _save() async {
    if (_busy) return;
    final local = _d.validate();
    if (local.isNotEmpty) {
      setState(() => _formError = local['process']);
      return;
    }
    setState(() {
      _busy = true;
      _server = const {};
      _formError = null;
    });
    try {
      await ref.read(nkActionsProvider).saveSettings(_d.body());
      if (!mounted) return;
      setState(() => _done = true);
      showOmniToast(context, 'Đã lưu');
      Navigator.of(context).pop();
    } on ValidationException catch (e) {
      if (!mounted) return;
      final errs = nkFieldErrors(e);
      final other = errs.entries.where((x) => !_shown.hasMatch(x.key));
      setState(() {
        _busy = false;
        _server = errs;
        _formError = errs.isEmpty
            ? nkErrorText(e)
            : errs['process'] ?? (other.isEmpty ? null : other.first.value);
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _formError = nkErrorText(e);
      });
    }
  }

  /// "Về quy trình mẫu" (artifact nk-proc-reset): hỏi lại — mọi bước đang
  /// sửa bị thay, dấu đã xong của việc khác tên trên lô không còn khớp.
  Future<void> _reset() async {
    if (_busy) return;
    final ok = await showOmniConfirm(
      context: context,
      title: 'Về quy trình mẫu?',
      message:
          '${_d.steps.length} bước đang sửa thay bằng quy trình mẫu. Việc '
          'đã đánh dấu trên lô có tên khác sẽ không còn khớp.',
      confirmLabel: 'Về mẫu',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _server = const {};
      _formError = null;
    });
    try {
      await ref.read(nkActionsProvider).saveSettings(_d.resetBody());
      if (!mounted) return;
      setState(() => _done = true);
      showOmniToast(context, 'Đã lưu');
      Navigator.of(context).pop();
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _formError = nkErrorText(e);
      });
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
      setState(() => _done = true);
      Navigator.of(context).pop();
    }
  }

  void _add() {
    if (_busy || !_d.canAdd) return;
    _set(_d.added(DateTime.now()));
    _openStep(_d.steps.length - 1);
  }

  Future<void> _openStep(int i) => showOmniSheet<void>(
    context: context,
    builder: (_) => _StepSheet(
      initial: _d.steps[i],
      index: i,
      count: () => _d.steps.length,
      headline: () => nkProcessHeadline(_d.steps.length, _d.days),
      errorsOf: (j) => nkStepErrors(_errors, j),
      onChanged: (j, s) => _set(_d.replaced(j, s), clearPrefix: 'process.$j.'),
      onMove: (j, by) {
        _reshape(_d.moved(j, by));
        return (j + by).clamp(0, _d.steps.length - 1);
      },
      onDelete: (j) => _reshape(_d.removed(j)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final errors = _errors;
    final canSave = !_busy && _dirty && _d.validate().isEmpty;
    final dock = OmniBottomDock(
      key: const ValueKey('nk-pe-dock'),
      action: FilledButton(
        key: const ValueKey('nk-pe-save'),
        onPressed: canSave ? _save : null,
        child: Text(
          _busy ? 'Đang lưu…' : 'Lưu quy trình',
          maxLines: 1,
          softWrap: false,
        ),
      ),
    );
    return PopScope(
      canPop: _done || _busy || !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: const OmniAppBar(
          title: 'Sửa quy trình',
          showAccount: false,
          close: true,
        ),
        body: OmniDockLayer(
          dock: dock,
          body: ListView(
            key: const ValueKey('nk-pe-list'),
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              OmniDockLayer.listBottom(context),
            ),
            children: [
              if (_formError case final e?) ...[
                OmniBanner(
                  key: const ValueKey('nk-pe-error'),
                  tone: OmniBannerTone.danger,
                  title: 'Chưa lưu được',
                  message: e,
                ),
                const SizedBox(height: OmniSpacing.md),
              ],
              OmniGroupSection(
                children: [
                  OmniGroupRow(
                    key: const ValueKey('nk-pe-vat'),
                    title: 'VAT nhập khẩu tính vào giá vốn lô',
                    subtitle: 'Tắt khi công ty khấu trừ VAT đầu vào.',
                    chevron: false,
                    error: errors['vat_into_cost'],
                    trailing: Switch.adaptive(
                      value: _d.vat,
                      onChanged: _busy
                          ? null
                          : (v) => _set(
                              _d.copyWith(vat: v),
                              clearPrefix: 'vat_into_cost',
                            ),
                    ),
                    onTap: _busy
                        ? null
                        : () => _set(
                            _d.copyWith(vat: !_d.vat),
                            clearPrefix: 'vat_into_cost',
                          ),
                  ),
                ],
              ),
              const SizedBox(height: OmniGroupSection.gap),
              OmniGroupSection(
                key: const ValueKey('nk-pe-steps'),
                title: nkProcessHeadline(_d.steps.length, _d.days),
                dividerIndent: 56,
                trailingTitle: TextButton(
                  key: const ValueKey('nk-pe-add'),
                  onPressed: _busy || !_d.canAdd ? null : _add,
                  child: const Text('Thêm bước'),
                ),
                footer:
                    'Tối đa ${NkProcessLimits.steps} bước, '
                    '${NkProcessLimits.docs} việc mỗi bước.',
                children: [
                  for (final (i, s) in _d.steps.indexed)
                    () {
                      final e = nkStepErrors(errors, i);
                      return OmniGroupRow(
                        key: ValueKey('nk-pe-step-$i'),
                        leading: OmniNumberTile(i + 1),
                        title: s.name.trim().isEmpty ? 'Bước mới' : s.name,
                        subtitle: s.summary,
                        error: e.values.firstOrNull,
                        onTap: _busy ? null : () => _openStep(i),
                      );
                    }(),
                ],
              ),
              const SizedBox(height: OmniSpacing.sm),
              Center(
                child: TextButton(
                  key: const ValueKey('nk-pe-reset'),
                  onPressed: _busy ? null : _reset,
                  child: const Text('Về quy trình mẫu'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Sheet Sửa bước (artifact nk-step-edit; web fieldset của `ProcessDialog`).
/// Mọi ô ghi thẳng về bản nháp của màn ([onChanged]) — kéo sheet xuống không
/// mất chữ. Lên / Xuống đổi chỗ ngay và giữ sheet mở (tiêu đề đổi số bước);
/// Xóa bước đóng sheet (còn một bước thì khoá như web).
class _StepSheet extends StatefulWidget {
  const _StepSheet({
    required this.initial,
    required this.index,
    required this.count,
    required this.headline,
    required this.errorsOf,
    required this.onChanged,
    required this.onMove,
    required this.onDelete,
  });

  final NkStepDraft initial;
  final int index;
  final int Function() count;
  final String Function() headline;
  final Map<String, String> Function(int index) errorsOf;
  final void Function(int index, NkStepDraft step) onChanged;

  /// Đổi chỗ, trả chỉ số mới.
  final int Function(int index, int by) onMove;
  final void Function(int index) onDelete;

  @override
  State<_StepSheet> createState() => _StepSheetState();
}

class _StepSheetState extends State<_StepSheet> {
  late int _i = widget.index;
  late NkStepDraft _s = widget.initial;
  late final _name = TextEditingController(text: _s.name);
  late final _who = TextEditingController(text: _s.who);
  late final _days = TextEditingController(text: '${_s.days}');
  late final _desc = TextEditingController(text: _s.desc);

  @override
  void dispose() {
    for (final c in [_name, _who, _days, _desc]) {
      c.dispose();
    }
    super.dispose();
  }

  void _emit(NkStepDraft s) {
    setState(() => _s = s);
    widget.onChanged(_i, s);
  }

  void _sync() => _emit(
    _s.copyWith(
      name: _name.text,
      who: _who.text,
      days: int.tryParse(_days.text) ?? 0,
      desc: _desc.text,
    ),
  );

  void _move(int by) => setState(() => _i = widget.onMove(_i, by));

  Future<void> _pickStage() async {
    final picked = await showOmniSheet<NkStage>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Thuộc chặng của lô'),
        children: [
          OmniGroupSection(
            children: [
              for (final e in nkStepStageLabels.entries)
                OmniGroupRow(
                  key: ValueKey('nk-se-stage-${e.key.key}'),
                  title: e.value,
                  selected: e.key == _s.stage,
                  chevron: false,
                  onTap: () => Navigator.of(sheet).pop(e.key),
                ),
            ],
          ),
        ],
      ),
    );
    if (picked != null && mounted) _emit(_s.copyWith(stage: picked));
  }

  Future<void> _addDoc() async {
    final v = await showOmniPrompt(
      context: context,
      title: 'Thêm việc',
      confirmLabel: 'Thêm',
      hintText: 'Ví dụ: Vận đơn (B/L)',
      maxLength: NkProcessLimits.doc,
      fieldKey: const ValueKey('nk-se-doc-input'),
    );
    if (v == null || v.trim().isEmpty || !mounted) return;
    _emit(_s.copyWith(docs: [..._s.docs, v.trim()]));
  }

  /// Một việc: Sửa tên · Lên · Xuống · Xoá việc (thay kéo thả).
  Future<void> _docActions(int j) async {
    final doc = _s.docs[j];
    final last = _s.docs.length - 1;
    final act = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: OmniSheetHeader(title: doc),
        children: [
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('nk-se-doc-rename'),
                icon: LucideIcons.pencil,
                title: 'Sửa tên việc',
                chevron: false,
                onTap: () => Navigator.of(sheet).pop('rename'),
              ),
              if (j > 0)
                OmniGroupRow(
                  key: const ValueKey('nk-se-doc-up'),
                  icon: LucideIcons.arrowUp,
                  title: 'Lên',
                  chevron: false,
                  onTap: () => Navigator.of(sheet).pop('up'),
                ),
              if (j < last)
                OmniGroupRow(
                  key: const ValueKey('nk-se-doc-down'),
                  icon: LucideIcons.arrowDown,
                  title: 'Xuống',
                  chevron: false,
                  onTap: () => Navigator.of(sheet).pop('down'),
                ),
              OmniGroupRow(
                key: const ValueKey('nk-se-doc-delete'),
                icon: LucideIcons.trash2,
                title: 'Xóa việc',
                destructive: true,
                onTap: () => Navigator.of(sheet).pop('delete'),
              ),
            ],
          ),
        ],
      ),
    );
    if (act == null || !mounted) return;
    final docs = [..._s.docs];
    switch (act) {
      case 'rename':
        final v = await showOmniPrompt(
          context: context,
          title: 'Sửa tên việc',
          confirmLabel: 'Xong',
          initialValue: doc,
          maxLength: NkProcessLimits.doc,
          fieldKey: const ValueKey('nk-se-doc-input'),
        );
        if (v == null || v.trim().isEmpty || !mounted) return;
        docs[j] = v.trim();
      case 'up' || 'down':
        final k = act == 'up' ? j - 1 : j + 1;
        docs[j] = docs[k];
        docs[k] = doc;
      case 'delete':
        docs.removeAt(j);
    }
    _emit(_s.copyWith(docs: docs));
  }

  Widget _field(
    String field,
    String label,
    TextEditingController c, {
    required int max,
    String? error,
    bool required = false,
    bool multiline = false,
    bool digits = false,
    TextCapitalization caps = TextCapitalization.sentences,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return OmniGroupField(
      key: ValueKey('nk-se-f-$field'),
      label: label,
      required: required,
      error: error,
      child: TextField(
        key: ValueKey('nk-se-$field-input'),
        controller: c,
        keyboardType: digits
            ? TextInputType.number
            : multiline
            ? TextInputType.multiline
            : null,
        textCapitalization: caps,
        minLines: 1,
        maxLines: multiline ? 5 : 1,
        inputFormatters: [
          LengthLimitingTextInputFormatter(max),
          if (digits) FilteringTextInputFormatter.digitsOnly,
        ],
        style: OmniType.body.copyWith(color: scheme.onSurface),
        decoration: omniBareDecoration(),
        onChanged: (_) => _sync(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.count();
    final err = widget.errorsOf(_i);
    final docsFull = _s.docs.length >= NkProcessLimits.docs;
    final danger = OmniColors.dangerTextOf(context);
    return OmniSheetBody(
      key: const ValueKey('nk-se-sheet'),
      header: OmniSheetHeader(
        title: 'Bước ${_i + 1}',
        subtitle: widget.headline(),
      ),
      footer: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              key: const ValueKey('nk-se-up'),
              onPressed: _i == 0 ? null : () => _move(-1),
              icon: const Icon(LucideIcons.arrowUp, size: OmniIconSize.sm),
              label: const Text('Lên', maxLines: 1, softWrap: false),
            ),
          ),
          const SizedBox(width: OmniSpacing.sm),
          Expanded(
            child: OutlinedButton.icon(
              key: const ValueKey('nk-se-down'),
              onPressed: _i >= count - 1 ? null : () => _move(1),
              icon: const Icon(LucideIcons.arrowDown, size: OmniIconSize.sm),
              label: const Text('Xuống', maxLines: 1, softWrap: false),
            ),
          ),
          const SizedBox(width: OmniSpacing.sm),
          Expanded(
            child: OutlinedButton(
              key: const ValueKey('nk-se-delete'),
              style: OmniTintedButtons.tintedStyle(
                context,
                foreground: danger,
                tint: danger,
                amount: .08,
              ),
              onPressed: count <= 1
                  ? null
                  : () {
                      widget.onDelete(_i);
                      Navigator.of(context).pop();
                    },
              child: const Text('Xóa bước', maxLines: 1, softWrap: false),
            ),
          ),
        ],
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            _field(
              'name',
              'Tên bước',
              _name,
              max: NkProcessLimits.name,
              required: true,
              error: err['name'],
            ),
            _field(
              'who',
              'Người phụ trách',
              _who,
              max: NkProcessLimits.who,
              error: err['who'],
              caps: TextCapitalization.words,
            ),
            OmniGroupRow(
              key: const ValueKey('nk-se-stage'),
              title: 'Thuộc chặng của lô',
              value: nkStepStageLabels[_s.stage],
              error: err['stage'],
              onTap: _pickStage,
            ),
            _field(
              'days',
              'Số ngày dự kiến',
              _days,
              max: 3,
              digits: true,
              error: err['days'],
            ),
            _field(
              'desc',
              'Mô tả',
              _desc,
              max: NkProcessLimits.desc,
              multiline: true,
              error: err['desc'],
            ),
          ],
        ),
        OmniGroupSection(
          key: const ValueKey('nk-se-docs'),
          title: 'Việc cần làm · ${_s.docs.length}',
          footer: docsFull
              ? 'Tối đa ${NkProcessLimits.docs} việc mỗi bước.'
              : null,
          trailingTitle: TextButton(
            key: const ValueKey('nk-se-doc-add'),
            onPressed: docsFull ? null : _addDoc,
            child: const Text('Thêm việc'),
          ),
          children: [
            for (final (j, d) in _s.docs.indexed)
              OmniGroupRow(
                key: ValueKey('nk-se-doc-$j'),
                title: d,
                onTap: () => _docActions(j),
              ),
            if (_s.docs.isEmpty)
              OmniGroupRow(
                title: 'Chưa có việc nào.',
                chevron: false,
                error: err['docs'],
              )
            else if (err['docs'] case final e?)
              OmniGroupRow(
                key: const ValueKey('nk-se-docs-error'),
                title: e,
                destructive: true,
                chevron: false,
              ),
          ],
        ),
      ],
    );
  }
}
