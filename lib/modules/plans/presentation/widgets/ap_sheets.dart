import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../customers/customers.dart';
import '../../../tasks/routes.dart';
import '../../../tasks/tasks.dart';
import '../../application/ap_refurb_providers.dart';
import '../../domain/ap_refurb.dart';
import '../acoustic_page.dart' show ApRowTile;
import 'ep_sheets.dart' show epFailText;

/// Bấm "Xác nhận" một cây (dòng hoặc tấm chi tiết): gọi API (có
/// `Idempotency-Key`), báo đúng kết quả — đã xác nhận rồi, chưa đủ việc con,
/// việc khoá, hoặc xác nhận mà không tính KPI đội. Trả true khi đã xác nhận.
Future<bool> apConfirm(
  WidgetRef ref,
  ScaffoldMessengerState? messenger,
  ApRow row,
) async {
  final ApConfirmResult res;
  try {
    res = await ref.read(apRefurbActionsProvider).confirm([row.id]);
  } on Object catch (e) {
    showOmniToast(null, epFailText(e), messenger: messenger);
    return false;
  }
  showOmniToast(null, apConfirmText(res).text, messenger: messenger);
  return res.confirmed > 0;
}

/// Tấm chi tiết một cây (artifact `.bs`): Khách · Chặng x/y · việc con tick
/// được (khoá khi đã xác nhận) · Xác nhận / Mở lại · "Mở chi tiết việc" (ảnh,
/// bình luận, lịch sử ở màn việc đầy đủ).
Future<void> showApDetailSheet(
  BuildContext context, {
  required ApRow row,
  required bool canEdit,
  required bool canConfirm,
}) {
  final router = GoRouter.of(context);
  return showOmniSheet<void>(
    context: context,
    expand: true,
    builder: (_) => _ApDetailSheet(
      row: row,
      canEdit: canEdit,
      canConfirm: canConfirm,
      onOpenTask: () =>
          router.pushNamed(TaskRoutes.detail, pathParameters: {'id': row.id}),
    ),
  );
}

class _ApDetailSheet extends ConsumerStatefulWidget {
  const _ApDetailSheet({
    required this.row,
    required this.canEdit,
    required this.canConfirm,
    required this.onOpenTask,
  });

  final ApRow row;
  final bool canEdit;
  final bool canConfirm;
  final VoidCallback onOpenTask;

  @override
  ConsumerState<_ApDetailSheet> createState() => _ApDetailSheetState();
}

class _ApDetailSheetState extends ConsumerState<_ApDetailSheet> {
  late Task _task = widget.row.task;
  late bool _confirmed = widget.row.ap.stage == ApStage.confirmed;
  late String? _customer = widget.row.ap.customer;
  late String? _customerId = widget.row.ap.customerId;
  final _busySteps = <String>{};
  bool _busy = false;

  int get _done => _task.subtasks.where((s) => s.done).length;
  int get _total => _task.subtasks.length;
  ApStage get _stage => apStageOf(_done, _total, confirmed: _confirmed);
  bool get _confirmable =>
      _stage == ApStage.done || (_stage == ApStage.todo && _total == 0);

  Future<void> _toggle(Subtask s) async {
    if (_busySteps.contains(s.id)) return;
    setState(() => _busySteps.add(s.id));
    try {
      final next = await ref
          .read(apRefurbActionsProvider)
          .setStep(_task.id, s.id, done: !s.done);
      if (!mounted) return;
      final before = _stage;
      setState(() => _task = next);
      if (_stage != before) {
        showOmniToast(context, 'Đã chuyển sang ${_stage.label}');
      }
    } on Object catch (e) {
      if (mounted) showOmniToast(context, epFailText(e));
    } finally {
      if (mounted) setState(() => _busySteps.remove(s.id));
    }
  }

