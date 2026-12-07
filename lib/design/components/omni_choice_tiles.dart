import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../tokens/tokens.dart';

/// Một ô của [OmniChoiceTiles].
class OmniChoiceTile {
  const OmniChoiceTile(this.label, {this.icon, this.key});

  final String label;
  final IconData? icon;
  final Key? key;
}

/// Lưới nút chọn to (artifact Công việc `.mks`, duyệt 07/12/2026): ô cao 56,
/// bo 14, nền thẻ + bóng nhóm; ô đang chọn đặc mực (D12 "mực = chọn"). Dùng
/// cho lựa chọn thợ bấm bằng một tay ở xưởng (tình trạng cây, yêu cầu) thay
/// phân đoạn nhỏ 34. [columns] 2 = lưới 2×2, 1 = xếp dọc.
class OmniChoiceTiles extends StatelessWidget {
  const OmniChoiceTiles({
    super.key,
    required this.tiles,
    required this.selected,
    required this.onSelected,
    this.columns = 2,
  });

  final List<OmniChoiceTile> tiles;

  /// Ô đang chọn; null = chưa chọn ô nào.
  final int? selected;

  /// null = khoá cả lưới (đang gửi).
  final ValueChanged<int>? onSelected;
  final int columns;

  static const double height = 56;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < tiles.length; i += columns) {
      rows.add(
        Row(
          children: [
            for (var j = i; j < i + columns; j++) ...[
              if (j > i) const SizedBox(width: OmniSpacing.sm + 2),
              Expanded(
                child: j < tiles.length
                    ? _Tile(
                        tile: tiles[j],
                        on: selected == j,
                        onTap: onSelected == null ? null : () => onSelected!(j),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ],
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const SizedBox(height: OmniSpacing.sm + 2),
          rows[i],
        ],
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.tile, required this.on, this.onTap});

  final OmniChoiceTile tile;
  final bool on;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = on ? scheme.onSurface : scheme.surface;
    final fg = on ? scheme.surface : scheme.onSurface;
    const shape = BorderRadius.all(Radius.circular(14));
    return Semantics(
      button: true,
      selected: on,
      enabled: onTap != null,
      child: DecoratedBox(
        key: tile.key,
        decoration: BoxDecoration(
          borderRadius: shape,
          boxShadow: on ? const [] : OmniShadows.groupOf(context),
        ),
        child: Material(
          color: bg,
          borderRadius: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap == null
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    onTap!();
                  },
            child: SizedBox(
              height: OmniChoiceTiles.height,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: OmniSpacing.sm),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (tile.icon case final icon?) ...[
                      Icon(icon, size: OmniIconSize.md, color: fg),
                      const SizedBox(width: OmniSpacing.sm),
                    ],
                    Flexible(
                      child: Text(
                        tile.label,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.visible,
                        style: OmniType.bodyStrong.copyWith(color: fg),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
