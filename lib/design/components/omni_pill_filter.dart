import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../platform/omni_motion_scope.dart';
import '../tokens/tokens.dart';
import 'omni_pills.dart';
import 'omni_row_actions.dart';

/// Một viên trong [OmniPillFilter]. [count] > 0 thì hiện huy hiệu số đỏ nhạt —
/// chỉ dùng cho mục "cần xử lý" (Chưa đọc), không đếm cho mọi viên. [tally]
/// là số thường (xám, không huy hiệu) cho mục chỉ để biết, vd "Còn bán 24".
class OmniPillFilterItem {
  const OmniPillFilterItem(
    this.label, {
    this.count,
    this.tally,
    this.key,
    this.leading,
    this.dim = false,
  });

  /// Viên không còn mục khớp khi đang tìm / lọc (giữ chỗ, chữ phụ).
  final bool dim;

  final String label;

  /// Đầu viên (icon khoá 14, avatar 24) — đứng trước nhãn, cùng màu chữ.
  final Widget? leading;
  final int? count;
  final int? tally;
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
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
    this.leading,
    this.trailing,
    this.position,
  });

  /// Vị trí trang đang xem (0, 1.4, 2…) — thường là `PageController.page`.
  /// Có thì viên đang chọn là MỘT viên trượt theo ngón tay giữa hai chip, co
  /// giãn theo bề rộng chip (artifact Đàn cơ duyệt 14/12/2026); chữ đổi màu
  /// khi qua nửa đường. Giảm chuyển động: trang tự nhảy nên viên cũng nhảy.
  final ValueListenable<double>? position;

  final List<OmniPillFilterItem> items;
  final int index;
  final ValueChanged<int> onChanged;
  final String semanticsLabel;

  /// Đệm hai đầu hàng cuộn. Đặt trong danh sách đã có lề 16 → [EdgeInsets.zero].
  final EdgeInsetsGeometry padding;

  /// Viên đứng đầu hàng, trước các viên chọn một — thường là
  /// [OmniFilterLeadPill] "Lọc · N" mở sheet lọc nhiều chiều (duyệt 04/12/2026).
  final Widget? leading;

  /// Thao tác của cả màn ghim cuối hàng, ngoài vùng cuộn (header sạch, duyệt
  /// 09/12/2026): icon trơn 44 hoặc nút chữ ("Đọc hết").
  final Widget? trailing;

  static const double height = 44;

  @override
  Size get preferredSize => const Size.fromHeight(height);

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: semanticsLabel,
      child: SizedBox(
        width: double.infinity,
        height: height,
        // Hàng luôn bắt đầu từ trái, kể cả khi nằm trong vùng căn giữa (đáy
        // thanh trên).
        child: _withTrailing(
          context,
          (pad) => position != null
              ? _SlidingPills(
                  items: items,
                  position: position!,
                  onChanged: onChanged,
                  padding: pad,
                )
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: pad,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (leading case final lead?) ...[
                        lead,
                        const SizedBox(width: 6),
                        const OmniFilterDivider(),
                        const SizedBox(width: 8),
                      ],
                      for (var i = 0; i < items.length; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        OmniPill(
                          key: items[i].key,
                          label: items[i].label,
                          count: items[i].count,
                          tally: items[i].tally,
                          leading: items[i].leading,
                          dim: items[i].dim,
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
      ),
    );
  }

  /// Không có [trailing]: hàng cuộn như cũ. Có: hàng cuộn giãn, [trailing]
  /// đứng cuối, lề phải dồn cho nó.
  Widget _withTrailing(
    BuildContext context,
    Widget Function(EdgeInsetsGeometry pad) scroller,
  ) {
    final end = trailing;
    if (end == null) return scroller(padding);
    final pad = padding.resolve(Directionality.of(context));
    return Padding(
      padding: EdgeInsets.only(right: pad.right),
      // Mép phải mờ dần: viên cuối bị nút che trông như "còn cuộn tiếp",
      // không như chữ bị cắt.
      child: OmniRowActions.trail(
        ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (r) => LinearGradient(
            colors: const [Colors.black, Colors.black, Colors.transparent],
            stops: [0, r.width <= 32 ? 0 : 1 - 32 / r.width, 1],
          ).createShader(r),
          child: scroller(EdgeInsets.only(left: pad.left)),
        ),
        [end],
      ),
    );
  }
}

