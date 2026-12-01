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
  });

  final ValueChanged<String> onChanged;
  final String hint;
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

    final input = TextField(
      key: widget.fieldKey,
      controller: _controller,
      autofocus: widget.autofocus,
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
      style: OmniType.search.copyWith(color: ink),
      textAlignVertical: TextAlignVertical.center,
      // Viên thuốc tự vẽ nền: ô nhập không viền / nền nào, kể cả viền focus
      // của theme (không quầng — câu chốt 2).
      decoration: InputDecoration(
        isCollapsed: true,
        isDense: true,
        // Theme có contentPadding riêng: đặt 0 để khe kính lúp → chữ đúng 8.
        contentPadding: EdgeInsets.zero,
        filled: false,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
        hintText: widget.hint,
        hintStyle: OmniType.searchHint.copyWith(color: muted),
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
              children: [
                const SizedBox(width: 12),
                Icon(LucideIcons.search, color: muted, size: OmniIconSize.md),
                const SizedBox(width: 8),
                Expanded(child: input),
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
  });

  final String hint;
  final ValueChanged<String> onChanged;
  final Key? fieldKey;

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

  @override
  Size get preferredSize => const Size.fromHeight(44);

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

/// Bọc CẢ màn gốc (Scaffold có [OmniTopBar] với ô tìm). Chạm ô là vào chế độ
/// tìm kiểu Messenger; danh sách gốc giữ nguyên trong cây nên "Huỷ" trả về
/// đúng chỗ cuộn.
///
/// - [local]: lọc tại chỗ mỗi phím trên dữ liệu đã tải, trả nhóm kết quả.
/// - [remote]: tuỳ chọn; gọi sau 300 ms ngừng gõ, từ 2 ký tự; gõ tiếp thì bỏ
///   lượt cũ. Kết quả trùng [OmniSearchItem.id] với [local] bị bỏ.
/// - Không có cả hai: màn tự lọc danh sách của mình (qua `onChanged` của ô),
///   lớp tìm chỉ hiện khi chưa gõ (Tìm gần đây + Gợi ý); mở một mục từ danh
///   sách đã lọc thì gọi [remember] để nó vào "Tìm gần đây".
/// - [suggestions]: gợi ý theo màn khi chưa gõ (≤ 5).
/// - [browse]: nhóm duyệt khi chưa gõ, hiện đủ dòng ("Đang hoạt động" /
///   "Không hoạt động" của Nhắn tin — Messenger: chạm ô tìm = danh bạ). Có
///   nhóm nào không rỗng thì thay [suggestions].
/// - [onOpen]: mở một mục (kết quả, gợi ý, gần đây) — theo [OmniSearchItem.id].
class OmniSearchScreen<T> extends StatefulWidget {
  const OmniSearchScreen({
    super.key,
    required this.id,
    required this.child,
    required this.onOpen,
    this.local,
    this.remote,
    this.suggestions,
    this.browse,
    this.recentCards = false,
    this.remoteDelay = const Duration(milliseconds: 300),
  });

  /// Khoá "Tìm gần đây" của màn (`search.recent.<công ty>.<người>.<id>`).
  final String id;
  final Widget child;
  final void Function(OmniSearchItem<T> item) onOpen;
  final List<OmniSearchGroup<T>> Function(String query)? local;
  final Future<List<OmniSearchGroup<T>>> Function(String query)? remote;
  final List<OmniSearchItem<T>> Function()? suggestions;
  final List<OmniSearchGroup<T>> Function()? browse;

  /// "Tìm gần đây" dạng thẻ 156 (đơn hàng, lô) thay avatar 56.
  final bool recentCards;
  final Duration remoteDelay;

  /// Ghi [item] vào "Tìm gần đây" của màn đang bọc [context] — dùng ở màn lọc
  /// tại chỗ khi người dùng mở một dòng lúc đang tìm. Không ở chế độ tìm thì
  /// thôi (chỉ lưu thứ mở TỪ kết quả tìm).
  static void remember(BuildContext context, OmniSearchItem<Object?> item) {
    final host = OmniSearchHost.maybeOf(context);
    if (host is _OmniSearchScreenState && host._active) {
      host._remember(item.entry);
    }
  }

  @override
  State<OmniSearchScreen<T>> createState() => _OmniSearchScreenState<T>();
}

class _OmniSearchScreenState<T> extends State<OmniSearchScreen<T>>
    implements OmniSearchHost {
  final _bar = ValueNotifier<Animation<double>?>(null);
  final Object _tapGroup = Object();
  double _restBottom = 0;
  double _slide = OmniSearchMotion.slide;

  bool _active = false;
  String _query = '';
  bool _editingRecents = false;
  final Set<String> _expanded = {};

  Timer? _remoteTimer;
  int _remoteToken = 0;
  bool _remoteLoading = false;
  List<OmniSearchGroup<T>> _remoteGroups = const [];

  RecentSearchStore? _store;
  RecentSearchStore? _fallback;

  @override
  Object get tapGroup => _tapGroup;

  @override
  ValueListenable<Animation<double>?> get bar => _bar;

  @override
  double get slide => _slide;

  @override
  bool get inPlace => widget.local == null && widget.remote == null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final store =
        RecentSearchScope.maybeOf(context) ??
        (_fallback ??= RecentSearchStore.memory());
    if (store != _store) {
      _store?.removeListener(_onStore);
      _store = store..addListener(_onStore);
    }
    _slide = OmniMotion.enabled(context) ? OmniSearchMotion.slide : 0;
  }

  @override
  void dispose() {
    _remoteTimer?.cancel();
    _store?.removeListener(_onStore);
    _fallback?.dispose();
    _bar.dispose();
    super.dispose();
  }

  void _onStore() {
    if (mounted) setState(() {});
  }

  @override
  void bindBar(Animation<double>? animation, {required double restBottom}) {
    _restBottom = restBottom;
    if (_bar.value != animation) {
      // Gắn trong lúc thanh trên đang dựng: báo sau khung hình.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _bar.value = animation;
      });
    }
  }

  @override
  void searchActive(bool active) {
    if (!mounted || active == _active) return;
    setState(() {
      _active = active;
      if (!active) {
        _editingRecents = false;
        _expanded.clear();
      }
    });
  }

  @override
  void searchQuery(String query) {
    if (!mounted || query == _query) return;
    setState(() {
      _query = query;
      _expanded.clear();
    });
    _scheduleRemote(query);
  }

  void _scheduleRemote(String query) {
    _remoteTimer?.cancel();
    final remote = widget.remote;
    final token = ++_remoteToken;
    if (remote == null || omniFoldQuery(query).length < 2) {
      if (_remoteLoading || _remoteGroups.isNotEmpty) {
        setState(() {
          _remoteLoading = false;
          _remoteGroups = const [];
        });
      }
      return;
    }
    setState(() => _remoteLoading = true);
    _remoteTimer = Timer(widget.remoteDelay, () async {
      List<OmniSearchGroup<T>> groups;
      try {
        groups = await remote(query);
      } on Object {
        groups = const []; // Lỗi máy chủ: vẫn còn kết quả tại chỗ.
      }
      if (!mounted || token != _remoteToken) return;
      setState(() {
        _remoteLoading = false;
        _remoteGroups = groups;
      });
    });
  }

  void _remember(RecentSearchEntry entry) {
    unawaited(_store?.add(widget.id, entry));
  }

  void _open(OmniSearchItem<T> item) {
    HapticFeedback.selectionClick();
    _remember(item.entry);
    widget.onOpen(item);
  }

  List<OmniSearchGroup<T>> _groups() {
    final local = widget.local?.call(_query) ?? const [];
    if (_remoteGroups.isEmpty) {
      return [
        for (final g in local)
          if (g.items.isNotEmpty) g,
      ];
    }
    final seen = {
      for (final g in local)
        for (final i in g.items) i.id,
    };
    return [
      for (final g in local)
        if (g.items.isNotEmpty) g,
      for (final g in _remoteGroups)
        if (g.items.where((i) => !seen.contains(i.id)).toList() case final items
            when items.isNotEmpty)
          OmniSearchGroup<T>(g.title, items),
    ];
  }

  bool get _typing => omniFoldQuery(_query).isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final scoped = _OmniSearchHostScope(host: this, child: widget.child);
    return Stack(
      children: [
        scoped,
        ValueListenableBuilder<Animation<double>?>(
          valueListenable: _bar,
          builder: (context, animation, _) {
            if (animation == null) return const SizedBox.shrink();
            return AnimatedBuilder(
              animation: animation,
              builder: (context, _) => _layer(context, animation.value),
            );
          },
        ),
      ],
    );
  }

  Widget _layer(BuildContext context, double t) {
    if (t == 0 && !_active) return const SizedBox.shrink();
    final recents = _store?.list(widget.id) ?? const <RecentSearchEntry>[];
    final browse = [
      for (final g in widget.browse?.call() ?? <OmniSearchGroup<T>>[])
        if (g.items.isNotEmpty) g,
    ];
    final suggestions = browse.isNotEmpty
        ? <OmniSearchItem<T>>[]
        : (widget.suggestions?.call() ?? const []).take(5).toList();
    final showLayer = inPlace
        ? !_typing &&
              (recents.isNotEmpty ||
                  suggestions.isNotEmpty ||
                  browse.isNotEmpty)
        : true;
    if (!showLayer) return const SizedBox.shrink();

    final top = _restBottom - _slide * OmniSearchMotion.strip.transform(t) + 8;
    final veil = OmniSearchMotion.veil.transform(t);
    final reveal = OmniSearchMotion.layer.transform(t);
    final base = Theme.of(context).scaffoldBackgroundColor;

    final content = _typing
        ? _results(context)
        : _idle(context, recents, suggestions, browse);

    return Positioned(
      top: top,
      left: 0,
      right: 0,
      bottom: 0,
      child: TapRegion(
        groupId: _tapGroup,
        child: IgnorePointer(
          ignoring: !_active,
          // Lớp tìm nằm ngoài Scaffold: cần Material cho chữ / gợn chạm.
          child: Material(
            type: MaterialType.transparency,
            child: ColoredBox(
              key: const ValueKey('omni-search-layer'),
              color: base.withValues(alpha: veil),
              child: Opacity(
                opacity: reveal,
                child: Transform.translate(
                  offset: Offset(0, 8 * (1 - reveal)),
                  child: content,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  EdgeInsets _listPadding(BuildContext context) => EdgeInsets.only(
    top: 4,
    bottom: MediaQuery.viewInsetsOf(context).bottom + 24,
  );

  Widget _idle(
    BuildContext context,
    List<RecentSearchEntry> recents,
    List<OmniSearchItem<T>> suggestions, [
    List<OmniSearchGroup<T>> browse = const [],
  ]) {
    return ListView(
      key: const ValueKey('omni-search-idle'),
      padding: _listPadding(context),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        if (recents.isNotEmpty) ...[
          _SectionHeader(
            title: 'Tìm gần đây',
            actions: [
              if (_editingRecents)
                _HeaderAction(
                  key: const ValueKey('omni-search-recent-clear'),
                  label: 'Xoá hết',
                  onTap: () {
                    setState(() => _editingRecents = false);
                    unawaited(_store?.clear(widget.id));
                  },
                ),
              _HeaderAction(
                key: const ValueKey('omni-search-recent-edit'),
                label: _editingRecents ? 'Xong' : 'Chỉnh sửa',
                onTap: () => setState(() => _editingRecents = !_editingRecents),
              ),
            ],
          ),
          _RecentStrip(
            entries: recents,
            cards: widget.recentCards,
            editing: _editingRecents,
            onOpen: (e) => _open(
              OmniSearchItem<T>(
                id: e.id,
                title: e.title,
                subtitle: e.subtitle,
                avatarUrl: e.avatarUrl,
              ),
            ),
            onRemove: (e) => unawaited(_store?.remove(widget.id, e.id)),
          ),
        ],
        if (suggestions.isNotEmpty) ...[
          const _SectionHeader(title: 'Gợi ý'),
          _ResultCard<T>(items: suggestions, query: '', onOpen: _open),
        ],
        for (final g in browse) ...[
          _SectionHeader(title: g.title),
          _ResultCard<T>(items: g.items, query: '', onOpen: _open),
        ],
      ],
    );
  }

  Widget _results(BuildContext context) {
    final groups = _groups();
    final none = groups.isEmpty && !_remoteLoading;
    return ListView(
      key: const ValueKey('omni-search-results'),
      padding: _listPadding(context),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        for (final (i, g) in groups.indexed) ...[
          _SectionHeader(
            title: g.title,
            actions: [
              if (i > 0 && g.items.length > 3 && !_expanded.contains(g.title))
                _HeaderAction(
                  key: ValueKey('omni-search-more-${g.title}'),
                  label: 'Xem tất cả',
                  onTap: () => setState(() => _expanded.add(g.title)),
                ),
            ],
          ),
          _ResultCard<T>(
            items: i == 0 || _expanded.contains(g.title)
                ? g.items
                : g.items.take(3).toList(),
            query: _query,
            onOpen: _open,
          ),
        ],
        if (_remoteLoading) const _ResultSkeleton(),
        if (none)
          Padding(
            key: const ValueKey('omni-search-none'),
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
            child: Text(
              'Không thấy kết quả cho “${_query.trim()}”.',
              textAlign: TextAlign.center,
              style: OmniType.body.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}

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
