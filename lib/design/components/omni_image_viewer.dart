import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/utils/save_image_to_gallery.dart';
import '../platform/omni_motion_scope.dart';
import '../theme/omni_theme.dart';
import '../tokens/tokens.dart';
import 'omni_feedback.dart';
import 'omni_glass.dart';
import 'omni_top_bar.dart';

/// Một ảnh trong khung xem: URL, tên (tên tệp khi lưu), dòng phụ (thuộc việc nào, ai, lúc nào).
class OmniViewerImage {
  const OmniViewerImage({
    required this.url,
    this.name,
    this.caption,
    this.title,
    this.thumbUrl,
  });
  final String url;

  /// Tên tệp (dùng khi lưu). Hiện ở đáy khi không có [title].
  final String? name;
  final String? caption;

  /// Dòng đậm ở đáy thay cho tên tệp (vd người gửi).
  final String? title;

  /// Ảnh nhỏ cho dải chọn dưới đáy; trống thì dùng [url].
  final String? thumbUrl;
}

/// Mở khung xem ảnh toàn màn ngay trên màn đang đứng (rà soát 23/11/2026): vuốt ngang đổi
/// ảnh, chụm hai ngón phóng to, Lưu ảnh vào thư viện máy. Đóng là về đúng chỗ cũ — không
/// mở trình duyệt. Dựng từ khung xem ảnh của Hộp thư (`message_images.dart`).
///
/// [actionLabel] (vd "Đi tới tin nhắn"): nút rộng ở đáy cạnh Lưu; chạm thì
/// trình xem đóng và trả về ảnh đang xem (Future), chỗ gọi tự làm tiếp.
Future<OmniViewerImage?> openOmniImageViewer(
  BuildContext context, {
  required List<OmniViewerImage> images,
  int initialIndex = 0,
  String? actionLabel,
  IconData? actionIcon,
}) {
  final usable = images.where((i) => i.url.isNotEmpty).toList();
  if (usable.isEmpty) return Future.value();
  final picked = initialIndex >= 0 && initialIndex < images.length
      ? images[initialIndex]
      : null;
  final start = picked == null
      ? 0
      : usable.indexOf(picked).clamp(0, usable.length - 1);
  return Navigator.of(context).push(
    PageRouteBuilder<OmniViewerImage>(
      opaque: true,
      barrierColor: Colors.black,
      transitionDuration: OmniDuration.base,
      reverseTransitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (_, animation, _) => FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: OmniImageViewer(
          images: usable,
          initialIndex: start,
          actionLabel: actionLabel,
          actionIcon: actionIcon,
        ),
      ),
    ),
  );
}

class OmniImageViewer extends StatefulWidget {
  const OmniImageViewer({
    super.key,
    required this.images,
    this.initialIndex = 0,
    this.actionLabel,
    this.actionIcon,
  });

  final List<OmniViewerImage> images;
  final int initialIndex;

  /// Nút rộng ở đáy (cạnh Lưu): đóng trình xem, trả ảnh đang xem.
  final String? actionLabel;
  final IconData? actionIcon;

  @override
  State<OmniImageViewer> createState() => _OmniImageViewerState();
}

