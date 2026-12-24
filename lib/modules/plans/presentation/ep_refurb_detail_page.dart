import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../tasks/tasks.dart';
import '../application/ep_refurb_providers.dart';
import '../domain/ep_refurb.dart';
import 'widgets/ep_sheets.dart';

/// Chi tiết một cây đàn điện (artifact viec-dien-cay · viec-dien-xn ·
/// viec-dien-menu · viec-dien-mo-lai · viec-dien-loi, duyệt 07/12/2026; đồng
/// bộ panel web `/work/electric`): "n / tổng" · tên cây + serial · khách ·
/// đơn · Yêu cầu + Hẹn giao chạm để sửa (quản lý) · bốn nút tình trạng 56 ·
/// cờ Lỗi / Không thấy kèm câu Kho / đơn chưa hiện lỗi · ảnh hoàn thành ·
/// ghi chú tự lưu ("Ghi chú, lỗi" khi báo lỗi: lý do giữ lại và hiện lại) ·
/// lịch sử. Khay đáy: "Cây sau" + Duyệt sẵn sàng / Xác nhận Lỗi / Mở lại.
class EpRefurbDetailPage extends ConsumerStatefulWidget {
  const EpRefurbDetailPage({
    super.key,
    required this.taskId,
    this.done = false,
    this.archived = false,
  });

  final String taskId;

  /// Mở từ danh sách "Đã xong tháng này" — đọc danh sách tháng.
  final bool done;

  /// Mở từ tab "Lưu trữ" — đọc danh sách `scope=archived`.
  final bool archived;

  @override
  ConsumerState<EpRefurbDetailPage> createState() => _EpRefurbDetailPageState();
}

class _EpRefurbDetailPageState extends ConsumerState<EpRefurbDetailPage> {
  late String _id = widget.taskId;
  final _note = TextEditingController();
  String _savedNote = '';
  String? _noteFor;
  Timer? _debounce;
  bool _busy = false;
  ScaffoldMessengerState? _messenger;

