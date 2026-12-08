import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/nav/reported_screen.dart';
import '../../../core/network/api_client.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/feedback_providers.dart';
import '../domain/feedback_models.dart';
import 'widgets/feedback_ui.dart';

/// Kết quả sheet: góp ý vừa gửi / vừa sửa.
typedef FeedbackSheetResult = ({String id, int number, bool created});

/// Sheet "Gửi góp ý" (artifact Góp ý app › Gửi mới): Tiêu đề + Mô tả · Màn
/// hình · Ảnh (chụp / thư viện) · Ưu tiên; người gửi, ngày, phiên bản app tự
/// ghi (`context`). [screen] điền sẵn từ "Báo lỗi màn này".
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
  late String? _screenLabel =
      widget.editing?.summary.screen?.label ?? widget.screen?.label;
  late final String? _screenUrl =
      widget.editing?.summary.screen?.url ?? widget.screen?.url;
  late String _priority =
      widget.editing?.summary.priority ?? FeedbackPriority.binhThuong;
  final _images = <UploadSource>[];
  bool _busy = false;
  bool _tried = false;
  Map<String, String> _errors = const {};

  bool get _editing => widget.editing != null;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  bool _dirty() {
    final e = widget.editing;
    if (e == null) {
      return _title.text.trim().isNotEmpty ||
          _description.text.trim().isNotEmpty ||
          _images.isNotEmpty;
    }
    return _changes().isNotEmpty || _images.isNotEmpty;
  }

  /// Khoá đã đổi so với góp ý đang sửa.
  Map<String, dynamic> _changes() {
    final e = widget.editing!;
    final title = _title.text.trim();
    final description = _description.text.trim();
    final label = _screenLabel?.trim() ?? '';
    return {
      if (title != e.summary.title) 'title': title,
      if (description != (e.description ?? '')) 'description': description,
      if (label != (e.summary.screen?.label ?? ''))
        'screen': label.isEmpty
            ? null
            : {'label': label, 'url': ?e.summary.screen?.url},
      if (_priority != e.summary.priority) 'priority': _priority,
    };
  }

  Future<void> _editScreen() async {
    final v = await showOmniPrompt(
      context: context,
      title: 'Màn hình',
      confirmLabel: 'Xong',
      hintText: 'Ví dụ: Kho › Nhận hàng',
      initialValue: _screenLabel ?? '',
      maxLength: 200,
      optional: true,
      fieldKey: const ValueKey('feedback-screen-field'),
    );
    if (v != null && mounted) setState(() => _screenLabel = v.trim());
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
          screenLabel: _screenLabel,
          screenUrl: _screenUrl,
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
      final fields = e is ValidationException
          ? e.errors
          : const <String, List<String>>{};
      setState(() {
        _busy = false;
        _errors = {
          for (final k in const ['title', 'description', 'priority', 'screen'])
            if (fields[k] case final v? when v.isNotEmpty) k: v.first,
        };
      });
      if (_errors.isEmpty) showOmniToast(context, _message(e));
    }
  }

  static String _message(Object e) =>
      e is AppException ? e.message : 'Không gửi được. Thử lại sau.';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurfaceVariant;
    final titleError =
        _errors['title'] ??
        (_tried && _title.text.trim().isEmpty ? 'Nhập tiêu đề.' : null);
    return OmniSheetGuard(
      draftKind: 'feedback.create',
      isDirty: _dirty,
      keepDraft: false,
      listenable: Listenable.merge([_title, _description]),
      child: OmniSheetBody(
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
            children: [
              OmniGroupRow(
                key: const ValueKey('feedback-screen'),
                title: 'Màn hình',
                value: (_screenLabel ?? '').isEmpty ? 'Chọn' : _screenLabel,
                error: _errors['screen'],
                onTap: _busy ? null : _editScreen,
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
                                final box =
                                    tile.findRenderObject() as RenderBox?;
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
            footer: _editing ? null : 'Người gửi, ngày, phiên bản app tự ghi.',
            children: [
              Padding(
                padding: const EdgeInsets.all(OmniSpacing.md),
                child: Wrap(
                  spacing: OmniSpacing.sm,
                  runSpacing: OmniSpacing.sm,
                  children: [
                    for (final p in widget.priorities)
                      OmniChoicePill(
                        key: ValueKey('feedback-priority-${p.key}'),
                        label: p.label,
                        selected: _priority == p.key,
                        onTap: _busy
                            ? null
                            : () => setState(() => _priority = p.key),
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
        ],
      ),
    );
  }
}