  /// Khách chọn / tìm / tạo trong danh sách khách Bán hàng (không gõ tay).
  Future<void> _editCustomer() async {
    final picked = await showOmniSheet<Customer>(
      context: context,
      expand: true,
      builder: (_) => CustomerPickerSheet(
        title: 'Chọn khách',
        allowCreate: true,
        allowClear: true,
        selectedId: _customerId,
      ),
    );
    if (picked == null || !mounted) return;
    final id = picked.id.isEmpty ? null : picked.id;
    if (id == _customerId) return;
    setState(() => _busy = true);
    try {
      await ref.read(apRefurbActionsProvider).setCustomer(_task.id, id);
      if (!mounted) return;
      setState(() {
        _customerId = id;
        _customer = id == null ? null : picked.name;
      });
      showOmniToast(context, id == null ? 'Đã bỏ chọn khách' : 'Đã lưu khách');
    } on Object catch (e) {
      if (mounted) showOmniToast(context, epFailText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirm() async {
    setState(() => _busy = true);
    final ok = await apConfirm(
      ref,
      ScaffoldMessenger.maybeOf(context),
      ApRow(task: _task, ap: widget.row.ap),
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (ok) _confirmed = true;
    });
  }

  Future<void> _reopen() async {
    setState(() => _busy = true);
    try {
      await ref.read(apRefurbActionsProvider).reopen(_task.id);
      if (!mounted) return;
      setState(() => _confirmed = false);
      showOmniToast(context, 'Đã mở lại · cây về cột theo tiến độ');
    } on Object catch (e) {
      if (mounted) showOmniToast(context, epFailText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final row = ApRow(task: _task, ap: widget.row.ap);
    final p = row.piano;
    final ap = widget.row.ap;
    final locked = _confirmed;
    final customerEditable = widget.canEdit && !ap.fromOrder;

    final Widget? footer;
    if (widget.canConfirm && _confirmed) {
      footer = OutlinedButton(
        key: const Key('ap-sheet-reopen'),
        onPressed: _busy ? null : _reopen,
        child: const Text('Mở lại'),
      );
    } else if (widget.canConfirm && _confirmable) {
      footer = FilledButton(
        key: const Key('ap-sheet-confirm'),
        onPressed: _busy ? null : _confirm,
        child: const Text('Xác nhận'),
      );
    } else {
      footer = null;
    }

    return OmniSheetBody(
      semanticsLabel: 'Chi tiết cây',
      header: OmniSheetHeader(
        title: p.serial == null ? p.name : '${p.name} · ${p.serial}',
      ),
      footer: footer,
      children: [
        OmniGroupSection(
          dividerIndent: 16,
          children: [
            OmniGroupRow(
              key: const Key('ap-sheet-customer'),
              title: 'Khách',
              value: _customer ?? 'Chưa có khách',
              subtitle: !ap.fromOrder
                  ? null
                  : ap.orderCode != null
                  ? 'Theo đơn ${ap.orderCode} · đổi khách ở đơn'
                  : 'Theo đơn · đổi khách ở đơn',
              chevron: customerEditable,
              onTap: customerEditable && !_busy ? _editCustomer : null,
            ),
            OmniGroupRow(
              key: const Key('ap-sheet-stage'),
              title: 'Chặng',
              value: _total == 0
                  ? _stage.label
                  : '${_stage.label} · $_done/$_total',
            ),
            if (_confirmed && ap.confirmedAt != null)
              OmniGroupRow(
                title: 'Xác nhận lúc',
                value: _stamp(ap.confirmedAt!),
              ),
          ],
        ),
        if (_task.subtasks.isNotEmpty)
          OmniGroupSection(
            title: 'Việc con',
            footer: locked ? 'Việc con bị khoá. Bấm Mở lại để sửa.' : null,
            dividerIndent: 52,
            children: [
              for (final s in _task.subtasks)
                OmniGroupRow(
                  key: Key('ap-step-${s.id}'),
                  leading: _busySteps.contains(s.id)
                      ? const SizedBox.square(
                          dimension: 22,
                          child: CircularProgressIndicator.adaptive(
                            strokeWidth: 2,
                          ),
                        )
                      : OmniCheckMark(
                          checked: s.done,
                          enabled: widget.canEdit && !locked,
                        ),
                  title: s.title,
                  // Tên thợ của bước chỉ khi khác thợ của cây (khỏi lặp 10 dòng).
                  subtitle: _task.assigneeNames.contains(s.assigneeName)
                      ? null
                      : s.assigneeName,
                  chevron: false,
                  semanticsLabel:
                      '${s.title}, ${s.done ? 'đã xong' : 'chưa xong'}',
                  onTap: widget.canEdit && !locked ? () => _toggle(s) : null,
                ),
            ],
          ),
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const Key('ap-sheet-open-task'),
              title: 'Mở chi tiết việc',
              subtitle: 'Ảnh, bình luận, lịch sử',
              chevron: true,
              onTap: () {
                Navigator.of(context).pop();
                widget.onOpenTask();
              },
            ),
          ],
        ),
        if (_task.subtasks.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'Việc chưa có việc con: nằm ở Chưa làm tới khi được xác nhận.',
              style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}

/// "Xem cũ hơn 30 ngày" cuối trang Đã xác nhận: tải theo trang
/// (`GET /tasks/ap/older`), lọc cùng ô lọc của trang.
class ApOlderBlock extends ConsumerStatefulWidget {
  const ApOlderBlock({
    super.key,
    required this.days,
    required this.match,
    required this.onOpen,
    this.highlightQuery = '',
    this.autoLoad = false,
  });

  final int days;

  /// Tìm / lọc chung của bảng (áp cả cây cũ đã tải).
  final bool Function(ApRow) match;
  final ValueChanged<ApRow> onOpen;

  /// Từ khoá tìm kiếm để tô sáng khớp trong cây cũ.
  final String highlightQuery;

  /// Tự động tải trang đầu khi người dùng bấm "Tìm thêm trong N cây cũ".
  final bool autoLoad;

  @override
  ConsumerState<ApOlderBlock> createState() => _ApOlderBlockState();
}

class _ApOlderBlockState extends ConsumerState<ApOlderBlock> {
  final _rows = <ApRow>[];
  int _page = 0;
  int _total = -1;
  bool _loading = false;
  Object? _error;
  Timer? _queryDebounce;
  String _loadedQuery = '';

  @override
  void initState() {
    super.initState();
    _loadedQuery = widget.highlightQuery.trim();
    if (widget.autoLoad) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _page == 0 && !_loading) _load();
      });
    }
  }

  @override
  void didUpdateWidget(covariant ApOlderBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextQuery = widget.highlightQuery.trim();
    if (widget.autoLoad && !oldWidget.autoLoad && _page == 0 && !_loading) {
      _loadedQuery = nextQuery;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _page == 0 && !_loading) _load();
      });
      return;
    }
    if (_page > 0 && nextQuery != _loadedQuery) {
      _queryDebounce?.cancel();
      _queryDebounce = Timer(const Duration(milliseconds: 250), () {
        if (!mounted) return;
        setState(() {
          _loadedQuery = nextQuery;
          _rows.clear();
          _page = 0;
          _total = -1;
          _error = null;
        });
        _load();
      });
    }
  }

  @override
  void dispose() {
    _queryDebounce?.cancel();
    super.dispose();
  }

  bool get _more => _total < 0 || _rows.length < _total;

  Future<void> _load() async {
    if (_loading) return;
    final reqQuery = widget.highlightQuery.trim();
    _loadedQuery = reqQuery;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ref
          .read(apRefurbActionsProvider)
          .older(page: _page + 1, query: reqQuery);
      if (!mounted || reqQuery != _loadedQuery) return;
      setState(() {
        _page++;
        _total = res.total;
        _rows.addAll(res.rows);
        if (res.rows.isEmpty) _total = _rows.length;
      });
    } on Object catch (e) {
      if (mounted && reqQuery == _loadedQuery) setState(() => _error = e);
    } finally {
      if (mounted && reqQuery == _loadedQuery) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final today = VnTime.today();
    final shown = _rows.where(widget.match).toList();
    final String label;
    if (_page == 0) {
      label = 'Xem cũ hơn ${widget.days} ngày';
    } else if (_more) {
      label = 'Xem thêm';
    } else {
      label = 'Đã hết cây cũ';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final r in shown) ...[
          ApRowTile(
            key: Key('ap-older-${r.id}'),
            row: r,
            today: today,
            highlightQuery: widget.highlightQuery,
            onTap: () => widget.onOpen(r),
          ),
          Divider(
            height: 1,
            thickness: 1,
            indent: 92,
            color: scheme.outlineVariant,
          ),
        ],
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              epFailText(_error!),
              style: OmniType.caption.copyWith(
                color: OmniColors.dangerTextOf(context),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: OmniSpacing.sm),
          child: Center(
            child: TextButton(
              key: const Key('ap-older'),
              onPressed: _loading || (_page > 0 && !_more) ? null : _load,
              child: _loading
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                    )
                  : Text(label),
            ),
          ),
        ),
      ],
    );
  }
}