  EpRefurbActions get _act => ref.read(epRefurbActionsProvider);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.maybeOf(context);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _flushNote();
    _note.dispose();
    super.dispose();
  }

  /// Ghi chú tự lưu sau 800ms ngừng gõ, và khi rời cây / rời màn. Lưu hỏng
  /// thì NÓI lý do (không nuốt lỗi) và giữ chữ để lần sau lưu lại.
  void _flushNote() {
    final id = _noteFor;
    final text = _note.text.trim();
    if (id == null || text == _savedNote) return;
    final before = _savedNote;
    _savedNote = text;
    final messenger = _messenger;
    unawaited(
      _act.saveNote(id, text).catchError((Object e) {
        if (_noteFor == id) _savedNote = before;
        showOmniToast(
          null,
          'Chưa lưu ghi chú: ${epFailText(e)}',
          messenger: messenger,
        );
      }),
    );
  }

  void _bindNote(EpRow row) {
    if (_noteFor == row.id) return;
    _flushNote();
    _noteFor = row.id;
    _savedNote = row.note;
    _note.text = row.note;
  }

  /// Một lượt ghi: khoá nút khi đang gửi; hỏng → lời của API.
  Future<bool> _run(
    Future<void> Function() fn, {
    String? ok,
    String? undoLabel,
    VoidCallback? onUndo,
  }) async {
    if (_busy) return false;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await fn();
      if (ok != null) {
        showOmniToast(
          null,
          ok,
          messenger: messenger,
          actionLabel: undoLabel,
          onAction: onUndo,
        );
      }
      return true;
    } on Object catch (e) {
      showOmniToast(null, epFailText(e), messenger: messenger);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Đổi tình trạng (+ Hoàn tác như web). Báo Lỗi / Không thấy gửi KÈM ghi
  /// chú đang gõ trong cùng lượt: API ghi chú trước rồi mới đánh dấu
  /// (`EpRefurbWork::update`), nên thông báo cho admin mang đúng lý do lỗi
  /// thay vì ghi chú cũ.
  Future<void> _mark(EpRow row, EpMark mark) async {
    if (mark == row.mark) return;
    final from = row.mark;
    final flag = mark == EpMark.error || mark == EpMark.missing;
    final text = _note.text.trim();
    final withNote = flag && _noteFor == row.id && text != _savedNote;
    if (withNote) {
      _debounce?.cancel();
      _savedNote = text;
    }
    await _run(
      () => withNote
          ? _act.markWithNote(row.id, mark, text)
          : _act.mark(row.id, mark),
      ok: 'Đã đổi ${row.name} sang ${mark.choice}.',
      undoLabel: 'Hoàn tác',
      onUndo: () => unawaited(
        _act.mark(row.id, from).catchError((Object e) {
          showOmniToast(null, epFailText(e), messenger: _messenger);
        }),
      ),
    );
  }

  Future<void> _request(EpRow row) async {
    final picked = await showEpRequestSheet(
      context,
      count: 1,
      current: row.request,
    );
    if (picked == null || picked == row.request || !mounted) return;
    await _run(() => _act.setRequest(row.id, picked), ok: 'Đã đổi yêu cầu.');
  }

  Future<void> _due(EpRow row) async {
    final now = DateTime.now();
    final cur = row.dueDate == null ? null : DateTime.tryParse(row.dueDate!);
    final picked = await pickOmniDate(
      context: context,
      initialDate: cur ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2),
      helpText: 'Hẹn giao',
    );
    if (picked == null || !mounted) return;
    final ymd =
        '${picked.year.toString().padLeft(4, '0')}-'
        '${picked.month.toString().padLeft(2, '0')}-'
        '${picked.day.toString().padLeft(2, '0')}';
    if (ymd == row.dueDate) return;
    await _run(() => _act.setDue(row.id, ymd), ok: 'Đã đổi hẹn giao.');
  }

  Future<void> _photo(EpRow row, {required bool camera}) async {
    final x = await ImagePicker().pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 1920,
      maxHeight: 1920,
      imageQuality: 85,
    );
    if (x == null) return;
    await _run(() => _act.addPhoto(row.id, x.path), ok: 'Đã thêm ảnh.');
  }

  /// Duyệt cây đã xong; cây Lỗi / Không thấy thì xác nhận cờ (Đợt 3b DD-03,
  /// cùng lệnh `POST /tasks/ep/confirm`, có Idempotency-Key).
  Future<void> _confirm(EpRow row) async {
    if (_busy) return;
    if (row.mark == EpMark.ready && row.photoCount == 0) {
      showOmniToast(context, 'Cần ít nhất 1 ảnh hoàn thành để duyệt');
      return;
    }
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final code = row.order?.code;
    try {
      final res = await _act.confirm([row.id]);
      showOmniToast(
        null,
        res.flagConfirmed > 0
            ? 'Đã xác nhận “${row.mark.label}”. Tồn kho'
                  '${code == null ? '' : ' và đơn $code'} đã hiện tình trạng này.'
            : res.confirmed > 0
            ? 'Đã duyệt ${row.name}.'
            : 'Chưa ${row.flagged ? 'xác nhận' : 'duyệt'} được: '
                  '${res.skippedReasons.map(epSkipReason).join(', ')}.',
        messenger: messenger,
      );
    } on Object catch (e) {
      showOmniToast(null, epFailText(e), messenger: messenger);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Mở lại cây đã duyệt (artifact viec-dien-mo-lai): lý do không bắt buộc
  /// (≤ 500); cây đã giao thì API chặn — câu của API hiện dưới ô.
  Future<void> _reopen(EpRow row) async {
    final ok = await showEpNoteSheet(
      context,
      title: 'Mở lại ${row.name}',
      subtitle: [?row.serial, 'Sẵn sàng${_dm(row.confirmedAt)}'].join(' · '),
      lead: '${Vocab.unitCap} về danh sách cần làm, rời số đã duyệt tháng này',
      fieldLabel: 'Cần sửa lại gì (không bắt buộc)',
      hint: 'Ví dụ: khách báo rè loa trái',
      submitLabel: 'Mở lại',
      fieldKey: const ValueKey('ep-reopen-reason'),
      submitKey: const ValueKey('ep-reopen-submit'),
      onSubmit: (reason) => _act.reopen(row.id, reason),
    );
    if (ok != true || !mounted) return;
    showOmniToast(context, 'Đã mở lại ${row.name}.');
    if (widget.done) context.pop();
  }

  /// Khách báo lỗi do tân trang (artifact viec-dien-loi) → trừ KPI đội.
  Future<void> _defect(EpRow row) async {
    final ok = await showEpNoteSheet(
      context,
      title: 'Khách báo lỗi',
      subtitle: [row.name, ?row.serial].join(' · '),
      lead:
          'Ghi vào KPI đội ${Vocab.checklistNoun} tháng này, trừ thưởng theo cấu hình của đội.',
      warning: true,
      fieldLabel: 'Lỗi khách báo',
      hint: 'Ví dụ: loa rè sau một tuần',
      submitLabel: 'Ghi lỗi',
      minLength: 2,
      fieldKey: const ValueKey('ep-defect-note'),
      submitKey: const ValueKey('ep-defect-submit'),
      onSubmit: (note) => _act.defect(row.id, note),
    );
    if (ok == true && mounted) {
      showOmniToast(
        context,
        'Đã ghi lỗi khách báo của ${row.name} vào KPI đội.',
      );
    }
  }

  Future<void> _setArchived(EpRow row, bool archive) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final act = _act;
    final ok = await _run(() => act.setArchived(row.id, archive));
    if (!ok) return;
    showOmniToast(
      null,
      archive ? 'Đã lưu trữ ${row.name}.' : 'Đã bỏ lưu trữ ${row.name}.',
      messenger: messenger,
      persist: archive,
      actionLabel: 'Hoàn tác',
      onAction: () => unawaited(
        act.setArchived(row.id, !archive).catchError((Object e) {
          showOmniToast(null, epFailText(e), messenger: messenger);
        }),
      ),
    );
    if (mounted) context.pop();
  }

  Future<void> _remove(EpRow row) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final ok = await _run(() => _act.remove(row.id));
    if (!ok) return;
    showOmniToast(
      null,
      'Đã bỏ ${row.name} khỏi danh sách ${Vocab.refurb}.',
      messenger: messenger,
      persist: true,
      actionLabel: 'Hoàn tác',
      onAction: () => unawaited(
        _act.restore(row.id).catchError((Object e) {
          showOmniToast(null, epFailText(e), messenger: messenger);
        }),
      ),
    );
    if (mounted) context.pop();
  }

  void _go(List<EpRow> rows, int i) {
    if (i < 0 || i >= rows.length) return;
    _flushNote();
    setState(() => _id = rows[i].id);
  }

  Future<void> _more(EpRow row, List<EpRow> open, bool manager) async {
    final key = epGroupKey(row);
    final group = key == null
        ? const <EpRow>[]
        : open.where((x) => !x.done && epGroupKey(x) == key).toList();
    final groupName = row.order?.code ?? shortCustomerName(row.customerName);
    final pick = await showEpMenuSheet(
      context,
      row: row,
      manager: manager,
      canWrite: ref.read(taskAccessProvider).canUpdate,
      groupLabel: group.length < 2
          ? null
          : groupName.isEmpty
          ? 'Ưu tiên cả đơn (${group.length})'
          : 'Ưu tiên cả đơn $groupName (${group.length})',
    );
    if (pick == null || !mounted) return;
    switch (pick) {
      case EpPickTop():
        final first = open.where((x) => !x.done).firstOrNull;
        await _run(
          () => _act.toTop(row.id, first?.position),
          ok: 'Đã đưa ${row.name} lên đầu.',
        );
      case EpPickGroupTop():
        final firstOut = open
            .where((x) => !x.done && !group.contains(x))
            .firstOrNull;
        await _run(
          () => _act.groupToTop([
            for (final g in group) g.id,
          ], firstOut?.position),
          ok: row.order != null
              ? 'Đã đưa ${group.length} ${Vocab.unit} của đơn $groupName lên đầu.'
              : groupName.isEmpty
              ? 'Đã đưa ${group.length} ${Vocab.unit} cùng khách lên đầu.'
              : 'Đã đưa ${group.length} ${Vocab.unit} của khách $groupName lên đầu.',
        );
      case EpPickCopySerial():
        await Clipboard.setData(ClipboardData(text: row.serial ?? ''));
        if (mounted) showOmniToast(context, 'Đã chép serial ${row.serial}.');
      case EpPickGallery():
        await _photo(row, camera: false);
      case EpPickMark(:final mark):
        await _mark(row, mark);
      case EpPickArchive(:final archived):
        await _setArchived(row, archived);
      case EpPickRemove():
        await _remove(row);
      case EpPickReopen():
        await _reopen(row);
      case EpPickDefect():
        await _defect(row);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.archived
        ? ref.watch(epArchivedListProvider)
        : ref.watch(epListProvider(widget.done));
    final access = ref.watch(taskAccessProvider);

    return switch (list) {
      AsyncData(:final value) => _body(
        context,
        value.rows,
        access.isAssigner,
        access.canUpdate,
        dot3b: value.counts.dot3b,
      ),
      AsyncError(:final error) => Scaffold(
        appBar: OmniAppBar(title: epScreenTitle, showAccount: false),
        body: OmniErrorView(
          error: error,
          onRetry: () => widget.archived
              ? ref.invalidate(epArchivedListProvider)
              : ref.invalidate(epListProvider(widget.done)),
        ),
      ),
      _ => Scaffold(
        appBar: OmniAppBar(title: epScreenTitle, showAccount: false),
        body: const Padding(
          padding: EdgeInsets.all(OmniSpacing.lg),
          child: OmniSkeletonList(inline: true, count: 4, height: 64),
        ),
      ),
    };
  }

  Widget _body(
    BuildContext context,
    List<EpRow> rows,
    bool manager,
    bool canWrite, {
    required bool dot3b,
  }) {
    final i = rows.indexWhere((r) => r.id == _id);
    if (i < 0) {
      return Scaffold(
        appBar: OmniAppBar(title: epScreenTitle, showAccount: false),
        body: OmniEmptyState(
          icon: LucideIcons.piano,
          title: '${Vocab.unitCap} này không còn trong danh sách',
          actionLabel: 'Về danh sách',
          onAction: () => context.pop(),
        ),
      );
    }
    final row = rows[i];
    _bindNote(row);
    final isArchived = widget.archived || row.archived;
    final scheme = Theme.of(context).colorScheme;
    final today = vnToday();
    final due = dueInfo(row.dueDate, today);
    // Đợt 3b (DD-03): cây Lỗi / Không thấy cần admin xác nhận thì Kho và Đơn
    // mới hiện lỗi; nút cùng chỗ nút Duyệt.
    final checkFlag =
        dot3b && !isArchived && !row.done && row.flagged && !row.flagChecked;
    final next = i < rows.length - 1 ? rows[i + 1] : null;
    final open = widget.done || widget.archived
        ? (ref.watch(epListProvider(false)).valueOrNull?.rows ?? rows)
        : rows;
    final history = ref.watch(epHistoryProvider(row.id)).valueOrNull;

    final sub = [
      if (row.serial != null) row.serial!,
      if (row.specs.isNotEmpty) row.specs,
      row.customerName ?? 'Hàng chưa bán',
      if (row.order?.code case final c?)
        c
      else if (row.lotCode != null)
        row.lotCode!,
    ].join(' · ');

    final flagText = !row.flagged || row.done
        ? null
        : row.flagChecked
        ? '${row.flagConfirmedByName ?? 'Admin'} đã xác nhận'
              '${_dm(row.flagConfirmedAt)}. Kho và đơn hàng hiện lỗi này.'
        : [
            if (row.markByName != null)
              '${row.markByName} đánh dấu ${row.mark.label}${_dm(row.markAt)}.',
            'Chờ admin kiểm tra thực tế, Kho và đơn hàng chưa hiện lỗi này.',
          ].join(' ');

    Widget header(String text, {Widget? trailing}) => Padding(
      padding: const EdgeInsets.only(top: OmniSpacing.lg),
      child: OmniGroupHeader(title: text, trailing: trailing),
    );

    final content = ListView(
      padding: EdgeInsets.fromLTRB(
        OmniSpacing.lg,
        OmniSpacing.sm,
        OmniSpacing.lg,
        OmniDockLayer.listBottom(context),
      ),
      children: [
        // Header sạch (duyệt 09/12/2026): hàng dưới header — ‹ › chuyển
        // ${Vocab.unit}, ⋮ tuỳ chọn ở cuối hàng.
        OmniActionRow(
          leading: Transform.translate(
            offset: const Offset(-OmniRowActions.slack, 0),
            child: Row(
              children: [
                OmniRowIcon(
                  key: const ValueKey('ep-prev'),
                  tooltip: '${Vocab.unitCap} trước',
                  onPressed: i > 0 ? () => _go(rows, i - 1) : null,
                  icon: const Icon(LucideIcons.chevronLeft),
                ),
                OmniRowIcon(
                  key: const ValueKey('ep-next-top'),
                  tooltip: '${Vocab.unitCap} sau',
                  onPressed: i + 1 < rows.length
                      ? () => _go(rows, i + 1)
                      : null,
                  icon: const Icon(LucideIcons.chevronRight),
                ),
              ],
            ),
          ),
          actions: [
            OmniRowIcon(
              key: const ValueKey('ep-more'),
              tooltip: 'Tuỳ chọn ${Vocab.unit}',
              onPressed: () => _more(row, open, manager),
              icon: const OmniMoreIcon(vertical: true),
            ),
          ],
        ),
        if (isArchived) ...[
          const OmniBanner(
            key: ValueKey('ep-archived-banner'),
            tone: OmniBannerTone.warning,
            icon: LucideIcons.archive,
            message:
                'Đang lưu trữ · Cây tạm ẩn khỏi danh sách cần làm. Bỏ lưu trữ để tiếp tục sửa hoặc đánh dấu.',
          ),
          const SizedBox(height: OmniSpacing.md),
        ],
        Text(row.name, style: OmniType.title, maxLines: 3),
        const SizedBox(height: OmniSpacing.xs),
        Text(
          sub,
          key: const ValueKey('ep-sub'),
          style: OmniType.bodySm.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: OmniSpacing.md),
        OmniGroupSection(
          dividerIndent: 54,
          children: [
            OmniGroupRow(
              key: const ValueKey('ep-request'),
              icon: LucideIcons.package,
              title: 'Yêu cầu',
              value: row.request.label,
              chevron: manager && !row.done && !isArchived,
              onTap: manager && !row.done && !isArchived && !_busy
                  ? () => _request(row)
                  : null,
            ),
            OmniGroupRow(
              key: const ValueKey('ep-due'),
              icon: LucideIcons.calendar,
              title: 'Hẹn giao',
              value: due == null
                  ? 'Chưa đặt'
                  : due.label == null || row.done
                  ? due.date
                  : '${due.date} · ${due.label}',
              chevron: manager && !row.done && !isArchived,
              onTap: manager && !row.done && !isArchived && !_busy
                  ? () => _due(row)
                  : null,
            ),
            if (row.order case final o? when o.total >= 2)
              OmniGroupRow(
                icon: LucideIcons.receiptText,
                title: 'Đơn ${o.code ?? '—'}',
                value: '${o.ready}/${o.total} ${Vocab.unit} đã sẵn sàng',
                chevron: false,
              ),
          ],
        ),
        header('Tình trạng'),
        if (row.done)
          OmniGroupSection(
            children: [
              OmniGroupRow(
                title: 'Sẵn sàng',
                subtitle: [
                  if (row.confirmedByName != null)
                    '${row.confirmedByName} duyệt${_dm(row.confirmedAt)}',
                  if (row.reopenCount > 0) 'Đã mở lại ${row.reopenCount} lần',
                ].join(' · '),
                trailing: const OmniStatusLabel(
                  label: 'Đã duyệt',
                  tone: OmniTone.success,
                  icon: LucideIcons.check,
                ),
                chevron: false,
              ),
            ],
          )
        else ...[
          OmniChoiceTiles(
            key: const ValueKey('ep-mark'),
            tiles: epMarkTiles(),
            selected: EpMark.values.indexOf(row.mark),
            onSelected: _busy || !canWrite || isArchived
                ? null
                : (k) => _mark(row, EpMark.values[k]),
          ),
          if (flagText != null) ...[
            const SizedBox(height: OmniSpacing.sm),
            OmniBanner(
              key: const ValueKey('ep-flag'),
              tone: row.flagChecked
                  ? OmniBannerTone.info
                  : OmniBannerTone.warning,
              icon: LucideIcons.info,
              message: flagText,
            ),
          ] else if (row.mark == EpMark.ready || row.markByName != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OmniSpacing.xs,
                OmniSpacing.sm,
                0,
                0,
              ),
              child: Text(
                row.mark == EpMark.ready
                    ? 'Thợ đã xong, chờ admin kiểm tra và duyệt.'
                    : 'Đánh dấu bởi ${row.markByName}',
                key: const ValueKey('ep-mark-line'),
                style: OmniType.caption.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
        header(
          'Ảnh hoàn thành',
          trailing: Text(
            row.photoCount == 0 ? 'Chưa có ảnh' : '${row.photoCount} ảnh',
            style: OmniType.caption.copyWith(
              color:
                  row.photoCount == 0 && (row.mark == EpMark.ready || row.done)
                  ? OmniColors.warningTextOf(context)
                  : scheme.onSurfaceVariant,
            ),
          ),
        ),
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('ep-photo'),
              icon: LucideIcons.camera,
              title: row.photoCount == 0 ? 'Chụp ảnh' : 'Chụp thêm ảnh',
              accent: true,
              onTap: _busy || !canWrite || isArchived
                  ? null
                  : () => _photo(row, camera: true),
            ),
          ],
        ),
        header(row.flagged && !row.done ? 'Ghi chú, lỗi' : 'Ghi chú'),
        OmniGroupSection(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: TextField(
                key: const ValueKey('ep-note'),
                controller: _note,
                readOnly: !canWrite || isArchived,
                minLines: 2,
                maxLines: 6,
                maxLength: 1000,
                textInputAction: TextInputAction.newline,
                decoration: InputDecoration(
                  hintText: row.flagged && !row.done
                      ? 'Lỗi gặp phải, vì sao không thấy…'
                      : 'Lỗi gặp phải, phụ kiện đã thay…',
                  counterText: '',
                ),
                onChanged: (_) {
                  _debounce?.cancel();
                  _debounce = Timer(
                    const Duration(milliseconds: 800),
                    _flushNote,
                  );
                },
                onTapOutside: (_) => FocusScope.of(context).unfocus(),
              ),
            ),
          ],
        ),
        if (manager && !isArchived) ...[
          const SizedBox(height: OmniSpacing.lg),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('ep-detail-archive'),
                  onPressed: _busy ? null : () => _setArchived(row, true),
                  icon: const Icon(LucideIcons.archive, size: 17),
                  label: const Text('Lưu trữ', maxLines: 1),
                ),
              ),
              if (!row.done) ...[
                const SizedBox(width: OmniSpacing.sm),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey('ep-detail-remove'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: OmniColors.dangerTextOf(context),
                      side: BorderSide(
                        color: OmniColors.dangerTextOf(
                          context,
                        ).withValues(alpha: .4),
                      ),
                    ),
                    onPressed: _busy ? null : () => _remove(row),
                    icon: const Icon(LucideIcons.trash2, size: 17),
                    label: const Text('Bỏ khỏi DS', maxLines: 1),
                  ),
                ),
              ],
            ],
          ),
        ],
        if (history != null && history.isNotEmpty) ...[
          header('Lịch sử'),
          OmniGroupSection(
            key: const ValueKey('ep-history'),
            dividerIndent: 14,
            children: [
              for (final h in history.take(6))
                OmniGroupRow(
                  title: h.text,
                  value: h.at == null ? null : _dmLocal(h.at!),
                  chevron: false,
                  maxTitleLines: 3,
                ),
            ],
          ),
        ],
      ],
    );

    // Khay đáy: "Cây sau" + nút chính theo tình trạng và quyền.
    final Widget? main = !manager
        ? null
        : isArchived
        ? FilledButton.icon(
            key: const ValueKey('ep-detail-unarchive'),
            onPressed: _busy ? null : () => _setArchived(row, false),
            icon: const Icon(LucideIcons.archiveRestore, size: 18),
            label: const Text('Bỏ lưu trữ', maxLines: 1),
          )
        : row.done
        ? (row.delivered
              ? null
              : FilledButton(
                  key: const ValueKey('ep-reopen'),
                  onPressed: _busy ? null : () => _reopen(row),
                  child: const Text('Mở lại để sửa', maxLines: 1),
                ))
        : checkFlag
        ? FilledButton(
            key: const ValueKey('ep-confirm'),
            onPressed: _busy ? null : () => _confirm(row),
            child: Text('Xác nhận ${row.mark.label}', maxLines: 1),
          )
        : row.mark == EpMark.ready
        ? FilledButton(
            key: const ValueKey('ep-confirm'),
            onPressed: _busy || row.photoCount == 0
                ? null
                : () => _confirm(row),
            child: const Text('Duyệt sẵn sàng', maxLines: 1),
          )
        : null;
    final needPhoto =
        manager &&
        !isArchived &&
        !row.done &&
        row.mark == EpMark.ready &&
        row.photoCount == 0;
    final dock = main == null && next == null
        ? null
        : OmniBottomDock(
            key: const ValueKey('ep-detail-dock'),
            extra: [
              if (needPhoto)
                Text(
                  'Cần ảnh hoàn thành',
                  textAlign: TextAlign.center,
                  style: OmniType.caption.copyWith(
                    color: OmniColors.warningTextOf(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
            action: Row(
              children: [
                // Nút chính rộng hơn: "Xác nhận Không thấy" một dòng ở 390.
                if (next != null)
                  Expanded(
                    flex: 2,
                    child: OutlinedButton(
                      key: const ValueKey('ep-next'),
                      onPressed: () => _go(rows, i + 1),
                      child: Text('${Vocab.unitCap} sau', maxLines: 1),
                    ),
                  ),
                if (next != null && main != null)
                  const SizedBox(width: OmniSpacing.sm),
                if (main != null) Expanded(flex: 3, child: main),
              ],
            ),
          );

    return Scaffold(
      appBar: OmniAppBar(
        title: '${i + 1} / ${rows.length}',
        showAccount: false,
      ),
      body: OmniDockLayer(body: content, dock: dock),
    );
  }
}

/// " 03/12" từ mốc ISO; trống / lạ thì rỗng.
String _dm(String? iso) {
  final d = iso == null || iso.isEmpty ? null : DateTime.tryParse(iso);
  if (d == null) return '';
  return ' ${_dmLocal(d.toLocal())}';
}

String _dmLocal(DateTime l) =>
    '${l.day.toString().padLeft(2, '0')}/${l.month.toString().padLeft(2, '0')}';
