import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../tasks/application/tasks_providers.dart';
import '../application/ep_refurb_providers.dart';
import '../domain/ep_refurb.dart';

/// Chi tiết một cây đàn điện (đồng bộ panel web `/work/electric`): tên cây + serial ·
/// lô · ↑↓ sang cây kề · tình trạng thợ chọn (phân đoạn) · thông tin đơn / khách / hạn ·
/// ghi chú tự lưu · ảnh hoàn thành. Quản lý: nút "Duyệt sẵn sàng" ở đáy (cần ảnh),
/// cây đã duyệt có "Mở lại" trong ⋯ (kèm lý do).
class EpRefurbDetailPage extends ConsumerStatefulWidget {
  const EpRefurbDetailPage({
    super.key,
    required this.taskId,
    this.done = false,
  });

  final String taskId;

  /// Mở từ danh sách "Đã duyệt" — đọc danh sách tháng thay vì việc đang mở.
  final bool done;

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

  EpRefurbActions get _act => ref.read(epRefurbActionsProvider);

  @override
  void dispose() {
    _debounce?.cancel();
    _flushNote();
    _note.dispose();
    super.dispose();
  }

  /// Ghi chú tự lưu sau 800ms ngừng gõ, và khi rời cây / rời màn.
  void _flushNote() {
    final id = _noteFor;
    final text = _note.text.trim();
    if (id == null || text == _savedNote) return;
    _savedNote = text;
    unawaited(_act.saveNote(id, text).catchError((_) {}));
  }

  void _bindNote(EpRow row) {
    if (_noteFor == row.id) return;
    _flushNote();
    _noteFor = row.id;
    _savedNote = row.note;
    _note.text = row.note;
  }