/// "Tạo việc Đàn cơ" (web `ApCreateDialog`, artifact Dt3vr79U9HmHjf2wyY7GZf
/// duyệt 15/12/2026): Tên đàn · Khách · (quản lý KPI) Loại đàn + Điểm KPI điền
/// sẵn theo loại. Không chọn thợ — KPI xưởng tính theo tổ. Việc mới nằm ở Chưa
/// làm, việc con theo mẫu của bảng. Trả true khi đã tạo.
Future<bool> showApCreateSheet(BuildContext context) async =>
    await showOmniSheet<bool>(
      context: context,
      guardInput: true,
      builder: (_) => const _ApCreateSheet(),
    ) ??
    false;

class _ApCreateSheet extends ConsumerStatefulWidget {
  const _ApCreateSheet();

  @override
  ConsumerState<_ApCreateSheet> createState() => _ApCreateSheetState();
}

class _ApCreateSheetState extends ConsumerState<_ApCreateSheet> {
  final _title = TextEditingController();

  /// Khách chọn từ danh sách khách Bán hàng (không bắt buộc, không gõ tay).
  final _customer = ValueNotifier<({String id, String name})?>(null);

  /// Loại đàn đã chọn (null = loại khác) và điểm; điểm null = chưa điền sẵn
  /// (bảng điểm chưa tải).
  String? _kind;
  int? _points;
  bool _saving = false;
  String? _titleError;