/// Hàng viên có viên chọn trượt ([OmniPillFilter.position]): ba lớp cùng bố
/// cục — nền xám từng viên, viên chọn trượt, chữ.
class _SlidingPills extends StatefulWidget {
  const _SlidingPills({
    required this.items,
    required this.position,
    required this.onChanged,
    required this.padding,
  });

  final List<OmniPillFilterItem> items;
  final ValueListenable<double> position;
  final ValueChanged<int> onChanged;
  final EdgeInsetsGeometry padding;

  @override
  State<_SlidingPills> createState() => _SlidingPillsState();
}

class _SlidingPillsState extends State<_SlidingPills> {
  final _stack = GlobalKey();
  late List<GlobalKey> _keys = _make();

  List<GlobalKey> _make() => [for (final _ in widget.items) GlobalKey()];

  @override
  void didUpdateWidget(_SlidingPills old) {
    super.didUpdateWidget(old);
    if (old.items.length != widget.items.length) _keys = _make();
  }

  Rect? _rectOf(int i) {
    final box = _keys[i].currentContext?.findRenderObject() as RenderBox?;
    final stack = _stack.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || stack == null || !box.hasSize || !stack.hasSize) {
      return null;
    }
    final o = box.localToGlobal(Offset.zero, ancestor: stack);
    // Viên trong vùng chạm 44: cao 34 giữa dọc; chữ lớn thì viên = cả chip.
    final h = box.size.height > 44 ? box.size.height : 34.0;
    return Rect.fromLTWH(
      o.dx,
      o.dy + (box.size.height - h) / 2,
      box.size.width,
      h,
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final n = items.length;
    return ValueListenableBuilder<double>(
      valueListenable: widget.position,
      builder: (context, raw, _) {
        final x = n == 0 ? 0.0 : raw.clamp(0.0, (n - 1).toDouble());
        final cur = x.round();
        Widget row(_PillLayer layer) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < n; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              OmniPill._layer(
                key: layer == _PillLayer.text ? _keys[i] : null,
                label: items[i].label,
                count: items[i].count,
                tally: items[i].tally,
                leading: items[i].leading,
                dim: items[i].dim,
                selected: i == cur,
                layer: layer,
                onTap: () {
                  if (i != cur) widget.onChanged(i);
                },
              ),
            ],
          ],
        );
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: widget.padding,
          child: Stack(
            key: _stack,
            children: [
              IgnorePointer(
                child: ExcludeSemantics(child: row(_PillLayer.fill)),
              ),
              // Viên chọn đo khung chip LÚC VẼ (sau layout): số đếm hiện ra
              // sau hay phông tải xong làm chip rộng ra thì viên vẫn ôm đủ.
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    key: const Key('pill-filter-thumb'),
                    painter: _ThumbPainter(
                      x: x,
                      count: n,
                      rectOf: _rectOf,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
              ),
              row(_PillLayer.text),
            ],
          ),
        );
      },
    );
  }
}

/// Viên chọn của hàng viên trượt: nội suy giữa khung hai chip kề nhau.
class _ThumbPainter extends CustomPainter {
  _ThumbPainter({
    required this.x,
    required this.count,
    required this.rectOf,
    required this.color,
  });

  final double x;
  final int count;
  final Rect? Function(int) rectOf;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (count == 0) return;
    final a = x.floor().clamp(0, count - 1), b = (a + 1).clamp(0, count - 1);
    final ra = rectOf(a), rb = rectOf(b);
    if (ra == null || rb == null) return;
    final pill = Rect.lerp(ra, rb, x - a)!;
    canvas.drawRRect(
      RRect.fromRectAndRadius(pill, Radius.circular(pill.height / 2)),
      Paint()..color = color,
    );
  }

  // Khung chip có thể đổi mà tham số không đổi (số đếm, phông): luôn vẽ lại.
  @override
  bool shouldRepaint(_ThumbPainter old) => true;
}

/// Lớp vẽ của [OmniPill] trong hàng viên trượt.
enum _PillLayer {
  /// Viên đủ (mặc định).
  full,

  /// Chỉ nền xám (chữ trong suốt, giữ cỡ).
  fill,

  /// Chỉ chữ (nền trong suốt) — nằm trên viên trượt.
  text,
}

