import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/nav/reported_screen.dart';
import '../../../core/nav/screen_menu.dart';
import '../../../core/network/api_client.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/feedback_providers.dart';
import '../domain/feedback_models.dart';
import '../domain/feedback_screen.dart';
import 'widgets/feedback_screen_ui.dart';
import 'widgets/feedback_ui.dart';

/// Kết quả sheet: góp ý vừa gửi / vừa sửa.
typedef FeedbackSheetResult = ({String id, int number, bool created});

/// Sheet "Gửi góp ý" (artifact Góp ý app › Gửi mới; chọn màn theo menu duyệt
/// 09/12/2026): Tiêu đề + Mô tả · Màn hình (chọn theo menu, đẩy vào trong
/// cùng khay; không bắt buộc) + Bản ghi · Ảnh · Ưu tiên · Chi tiết (link);
/// người gửi, ngày, phiên bản app tự ghi (`context`). [screen] điền sẵn từ
/// "Báo lỗi màn này": màn đang mở đổi theo menu (tiền tố dài nhất), không
/// khớp thì giữ nhãn cũ + link như phiếu cũ.
///
/// [editing]: sửa góp ý của mình khi còn Mới (`PUT`, chỉ gửi khoá đã đổi).
Future<FeedbackSheetResult?> showFeedbackCreateSheet(
  BuildContext context, {
  ReportedScreen? screen,
  FeedbackDetail? editing,
  List<FeedbackOption> priorities = FeedbackPriority.defaults,
}) => showOmniSheet<FeedbackSheetResult>(
  context: context,
  guardInput: true,
  expand: true,
  builder: (_) => FeedbackCreateSheet(
    screen: screen,
    editing: editing,
    priorities: editing?.priorities ?? priorities,
  ),
);

/// Ô "Màn hình" của sheet: lựa chọn theo menu, mã bản ghi, nhãn rời (phiếu
/// cũ / màn ngoài menu).
typedef _ScreenDraft = ({
  FeedbackScreenPick? pick,
  String? record,
  String? loose,
});

const _ScreenDraft _noScreen = (pick: null, record: null, loose: null);

/// Trang của khay: form, hoặc bộ chọn màn (gốc / một ứng dụng).
enum _Page { form, picker }

class FeedbackCreateSheet extends ConsumerStatefulWidget {
  const FeedbackCreateSheet({
    super.key,
    this.screen,
    this.editing,
    this.priorities = FeedbackPriority.defaults,
  });

  final ReportedScreen? screen;
  final FeedbackDetail? editing;
  final List<FeedbackOption> priorities;

  @override
  ConsumerState<FeedbackCreateSheet> createState() =>
      _FeedbackCreateSheetState();
}

class _FeedbackCreateSheetState extends ConsumerState<FeedbackCreateSheet> {
  late final _title = TextEditingController(
    text: widget.editing?.summary.title ?? '',
  );
  late final _description = TextEditingController(
    text: widget.editing?.description ?? '',
  );
  late final _link = TextEditingController(
    text: widget.editing?.summary.screen?.url ?? widget.screen?.url ?? '',
  );

  /// Link do "Báo lỗi màn này" tự ghi.
  late final bool _autoLink = (widget.screen?.url ?? '').isNotEmpty;

  /// null = chưa ai sửa ô Màn hình: suy lại từ cây màn mỗi lần dựng (cây tải
  /// xong sau khi mở sheet vẫn điền đúng).
  _ScreenDraft? _screenEdit;
  late bool _detailsOpen =
      widget.editing != null &&
      widget.editing!.summary.screen?.kind == null &&
      _link.text.isNotEmpty;
  _Page _page = _Page.form;
  String? _pickerApp;
  String _pickerQuery = '';

  late String _priority =
      widget.editing?.summary.priority ?? FeedbackPriority.binhThuong;
  final _images = <UploadSource>[];
  bool _busy = false;
  bool _tried = false;
  Map<String, String> _errors = const {};

  bool get _editing => widget.editing != null;