  @override
  void dispose() {
    _title.dispose();
    _customer.dispose();
    super.dispose();
  }

  Future<void> _pickCustomer() async {
    final picked = await showOmniSheet<Customer>(
      context: context,
      expand: true,
      builder: (_) => CustomerPickerSheet(
        title: 'Chọn khách',
        allowCreate: true,
        allowClear: true,
        selectedId: _customer.value?.id,
      ),
    );
    if (picked == null || !mounted) return;
    setState(
      () => _customer.value = picked.id.isEmpty
          ? null
          : (id: picked.id, name: picked.name),
    );
  }

  /// Ô điểm chỉ cho người quản lý KPI khi đội tính KPI theo điểm.
  ApPointsRule? get _rule {
    final board = ref.read(apBoardProvider).valueOrNull;
    return board != null && board.canEditPoints ? board.pointsRule : null;
  }

  Future<void> _submit() async {
    final title = _title.text.trim();
    final rule = _rule;
    final points = rule == null ? null : _points ?? rule.presetOf(_kind);
    if (title.isEmpty) {
      setState(() => _titleError = 'Nhập tên đàn.');
      return;
    }
    if (points != null && points < 1) return;
    setState(() {
      _saving = true;
      _titleError = null;
    });
    final navigator = Navigator.of(context);
    try {
      await ref
          .read(apRefurbActionsProvider)
          .create(
            title: title,
            customerId: _customer.value?.id,
            points: points,
          );
      if (mounted) navigator.pop(true);
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _titleError = e.errors['title']?.firstOrNull ?? e.message;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showOmniToast(context, epFailText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final board = ref.watch(apBoardProvider).valueOrNull;
    final rule = board != null && board.canEditPoints ? board.pointsRule : null;
    final points = rule == null ? 0 : _points ?? rule.presetOf(_kind);
    return OmniSheetGuard(
      draftKind: 'plans.ap.create',
      length: OmniSheetLength.short,
      listenable: Listenable.merge([_title, _customer]),
      isDirty: () => _title.text.trim().isNotEmpty || _customer.value != null,
      toDraft: () => {
        'title': _title.text,
        if (_customer.value case final c?) ...{
          'customer_id': c.id,
          'customer_name': c.name,
        },
      },
      onRestore: (d) => setState(() {
        _title.text = d['title'] as String? ?? '';
        final id = d['customer_id'] as String?;
        _customer.value = id == null || id.isEmpty
            ? null
            : (id: id, name: d['customer_name'] as String? ?? '');
      }),
      summary: () => _title.text.trim(),
      discardPrompt: 'Bỏ việc đang nhập?',
      child: OmniSheetBody(
        semanticsLabel: 'Tạo việc Đàn cơ',
        header: const OmniSheetHeader(title: 'Tạo việc Đàn cơ'),
        footer: FilledButton(
          key: const Key('ap-create-submit'),
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                )
              : const Text('Tạo việc'),
        ),
        children: [
          OmniGroupSection(
            dividerIndent: 14,
            footer: 'Việc mới nằm ở Chưa làm, việc con theo mẫu của bảng.',
            children: [
              OmniGroupField(
                label: 'Tên đàn',
                required: true,
                error: _titleError,
                child: TextField(
                  key: const Key('ap-create-title'),
                  controller: _title,
                  autofocus: true,
                  maxLength: 500,
                  textCapitalization: TextCapitalization.characters,
                  decoration: omniBareDecoration(
                    const InputDecoration(
                      hintText: 'VD: YAMAHA U3H 1820311',
                      counterText: '',
                    ),
                  ),
                  onChanged: (_) {
                    if (_titleError != null) {
                      setState(() => _titleError = null);
                    }
                  },
                ),
              ),
            ],
          ),
          OmniGroupSection(
            dividerIndent: 16,
            children: [
              OmniGroupRow(
                key: const Key('ap-create-customer'),
                title: 'Khách',
                value: _customer.value?.name ?? 'Không bắt buộc',
                chevron: true,
                onTap: _pickCustomer,
              ),
            ],
          ),
          if (rule != null) ...[
            if (rule.kinds.isNotEmpty) ...[
              const OmniGroupHeader(title: 'Loại đàn'),
              OmniGroupSection(
                key: const Key('ap-create-kinds'),
                dividerIndent: 16,
                children: [
                  for (final k in [
                    ...rule.kinds.map((k) => (name: k.name, label: k.name)),
                    (name: null, label: 'Loại khác'),
                  ])
                    OmniGroupRow(
                      key: Key('ap-create-kind-${k.name ?? 'other'}'),
                      title: k.label,
                      value: '${formatPoints(rule.presetOf(k.name))} điểm',
                      selected: _kind == k.name,
                      chevron: false,
                      onTap: () => setState(() {
                        _kind = k.name;
                        _points = null;
                      }),
                    ),
                ],
              ),
            ],
            OmniGroupSection(
              dividerIndent: 16,
              footer: points < 1
                  ? null
                  : 'Điền sẵn theo loại đàn (Cài đặt KPI đội thợ).',
              children: [
                OmniGroupRow(
                  key: const Key('ap-create-points'),
                  title: 'Điểm KPI',
                  error: points < 1 ? 'Cây 0 điểm không được tính KPI.' : null,
                  chevron: false,
                  trailing: OmniStepper(
                    key: const Key('ap-create-points-stepper'),
                    value: points,
                    min: 0,
                    max: kMaxTaskPoints,
                    decrementLabel: 'Bớt 1 điểm',
                    incrementLabel: 'Thêm 1 điểm',
                    onChanged: _saving
                        ? null
                        : (n) => setState(() => _points = n),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// `HH:mm dd/mm/yyyy` giờ VN; chuỗi lạ thì trả nguyên.
String _stamp(String iso) {
  final t = DateUtilsX.parse(iso);
  return t == null ? iso : '${Formatters.time(t)} ${Formatters.date(t)}';
}