class _OmniImageViewerState extends State<OmniImageViewer> {
  late final PageController _controller;
  late int _index;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex;
    _controller = PageController(initialPage: widget.initialIndex);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _jump(int i) {
    if (i == _index) return;
    if (OmniMotion.enabled(context)) {
      _controller.animateToPage(
        i,
        duration: OmniDuration.base,
        curve: Curves.easeOutCubic,
      );
    } else {
      _controller.jumpToPage(i);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final image = widget.images[_index];
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await saveNetworkImageToGallery(image.url, name: image.name);
      showOmniToast(null, 'Đã lưu ảnh vào thư viện', messenger: messenger);
    } on SaveImageException catch (e) {
      showOmniToast(null, e.message, messenger: messenger);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Trình xem là màn TỐI cố định (nền đen): mọi nút trên thanh trên / dưới
  /// dùng theme Tối — ✕, bộ đếm, Lưu, "Đi tới tin nhắn" luôn chữ trắng trên
  /// kính tối, kể cả khi app đang ở chế độ Sáng.
  @override
  Widget build(BuildContext context) => Theme(
    data: OmniTheme.dark(Theme.of(context).platform),
    child: Builder(builder: _body),
  );

  Widget _body(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final image = widget.images[_index];
    final count = widget.images.length;
    final caption = [
      if ((image.title ?? '').isNotEmpty)
        image.title!
      else if ((image.name ?? '').isNotEmpty)
        image.name!,
      if ((image.caption ?? '').isNotEmpty) image.caption!,
    ];

    return Scaffold(
      key: const ValueKey('omni-image-viewer'),
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          PageView.builder(
            controller: _controller,
            itemCount: count,
            onPageChanged: (i) => setState(() => _index = i),
            itemBuilder: (context, i) => Center(
              child: InteractiveViewer(
                // PageView giữ thao tác vuốt một ngón để đổi ảnh nhẹ như Messenger/Zalo;
                // chụm hai ngón vẫn phóng to được.
                panEnabled: false,
                minScale: 1,
                maxScale: 4,
                child: SizedBox(
                  width: double.infinity,
                  height: MediaQuery.sizeOf(context).height,
                  child: CachedNetworkImage(
                    imageUrl: widget.images[i].url,
                    fit: BoxFit.contain,
                    placeholder: (_, _) => const Center(
                      child: SizedBox.square(
                        dimension: 28,
                        child: CircularProgressIndicator(strokeWidth: 2.4),
                      ),
                    ),
                    errorWidget: (_, _, _) => Center(
                      child: Text(
                        'Không tải được ảnh này',
                        style: OmniType.body.copyWith(color: Colors.white70),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Thanh trên: Đóng · bộ đếm.
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: SizedBox(
                height: 44,
                child: Row(
                  children: [
                    OmniGlassCircle(
                      child: IconButton(
                        tooltip: 'Đóng',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(
                          width: 44,
                          height: 44,
                        ),
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(
                          LucideIcons.x,
                          size: OmniIconSize.md,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (count > 1)
                      OmniGlass(
                        blur: false,
                        radius: 22,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        child: Text(
                          '${_index + 1} / $count',
                          key: const Key('omni-image-viewer-count'),
                          style: OmniType.caption.copyWith(
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface,
                            fontFeatures: OmniType.tabular,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          // Đáy (vùng ngón cái): chú thích · Lưu ảnh.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (caption.isNotEmpty) ...[
                      Text(
                        caption.first,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: OmniType.body.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (caption.length > 1)
                        Text(
                          caption[1],
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: OmniType.caption.copyWith(
                            color: Colors.white70,
                          ),
                        ),
                      const SizedBox(height: 12),
                    ],
                    if (count > 1) ...[
                      _ThumbStrip(
                        images: widget.images,
                        index: _index,
                        onPick: _jump,
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (widget.actionLabel case final label?)
                      Row(
                        children: [
                          Expanded(
                            child: OmniGlass(
                              blur: false,
                              radius: 14,
                              child: TextButton.icon(
                                key: const Key('omni-image-viewer-action'),
                                onPressed: () =>
                                    Navigator.of(context).pop(image),
                                style: TextButton.styleFrom(
                                  minimumSize: const Size.fromHeight(50),
                                  foregroundColor: scheme.onSurface,
                                ),
                                icon: Icon(
                                  widget.actionIcon ??
                                      LucideIcons.messageSquare,
                                  size: 18,
                                ),
                                label: Text(label),
                              ),
                            ),
                          ),
                          const SizedBox(width: OmniSpacing.md),
                          OmniGlass(
                            blur: false,
                            radius: 14,
                            child: IconButton(
                              key: const Key('omni-image-viewer-save'),
                              tooltip: 'Lưu ảnh',
                              onPressed: _saving ? null : _save,
                              constraints: const BoxConstraints.tightFor(
                                width: 50,
                                height: 50,
                              ),
                              color: scheme.onSurface,
                              icon: _saving
                                  ? const SizedBox.square(
                                      dimension: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(LucideIcons.download, size: 20),
                            ),
                          ),
                        ],
                      )
                    else
                      Center(
                        child: OmniGlass(
                          blur: false,
                          radius: 22,
                          child: TextButton.icon(
                            onPressed: _saving ? null : _save,
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 44),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                              ),
                              foregroundColor: scheme.onSurface,
                            ),
                            icon: _saving
                                ? const SizedBox.square(
                                    dimension: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(LucideIcons.download, size: 18),
                            label: const Text('Lưu ảnh'),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Dải ảnh nhỏ 48 dưới đáy trình xem: ô đang xem rõ + viền trắng, ô khác mờ.
class _ThumbStrip extends StatelessWidget {
  const _ThumbStrip({
    required this.images,
    required this.index,
    required this.onPick,
  });

  final List<OmniViewerImage> images;
  final int index;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 52,
    child: Center(
      child: ListView.separated(
        key: const Key('omni-image-viewer-strip'),
        shrinkWrap: true,
        scrollDirection: Axis.horizontal,
        itemCount: images.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (context, i) {
          final on = i == index;
          final thumb = images[i].thumbUrl;
          return Semantics(
            button: true,
            selected: on,
            label: 'Ảnh ${i + 1}',
            child: GestureDetector(
              onTap: () => onPick(i),
              child: AnimatedOpacity(
                opacity: on ? 1 : .55,
                duration: OmniDuration.fast,
                child: Container(
                  width: 48,
                  height: 48,
                  margin: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    border: on
                        ? Border.all(color: Colors.white, width: 2)
                        : null,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: CachedNetworkImage(
                    imageUrl: (thumb ?? '').isNotEmpty ? thumb! : images[i].url,
                    fit: BoxFit.cover,
                    errorWidget: (_, _, _) =>
                        const ColoredBox(color: Color(0xFF2C2C2E)),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}