  Future<void> _run(Future<void> Function() fn, {String? ok}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await fn();
      if (ok != null) showOmniToast(null, ok, messenger: messenger);
    } catch (e) {
      showOmniToast(null, 'Chưa lưu được. Thử lại.', messenger: messenger);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _mark(EpRow row, EpMark mark) =>
      _run(() => _act.mark(row.id, mark));

  Future<void> _request(EpRow row, Rect anchor) async {
    final picked = await showOmniAnchoredMenu<EpRequest>(
      context: context,
      anchor: anchor,
      width: 220,
      menuKey: const Key('ep-request-menu'),
      semanticsLabel: 'Đổi yêu cầu',
      scrollable: false,
      builder: (menu) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final r in EpRequest.values)
            OmniAnchoredMenuItem(
              icon: r == row.request ? LucideIcons.check : LucideIcons.package,
              label: r.label,
              onTap: () => Navigator.of(menu).pop(r),
            ),
        ],
      ),
    );
    if (picked == null || picked == row.request) return;
    await _run(() => _act.setRequest(row.id, picked), ok: 'Đã đổi yêu cầu.');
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
  /// cùng lệnh `POST /tasks/ep/confirm`).
  Future<void> _confirm(EpRow row) async {
    if (_busy) return;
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
                  '${res.skippedReasons.map(_reason).join(', ')}.',
        messenger: messenger,
      );
    } catch (_) {
      showOmniToast(null, 'Chưa lưu được. Thử lại.', messenger: messenger);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Mở lại cây đã duyệt. Từ Đợt 3b (DD-20, thiết kế `epReopen`) lý do không
  /// bắt buộc; API cũ còn đòi lý do ≥ 2 ký tự.
  Future<void> _reopen(EpRow row, {required bool optional}) async {
    final reason = await showOmniPrompt(
      context: context,
      title: optional ? 'Mở lại để sửa' : 'Mở lại ${row.name}',
      message: optional
          ? '${row.name}. Cây quay về danh sách cần làm với tình trạng '
                '“Chờ làm”, yêu cầu giữ nguyên.'
          : null,
      confirmLabel: 'Mở lại',
      hintText: optional
          ? 'Cần sửa lại gì (không bắt buộc)'
          : 'Lý do (vd khách báo lỗi phím)',
      maxLength: 500,
      optional: optional,
      fieldKey: const ValueKey('ep-reopen-reason'),
    );
    if (reason == null) return;
    if (!optional && reason.trim().length < 2) return;
    await _run(
      () => _act.reopen(row.id, reason.trim()),
      ok: 'Đã mở lại ${row.name}.',
    );
    if (mounted && widget.done) context.pop();
  }

  /// Khách báo lỗi do tân trang → trừ KPI đội đàn điện tháng này (customer_defect).
  Future<void> _defect(EpRow row) async {
    final note = await showOmniPrompt(
      context: context,
      title: 'Khách báo lỗi · ${row.name}',
      message: 'Ghi vào KPI đội đàn điện tháng này.',
      confirmLabel: 'Ghi lỗi',
      hintText: 'Ví dụ: loa rè sau một tuần',
      maxLength: 500,
    );
    if (note == null || note.trim().length < 2) return;
    await _run(
      () => _act.defect(row.id, note.trim()),
      ok: 'Đã ghi lỗi khách báo vào KPI đội.',
    );
  }

  void _go(List<EpRow> rows, int i) {
    if (i < 0 || i >= rows.length) return;
    _flushNote();
    setState(() => _id = rows[i].id);
  }

  Future<void> _more(
    BuildContext btn,
    EpRow row,
    bool manager, {
    required bool dot3b,
  }) async {
    final box = btn.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final pick = await showOmniAnchoredMenu<String>(
      context: btn,
      anchor: box.localToGlobal(Offset.zero) & box.size,
      width: 220,
      menuKey: const Key('ep-more-menu'),
      semanticsLabel: 'Tuỳ chọn cây',
      scrollable: false,
      builder: (menu) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          OmniAnchoredMenuItem(
            icon: LucideIcons.images,
            label: 'Thêm ảnh từ thư viện',
            onTap: () => Navigator.of(menu).pop('gallery'),
          ),
          if (manager && row.done)
            OmniAnchoredMenuItem(
              icon: LucideIcons.rotateCcw,
              label: 'Mở lại',
              destructive: true,
              onTap: () => Navigator.of(menu).pop('reopen'),
            ),
          if (manager && row.done)
            OmniAnchoredMenuItem(
              icon: LucideIcons.messageSquareWarning,
              label: 'Khách báo lỗi',
              onTap: () => Navigator.of(menu).pop('defect'),
            ),
        ],
      ),
    );
    if (pick == 'gallery') await _photo(row, camera: false);
    if (pick == 'reopen') await _reopen(row, optional: dot3b);
    if (pick == 'defect') await _defect(row);
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(epListProvider(widget.done));
    final manager = ref.watch(taskAccessProvider).isAssigner;

    return switch (list) {
      AsyncData(:final value) => _body(
        context,
        value.rows,
        manager,
        dot3b: value.counts.dot3b,
      ),
      AsyncError(:final error) => Scaffold(
        appBar: const OmniAppBar(title: 'Đàn điện', showAccount: false),
        body: OmniErrorView(
          error: error,
          onRetry: () => ref.invalidate(epListProvider(widget.done)),
        ),
      ),
      _ => const Scaffold(
        appBar: OmniAppBar(title: 'Đàn điện', showAccount: false),
        body: Center(child: CircularProgressIndicator.adaptive()),
      ),
    };
  }

  Widget _body(
    BuildContext context,
    List<EpRow> rows,
    bool manager, {
    required bool dot3b,
  }) {
    final i = rows.indexWhere((r) => r.id == _id);
    if (i < 0) {
      return Scaffold(
        appBar: const OmniAppBar(title: 'Đàn điện', showAccount: false),
        body: OmniEmptyState(
          icon: LucideIcons.piano,
          title: 'Cây này không còn trong danh sách',
          actionLabel: 'Về danh sách',
          onAction: () => context.pop(),
        ),
      );
    }
    final row = rows[i];
    _bindNote(row);
    final scheme = Theme.of(context).colorScheme;
    final today = vnToday();
    final due = dueInfo(row.dueDate, today);
    // Đợt 3b (DD-03): cây Lỗi / Không thấy cần admin xác nhận thì Kho và Đơn
    // mới hiện lỗi; nút cùng chỗ nút Duyệt.
    final checkFlag = dot3b && !row.done && row.flagged && !row.flagChecked;
    final canConfirm =
        manager && !row.done && (row.mark == EpMark.ready || checkFlag);
    final markLine = [
      if (row.markByName != null) 'Đánh dấu bởi ${row.markByName}',
      if (dot3b && row.flagged && !row.done)
        row.flagChecked
            ? 'Admin đã xác nhận${_dm(row.flagConfirmedAt)}'
            : 'Chờ admin xác nhận',
    ].join(' · ');

    final sub = [
      if (row.serial != null) row.serial!,
      if (row.lotCode != null) 'Lô ${row.lotCode}',
    ].join(' · ');

    final content = ListView(
      padding: EdgeInsets.fromLTRB(
        OmniSpacing.lg,
        OmniSpacing.md,
        OmniSpacing.lg,
        MediaQuery.viewPaddingOf(context).bottom + (canConfirm ? 120 : 32),
      ),
      children: [
        Text(row.name, style: OmniType.title, maxLines: 3),
        if (sub.isNotEmpty) ...[
          const SizedBox(height: OmniSpacing.xs),
          Text(
            sub,
            style: OmniType.bodySm.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
        const SizedBox(height: OmniSpacing.lg),
        if (row.done)
          OmniGroupSection(
            title: 'Tình trạng',
            children: [
              OmniGroupRow(
                title: 'Sẵn sàng',
                subtitle: [
                  if (row.confirmedByName != null)
                    'Duyệt bởi ${row.confirmedByName}',
                  if (row.reopenCount > 0) 'Mở lại ${row.reopenCount} lần',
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
          Padding(
            padding: const EdgeInsets.only(
              left: OmniSpacing.xs,
              bottom: OmniSpacing.sm,
            ),
            child: Text(
              'TÌNH TRẠNG',
              style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          OmniSegmented(
            key: const ValueKey('ep-mark'),
            labels: [for (final m in EpMark.values) m.choice],
            index: EpMark.values.indexOf(row.mark),
            onChanged: _busy ? (_) {} : (k) => _mark(row, EpMark.values[k]),
          ),
          if (markLine.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OmniSpacing.xs,
                OmniSpacing.sm,
                0,
                0,
              ),
              child: Text(
                markLine,
                key: const ValueKey('ep-mark-line'),
                style: OmniType.caption.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
        const SizedBox(height: OmniSpacing.lg),
        OmniGroupSection(
          title: 'Thông tin',
          children: [
            Builder(
              builder: (cell) => OmniGroupRow(
                key: const ValueKey('ep-request'),
                title: 'Yêu cầu',
                value: row.request.label,
                chevron: manager && !row.done,
                onTap: manager && !row.done
                    ? () {
                        final box = cell.findRenderObject() as RenderBox?;
                        if (box == null || !box.hasSize) return;
                        _request(
                          row,
                          box.localToGlobal(Offset.zero) & box.size,
                        );
                      }
                    : null,
              ),
            ),
            OmniGroupRow(
              title: 'Khách',
              value: row.customerName ?? 'Hàng chưa bán',
              chevron: false,
            ),
            if (row.order != null)
              OmniGroupRow(
                title: 'Đơn',
                value:
                    '${row.order!.code ?? '—'} · ${row.order!.ready}/${row.order!.total} cây sẵn sàng',
                chevron: false,
              ),
            if (due != null)
              OmniGroupRow(
                title: 'Hẹn giao',
                value: due.label == null || row.done
                    ? due.date
                    : '${due.date} · ${due.label}',
                chevron: false,
              ),
          ],
        ),
        const SizedBox(height: OmniSpacing.lg),
        OmniGroupSection(
          title: 'Ảnh hoàn thành',
          children: [
            OmniGroupRow(
              key: const ValueKey('ep-photo'),
              icon: LucideIcons.camera,
              title: row.photoCount == 0 ? 'Chụp ảnh' : 'Chụp thêm ảnh',
              value: row.photoCount == 0 ? 'Chưa có' : '${row.photoCount} ảnh',
              accent: true,
              onTap: _busy ? null : () => _photo(row, camera: true),
            ),
          ],
        ),
        const SizedBox(height: OmniSpacing.lg),
        Padding(
          padding: const EdgeInsets.only(
            left: OmniSpacing.xs,
            bottom: OmniSpacing.sm,
          ),
          child: Text(
            'GHI CHÚ',
            style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
        TextField(
          key: const ValueKey('ep-note'),
          controller: _note,
          minLines: 3,
          maxLines: 6,
          maxLength: 1000,
          textInputAction: TextInputAction.newline,
          decoration: const InputDecoration(
            hintText: 'Tình trạng phím, phụ kiện thiếu…',
            counterText: '',
          ),
          onChanged: (_) {
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 800), _flushNote);
          },
          onTapOutside: (_) => FocusScope.of(context).unfocus(),
        ),
      ],
    );

    return Scaffold(
      appBar: OmniAppBar(
        title: row.name,
        showAccount: false,
        actions: [
          IconButton(
            key: const ValueKey('ep-prev'),
            tooltip: 'Cây trước',
            onPressed: i > 0 ? () => _go(rows, i - 1) : null,
            icon: const Icon(LucideIcons.chevronUp),
          ),
          IconButton(
            key: const ValueKey('ep-next'),
            tooltip: 'Cây sau',
            onPressed: i < rows.length - 1 ? () => _go(rows, i + 1) : null,
            icon: const Icon(LucideIcons.chevronDown),
          ),
          Builder(
            builder: (btn) => IconButton(
              key: const ValueKey('ep-more'),
              tooltip: 'Tuỳ chọn cây',
              onPressed: () => _more(btn, row, manager, dot3b: dot3b),
              icon: const Icon(LucideIcons.ellipsis),
            ),
          ),
        ],
      ),
      body: canConfirm
          ? OmniDockLayer(
              body: content,
              dock: checkFlag
                  ? OmniBottomDock(
                      title: 'Thợ báo ${row.mark.label}',
                      subtitle: 'Kiểm tra thực tế rồi xác nhận',
                      action: FilledButton(
                        key: const ValueKey('ep-confirm'),
                        onPressed: _busy ? null : () => _confirm(row),
                        child: const Text('Xác nhận'),
                      ),
                    )
                  : OmniBottomDock(
                      title: row.photoCount == 0
                          ? 'Cần ảnh hoàn thành'
                          : 'Thợ đã làm xong',
                      subtitle: row.photoCount == 0
                          ? null
                          : '${row.photoCount} ảnh',
                      action: FilledButton(
                        key: const ValueKey('ep-confirm'),
                        onPressed: _busy || row.photoCount == 0
                            ? null
                            : () => _confirm(row),
                        child: const Text('Duyệt sẵn sàng'),
                      ),
                    ),
            )
          : content,
    );
  }
}

String _reason(String code) => switch (code) {
  'no_photo' => 'chưa có ảnh',
  'not_ready' => 'thợ chưa đánh dấu xong',
  'confirmed' => 'đã duyệt',
  'checked' => 'đã xác nhận rồi',
  'locked' => 'việc đã khoá',
  _ => 'không tìm thấy',
};

/// " 03/12" từ mốc ISO; trống / lạ thì rỗng.
String _dm(String? iso) {
  final d = iso == null || iso.isEmpty ? null : DateTime.tryParse(iso);
  if (d == null) return '';
  final l = d.toLocal();
  return ' ${l.day.toString().padLeft(2, '0')}/${l.month.toString().padLeft(2, '0')}';
}