  ScreenMenu get _menu => ref.read(screenMenuProvider);

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _link.dispose();
    super.dispose();
  }

  _ScreenDraft _initialScreen(ScreenMenu menu) {
    if (widget.editing case final e?) {
      final saved = e.summary.screen;
      final pick = feedbackPickOf(saved);
      return (
        pick: pick,
        record: pick == null ? null : saved?.record,
        loose: pick == null ? saved?.label : null,
      );
    }
    final open = widget.screen;
    if (open == null) return _noScreen;
    final found = feedbackScreenForPath(menu, open.url);
    if (found == null) return (pick: null, record: null, loose: open.label);
    return (
      pick: found.pick,
      record: found.detail
          ? feedbackRecordOf(open.url, found.item, open.title)
          : null,
      loose: null,
    );
  }

  _ScreenDraft _screen(ScreenMenu menu) => _screenEdit ?? _initialScreen(menu);

  FeedbackScreen? _payload(ScreenMenu menu) {
    final s = _screen(menu);
    return feedbackScreenPayload(
      pick: s.pick,
      menu: menu,
      url: _link.text,
      record: s.record,
      looseLabel: s.loose,
    );
  }

  void _editScreen(_ScreenDraft next) => setState(() {
    _screenEdit = next;
    _errors = {..._errors}
      ..remove('screen')
      ..remove('record');
  });

  bool _dirty() {
    final e = widget.editing;
    if (e == null) {
      return _title.text.trim().isNotEmpty ||
          _description.text.trim().isNotEmpty ||
          _images.isNotEmpty;
    }
    return _changes().isNotEmpty || _images.isNotEmpty;
  }

  /// Khoá đã đổi so với góp ý đang sửa; `screen` chỉ khi đổi.
  Map<String, dynamic> _changes() {
    final e = widget.editing!;
    final title = _title.text.trim();
    final description = _description.text.trim();
    final screen = _payload(_menu);
    return {
      if (title != e.summary.title) 'title': title,
      if (description != (e.description ?? '')) 'description': description,
      if (!feedbackSameScreen(screen, e.summary.screen))
        'screen': screen?.toJson(),
      if (_priority != e.summary.priority) 'priority': _priority,
    };
  }

  void _openPicker() => setState(() {
    _page = _Page.picker;
    final pick = _screen(_menu).pick;
    // Mở thẳng ứng dụng của màn đang chọn: chọn màn bên cạnh chỉ một chạm.
    _pickerApp = switch (pick) {
      PickScreenItem(:final app) ||
      PickScreenApp(:final app) when _menu.app(app) != null => app,
      _ => null,
    };
    _pickerQuery = '';
  });

  void _pickerBack() => setState(() {
    if (_pickerApp != null) {
      _pickerApp = null;
    } else {
      _page = _Page.form;
    }
  });

  void _choose(FeedbackScreenPick pick) {
    final cur = _screen(_menu);
    setState(() {
      _screenEdit = (
        pick: pick,
        // Mã bản ghi chỉ còn đúng khi vẫn là màn đó.
        record: pick == cur.pick ? cur.record : null,
        loose: null,
      );
      _errors = {..._errors}
        ..remove('screen')
        ..remove('record');
      _page = _Page.form;
      _pickerApp = null;
      _pickerQuery = '';
    });
  }

  Future<void> _addImage(Rect anchor) async {
    if (_images.length + (widget.editing?.attachments.length ?? 0) >=
        feedbackMaxImages) {
      showOmniToast(context, 'Tối đa $feedbackMaxImages ảnh mỗi góp ý.');
      return;
    }
    final source = await showOmniAnchoredMenu<FeedbackImageSource>(
      context: context,
      anchor: anchor,
      menuKey: const Key('feedback-image-menu'),
      semanticsLabel: 'Thêm ảnh',
      scrollable: false,
      builder: (menu) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          OmniAnchoredMenuItem(
            key: const ValueKey('feedback-image-camera'),
            icon: LucideIcons.camera,
            label: 'Chụp ảnh',
            onTap: () => Navigator.of(menu).pop(FeedbackImageSource.camera),
          ),
          OmniAnchoredMenuItem(
            key: const ValueKey('feedback-image-gallery'),
            icon: LucideIcons.image,
            label: 'Chọn ảnh',
            divider: true,
            onTap: () => Navigator.of(menu).pop(FeedbackImageSource.gallery),
          ),
        ],
      ),
    );
    if (source == null || !mounted) return;
    try {
      final picked = await ref.read(feedbackImagePickerProvider)(source);
      if (picked == null || !mounted) return;
      if ((picked.bytes?.length ?? 0) > feedbackImageMaxBytes) {
        showOmniToast(context, 'Ảnh lớn hơn 10 MB, chọn ảnh nhỏ hơn.');
        return;
      }
      setState(() => _images.add(picked));
    } on FeedbackPickError catch (e) {
      if (mounted) showOmniToast(context, e.message);
    }
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _tried = true);
      return;
    }
    setState(() {
      _busy = true;
      _errors = const {};
    });
    final actions = ref.read(feedbackActionsProvider);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final FeedbackSheetResult result;
      final int failed;
      if (widget.editing case final e?) {
        failed = await actions.update(e.id, _changes(), images: _images);
        result = (id: e.id, number: e.summary.number, created: false);
      } else {
        final body = feedbackCreateBody(
          title: title,
          description: _description.text,
          screen: _payload(_menu),
          priority: _priority,
          context: feedbackDeviceContext(context),
        );
        final (created, f) = await actions.create(body, images: _images);
        failed = f;
        result = (
          id: created.id,
          number: created.summary.number,
          created: true,
        );
      }
      if (failed > 0) {
        showOmniToast(
          null,
          'Đã lưu, $failed ảnh chưa tải được — thêm lại ở trang góp ý.',
          messenger: messenger,
        );
      }
      if (mounted) Navigator.of(context).pop(result);
    } on Object catch (e) {
      if (!mounted) return;
      final errors = feedbackFieldErrors(e);
      setState(() {
        _busy = false;
        _errors = errors;
        if (errors.containsKey('link')) _detailsOpen = true;
      });
      // Màn bị từ chối (không còn trong menu): tải lại cây để bộ chọn bỏ nó.
      if (errors.containsKey('screen')) _menu.retry?.call();
      if (errors.isEmpty) showOmniToast(context, _message(e));
    }
  }

  static String _message(Object e) =>
      e is AppException ? e.message : 'Không gửi được. Thử lại sau.';

  @override
  Widget build(BuildContext context) {
    final menu = ref.watch(screenMenuProvider);
    return OmniSheetGuard(
      draftKind: 'feedback.create',
      isDirty: _dirty,
      keepDraft: false,
      listenable: Listenable.merge([_title, _description, _link]),
      innerPage: () => _page != _Page.form,
      onInnerBack: _pickerBack,
      child: _page == _Page.picker
          ? FeedbackScreenPicker(
              key: const ValueKey('feedback-screen-picker'),
              menu: menu,
              pick: _screen(menu).pick,
              app: _pickerApp,
              query: _pickerQuery,
              backLabel: _editing ? 'Sửa góp ý' : 'Gửi góp ý',
              onQuery: (q) => setState(() => _pickerQuery = q),
              onOpenApp: (app) => setState(() => _pickerApp = app),
              onPick: _choose,
              onBack: () => setState(() => _page = _Page.form),
            )
          : _form(context, menu),
    );
  }

  Widget _form(BuildContext context, ScreenMenu menu) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurfaceVariant;
    final titleError =
        _errors['title'] ??
        (_tried && _title.text.trim().isEmpty ? 'Nhập tiêu đề.' : null);
    final screen = _screen(menu);
    final pick = screen.pick;
    final linkSet = _link.text.trim().isNotEmpty;
    return OmniSheetBody(
      fill: true,
      header: OmniSheetHeader(title: _editing ? 'Sửa góp ý' : 'Gửi góp ý'),
      footer: FilledButton(
        key: const ValueKey('feedback-submit'),
        onPressed: _busy ? null : _save,
        child: Text(
          _busy
              ? (_editing ? 'Đang lưu…' : 'Đang gửi…')
              : (_editing ? 'Lưu' : 'Gửi'),
        ),
      ),
      children: [
        OmniGroupSection(
          children: [
            OmniGroupField(
              label: 'Tiêu đề',
              required: true,
              error: titleError,
              child: TextField(
                key: const ValueKey('feedback-title'),
                controller: _title,
                enabled: !_busy,
                maxLength: 200,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) {
                  if (_tried) setState(() {});
                },
                decoration: omniBareDecoration(
                  const InputDecoration(
                    counterText: '',
                    hintText: 'Ví dụ: Nút Lưu bị che khi mở bàn phím',
                  ),
                ),
              ),
            ),
            OmniGroupField(
              label: 'Mô tả',
              error: _errors['description'],
              child: TextField(
                key: const ValueKey('feedback-description'),
                controller: _description,
                enabled: !_busy,
                maxLength: 5000,
                minLines: 3,
                maxLines: 8,
                textCapitalization: TextCapitalization.sentences,
                decoration: omniBareDecoration(
                  const InputDecoration(
                    counterText: '',
                    hintText: 'Làm gì thì gặp, mong muốn ra sao',
                  ),
                ),
              ),
            ),
          ],
        ),
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            if (pick == null && (screen.loose ?? '').trim().isEmpty)
              OmniGroupRow(
                key: const ValueKey('feedback-screen'),
                title: 'Màn hình',
                value: 'Chọn màn',
                error: _errors['screen'],
                onTap: _busy ? null : _openPicker,
              )
            else
              FeedbackValueRow(
                key: const ValueKey('feedback-screen'),
                title: 'Màn hình',
                text: pick == null
                    ? screen.loose!.trim()
                    : feedbackPickLabel(
                        pick,
                        menu,
                        fallback: feedbackGoneScreenLabel,
                      ),
                lead: switch (pick) {
                  PickScreenItem(:final app) || PickScreenApp(:final app)
                      when menu.app(app) != null =>
                    FeedbackAppTile(menu: menu, appKey: app, size: 20),
                  _ => null,
                },
                error: _errors['screen'],
                onTap: _busy ? null : _openPicker,
                clearKey: const ValueKey('feedback-screen-clear'),
                clearLabel: 'Bỏ màn',
                onClear: _busy ? null : () => _editScreen(_noScreen),
              ),
            if (pick != null && (screen.record ?? '').isNotEmpty)
              FeedbackValueRow(
                key: const ValueKey('feedback-record'),
                title: 'Bản ghi',
                text: screen.record!,
                lead: Icon(LucideIcons.box, size: 16, color: muted),
                error: _errors['record'],
                clearKey: const ValueKey('feedback-record-clear'),
                clearLabel: 'Bỏ bản ghi ${screen.record}',
                onClear: _busy
                    ? null
                    : () => _editScreen((
                        pick: screen.pick,
                        record: null,
                        loose: screen.loose,
                      )),
              ),
          ],
        ),
        OmniGroupSection(
          title: 'Ảnh',
          children: [
            Padding(
              padding: const EdgeInsets.all(OmniSpacing.md),
              child: Wrap(
                spacing: OmniSpacing.sm,
                runSpacing: OmniSpacing.sm,
                children: [
                  for (final (i, img) in _images.indexed)
                    Stack(
                      key: ValueKey('feedback-image-$i'),
                      clipBehavior: Clip.none,
                      children: [
                        FeedbackThumb(
                          semanticsLabel: 'Ảnh ${i + 1}',
                          child: img.bytes == null
                              ? Icon(LucideIcons.image, color: muted)
                              : Image.memory(img.bytes!, fit: BoxFit.cover),
                        ),
                        Positioned(
                          top: -11,
                          right: -11,
                          child: Semantics(
                            button: true,
                            label: 'Bỏ ảnh ${i + 1}',
                            excludeSemantics: true,
                            child: GestureDetector(
                              key: ValueKey('feedback-image-remove-$i'),
                              behavior: HitTestBehavior.opaque,
                              onTap: _busy
                                  ? null
                                  : () => setState(() => _images.removeAt(i)),
                              // Vùng chạm 44, hình 22.
                              child: SizedBox.square(
                                dimension: 44,
                                child: Center(
                                  child: Container(
                                    width: 22,
                                    height: 22,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: scheme.inverseSurface,
                                    ),
                                    child: Icon(
                                      LucideIcons.x,
                                      size: 14,
                                      color: scheme.onInverseSurface,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  Builder(
                    builder: (tile) => FeedbackThumb(
                      key: const ValueKey('feedback-image-add'),
                      semanticsLabel: 'Thêm ảnh',
                      onTap: _busy
                          ? null
                          : () {
                              final box = tile.findRenderObject() as RenderBox?;
                              if (box == null || !box.hasSize) return;
                              _addImage(
                                box.localToGlobal(Offset.zero) & box.size,
                              );
                            },
                      child: Icon(LucideIcons.camera, color: muted),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        OmniGroupSection(
          title: 'Ưu tiên',
          children: [
            Padding(
              padding: const EdgeInsets.all(OmniSpacing.md),
              child: Wrap(
                spacing: OmniSpacing.sm,
                runSpacing: OmniSpacing.sm,
                children: [
                  for (final p in widget.priorities)
                    // Viên mực khi chọn (D12), cùng kiểu sheet Lọc.
                    OmniFilterPill(
                      key: ValueKey('feedback-priority-${p.key}'),
                      label: p.label,
                      selected: _priority == p.key,
                      onTap: () {
                        if (!_busy) setState(() => _priority = p.key);
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
        if (_errors['priority'] case final err?)
          Text(
            err,
            style: OmniType.caption.copyWith(
              color: OmniColors.dangerTextOf(context),
            ),
          ),
        OmniGroupSection(
          dividerIndent: 14,
          footer: _editing ? null : 'Người gửi, ngày, phiên bản app tự ghi.',
          children: [
            OmniGroupRow(
              key: const ValueKey('feedback-details'),
              title: 'Chi tiết',
              value: linkSet ? (_autoLink ? 'Đã ghi link' : 'Có link') : 'Link',
              semanticsLabel: _detailsOpen ? 'Thu gọn chi tiết' : null,
              trailing: Icon(
                _detailsOpen ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                size: 18,
                color: muted,
              ),
              onTap: () => setState(() => _detailsOpen = !_detailsOpen),
            ),
            if (_detailsOpen)
              OmniGroupField(
                label: 'Link',
                error: _errors['link'],
                child: TextField(
                  key: const ValueKey('feedback-link'),
                  controller: _link,
                  enabled: !_busy,
                  maxLength: 1000,
                  keyboardType: TextInputType.url,
                  decoration: omniBareDecoration(
                    const InputDecoration(
                      counterText: '',
                      hintText: 'Link (không bắt buộc)',
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Lỗi 422 theo ô của sheet: `title`, `description`, `priority`; mọi lỗi
/// `screen.*` về một câu dưới ô Màn hình (màn không còn trong menu), trừ
/// `screen.url` (dưới ô Link) và `screen.record` (dưới dòng Bản ghi).
Map<String, String> feedbackFieldErrors(Object e) {
  if (e is! ValidationException) return const {};
  String? first(String k) => switch (e.errors[k]) {
    final v? when v.isNotEmpty => v.first,
    _ => null,
  };
  final screenKeys = e.errors.keys.where(
    (k) =>
        (k == 'screen' || k.startsWith('screen.')) &&
        k != 'screen.url' &&
        k != 'screen.record',
  );
  return {
    for (final k in const ['title', 'description', 'priority']) k: ?first(k),
    if (screenKeys.isNotEmpty)
      'screen':
          'Màn này không còn trong menu của bạn. Chọn màn khác hoặc '
          '“$feedbackOtherScreenLabel”.',
    'link': ?first('screen.url'),
    'record': ?first('screen.record'),
  };
}
