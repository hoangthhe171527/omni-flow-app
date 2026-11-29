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
import '../data/ep_refurb_api.dart';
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

  EpRefurbApi get _api => ref.read(epRefurbApiProvider);

  @override
  void dispose() {
    _debounce?.cancel();
    _flushNote();
    _note.dispose();
    super.dispose();
  }

  void _refresh() {
    ref.invalidate(epListProvider(false));
    ref.invalidate(epListProvider(true));
  }

  /// Ghi chú tự lưu sau 800ms ngừng gõ, và khi rời cây / rời màn.
  void _flushNote() {
    final id = _noteFor;
    final text = _note.text.trim();
    if (id == null || text == _savedNote) return;
    _savedNote = text;
    unawaited(_api.update(id, note: text).catchError((_) {}));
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
      _refresh();
      if (ok != null) showOmniToast(null, ok, messenger: messenger);
    } catch (e) {
      showOmniToast(null, 'Chưa lưu được. Thử lại.', messenger: messenger);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _mark(EpRow row, EpMark mark) =>
      _run(() => _api.update(row.id, mark: mark));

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
    await _run(
      () => _api.update(row.id, request: picked),
      ok: 'Đã đổi yêu cầu.',
    );
  }

  Future<void> _photo(EpRow row, {required bool camera}) async {
    final x = await ImagePicker().pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 1920,
      maxHeight: 1920,
      imageQuality: 85,
    );
    if (x == null) return;
    await _run(() => _api.addPhoto(row.id, x.path), ok: 'Đã thêm ảnh.');
  }

  Future<void> _confirm(EpRow row) async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final res = await _api.confirm([row.id]);
      _refresh();
      showOmniToast(
        null,
        res.confirmed > 0
            ? 'Đã duyệt ${row.name}.'
            : 'Chưa duyệt được: ${res.skippedReasons.map(_reason).join(', ')}.',
        messenger: messenger,
      );
    } catch (_) {
      showOmniToast(null, 'Chưa lưu được. Thử lại.', messenger: messenger);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reopen(EpRow row) async {
    final reason = await showOmniPrompt(
      context: context,
      title: 'Mở lại ${row.name}',
      confirmLabel: 'Mở lại',
      hintText: 'Lý do (vd khách báo lỗi phím)',
      maxLength: 500,
    );
    if (reason == null || reason.trim().length < 2) return;
    await _run(
      () => _api.reopen(row.id, reason.trim()),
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
      () => _api.defect(row.id, note.trim()),
      ok: 'Đã ghi lỗi khách báo vào KPI đội.',
    );
    ref.invalidate(epKpiProvider);
  }

  void _go(List<EpRow> rows, int i) {
    if (i < 0 || i >= rows.length) return;
    _flushNote();
    setState(() => _id = rows[i].id);
  }

  Future<void> _more(BuildContext btn, EpRow row, bool manager) async {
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
    if (pick == 'reopen') await _reopen(row);
    if (pick == 'defect') await _defect(row);
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(epListProvider(widget.done));
    final manager = ref.watch(taskAccessProvider).isAssigner;

    return switch (list) {
      AsyncData(:final value) => _body(context, value.rows, manager),
      AsyncError(:final error) => Scaffold(
        appBar: const OmniAppBar(title: 'Đàn điện', showAccount: false),
        body: OmniErrorView(error: error, onRetry: _refresh),
      ),
      _ => const Scaffold(
        appBar: OmniAppBar(title: 'Đàn điện', showAccount: false),
        body: Center(child: CircularProgressIndicator.adaptive()),
      ),
    };
  }

  Widget _body(BuildContext context, List<EpRow> rows, bool manager) {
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
    final canConfirm = manager && !row.done && row.mark == EpMark.ready;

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
          if (row.markByName != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OmniSpacing.xs,
                OmniSpacing.sm,
                0,
                0,
              ),
              child: Text(
                'Đánh dấu bởi ${row.markByName}',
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
              onPressed: () => _more(btn, row, manager),
              icon: const Icon(LucideIcons.ellipsis),
            ),
          ),
        ],
      ),
      body: canConfirm
          ? OmniDockLayer(
              body: content,
              dock: OmniBottomDock(
                title: row.photoCount == 0
                    ? 'Cần ảnh hoàn thành'
                    : 'Thợ đã làm xong',
                subtitle: row.photoCount == 0 ? null : '${row.photoCount} ảnh',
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
  'locked' => 'việc đã khoá',
  _ => 'không tìm thấy',
};
