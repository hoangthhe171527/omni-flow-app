import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../platform/omni_motion_scope.dart';
import '../tokens/tokens.dart';

/// Một viên trong [OmniPillFilter]. [count] > 0 thì hiện huy hiệu số đỏ nhạt —
/// chỉ dùng cho mục "cần xử lý" (Chưa đọc), không đếm cho mọi viên.
class OmniPillFilterItem {
  const OmniPillFilterItem(this.label, {this.count, this.key});

  final String label;
  final int? count;
  final Key? key;
}

/// Bộ lọc dạng VIÊN THUỐC tách rời (duyệt 02/12/2026, `bo-loc-mobile.html`
/// mục 02 "Phương án đã chọn"): viên cao 34 trong vùng chạm 44, bo tròn hẳn,
/// cách nhau 8, đệm ngang 14. Chưa chọn = nền xám nhạt chữ mực; đang chọn =
/// nền mực chữ màu nền, đậm 600 (tối: nền trắng chữ đen).
///
/// Đặt ngay dưới ô tìm, trong thanh trên ([OmniTopBar.filters]) để dính cùng
/// thanh khi cuộn. Chữ lớn: viên co theo chữ, hàng cuộn ngang khi tràn — không
/// cắt chữ.
class OmniPillFilter extends StatelessWidget implements PreferredSizeWidget {
  const OmniPillFilter({
    super.key,
    required this.items,
    required this.index,
    required this.onChanged,
    this.semanticsLabel = 'Lọc',
  });

  final List<OmniPillFilterItem> items;
  final int index;
  final ValueChanged<int> onChanged;
  final String semanticsLabel;

  static const double height = 44;

  @override
  Size get preferredSize => const Size.fromHeight(height);

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: semanticsLabel,
      child: SizedBox(
        height: height,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                OmniPill(
                  key: items[i].key,
                  label: items[i].label,
                  count: items[i].count,
                  selected: i == index,
                  onTap: () {
                    if (i == index) return;
                    onChanged(i);
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Một viên thuốc của [OmniPillFilter].
class OmniPill extends StatelessWidget {
  const OmniPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
  });

  final String label;
  final bool selected;
  final int? count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final background = selected
        ? scheme.onSurface
        : scheme.surfaceContainerHighest;
    final foreground = selected
        ? theme.scaffoldBackgroundColor
        : scheme.onSurface;
    final n = count ?? 0;

    return Semantics(
      button: true,
      selected: selected,
      label: n > 0 ? '$label, $n' : label,
      excludeSemantics: true,
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        customBorder: const StadiumBorder(),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Center(
            widthFactor: 1,
            child: AnimatedContainer(
              duration: OmniMotion.of(context).fast,
              constraints: const BoxConstraints(minHeight: 34),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              decoration: BoxDecoration(
                color: background,
                borderRadius: OmniRadius.pillAll,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    style: OmniType.chip.copyWith(
                      color: foreground,
                      height: 1.2,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                  if (n > 0) ...[
                    const SizedBox(width: 6),
                    OmniPillCount(count: n, onInk: selected),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Huy hiệu số trong viên: nền đỏ nhạt chữ đỏ; trên viên đang chọn (nền mực)
/// thì nền đỏ chữ trắng.
class OmniPillCount extends StatelessWidget {
  const OmniPillCount({super.key, required this.count, this.onInk = false});

  final int count;
  final bool onInk;

  @override
  Widget build(BuildContext context) {
    final bg = onInk
        ? OmniColors.attentionOf(context)
        : OmniColors.dangerSoftOf(context);
    final fg = onInk ? Colors.white : OmniColors.dangerTextOf(context);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final side = 18 * scale.clamp(1.0, 1.4);
    return Container(
      key: const Key('omni-pill-count'),
      constraints: BoxConstraints(minWidth: side, minHeight: side),
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(side / 2),
      ),
      // Không `alignment` trên Container: nó sẽ giãn kín chiều cao viên.
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          count > 99 ? '99+' : '$count',
          style: OmniType.chip.copyWith(
            fontSize: 12,
            height: 1.2,
            fontWeight: FontWeight.w600,
            color: fg,
            fontFeatures: OmniType.tabular,
          ),
        ),
      ),
    );
  }
}

/// Trống vì đang lọc bằng viên (vd "Không có tin chưa đọc"): icon tròn xám,
/// một câu, nút chữ "Xem tất cả" gỡ lọc. Không đoạn giải thích.
class OmniPillFilterEmpty extends StatelessWidget {
  const OmniPillFilterEmpty({
    super.key,
    required this.icon,
    required this.title,
    required this.onShowAll,
    this.actionLabel = 'Xem tất cả',
  });

  final IconData icon;
  final String title;
  final VoidCallback onShowAll;
  final String actionLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 96, 32, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 28, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: OmniType.section.copyWith(
              fontSize: 17,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          TextButton(
            key: const Key('omni-pill-show-all'),
            onPressed: onShowAll,
            style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
            child: Text(actionLabel),
          ),
        ],
      ),
    );
  }
}
