import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/search/omni_fold.dart';
import '../../core/search/omni_highlight.dart';
import '../../core/search/recent_search_store.dart';
import '../platform/omni_motion_scope.dart';
import '../tokens/tokens.dart';
import 'omni_avatar.dart';
import 'omni_states.dart';

part 'omni_search_screen.dart';
part 'omni_search_results.dart';

// ---------------------------------------------------------------------------
// Thanh tìm chung kiểu Messenger (duyệt 01/12/2026, artifact `tim-kiem.html`).
//
// - [OmniSearchField]: viên thuốc 38, bo 999, nền `fill`, không viền / quầng;
//   kính lúp 18, chữ 16 thẳng; ✕ tròn 18 (vùng chạm 44); nút lọc tuỳ chọn.
// - [OmniSearchScreen]: bọc màn gốc. Chạm ô: tiêu đề lớn mờ + lên 10, ô trượt
//   lên 56, "Huỷ" hiện, danh sách mờ nhưng vẫn trong cây (giữ cuộn), lớp tìm
//   hiện: chưa gõ = Tìm gần đây + Gợi ý; gõ = kết quả theo nhóm.
// - Bỏ cả bộ "Biến hình" 26/11: gợi ý quay vòng, viền cầu vồng, quầng xanh,
//   thân màn lùi 94%.
// ---------------------------------------------------------------------------

/// Thông số chuyển động của chế độ tìm (mục "Thông số chuyển động").
abstract final class OmniSearchMotion {
  /// Cả nhịp vào = dur-slow (ô trượt lên); ra = 0,7×.
  static const Duration enter = OmniDuration.slow;
  static const Duration exit = Duration(milliseconds: 224);

  /// Ô trượt lên đúng bằng hàng tiêu đề lớn (48) + khe (8).
  static const double slide = 56;

  /// Bề ngang "Huỷ" + khe 12.
  static const double cancelWidth = 72;

  static double _t(int ms) => ms / enter.inMilliseconds;

  /// Tiêu đề lớn: mờ + lên 10 trong dur-base.
  static final Curve title = Interval(0, _t(200), curve: OmniCurves.standard);

  /// Ô trượt + "Huỷ" giãn: cả nhịp, ease-standard.
  static const Curve strip = OmniCurves.standard;

  /// Chữ "Huỷ" hiện trễ 80.
  static final Curve cancelText = Interval(_t(80), 1, curve: Curves.easeOut);

  /// Nền lớp tìm (danh sách mờ đi) trong dur-fast.
  static final Curve veil = Interval(0, _t(120), curve: Curves.easeOut);

  /// Nội dung lớp tìm: hiện + lên 8 trong 200, trễ 40.
  static final Curve layer = Interval(_t(40), _t(240), curve: Curves.easeOut);
}

/// Ô tìm chung. Lọc tại chỗ thì để [debounce] = 0 (gửi mỗi phím); gọi máy chủ
/// thì để ô tự chờ ngừng gõ.
class OmniSearchField extends StatefulWidget {
  const OmniSearchField({
    super.key,
    required this.onChanged,
    this.hint = 'Tìm kiếm',
    this.initialValue,
    this.debounce = const Duration(milliseconds: 350),
    this.trailing,
    this.filter,
    this.outlined = false,
    this.flat = false,
    this.dense = false,
    this.autofocus = false,
    this.onSubmitted,
    this.value,
    this.onCover = false,
    this.fieldKey,
    this.onOpen,
  });

  final ValueChanged<String> onChanged;
  final String hint;

  /// Có thì ô chỉ là LỐI VÀO màn tìm riêng: chạm mở màn đó, không gõ tại chỗ
  /// (vd Việc của tôi → Tìm cây đàn).
  final VoidCallback? onOpen;
  final String? initialValue;

  /// Chờ ngừng gõ bao lâu mới gửi. `Duration.zero` = gửi mỗi phím.
  final Duration debounce;

