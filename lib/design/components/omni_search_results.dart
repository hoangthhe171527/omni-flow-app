part of 'omni_search.dart';

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.actions = const []});

  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Container(
      constraints: const BoxConstraints(minHeight: 40),
      padding: const EdgeInsets.fromLTRB(20, 8, 8, 2),
      alignment: Alignment.bottomLeft,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Semantics(
              header: true,
              label: title,
              excludeSemantics: true,
              child: Text(
                title.toUpperCase(),
                style: OmniType.overline.copyWith(
                  color: muted,
                  letterSpacing: 0.4,
                ),
              ),
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

class _HeaderAction extends StatelessWidget {
  const _HeaderAction({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                style: OmniType.body.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Dải ngang "Tìm gần đây": avatar 56 + tên 12/500 một dòng (ô 64, khe 12);
/// thẻ 156 cho đơn / lô. Chỉnh sửa: ✕ trên từng mục.
class _RecentStrip extends StatelessWidget {
  const _RecentStrip({
    required this.entries,
    required this.cards,
    required this.editing,
    required this.onOpen,
    required this.onRemove,
  });

  final List<RecentSearchEntry> entries;
  final bool cards;
  final bool editing;
  final ValueChanged<RecentSearchEntry> onOpen;
  final ValueChanged<RecentSearchEntry> onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: cards ? 72 : 88,
      child: ListView.separated(
        key: const ValueKey('omni-search-recents'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        itemCount: entries.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, i) {
          final e = entries[i];
          final Widget face = cards
              ? Container(
                  width: 156,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    borderRadius: BorderRadius.circular(OmniRadius.md),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        e.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: OmniType.bodyStrong.copyWith(
                          color: scheme.onSurface,
                        ),
                      ),
                      if ((e.subtitle ?? '').isNotEmpty)
                        Text(
                          e.subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: OmniType.caption.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                )
              : SizedBox(
                  width: 64,
                  child: Column(
                    children: [
                      OmniAvatar(
                        name: e.title,
                        imageUrl: e.avatarUrl,
                        size: 56,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        e.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: OmniType.micro.copyWith(color: scheme.onSurface),
                      ),
                    ],
                  ),
                );
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Semantics(
                button: true,
                label: e.title,
                child: GestureDetector(
                  key: ValueKey('omni-search-recent-${e.id}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: editing ? null : () => onOpen(e),
                  child: face,
                ),
              ),
              if (editing)
                Positioned(
                  top: -6,
                  right: cards ? -6 : 0,
                  child: Semantics(
                    button: true,
                    label: 'Bỏ ${e.title} khỏi gần đây',
                    excludeSemantics: true,
                    onTap: () => onRemove(e),
                    child: GestureDetector(
                      key: ValueKey('omni-search-recent-remove-${e.id}'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onRemove(e),
                      child: SizedBox.square(
                        dimension: 32,
                        child: Center(
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              color: scheme.onSurfaceVariant,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Theme.of(
                                  context,
                                ).scaffoldBackgroundColor,
                                width: 2,
                              ),
                            ),
                            child: Icon(
                              LucideIcons.x,
                              size: 12,
                              color: scheme.surface,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Nhóm lồng: các dòng là MỘT thẻ bo 16 cách mép 16, kẻ mảnh thụt qua avatar.
class _ResultCard<T> extends StatelessWidget {
  const _ResultCard({
    required this.items,
    required this.query,
    required this.onOpen,
  });

  final List<OmniSearchItem<T>> items;
  final String query;
  final ValueChanged<OmniSearchItem<T>> onOpen;

  @override
  Widget build(BuildContext context) {
    final divider = Divider(
      height: 1,
      thickness: 1,
      indent: 68,
      color: OmniColors.byBrightness(
        context,
        OmniColors.divider,
        OmniColors.darkBorder,
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) divider,
              _ResultRow<T>(
                item: items[i],
                query: query,
                onTap: () => onOpen(items[i]),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ResultRow<T> extends StatelessWidget {
  const _ResultRow({
    required this.item,
    required this.query,
    required this.onTap,
  });

  final OmniSearchItem<T> item;
  final String query;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final leading =
        item.leading ??
        (item.icon != null
            ? Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: OmniColors.byBrightness(
                    context,
                    OmniColors.muted,
                    OmniColors.darkMuted,
                  ),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  item.icon,
                  size: OmniIconSize.md,
                  color: scheme.onSurfaceVariant,
                ),
              )
            : OmniAvatar(name: item.title, imageUrl: item.avatarUrl, size: 40));
    final sub = item.subtitle;
    return InkWell(
      key: ValueKey('omni-search-row-${item.id}'),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              SizedBox.square(dimension: 40, child: leading),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    OmniHighlight(
                      item.title,
                      query: query,
                      wordStart: item.wordStart,
                      maxLines: 2,
                      style: OmniType.body.copyWith(color: scheme.onSurface),
                    ),
                    if (sub != null && sub.isNotEmpty)
                      OmniHighlight(
                        sub,
                        query: query,
                        style: OmniType.caption.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              if (item.trailing case final trail? when trail.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  trail,
                  style: OmniType.caption.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontFeatures: OmniType.tabular,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Chờ máy chủ: hai dòng khung xương.
class _ResultSkeleton extends StatelessWidget {
  const _ResultSkeleton();

  @override
  Widget build(BuildContext context) {
    Widget row() => const Padding(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          OmniSkeletonBox(width: 40, height: 40, radius: 20),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                OmniSkeletonBox(height: 14, width: 160),
                SizedBox(height: 6),
                OmniSkeletonBox(height: 12, width: 100),
              ],
            ),
          ),
        ],
      ),
    );
    return Padding(
      key: const ValueKey('omni-search-loading'),
      padding: const EdgeInsets.only(top: 8),
      child: Column(children: [row(), row()]),
    );
  }
}
