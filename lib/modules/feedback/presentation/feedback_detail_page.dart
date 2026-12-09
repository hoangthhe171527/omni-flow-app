import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/nav/screen_menu.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/feedback_providers.dart';
import '../domain/feedback_models.dart';
import '../domain/feedback_screen.dart';
import 'feedback_create_sheet.dart';
import 'widgets/feedback_ui.dart';

/// Chi tiết góp ý (artifact § 3 › App › Người xử lý / Người báo): tiêu đề,
/// ưu tiên + trạng thái + người báo · ngày; mô tả, ảnh, màn hình, thiết bị;
/// Tiến độ bốn bước; Trao đổi (nhãn "Agent · PR #…" khi trợ lý AI làm qua
/// MCP) + ô trả lời; khay đáy theo `can`: Nhận việc · Đã sửa · Mở lại |
/// Đã kiểm tra (hai lựa chọn ngang hàng, cùng cỡ).
class FeedbackDetailPage extends ConsumerStatefulWidget {
  const FeedbackDetailPage({super.key, required this.id});

  final String id;

  @override
  ConsumerState<FeedbackDetailPage> createState() => _FeedbackDetailPageState();
}

class _FeedbackDetailPageState extends ConsumerState<FeedbackDetailPage> {
  final _reply = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _reply.dispose();
    super.dispose();
  }

  FeedbackActions get _actions => ref.read(feedbackActionsProvider);

  /// Chạy một lệnh ghi; lỗi (bước sai vì người khác vừa bấm → 422, không
  /// quyền → 403) hiện toast với lời của máy chủ.
  Future<bool> _run(Future<void> Function() f, [String? done]) async {
    if (_busy) return false;
    setState(() => _busy = true);
    try {
      await f();
      if (mounted && done != null) showOmniToast(context, done);
      return true;
    } on Object catch (e) {
      if (mounted) {
        showOmniToast(
          context,
          e is AppException ? e.message : 'Không lưu được. Thử lại sau.',
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _fix(FeedbackDetail d) async {
    final r = await showOmniSheet<({String? note, String? pr})>(
      context: context,
      guardInput: true,
      builder: (_) => _FixSheet(askPr: d.can.attachPr),
    );
    if (r == null) return;
    await _run(
      () => _actions.fix(d.id, comment: r.note, prUrl: r.pr),
      'Đã báo đã sửa.',
    );
  }

  Future<void> _reopen(FeedbackDetail d) async {
    final reason = await showOmniPrompt(
      context: context,
      title: 'Mở lại góp ý?',
      message: 'Góp ý về Đang làm và báo cho người xử lý.',
      confirmLabel: 'Mở lại',
      hintText: 'Còn lỗi gì (không bắt buộc)',
      optional: true,
      maxLength: 5000,
      fieldKey: const ValueKey('feedback-reopen-reason'),
    );
    if (reason == null) return;
    await _run(() => _actions.reopen(d.id, comment: reason), 'Đã mở lại.');
  }

  Future<void> _pickPriority(FeedbackDetail d) async {
    final picked = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Ưu tiên'),
        children: [
          OmniGroupSection(
            children: [
              for (final p in d.priorities)
                OmniGroupRow(
                  key: ValueKey('feedback-set-priority-${p.key}'),
                  title: p.label,
                  selected: p.key == d.summary.priority,
                  chevron: false,
                  onTap: () => Navigator.of(sheet).pop(p.key),
                ),
            ],
          ),
        ],
      ),
    );
    if (picked == null || picked == d.summary.priority) return;
    await _run(() => _actions.setPriority(d.id, picked));
  }

  Future<void> _send(FeedbackDetail d) async {
    final text = _reply.text.trim();
    if (text.isEmpty) return;
    final ok = await _run(() => _actions.reply(d.id, text));
    if (ok) _reply.clear();
  }

  OmniBottomDock? _dock(FeedbackDetail d) {
    final can = d.can;
    Widget filled(String key, String label, VoidCallback onTap) => FilledButton(
      key: ValueKey(key),
      onPressed: _busy ? null : onTap,
      child: Text(label, maxLines: 1),
    );
    // Người báo / quản trị ở bước Đã sửa: Mở lại | Đã kiểm tra cùng cỡ.
    if (can.verify && can.reopen) {
      return OmniBottomDock(
        key: const ValueKey('feedback-detail-dock'),
        action: Row(
          children: [
            Expanded(
              child: OutlinedButton(
                key: const ValueKey('feedback-reopen'),
                onPressed: _busy ? null : () => _reopen(d),
                child: const Text('Mở lại', maxLines: 1),
              ),
            ),
            const SizedBox(width: OmniSpacing.md),
            Expanded(
              child: filled(
                'feedback-verify',
                'Đã kiểm tra',
                () => _run(() => _actions.verify(d.id), 'Đã kiểm tra.'),
              ),
            ),
          ],
        ),
      );
    }
    final Widget? action = switch (can) {
      FeedbackCan(start: true) => filled(
        'feedback-start',
        'Nhận việc',
        () => _run(() => _actions.start(d.id), 'Đã nhận việc.'),
      ),
      FeedbackCan(fix: true) => filled('feedback-fix', 'Đã sửa', () => _fix(d)),
      FeedbackCan(verify: true) => filled(
        'feedback-verify',
        'Đã kiểm tra',
        () => _run(() => _actions.verify(d.id), 'Đã kiểm tra.'),
      ),
      FeedbackCan(reopen: true) => filled(
        'feedback-reopen',
        'Mở lại',
        () => _reopen(d),
      ),
      _ => null,
    };
    return action == null
        ? null
        : OmniBottomDock(
            key: const ValueKey('feedback-detail-dock'),
            action: action,
          );
  }

  @override
  Widget build(BuildContext context) {
    final res = ref.watch(feedbackDetailProvider(widget.id));
    final d = res.valueOrNull;
    final title = d == null ? 'Góp ý' : '#${d.summary.number}';
    final dock = d == null ? null : _dock(d);
    return Scaffold(
      appBar: OmniAppBar(title: title),
      body: OmniDockLayer(
        dock: dock,
        body: RefreshIndicator(
          onRefresh: () =>
              ref.refresh(feedbackDetailProvider(widget.id).future),
          child: res.when(
            skipLoadingOnReload: true,
            skipLoadingOnRefresh: true,
            loading: () => const OmniSkeletonList(count: 4),
            error: (e, _) => ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                OmniErrorView(
                  error: e,
                  onRetry: () =>
                      ref.invalidate(feedbackDetailProvider(widget.id)),
                ),
              ],
            ),
            data: (d) => _body(context, d, hasDock: dock != null),
          ),
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    FeedbackDetail d, {
    required bool hasDock,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurfaceVariant;
    final s = d.summary;
    final images = [
      for (final a in d.attachments)
        if (a.isImage && a.url.isNotEmpty) a,
    ];
    final ctx = d.context;
    final device = [
      if (ctx['client'] case final String c when c.isNotEmpty)
        c == 'app' ? 'App' : (c == 'web' ? 'Web' : c),
      if (ctx['version'] case final String v when v.isNotEmpty) v,
      if (ctx['platform'] case final String p when p.isNotEmpty) p,
      if (ctx['viewport'] case final String w when w.isNotEmpty) w,
    ].join(' · ');
    final thread = d.comments;
    // Tên màn theo menu hiện tại của người xem; nhãn lưu chỉ khi màn không còn.
    final screen = feedbackScreenView(s.screen, ref.watch(screenMenuProvider));
    return ListView(
      key: const ValueKey('feedback-detail'),
      physics: const AlwaysScrollableScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(
        OmniSpacing.lg,
        OmniSpacing.sm,
        OmniSpacing.lg,
        hasDock
            ? OmniDockLayer.listBottom(context)
            : OmniFabLayer.listBottom(context, hasFab: false),
      ),
      children: [
        // Header sạch (duyệt 09/12/2026): Sửa ở đầu góp ý.
        OmniRowActions.trail(
          Text(
            s.title,
            key: const ValueKey('feedback-title-text'),
            maxLines: 3,
            style: OmniType.title.copyWith(color: scheme.onSurface),
          ),
          [
            if (d.can.edit)
              TextButton(
                key: const ValueKey('feedback-edit'),
                onPressed: _busy
                    ? null
                    : () => showFeedbackCreateSheet(context, editing: d),
                child: const Text('Sửa'),
              ),
          ],
        ),
        const SizedBox(height: OmniSpacing.sm),
        Wrap(
          spacing: OmniSpacing.sm,
          runSpacing: OmniSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FeedbackPriorityLabel(priority: s.priority, label: s.priorityLabel),
            FeedbackStatusLabel(status: s.status, label: s.statusLabel),
            Text(
              [
                ?s.reporter?.name,
                if (s.createdAt case final at?) Formatters.date(at),
              ].join(' · '),
              style: OmniType.caption.copyWith(color: muted),
            ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.gap),
        OmniGroupSection(
          children: [
            if ((d.description ?? '').trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(OmniSpacing.lg),
                child: Text(
                  d.description!.trim(),
                  key: const ValueKey('feedback-description-text'),
                  style: OmniType.rowBody.copyWith(color: scheme.onSurface),
                ),
              ),
            if (images.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(OmniSpacing.md),
                child: Wrap(
                  spacing: OmniSpacing.sm,
                  runSpacing: OmniSpacing.sm,
                  children: [
                    for (final (i, a) in images.indexed)
                      FeedbackThumb(
                        key: ValueKey('feedback-photo-$i'),
                        semanticsLabel: 'Ảnh ${i + 1}: ${a.name}',
                        onTap: () => openOmniImageViewer(
                          context,
                          images: [
                            for (final x in images)
                              OmniViewerImage(url: x.url, name: x.name),
                          ],
                          initialIndex: i,
                        ),
                        child: Image.network(
                          a.url,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) =>
                              Icon(LucideIcons.imageOff, color: muted),
                        ),
                      ),
                  ],
                ),
              ),
            OmniGroupRow(
              key: const ValueKey('feedback-screen-row'),
              title: 'Màn hình',
              value: screen?.text ?? '—',
              chevron: false,
            ),
            if (screen?.record case final record?)
              OmniGroupRow(
                key: const ValueKey('feedback-record-row'),
                title: 'Bản ghi',
                value: record,
                chevron: false,
              ),
            OmniGroupRow(
              key: const ValueKey('feedback-priority-row'),
              title: 'Ưu tiên',
              value: s.priorityLabel,
              chevron: d.can.changePriority,
              onTap: d.can.changePriority && !_busy
                  ? () => _pickPriority(d)
                  : null,
            ),
            if (d.handler case final h?)
              OmniGroupRow(title: 'Người xử lý', value: h.name, chevron: false),
            if (device.isNotEmpty)
              OmniGroupRow(title: 'Gửi từ', value: device, chevron: false),
          ],
        ),
        if (d.timeline.isNotEmpty)
          OmniGroupSection(
            key: const ValueKey('feedback-timeline'),
            title: 'Tiến độ',
            footer: d.reopenedCount > 0
                ? 'Đã mở lại ${d.reopenedCount} lần.'
                : null,
            children: [FeedbackTimeline(steps: d.timeline)],
          ),
        OmniGroupSection(
          key: const ValueKey('feedback-thread'),
          // Đếm mọi dòng của luồng (trả lời + đổi trạng thái) — đúng số dòng
          // người dùng thấy dưới tiêu đề.
          title:
              'Trao đổi · ${d.commentsTotal > thread.length ? d.commentsTotal : thread.length}',
          children: [
            if (thread.isEmpty)
              Padding(
                padding: const EdgeInsets.all(OmniSpacing.lg),
                child: Text(
                  'Chưa có trao đổi.',
                  style: OmniType.rowBody.copyWith(color: muted),
                ),
              ),
            for (final c in thread) FeedbackCommentRow(comment: c),
          ],
        ),
        if (d.can.comment) ...[
          const SizedBox(height: OmniGroupSection.gap),
          _ReplyBar(controller: _reply, busy: _busy, onSend: () => _send(d)),
        ],
      ],
    );
  }
}

/// Ô "Trả lời…" + nút ↑ tròn (artifact `.rpl`): ô nền `fill`, nút chỉ đậm
/// khi có chữ.
class _ReplyBar extends StatelessWidget {
  const _ReplyBar({
    required this.controller,
    required this.busy,
    required this.onSend,
  });

  final TextEditingController controller;
  final bool busy;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, v, _) {
        final ready = v.text.trim().isNotEmpty && !busy;
        return Container(
          key: const ValueKey('feedback-reply-bar'),
          padding: const EdgeInsets.only(left: OmniSpacing.lg),
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('feedback-reply'),
                  controller: controller,
                  enabled: !busy,
                  minLines: 1,
                  maxLines: 5,
                  maxLength: 5000,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: omniBareDecoration(
                    const InputDecoration(
                      counterText: '',
                      hintText: 'Trả lời…',
                    ),
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('feedback-reply-send'),
                tooltip: 'Gửi trả lời',
                onPressed: ready ? onSend : null,
                constraints: const BoxConstraints.tightFor(
                  width: 48,
                  height: 48,
                ),
                icon: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: ready
                        ? OmniColors.primaryFillOf(context)
                        : scheme.surfaceContainerHighest,
                  ),
                  child: Icon(
                    LucideIcons.arrowUp,
                    size: 18,
                    color: ready
                        ? OmniColors.primaryForeground
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// "Đã sửa": lời nhắn + liên kết PR (khi `can.attach_pr`).
class _FixSheet extends StatefulWidget {
  const _FixSheet({required this.askPr});

  final bool askPr;

  @override
  State<_FixSheet> createState() => _FixSheetState();
}

class _FixSheetState extends State<_FixSheet> {
  final _note = TextEditingController();
  final _pr = TextEditingController();
  String? _prError;

  @override
  void dispose() {
    _note.dispose();
    _pr.dispose();
    super.dispose();
  }

  void _done() {
    final pr = _pr.text.trim();
    if (pr.isNotEmpty && !RegExp(r'^https?://\S+$').hasMatch(pr)) {
      setState(() => _prError = 'Dán liên kết bắt đầu bằng https://');
      return;
    }
    Navigator.of(context).pop((
      note: _note.text.trim().isEmpty ? null : _note.text.trim(),
      pr: pr.isEmpty ? null : pr,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return OmniSheetGuard(
      draftKind: 'feedback.fix',
      keepDraft: false,
      length: OmniSheetLength.short,
      isDirty: () => _note.text.trim().isNotEmpty || _pr.text.trim().isNotEmpty,
      listenable: Listenable.merge([_note, _pr]),
      child: OmniSheetBody(
        header: const OmniSheetHeader(title: 'Đã sửa'),
        footer: FilledButton(
          key: const ValueKey('feedback-fix-confirm'),
          onPressed: _done,
          child: const Text('Báo đã sửa'),
        ),
        children: [
          OmniGroupSection(
            footer: 'Người báo nhận thông báo để kiểm tra.',
            children: [
              OmniGroupField(
                label: 'Đã sửa gì · không bắt buộc',
                child: TextField(
                  key: const ValueKey('feedback-fix-note'),
                  controller: _note,
                  minLines: 2,
                  maxLines: 5,
                  maxLength: 5000,
                  decoration: omniBareDecoration(
                    const InputDecoration(counterText: ''),
                  ),
                ),
              ),
              if (widget.askPr)
                OmniGroupField(
                  label: 'Liên kết PR · không bắt buộc',
                  error: _prError,
                  child: TextField(
                    key: const ValueKey('feedback-fix-pr'),
                    controller: _pr,
                    keyboardType: TextInputType.url,
                    decoration: omniBareDecoration(
                      const InputDecoration(
                        counterText: '',
                        hintText: 'https://github.com/…/pull/123',
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