/// Một viên thuốc của [OmniPillFilter].
class OmniPill extends StatelessWidget {
  const OmniPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
    this.tally,
    this.leading,
    this.dim = false,
  }) : _layer = _PillLayer.full;

  const OmniPill._layer({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    required _PillLayer layer,
    this.count,
    this.tally,
    this.leading,
    this.dim = false,
  }) : _layer = layer;

  final _PillLayer _layer;

  /// Không còn mục khớp (đang tìm / lọc): chữ phụ khi không được chọn.
  final bool dim;

  final String label;
  final bool selected;

  /// Đầu viên (icon, avatar nhỏ) trước nhãn.
  final Widget? leading;
  final int? count;

  /// Số thường (xám / mờ trên viên chọn), không phải huy hiệu.
  final int? tally;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final layer = _layer;
    final background = switch (layer) {
      _PillLayer.text => Colors.transparent,
      _PillLayer.fill => scheme.surfaceContainerHighest,
      _PillLayer.full =>
        selected ? scheme.onSurface : scheme.surfaceContainerHighest,
    };
    final foreground = layer == _PillLayer.fill
        ? Colors.transparent
        : selected
        ? theme.scaffoldBackgroundColor
        : dim
        ? scheme.onSurfaceVariant
        : scheme.onSurface;
    final n = count ?? 0;
    final t = tally;

    return Semantics(
      button: true,
      selected: selected,
      label: n > 0
          ? '$label, $n'
          : t != null
          ? '$label, $t'
          : label,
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
                  if (leading case final lead?) ...[
                    IconTheme.merge(
                      data: IconThemeData(size: 14, color: foreground),
                      child: lead,
                    ),
                    const SizedBox(width: 6),
                  ],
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
                    // Lớp nền của hàng viên trượt chỉ giữ chỗ, không vẽ.
                    Opacity(
                      opacity: layer == _PillLayer.fill ? 0 : 1,
                      child: OmniPillCount(count: n, onInk: selected),
                    ),
                  ] else if (t != null) ...[
                    const SizedBox(width: 5),
                    Text(
                      '$t',
                      style: OmniType.chip.copyWith(
                        fontSize: 12,
                        height: 1.2,
                        fontWeight: FontWeight.w600,
                        fontFeatures: OmniType.tabular,
                        color: foreground.withValues(alpha: .62),
                      ),
                    ),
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

/// Nút đầu hàng mở sheet lọc nhiều chiều.
///
/// Mặc định ([iconOnly]) là nút icon ≡ 40 × 34 trong vùng chạm 44 (Lọc gọn,
/// duyệt 09/12/2026): mặt lọc phụ (người làm, loại, nguồn, kho) nằm trong sheet,
/// đang lọc ([count] > 0) thì nút có chấm. [label] còn là nhãn đọc màn hình và
/// chú giải. `iconOnly: false` giữ viên "Lọc · N" (duyệt 04/12/2026) cho chỗ
/// nhãn là giá trị đang chọn (vd tên kho).
class OmniFilterLeadPill extends StatelessWidget {
  const OmniFilterLeadPill({
    super.key,
    required this.count,
    required this.onTap,
    this.label = 'Lọc',
    this.iconOnly = true,
  });

  final int count;
  final VoidCallback onTap;
  final String label;
  final bool iconOnly;

  @override
  Widget build(BuildContext context) {
    if (iconOnly) return _icon(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final active = count > 0;
    final dark = theme.brightness == Brightness.dark;
    final bg = active
        ? (dark ? OmniColors.darkInfoSoft : OmniColors.infoSoft)
        : scheme.surfaceContainerHighest;
    final fg = active
        ? (dark ? OmniColors.darkInfoText : OmniColors.infoText)
        : scheme.onSurface;
    final text = active ? '$label · $count' : label;
    return Semantics(
      button: true,
      label: active ? '$label, đang lọc $count' : label,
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
            child: Container(
              constraints: const BoxConstraints(minHeight: 34),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: OmniRadius.pillAll,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(LucideIcons.slidersHorizontal, size: 16, color: fg),
                  const SizedBox(width: 5),
                  Text(
                    text,
                    maxLines: 1,
                    softWrap: false,
                    style: OmniType.chip.copyWith(
                      color: fg,
                      height: 1.2,
                      fontWeight: FontWeight.w600,
                      fontFeatures: OmniType.tabular,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

extension on OmniFilterLeadPill {
  Widget _icon(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = count > 0;
    return Semantics(
      button: true,
      label: active ? '$label, đang lọc $count' : label,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          customBorder: const StadiumBorder(),
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 40,
                    height: 34,
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest,
                      borderRadius: OmniRadius.pillAll,
                    ),
                    child: Icon(
                      LucideIcons.slidersHorizontal,
                      size: OmniIconSize.sm,
                      color: scheme.onSurface,
                    ),
                  ),
                  if (active)
                    const Positioned(
                      top: -2,
                      right: -2,
                      child: OmniUnreadDot(
                        key: Key('omni-filter-dot'),
                        excludeSemantics: true,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Viên chọn kiểu xem "▦ Bảng ⌄" (Lọc gọn, duyệt 09/12/2026): thay phân đoạn
/// Bảng · Lịch · Tổng quan chiếm cả một hàng — ít khi đổi nên gọn vào menu.
/// Viên viền mảnh cao 34 trong vùng chạm 44; [onTap] nhận khung của viên để
/// neo [showOmniAnchoredMenu].
class OmniMenuChip extends StatelessWidget {
  const OmniMenuChip({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.semanticsLabel,
  });

  final String label;
  final IconData? icon;
  final ValueChanged<Rect> onTap;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: semanticsLabel ?? label,
      excludeSemantics: true,
      child: Builder(
        builder: (anchor) => InkWell(
          customBorder: const StadiumBorder(),
          onTap: () {
            final box = anchor.findRenderObject() as RenderBox?;
            if (box == null || !box.hasSize) return;
            HapticFeedback.selectionClick();
            onTap(box.localToGlobal(Offset.zero) & box.size);
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Center(
              widthFactor: 1,
              child: Container(
                constraints: const BoxConstraints(minHeight: 34),
                padding: const EdgeInsets.fromLTRB(12, 4, 10, 4),
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: OmniRadius.pillAll,
                  border: Border.all(
                    color: scheme.outlineVariant.withValues(alpha: .8),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon case final i?) ...[
                      Icon(i, size: OmniIconSize.sm, color: scheme.onSurface),
                      const SizedBox(width: 6),
                    ],
                    // Tên dài (người, kho) co lại và xuống tối đa 2 dòng
                    // thay vì tràn ra ngoài chip.
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: OmniType.chip.copyWith(
                          color: scheme.onSurface,
                          height: 1.2,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      LucideIcons.chevronDown,
                      size: 14,
                      color: scheme.onSurfaceVariant,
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

/// Vạch dọc 1 × 22 ngăn nút Lọc với chip trạng thái (Lọc gọn 09/12/2026).
class OmniFilterDivider extends StatelessWidget {
  const OmniFilterDivider({super.key});

  @override
  Widget build(BuildContext context) => Container(
    width: 1,
    height: 22,
    color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: .7),
  );
}

/// Một giá trị đang lọc: viên mực có ✕ (chạm để gỡ).
typedef OmniActiveFilter = ({String label, VoidCallback onRemove, Key? key});

/// Hàng viên "đang lọc" dưới hàng viên chọn (duyệt 04/12/2026): mỗi giá trị
/// của sheet Lọc thành một viên mực có ✕. Rỗng → không chiếm chỗ.
class OmniActiveFilterRow extends StatelessWidget {
  const OmniActiveFilterRow({
    super.key,
    required this.filters,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
  });

  final List<OmniActiveFilter> filters;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    if (filters.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final bg = theme.colorScheme.onSurface;
    final fg = theme.scaffoldBackgroundColor;
    return SizedBox(
      height: OmniPillFilter.height,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: padding,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < filters.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Semantics(
                button: true,
                label: 'Bỏ lọc ${filters[i].label}',
                excludeSemantics: true,
                child: InkWell(
                  key: filters[i].key,
                  onTap: filters[i].onRemove,
                  customBorder: const StadiumBorder(),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Center(
                      widthFactor: 1,
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 34),
                        padding: const EdgeInsets.fromLTRB(14, 4, 10, 4),
                        decoration: BoxDecoration(
                          color: bg,
                          borderRadius: OmniRadius.pillAll,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              filters[i].label,
                              maxLines: 1,
                              softWrap: false,
                              style: OmniType.chip.copyWith(
                                color: fg,
                                height: 1.2,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              LucideIcons.x,
                              size: 14,
                              color: fg.withValues(alpha: .7),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
