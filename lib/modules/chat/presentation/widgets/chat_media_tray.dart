part of 'chat_composer.dart';

/// Viên tệp đang chờ gửi: icon + tên 1 dòng + ✕ (chạm cả viên để bỏ).
class InputChipLike extends StatelessWidget {
  const InputChipLike({
    super.key,
    required this.label,
    required this.icon,
    required this.onRemove,
  });

  final String label;
  final IconData icon;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: 'Bỏ tệp $label',
      excludeSemantics: true,
      child: Material(
        color: scheme.surfaceContainerHighest,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onRemove,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: OmniIconSize.sm,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: OmniType.caption.copyWith(color: scheme.onSurface),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(LucideIcons.x, size: 14, color: scheme.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Khay ảnh chờ gửi (duyệt 02/12/2026, `nhieu-anh.html` mục 2): ô 64 bo 10
/// cuộn ngang, ✕ góc (vùng chạm 44), giữ một ô để kéo đổi thứ tự, ô "+" thêm
/// ảnh, đếm "x/10".
class ChatMediaTray extends StatelessWidget {
  const ChatMediaTray({
    super.key,
    required this.images,
    required this.total,
    required this.onRemove,
    required this.onReorder,
    this.onAdd,
  });

  final List<ChatLocalFile> images;

  /// Số tệp cả tin (ảnh + tệp khác) — đếm theo giới hạn mỗi tin.
  final int total;
  final ValueChanged<ChatLocalFile> onRemove;
  final void Function(int from, int to) onReorder;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      key: const Key('chat-tray'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 80,
          child: ReorderableListView.builder(
            scrollDirection: Axis.horizontal,
            buildDefaultDragHandles: false,
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 0),
            itemCount: images.length,
            onReorderItem: onReorder,
            proxyDecorator: (child, _, animation) => AnimatedBuilder(
              animation: animation,
              child: child,
              builder: (context, child) {
                final t = Curves.easeOut.transform(animation.value);
                return Transform.rotate(
                  angle: -0.05 * t,
                  child: Transform.scale(
                    scale: 1 + .06 * t,
                    child: Material(color: Colors.transparent, child: child),
                  ),
                );
              },
            ),
            itemBuilder: (context, i) => ReorderableDelayedDragStartListener(
              key: ObjectKey(images[i]),
              index: i,
              child: _TrayTile(
                file: images[i],
                index: i,
                onRemove: () => onRemove(images[i]),
              ),
            ),
            footer: onAdd == null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Semantics(
                      button: true,
                      label: 'Thêm ảnh',
                      excludeSemantics: true,
                      child: InkWell(
                        key: const Key('chat-tray-add'),
                        onTap: onAdd,
                        borderRadius: BorderRadius.circular(10),
                        child: SizedBox(
                          width: 64,
                          child: OmniDashedBox(
                            height: 64,
                            radius: 10,
                            strokeWidth: 1,
                            color: scheme.onSurfaceVariant,
                            fill: Colors.transparent,
                            child: Center(
                              child: Icon(
                                LucideIcons.plus,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  images.length > 1 ? 'Giữ ảnh để đổi thứ tự' : '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: OmniType.caption.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              Text(
                '$total/$kChatMaxAttachments',
                key: const Key('chat-tray-count'),
                style: OmniType.caption.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w600,
                  fontFeatures: OmniType.tabular,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TrayTile extends StatelessWidget {
  const _TrayTile({
    required this.file,
    required this.index,
    required this.onRemove,
  });

  final ChatLocalFile file;
  final int index;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 72,
      height: 76,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 10,
            width: 64,
            height: 64,
            child: Semantics(
              image: true,
              label: 'Ảnh ${index + 1}: ${file.name}',
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.file(
                  File(file.path),
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => ColoredBox(
                    color: scheme.surfaceContainerHighest,
                    child: Icon(
                      LucideIcons.image,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ),
          // ✕ nhìn 24 ở góc, vùng chạm 44.
          Positioned(
            left: 28,
            top: 0,
            width: 44,
            height: 44,
            child: Semantics(
              button: true,
              label: 'Bỏ ảnh ${index + 1}',
              excludeSemantics: true,
              child: GestureDetector(
                key: ValueKey('chat-tray-remove-$index'),
                behavior: HitTestBehavior.opaque,
                onTap: onRemove,
                child: Padding(
                  padding: const EdgeInsets.only(left: 18, top: 4),
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: const Color(0xB3000000),
                        shape: BoxShape.circle,
                        border: Border.all(color: scheme.surface, width: 2),
                      ),
                      child: const Icon(
                        LucideIcons.x,
                        size: 12,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