  /// Nút cuối ô khi ô TRỐNG (có chữ thì nhường chỗ cho ✕).
  final Widget? trailing;

  /// Nút lọc trong ô, luôn hiện ở mép phải ([OmniSearchFilterButton]).
  final Widget? filter;

  /// Kiểu biểu mẫu: nền mặt thẻ + viền mảnh (ranh giới nhập liệu rõ).
  final bool outlined;

  /// Giữ để nơi gọi cũ không phải sửa: mọi ô tìm giờ cùng một viên thuốc.
  final bool flat;

  /// Giữ để nơi gọi cũ không phải sửa (xem [flat]).
  final bool dense;

  final bool autofocus;
  final ValueChanged<String>? onSubmitted;

  /// Giá trị từ nơi giữ trạng thái (provider bộ lọc). Có thì ô là ô "có điều
  /// khiển": khi [value] đổi thành thứ khác chữ ô vừa gửi đi (bộ lọc bị đặt
  /// lại, quyền đổi) thì ô theo [value] và huỷ lượt gõ đang chờ.
  final String? value;

  /// Ô nằm trên ảnh bìa (đầu Bảng kế hoạch): viên trắng mờ, chữ trắng.
  final bool onCover;

  /// Key gắn lên chính ô nhập (bài kiểm `enterText`).
  final Key? fieldKey;

  @override
  State<OmniSearchField> createState() => _OmniSearchFieldState();
}

class _OmniSearchFieldState extends State<OmniSearchField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.value ?? widget.initialValue,
  );
  Timer? _timer;

  /// Chữ ô đã gửi lên gần nhất (chế độ có điều khiển). Gán trong [initState]
  /// — đọc lần đầu rơi vào [didUpdateWidget] lúc `widget` đã là widget MỚI.
  late String _sent;

  @override
  void initState() {
    super.initState();
    _sent = (widget.value ?? widget.initialValue ?? '').trim();
    _controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(OmniSearchField old) {
    super.didUpdateWidget(old);
    final v = widget.value;
    if (v != null && v != old.value && v != _sent) {
      _timer?.cancel();
      _sent = v;
      if (_controller.text != v) _controller.text = v;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  bool _hadText = false;

  /// Ô đổi chữ từ nơi khác (nút "Huỷ" của thanh trên): vẽ lại ✕.
  void _onControllerChanged() {
    final has = _controller.text.isNotEmpty;
    if (has != _hadText && mounted) setState(() => _hadText = has);
  }

  void _emit(String value) {
    _sent = value;
    widget.onChanged(value);
  }

  void _onChanged(String value) {
    _timer?.cancel();
    if (widget.debounce == Duration.zero) {
      _emit(value.trim());
      return;
    }
    _timer = Timer(widget.debounce, () {
      if (mounted) _emit(value.trim());
    });
  }

  void _clear() {
    _timer?.cancel();
    _controller.clear();
    _emit('');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hc = MediaQuery.highContrastOf(context);
    final onCover = widget.onCover;
    final ink = onCover ? Colors.white : scheme.onSurface;
    final muted = onCover
        ? Colors.white.withValues(alpha: .82)
        : scheme.onSurfaceVariant;
    final fill = onCover
        ? (hc ? OmniCovers.glass : Colors.white.withValues(alpha: .20))
        : widget.outlined
        ? scheme.surface
        : OmniColors.byBrightness(
            context,
            OmniColors.muted,
            OmniColors.darkMuted,
          );
    final edge = onCover
        ? Colors.white.withValues(alpha: .36)
        : widget.outlined || hc
        ? scheme.outline
        : null;
    final hasText = _controller.text.isNotEmpty;

    final textStyle = (widget.dense ? OmniType.bodySm : OmniType.search)
        .copyWith(
          color: ink,
          height: 1.2,
          leadingDistribution: TextLeadingDistribution.even,
        );
    final hintStyle = (widget.dense ? OmniType.bodySm : OmniType.searchHint)
        .copyWith(
          color: muted,
          height: 1.2,
          leadingDistribution: TextLeadingDistribution.even,
        );
    final iconSize = widget.dense ? OmniIconSize.sm : OmniIconSize.md;

    final input = TextField(
      key: widget.fieldKey,
      controller: _controller,
      autofocus: widget.autofocus,
      readOnly: widget.onOpen != null,
      showCursor: widget.onOpen == null,
      enableInteractiveSelection: widget.onOpen == null,
      onTap: widget.onOpen,
      onChanged: _onChanged,
      onSubmitted: widget.onSubmitted == null
          ? null
          : (value) {
              _timer?.cancel();
              _sent = value.trim();
              widget.onSubmitted!(value.trim());
            },
      textInputAction: TextInputAction.search,
      cursorColor: onCover ? Colors.white : null,
      style: textStyle,
      strutStyle: StrutStyle.fromTextStyle(
        textStyle,
        forceStrutHeight: true,
        leadingDistribution: TextLeadingDistribution.even,
      ),
      textAlignVertical: TextAlignVertical.center,
      // Viên thuốc tự vẽ nền: ô nhập không viền / nền nào, kể cả viền focus
      // của theme (không quầng — câu chốt 2).
      decoration: InputDecoration(
        isCollapsed: true,
        isDense: true,
        // Bù baseline hơi thấp của Be Vietnam Pro để chữ nằm đúng tâm dọc
        // ngang với icon kính lúp và icon lọc.
        contentPadding: const EdgeInsets.only(bottom: 2),
        filled: false,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
        hintText: widget.hint,
        hintStyle: hintStyle,
        hintMaxLines: 1,
      ),
    );

    final clear = Semantics(
      button: true,
      label: 'Xoá tìm kiếm',
      excludeSemantics: true,
      onTap: _clear,
      child: Tooltip(
        message: 'Xoá tìm kiếm',
        excludeFromSemantics: true,
        child: GestureDetector(
          key: const ValueKey('omni-search-clear'),
          behavior: HitTestBehavior.opaque,
          onTap: _clear,
          child: SizedBox.square(
            dimension: 44,
            child: Center(
              child: Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: muted.withValues(alpha: onCover ? .5 : .55),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  LucideIcons.x,
                  size: 12,
                  color: onCover ? Colors.black : fill,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final end = <Widget>[
      if (hasText) clear else if (widget.trailing != null) widget.trailing!,
      if (widget.filter != null) widget.filter!,
    ];

    return SizedBox(
      height: 44,
      child: Stack(
        children: [
          // Viên 38 nằm giữa hàng 44 (vùng chạm của ✕ / nút lọc là 44).
          Positioned.fill(
            top: 3,
            bottom: 3,
            child: DecoratedBox(
              key: const ValueKey('omni-search-pill'),
              decoration: BoxDecoration(
                color: fill,
                borderRadius: OmniRadius.pillAll,
                border: edge == null ? null : Border.all(color: edge),
              ),
            ),
          ),
          Positioned.fill(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const SizedBox(width: 12),
                Icon(LucideIcons.search, color: muted, size: iconSize),
                const SizedBox(width: 8),
                Expanded(
                  child: Align(alignment: Alignment.centerLeft, child: input),
                ),
                if (end.isEmpty) const SizedBox(width: 12) else ...end,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Nút lọc trong ô tìm (duyệt 26/11/2026, rà soát mục 6): chưa lọc = icon
/// sliders XÁM; đang lọc = viên đặc `onSurface` chữ `surface` kèm số bộ lọc
/// đang bật. Vùng chạm tối thiểu 44.
class OmniSearchFilterButton extends StatelessWidget {
  const OmniSearchFilterButton({
    super.key,
    required this.onPressed,
    this.activeFilters,
    this.semanticsLabel,
    this.open,
    this.countKey,
  });

  final VoidCallback? onPressed;

  /// Số bộ lọc đang bật; null hoặc 0 = chưa lọc.
  final int? activeFilters;

  /// Nhãn trình đọc màn hình; null = "Lọc" / "Lọc · đang bật N".
  final String? semanticsLabel;

  /// Bảng lọc đang mở (trình đọc màn hình đọc "đã mở rộng"); null = không báo.
  final bool? open;

  /// Key cho viên đếm (bài kiểm tìm theo key).
  final Key? countKey;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final n = activeFilters ?? 0;
    final label = semanticsLabel ?? (n > 0 ? 'Lọc · đang bật $n' : 'Lọc');
    final Widget face = n > 0
        ? Container(
            key: countKey,
            height: 26,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: scheme.onSurface,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  LucideIcons.slidersHorizontal,
                  size: 14,
                  color: scheme.surface,
                ),
                const SizedBox(width: 4),
                Text(
                  '$n',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                    color: scheme.surface,
                    fontFeatures: OmniType.tabular,
                  ),
                ),
              ],
            ),
          )
        : Icon(
            LucideIcons.slidersHorizontal,
            size: OmniIconSize.md,
            color: open == true ? scheme.onSurface : scheme.onSurfaceVariant,
          );

    return Semantics(
      button: true,
      label: label,
      expanded: open,
      excludeSemantics: true,
      onTap: onPressed,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: 44,
            minHeight: 44,
            maxHeight: 44,
          ),
          child: Material(
            color: Colors.transparent,
            child: InkResponse(
              onTap: onPressed,
              radius: 22,
              containedInkWell: true,
              highlightShape: BoxShape.circle,
              child: Center(widthFactor: 1, child: face),
            ),
          ),
        ),
      ),
    );
  }
}

/// Ô tìm cao 44 làm `bottom` của [OmniAppBar] / [OmniTopBar]. Giữ tên cũ: bên
/// trong là [OmniSearchField] mới nên ~40 chỗ dùng không phải sửa.
class OmniSearchBottom extends StatelessWidget implements PreferredSizeWidget {
  const OmniSearchBottom({
    super.key,
    required this.hint,
    required this.onChanged,
    this.fieldKey,
    this.initialValue,
    this.debounce = const Duration(milliseconds: 350),
    this.autofocus = false,
    this.onSubmitted,
    this.trailing,
    this.onFilter,
    this.activeFilters,
    this.filterKey,
    this.onOpen,
  });

  final String hint;
  final ValueChanged<String> onChanged;
  final Key? fieldKey;

  /// Ô chỉ là lối vào màn tìm riêng ([OmniSearchField.onOpen]).
  final VoidCallback? onOpen;

  /// Nút cuối ô (thay nút lọc).
  final Widget? trailing;

  /// Có thì trong ô có nút lọc [OmniSearchFilterButton] (khi không truyền
  /// [trailing]).
  final VoidCallback? onFilter;

  /// Số bộ lọc đang bật — nút lọc thành viên đặc có số.
  final int? activeFilters;

  /// Key của nút lọc.
  final Key? filterKey;
  final String? initialValue;
  final Duration debounce;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;

  static const double height = 44;

  @override
  Size get preferredSize => const Size.fromHeight(height);

  @override
  Widget build(BuildContext context) {
    final end =
        trailing ??
        (onFilter == null
            ? null
            : OmniSearchFilterButton(
                key: filterKey,
                onPressed: onFilter,
                activeFilters: activeFilters,
              ));
    return OmniSearchField(
      key: fieldKey,
      hint: hint,
      initialValue: initialValue,
      debounce: debounce,
      autofocus: autofocus,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      filter: end,
      onOpen: onOpen,
    );
  }
}

// ---------------------------------------------------------------------------
// Màn tìm
// ---------------------------------------------------------------------------

/// Một dòng kết quả. [id] là thứ màn dùng để mở lại mục (cả từ "Tìm gần đây",
/// lúc đó [value] là null).
@immutable
class OmniSearchItem<T> {
  const OmniSearchItem({
    required this.id,
    required this.title,
    this.subtitle,
    this.trailing,
    this.avatarUrl,
    this.icon,
    this.leading,
    this.value,
    this.wordStart = false,
  });

  final String id;
  final String title;
  final String? subtitle;

  /// Chữ phụ cuối dòng (giờ, số tiền — số đủ, không rút gọn).
  final String? trailing;
  final String? avatarUrl;

  /// Có thì ô đầu dòng là icon (đơn, lô) thay avatar chữ cái.
  final IconData? icon;

  /// Ô đầu dòng tuỳ biến (avatar nhóm…); thắng [icon] / avatar.
  final Widget? leading;
  final T? value;

  /// Tô phần khớp ở đầu từ (tên người) — cùng luật màn đã dùng để lọc.
  final bool wordStart;

  RecentSearchEntry get entry => RecentSearchEntry(
    id: id,
    title: title,
    subtitle: subtitle,
    avatarUrl: avatarUrl,
  );
}

/// Một nhóm kết quả theo loại ("Người", "Nhóm", "Đơn"…). Nhóm đầu hiện đủ;
/// các nhóm sau ≤ 3 dòng + "Xem tất cả".
@immutable
class OmniSearchGroup<T> {
  const OmniSearchGroup(this.title, this.items);

  final String title;
  final List<OmniSearchItem<T>> items;
}

/// Phần chung (không kiểu) của [OmniSearchScreen] mà [OmniTopBar] và thân màn
/// cần: thanh trên báo vào / ra chế độ tìm và chữ đang gõ; thân màn đọc độ
/// trượt để đi cùng ô khi màn lọc tại chỗ.
abstract class OmniSearchHost {
  /// Nhóm vùng chạm: chạm vào lớp tìm không tính là "chạm ra ngoài ô".
  Object get tapGroup;

  /// Thanh trên gắn nhịp chuyển động và vị trí mép dưới ô (lúc nghỉ).
  void bindBar(Animation<double>? animation, {required double restBottom});

  /// Có trượt ô lên không (giảm chuyển động = không).
  double get slide;

  void searchActive(bool active);
  void searchQuery(String query);

  /// Màn tự lọc tại chỗ (không có `local`): thân màn đi lên cùng ô.
  bool get inPlace;

  ValueListenable<Animation<double>?> get bar;

  static OmniSearchHost? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_OmniSearchHostScope>()?.host;
}

class _OmniSearchHostScope extends InheritedWidget {
  const _OmniSearchHostScope({required this.host, required super.child});

  final OmniSearchHost host;

  @override
  bool updateShouldNotify(_OmniSearchHostScope oldWidget) =>
      host != oldWidget.host;
}

/// Thân màn đi lên cùng ô tìm khi màn lọc tại chỗ ([OmniSearchHost.inPlace]):
/// danh sách đã lọc nằm ngay dưới ô ở đỉnh. Chỉ transform. [OmniTopBarOverlap]
/// bọc sẵn widget này cho mọi thân chạy dưới thanh trên.
class OmniSearchShift extends StatelessWidget {
  const OmniSearchShift({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final host = OmniSearchHost.maybeOf(context);
    if (host == null || !host.inPlace) return child;
    return ValueListenableBuilder<Animation<double>?>(
      valueListenable: host.bar,
      child: child,
      builder: (context, animation, child) {
        if (animation == null) return child!;
        return AnimatedBuilder(
          animation: animation,
          child: child,
          builder: (context, child) {
            final dy =
                host.slide * OmniSearchMotion.strip.transform(animation.value);
            return dy == 0
                ? child!
                : Transform.translate(offset: Offset(0, -dy), child: child);
          },
        );
      },
    );
  }
}
