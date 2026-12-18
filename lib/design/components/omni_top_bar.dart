import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/nav/search_mode.dart';
import '../platform/omni_motion_scope.dart';
import '../platform/omni_performance.dart';
import '../platform/omni_platform.dart';
import '../tokens/tokens.dart';
import 'brand_anchor.dart';
import 'omni_app_bar.dart';
import 'omni_brand.dart';
import 'omni_search.dart';
import 'omni_pills.dart';

/// Chỗ cắm cho phần của [OmniTopBar] thuộc về `modules/`: số thông báo chưa đọc
/// và nơi nút chuông dẫn tới. Cùng lý do với [OmniAccountSlot] — `design/` chỉ
/// được phụ thuộc `core/`, nên app cắm nội dung vào một lần ở gốc.
class OmniTopBarSlot extends InheritedWidget {
  const OmniTopBarSlot({
    super.key,
    required this.unreadOf,
    required this.onBell,
    required super.child,
  });

  /// Số thông báo chưa đọc; được gọi trong `build` nên có thể `ref.watch`.
  final int Function(WidgetRef ref) unreadOf;

  /// Mở menu thông báo nhanh, neo vào hình chữ nhật của nút chuông.
  final void Function(BuildContext context, Rect anchor) onBell;

  static OmniTopBarSlot? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<OmniTopBarSlot>();

  @override
  bool updateShouldNotify(OmniTopBarSlot oldWidget) =>
      unreadOf != oldWidget.unreadOf || onBell != oldWidget.onBell;
}

/// Chỗ cắm phần ĐẦU thanh của màn gốc, thay cho logo Viomni. Khung ứng dụng
/// cắm nút ô lưới + tên ứng dụng + tên màn quanh các tab; màn Chọn ứng dụng
/// cắm tên công ty. Không cắm thì logo như cũ. Màn con (có nút quay lại) không
/// đọc chỗ cắm này.
class OmniTopBarLeading extends InheritedWidget {
  const OmniTopBarLeading({
    super.key,
    required this.builder,
    required super.child,
  });

  /// [title]: tên màn ([OmniTopBar.semanticsTitle]).
  final Widget Function(BuildContext context, String? title) builder;

  static OmniTopBarLeading? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<OmniTopBarLeading>();

  @override
  bool updateShouldNotify(OmniTopBarLeading oldWidget) =>
      builder != oldWidget.builder;
}

/// Đánh dấu nút của màn đang đứng cạnh ô tìm hoặc hàng điều khiển đầu màn
/// (header gọn, duyệt 09/12/2026) — [OmniMoreIcon] bên dưới thành ⋮.
class OmniBesideSearch extends InheritedWidget {
  const OmniBesideSearch({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<OmniBesideSearch>() != null;

  @override
  bool updateShouldNotify(OmniBesideSearch oldWidget) => false;
}

/// Biểu tượng "Thêm thao tác" của màn: ⋮ khi đứng cạnh ô tìm / hàng điều
/// khiển ([OmniBesideSearch] hoặc [vertical]), ⋯ ở thanh trên và màn con.
class OmniMoreIcon extends StatelessWidget {
  const OmniMoreIcon({super.key, this.size, this.color, this.vertical});

  final double? size;
  final Color? color;

  /// Ép kiểu; null = theo chỗ đứng.
  final bool? vertical;

  @override
  Widget build(BuildContext context) => Icon(
    (vertical ?? OmniBesideSearch.of(context))
        ? LucideIcons.ellipsisVertical
        : LucideIcons.ellipsis,
    size: size ?? OmniIconSize.md,
    color: color,
  );
}

/// Thanh trên kiểu "nút kính rời" (`viomni-apple-uiux.html`, duyệt 07/11):
/// tiêu đề lớn của màn bên trái, các nút là viên kính tròn 44 rời nhau (thêm
/// của màn → chuông → tài khoản), ô tìm của màn ([bottom]) đặt trên một viên
/// kính bên dưới.
///
/// Chạm ô tìm (thanh tìm chung kiểu Messenger, duyệt 01/12/2026): "Huỷ" hiện
/// bên phải, thanh tab trượt ẩn ([searchModeProvider]). Màn bọc
/// [OmniSearchScreen] thì thêm: tiêu đề lớn mờ + lên 10, ô trượt lên đỉnh, lớp
/// tìm hiện. "Huỷ" xoá chữ (qua đúng `onChanged` của ô, nên bộ lọc của màn
/// cũng về trống), hạ bàn phím rồi thoát.
class OmniTopBar extends StatefulWidget implements PreferredSizeWidget {
  const OmniTopBar({
    super.key,
    this.bottom,
    this.tabs,
    this.filters,
    this.semanticsTitle,
    this.allowBack = false,
    this.onBack,
    this.actions = const [],
    this.searchBottom = true,
    this.showBell = true,
    this.showAccount = true,
    this.backIcon,
    this.subtitle,
  });

  /// Dòng phụ dưới tiêu đề màn con (12 xám). Màn gốc bỏ qua.
  final String? subtitle;

  /// Ô tìm, bộ lọc, nút riêng của màn. Cần biết chiều cao để Scaffold chừa chỗ.
  final PreferredSizeWidget? bottom;

  /// Thẻ của màn có thẻ ([OmniPageTabs]) dưới ô tìm, dính cùng thanh; đang
  /// tìm trên màn có lớp tìm thì mờ đi cùng tiêu đề.
  final PreferredSizeWidget? tabs;

  /// Hàng lọc dạng viên ([OmniPillFilter]) ngay dưới ô tìm, dính cùng thanh
  /// khi cuộn. Tràn sát mép màn (tự đệm 16 bên trong) để cuộn ngang khi chữ
  /// lớn. Đang tìm trên màn có lớp tìm thì mờ đi cùng tiêu đề.
  final PreferredSizeWidget? filters;

  /// Tên màn — hiện thành tiêu đề lớn và là `header` cho trình đọc màn hình.
  final String? semanticsTitle;

  /// Hiện nút kính quay lại khi màn này được đẩy lên stack.
  final bool allowBack;

  /// [bottom] là ô tìm (bọc viên kính, chạm vào là chế độ tìm). False khi
  /// [bottom] tự là một viên kính khác, vd bộ chọn nhóm việc.
  final bool searchBottom;

  /// False trên chính trang Thông báo: chuông ở đó chỉ mở lại trang đang xem.
  final bool showBell;

  /// False cho màn cố ý không muốn nút tài khoản.
  final bool showAccount;

  /// Biểu tượng nút quay lại của màn con; null = mũi tên theo nền tảng. Form
  /// tạo/sửa mở toàn màn dùng ✕ (đóng, không lưu).
  final IconData? backIcon;

  /// Màn con (chi tiết, sửa): có thì thanh đổi sang kiểu màn con — nút kính
  /// quay lại, tiêu đề nhỏ ở giữa, nút riêng bên phải, không chuông/avatar.
  /// Màn tự quyết quay về đâu khi không còn gì để pop.
  final VoidCallback? onBack;

  /// Nút riêng của màn (vd "Sửa menu"), mỗi nút thành một viên kính tròn đứng
  /// trước chuông. Truyền [OmniTopBarAction].
  final List<Widget> actions;

  static const double _rowHeight = 48;
  static const double _topPad = 4;
  static const double _bottomPad = 8;

  @override
  Size get preferredSize => Size.fromHeight(
    _topPad +
        _rowHeight +
        _bottomPad +
        (bottom == null ? 0 : bottom!.preferredSize.height + _bottomPad) +
        (tabs == null ? 0 : tabs!.preferredSize.height + _bottomPad) +
        (filters?.preferredSize.height ?? 0),
  );

  @override
  State<OmniTopBar> createState() => _OmniTopBarState();
}

/// Không phải ConsumerStatefulWidget: OmniAppBar dựng thanh này ở mọi màn,
/// kể cả bài kiểm một màn lẻ không có ProviderScope. Riverpod chỉ được chạm
/// khi thật sự cần — số chuông (chỉ khi app đã cắm [OmniTopBarSlot]) và cờ
/// chế độ tìm (chỉ khi ô tìm có focus).
class _OmniTopBarState extends State<OmniTopBar>
    with SingleTickerProviderStateMixin {
  final _barKey = GlobalKey(debugLabel: 'OmniTopBar');
  StateController<bool>? _mode;
  EditableTextState? _field;
  bool _hasQuery = false;

  /// Đang ở chế độ tìm: vào khi ô có focus; ra khi bấm "Huỷ", nút quay lại,
  /// hoặc chạm ra ngoài lúc ô còn trống. Hạ bàn phím (kéo kết quả, mở một
  /// mục) KHÔNG thoát — quay lại vẫn còn chữ và kết quả.
  bool _active = false;

  /// Nhịp vào / ra của chế độ tìm (0 → 1), xem [OmniSearchMotion].
  late final AnimationController _search = AnimationController(
    vsync: this,
    duration: OmniSearchMotion.enter,
    reverseDuration: OmniSearchMotion.exit,
  );

  /// Màn bọc [OmniSearchScreen] (nếu có): nhận vào / ra, chữ đang gõ.
  OmniSearchHost? _host;

  /// Nội dung đã cuộn vào dưới thanh → thanh hiện nền kính phẳng (chuẩn iOS,
  /// gói Viomni: "thanh trên khi đã cuộn"). Đầu trang: trong suốt.
  ScrollNotificationObserverState? _scrollObserver;
  bool _scrolledUnder = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final observer = ScrollNotificationObserver.maybeOf(context);
    if (observer != _scrollObserver) {
      _scrollObserver?.removeListener(_onScroll);
      _scrollObserver = observer?..addListener(_onScroll);
    }
    final host = widget.searchBottom && widget.bottom != null
        ? OmniSearchHost.maybeOf(context)
        : null;
    if (host != _host) {
      _host?.bindBar(null, restBottom: 0);
      _host = host;
    }
    // Giảm chuyển động: không trượt, chỉ mờ trong dur-base.
    final motion = OmniMotion.enabled(context);
    _search
      ..duration = motion ? OmniSearchMotion.enter : OmniDuration.base
      ..reverseDuration = motion ? OmniSearchMotion.exit : OmniDuration.base;
  }

  void _onScroll(ScrollNotification n) {
    // Chỉ danh sách dọc của thân màn (độ sâu 0, hoặc 1 khi nằm trong một
    // PageView ngang); dải chip / thẻ cuộn ngang không làm đổi thanh.
    if (n is! ScrollUpdateNotification ||
        n.depth > 1 ||
        n.metrics.axis != Axis.vertical) {
      return;
    }
    final under = n.metrics.extentBefore > 0;
    if (under != _scrolledUnder && mounted) {
      setState(() => _scrolledUnder = under);
    }
  }

  StateController<bool>? _searchMode() {
    if (_mode != null) return _mode;
    try {
      return _mode = ProviderScope.containerOf(
        context,
        listen: false,
      ).read(searchModeProvider.notifier);
    } on StateError {
      return null; // Không có ProviderScope (bài kiểm một màn lẻ).
    }
  }

  @override
  void dispose() {
    _scrollObserver?.removeListener(_onScroll);
    _detach();
    final host = _host;
    host?.bindBar(null, restBottom: 0);
    if (_active) {
      // Rời màn khi đang tìm: trả thanh tab về (sau khung hình, không sửa
      // provider giữa lúc cây đang tháo).
      final mode = _mode;
      Future.microtask(() {
        // Cả ProviderScope có thể đã bị gỡ cùng lúc (đăng xuất, đóng app).
        if (mode != null && mode.mounted) mode.state = false;
        host?.searchActive(false);
      });
    }
    _search.dispose();
    super.dispose();
  }

  void _detach() {
    _field?.widget.controller.removeListener(_onText);
    _field = null;
  }

  void _attach() {
    final field = FocusManager.instance.primaryFocus?.context
        ?.findAncestorStateOfType<EditableTextState>();
    if (field == null || field == _field) return;
    _detach();
    _field = field..widget.controller.addListener(_onText);
    _onText();
  }

  void _onText() {
    final text = _field?.textEditingValue.text ?? '';
    _host?.searchQuery(text);
    final has = text.isNotEmpty;
    if (has != _hasQuery && mounted) setState(() => _hasQuery = has);
  }

  void _onFocus(bool focused) {
    if (!focused) return; // Hạ bàn phím không thoát chế độ tìm.
    _attach();
    if (_active) return;
    setState(() => _active = true);
    _search.forward();
    _searchMode()?.state = true;
    _host?.searchActive(true);
  }

  /// "Huỷ": xoá chữ (như người dùng tự xoá — đi qua `onChanged` của ô nên bộ
  /// lọc của màn cũng về trống), hạ bàn phím, về danh sách đúng chỗ cuộn.
  void _cancel() {
    final field = _field;
    if (field != null && field.textEditingValue.text.isNotEmpty) {
      field.userUpdateTextEditingValue(
        TextEditingValue.empty,
        SelectionChangedCause.keyboard,
      );
    }
    FocusManager.instance.primaryFocus?.unfocus();
    _detach();
    _host?.searchQuery('');
    if (!_active) return;
    setState(() {
      _active = false;
      _hasQuery = false;
    });
    _search.reverse();
    _searchMode()?.state = false;
    _host?.searchActive(false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final slot = OmniTopBarSlot.maybeOf(context);
    // Avatar tròn 36 nếu app cắm; không thì nút tài khoản thường.
    final account =
        OmniAccountSlot.maybeTileOf(context) ??
        OmniAccountSlot.maybeOf(context);
    final onBack = widget.onBack;
    final subPage = onBack != null;
    final showBack =
        subPage ||
        (widget.allowBack && (ModalRoute.of(context)?.canPop ?? false));
    final title = widget.semanticsTitle;
    final bottom = widget.bottom;
    final tabs = widget.tabs;
    final filters = widget.filters;
    final leading = subPage || showBack
        ? null
        : OmniTopBarLeading.maybeOf(context);
    // Header gọn (duyệt 09/12/2026): màn có ô tìm thì nút riêng của màn (⋮,
    // lọc…) đứng ngay cạnh ô tìm; hàng trên chỉ còn chuông + tài khoản. Header
    // sạch (cùng ngày): áp cho cả màn con — hàng trên chỉ ‹ · tên màn.
    final besideSearch =
        widget.searchBottom && bottom != null && widget.actions.isNotEmpty;

    final row = SizedBox(
      height: OmniTopBar._rowHeight,
      child: Row(
        children: [
          if (showBack) ...[
            // ‹ xanh trơn (spec phong cách iOS 25/11/2026 §3.3).
            OmniTopBarAction(
              icon:
                  widget.backIcon ??
                  (isApple(context)
                      ? LucideIcons.chevronLeft
                      : LucideIcons.arrowLeft),
              tooltip: 'Quay lại',
              color: scheme.primary,
              onPressed: onBack ?? () => Navigator.of(context).maybePop(),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: leading != null
                ? leading.builder(context, title)
                : !subPage && title != null
                // Màn gốc có tên (spec phong cách iOS 25/11/2026 Q4): tên màn
                // 28 đậm bên trái thay logo — thanh tab chỉ còn icon nên đây
                // là chỗ người dùng đọc mình đang ở đâu.
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: Semantics(
                      key: const ValueKey('omni-top-bar-title'),
                      container: true,
                      header: true,
                      // Tên dài (vd "Giao hàng và lắp đặt" cạnh hai nút ở
                      // 390) thu nhỏ chữ cho vừa thay vì mờ cụt đuôi — gu
                      // không cắt chữ (kiem-dinh B11).
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          title,
                          maxLines: 1,
                          softWrap: false,
                          style: OmniType.body.copyWith(
                            color: scheme.onSurface,
                            fontSize: 28,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.4,
                          ),
                        ),
                      ),
                    ),
                  )
                : !subPage
                // Màn gốc chưa khai tên: logo như cũ. BrandAnchor là đích bay
                // của logo ở màn mở app.
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: Semantics(
                      key: const ValueKey('omni-top-bar-brand'),
                      // Nút đọc riêng: không gộp với chuông thành một nhãn.
                      container: true,
                      header: title != null,
                      label: title ?? 'Viomni',
                      excludeSemantics: true,
                      // Màn hẹp nhiều nút (Chi phí ở 360 + chữ 1.15×): chỉ
                      // còn logo, bỏ chữ Viomni để không tràn dòng.
                      child: LayoutBuilder(
                        builder: (context, box) => box.maxWidth >= 120
                            ? const BrandAnchor(
                                withWordmark: true,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    OmniBrandMark(size: 30, framed: false),
                                    SizedBox(width: 8),
                                    Flexible(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: OmniWordmark(fontSize: 19),
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : const BrandAnchor(
                                child: OmniBrandMark(size: 30, framed: false),
                              ),
                      ),
                    ),
                  )
                : title == null
                ? const SizedBox.shrink()
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: OmniType.body.copyWith(
                            color: scheme.onSurface,
                            fontSize: 17,
                            height: 1.25,
                            fontWeight: widget.subtitle == null
                                ? FontWeight.w600
                                : FontWeight.w700,
                          ),
                        ),
                      ),
                      // Dòng phụ màn con (vd mã đơn dưới tên khách, spec §3.4).
                      if (widget.subtitle case final sub? when sub.isNotEmpty)
                        Text(
                          sub,
                          key: const ValueKey('omni-top-bar-subtitle'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.3,
                            fontWeight: FontWeight.w500,
                            color: scheme.onSurfaceVariant,
                            fontFeatures: OmniType.tabular,
                          ),
                        ),
                    ],
                  ),
          ),
          if (subPage) ...[
            const SizedBox(width: 10),
            if (widget.actions.isEmpty || besideSearch)
              // Giữ tiêu đề đúng giữa khi bên phải trống.
              const SizedBox(width: 44)
            else
              for (final (i, action) in widget.actions.indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                action,
              ],
          ] else ...[
            if (!besideSearch)
              for (final action in widget.actions) ...[
                action,
                const SizedBox(width: 8),
              ],
            if (widget.showBell)
              OmniGlassCircle(
                // Không có slot (bài kiểm một màn lẻ) thì không cần Riverpod.
                child: slot == null
                    ? const _BellButton(unread: 0, onTap: null)
                    : Consumer(
                        builder: (context, ref, _) => _BellButton(
                          unread: slot.unreadOf(ref),
                          onTap: (anchor) {
                            HapticFeedback.selectionClick();
                            slot.onBell(context, anchor);
                          },
                        ),
                      ),
              ),
            if (account != null && widget.showAccount) ...[
              const SizedBox(width: 8),
              OmniGlassCircle(child: account(context)),
            ],
          ],
        ],
      ),
    );

    final host = _host;
    final reduce = !OmniMotion.enabled(context);
    final slide = host != null && !reduce;
    if (host != null && bottom != null) {
      host.bindBar(
        _search,
        restBottom:
            MediaQuery.paddingOf(context).top +
            OmniTopBar._topPad +
            OmniTopBar._rowHeight +
            OmniTopBar._bottomPad +
            bottom.preferredSize.height,
      );
    }

    // Tiêu đề lớn + chuông: mờ + lên 10 khi ô trượt lên (chỉ màn có lớp tìm;
    // màn lọc tại chỗ giữ tiêu đề vì ô đứng yên).
    final titleRow = !slide
        ? row
        : AnimatedBuilder(
            animation: _search,
            child: row,
            builder: (context, child) {
              final t = OmniSearchMotion.title.transform(_search.value);
              return IgnorePointer(
                ignoring: _active,
                child: Opacity(
                  opacity: 1 - t,
                  child: Transform.translate(
                    offset: Offset(0, -10 * t),
                    child: child,
                  ),
                ),
              );
            },
          );

    final searchStrip = bottom == null
        ? null
        : !widget.searchBottom
        ? SizedBox(height: bottom.preferredSize.height, child: bottom)
        : AnimatedBuilder(
            animation: _search,
            child: SizedBox(height: bottom.preferredSize.height, child: bottom),
            builder: (context, child) {
              final t = _search.value;
              final eased = reduce
                  ? (t > 0 ? 1.0 : 0.0)
                  : OmniSearchMotion.strip.transform(t);
              final dy = slide ? OmniSearchMotion.slide * eased : 0.0;
              final cancelW = OmniSearchMotion.cancelWidth * eased;
              // Transform ngoài cùng: vùng chạm đi theo ô khi đã trượt lên.
              return Transform.translate(
                offset: Offset(0, -dy),
                child: TapRegion(
                  groupId: host?.tapGroup,
                  onTapOutside: (_) {
                    if (!_active) return;
                    if (!_hasQuery) {
                      _cancel();
                    } else {
                      FocusManager.instance.primaryFocus?.unfocus();
                    }
                  },
                  child: SizedBox(
                    height: bottom.preferredSize.height,
                    child: Row(
                      children: [
                        Expanded(
                          child: Focus(
                            canRequestFocus: false,
                            skipTraversal: true,
                            onFocusChange: _onFocus,
                            child: child!,
                          ),
                        ),
                        // Nút của màn cạnh ô tìm: thu lại khi "Huỷ" hiện.
                        if (besideSearch && eased < 1)
                          ClipRect(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              widthFactor: 1 - eased,
                              child: Opacity(
                                opacity: 1 - eased,
                                child: OmniBesideSearch(
                                  child: Row(
                                    key: const ValueKey(
                                      'omni-top-bar-search-actions',
                                    ),
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const SizedBox(width: 4),
                                      for (final (i, action)
                                          in widget.actions.indexed) ...[
                                        if (i > 0) const SizedBox(width: 4),
                                        action,
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (cancelW > 0)
                          SizedBox(
                            width: cancelW,
                            child: ClipRect(
                              child: OverflowBox(
                                alignment: Alignment.centerRight,
                                minWidth: OmniSearchMotion.cancelWidth,
                                maxWidth: OmniSearchMotion.cancelWidth,
                                child: Opacity(
                                  opacity: reduce
                                      ? t
                                      : OmniSearchMotion.cancelText.transform(
                                          t,
                                        ),
                                  child: _CancelButton(onTap: _cancel),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );

    final overlayStyle = Theme.of(context).brightness == Brightness.dark
        ? SystemUiOverlayStyle.light
        : SystemUiOverlayStyle.dark;
    return PopScope(
      // Nút quay lại của hệ khi đang tìm: thoát tìm trước, chưa rời màn.
      canPop: !_active,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _active) _cancel();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlayStyle,
        child: _TopBarBackdrop(
          visible: _scrolledUnder && !(_active && slide),
          child: Padding(
            key: _barKey,
            padding: EdgeInsets.fromLTRB(
              0,
              MediaQuery.paddingOf(context).top + OmniTopBar._topPad,
              0,
              OmniTopBar._bottomPad,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      titleRow,
                      if (searchStrip != null) ...[
                        const SizedBox(height: OmniTopBar._bottomPad),
                        searchStrip,
                      ],
                      if (tabs != null) ...[
                        const SizedBox(height: OmniTopBar._bottomPad),
                        SizedBox(
                          height: tabs.preferredSize.height,
                          child: !slide
                              ? tabs
                              : AnimatedBuilder(
                                  animation: _search,
                                  child: tabs,
                                  builder: (context, child) {
                                    final t = OmniSearchMotion.title.transform(
                                      _search.value,
                                    );
                                    return IgnorePointer(
                                      ignoring: _active,
                                      child: Opacity(
                                        opacity: 1 - t,
                                        child: child,
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (filters != null)
                  SizedBox(
                    width: double.infinity,
                    height: filters.preferredSize.height,
                    child: !slide
                        ? filters
                        : AnimatedBuilder(
                            animation: _search,
                            child: filters,
                            builder: (context, child) {
                              final t = OmniSearchMotion.title.transform(
                                _search.value,
                              );
                              return IgnorePointer(
                                ignoring: _active,
                                child: Opacity(opacity: 1 - t, child: child),
                              );
                            },
                          ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Huỷ" của chế độ tìm: chữ 16/400 màu nhấn, vùng chạm 44, khe 12 trước.
class _CancelButton extends StatelessWidget {
  const _CancelButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Huỷ tìm kiếm',
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        key: const ValueKey('omni-search-cancel'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          height: 44,
          width: OmniSearchMotion.cancelWidth,
          child: Align(
            alignment: Alignment.centerRight,
            child: Text(
              'Huỷ',
              maxLines: 1,
              style: OmniType.input.copyWith(
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Nền của thanh trên khi nội dung đã cuộn vào dưới nó: kính phẳng giống
/// thanh tab (nền .92, nhoè nhẹ) + một viền mảnh ở mép dưới — thanh tách khỏi
/// nội dung như iOS, chữ cuộn qua không đè lên tiêu đề. Hiện/ẩn bằng mờ dần;
/// tương phản cao: nền đặc + viền đậm.
class _TopBarBackdrop extends StatelessWidget {
  const _TopBarBackdrop({required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final solid = MediaQuery.highContrastOf(context);
    final fill = solid
        ? scheme.surface
        : dark
        ? const Color(0xFF1C1C1E).withValues(alpha: 0.92)
        : Colors.white.withValues(alpha: 0.92);
    final edge = solid
        ? scheme.outline
        : dark
        ? Colors.white.withValues(alpha: 0.08)
        : OmniColors.ink.withValues(alpha: 0.08);
    final face = DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        border: Border(bottom: BorderSide(color: edge, width: 0.5)),
      ),
    );
    final blur = !solid && !OmniPerformance.solidGlass(context);
    final sigma = OmniPerformance.glassSigma(context);

    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedOpacity(
              key: const Key('omni-top-bar-backdrop'),
              opacity: visible ? 1 : 0,
              duration: OmniMotion.of(context).base,
              child: blur
                  ? ClipRect(
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                        child: face,
                      ),
                    )
                  : face,
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// Nút riêng của màn trên thanh trên: nút icon trơn, vùng chạm 44.
class OmniTopBarAction extends StatelessWidget {
  const OmniTopBarAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.color,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  /// Màu icon; null = màu mực. Nút quay lại dùng màu chính.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return OmniGlassCircle(
      child: IconButton(
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        // Vùng chạm 44 đầy viên kính (mặc định IconButton chỉ 40).
        constraints: const BoxConstraints.tightFor(width: 44, height: 44),
        onPressed: () {
          HapticFeedback.selectionClick();
          onPressed();
        },
        icon: Icon(
          icon,
          size: OmniIconSize.md,
          color: color ?? Theme.of(context).colorScheme.onSurface,
        ),
      ),
    );
  }
}

/// Ô tròn 44 bọc một nút có sẵn (chuông, avatar, ⋯ của màn riêng).
///
/// Phong cách iOS 25/11/2026: nút icon TRƠN trên thanh trên — không viên kính,
/// không nền, không bóng (kính chỉ còn ở thanh tab / thanh trên khi cuộn).
/// Giữ tên và API để mọi màn đang gọi tự đổi theo. Tương phản cao: viền mảnh
/// để vẫn thấy ranh giới vùng chạm.
class OmniGlassCircle extends StatelessWidget {
  const OmniGlassCircle({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final box = SizedBox.square(dimension: 44, child: Center(child: child));
    if (!MediaQuery.highContrastOf(context)) return box;
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Theme.of(context).colorScheme.outline),
      ),
      child: box,
    );
  }
}

class _BellButton extends StatefulWidget {
  const _BellButton({required this.unread, required this.onTap});

  final int unread;
  final ValueChanged<Rect>? onTap;

  @override
  State<_BellButton> createState() => _BellButtonState();
}

class _BellButtonState extends State<_BellButton>
    with SingleTickerProviderStateMixin {
  final _buttonKey = GlobalKey(debugLabel: 'OmniTopBarBell');

  /// Lắc chuông một nhịp ~700ms khi mở bảng thông báo (duyệt 26/11/2026).
  late final AnimationController _ring = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  @override
  void dispose() {
    _ring.dispose();
    super.dispose();
  }

  void _open() {
    final box = _buttonKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    if (OmniMotion.enabled(context)) _ring.forward(from: 0);
    final origin = box.localToGlobal(Offset.zero);
    widget.onTap?.call(origin & box.size);
  }

  /// Góc lắc (radian) theo nhịp `@keyframes ring` của bản duyệt:
  /// 0 → 16° → -14° → 10° → -6° → 3° → 0.
  static double _ringAngle(double t) {
    const stops = [0.0, 0.15, 0.30, 0.45, 0.60, 0.75, 1.0];
    const degs = [0.0, 16.0, -14.0, 10.0, -6.0, 3.0, 0.0];
    for (var i = 1; i < stops.length; i++) {
      if (t <= stops[i]) {
        final k = (t - stops[i - 1]) / (stops[i] - stops[i - 1]);
        final d = degs[i - 1] + (degs[i] - degs[i - 1]) * k;
        return d * math.pi / 180;
      }
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Semantics(
      button: true,
      label: widget.unread > 0
          ? 'Thông báo, ${widget.unread} chưa đọc'
          : 'Thông báo',
      excludeSemantics: true,
      onTap: widget.onTap == null ? null : _open,
      child: GestureDetector(
        key: _buttonKey,
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap == null ? null : _open,
        child: SizedBox.square(
          dimension: 44,
          child: Material(
            key: const ValueKey('omni-top-bar-bell-face'),
            color: Colors.transparent,
            child: InkResponse(
              onTap: widget.onTap == null ? null : _open,
              radius: 22,
              containedInkWell: true,
              highlightShape: BoxShape.circle,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  AnimatedBuilder(
                    animation: _ring,
                    builder: (context, child) => Transform.rotate(
                      // Xoay quanh móc chuông (mép trên), như chuông thật.
                      alignment: Alignment.topCenter,
                      angle: _ringAngle(_ring.value),
                      child: child,
                    ),
                    child: Icon(
                      LucideIcons.bell,
                      size: OmniIconSize.md,
                      color: scheme.onSurface,
                    ),
                  ),
                  if (widget.unread > 0)
                    // Chấm chung của app (D4): 10, viền nền, `attentionOf`.
                    const Positioned(
                      right: 9,
                      top: 9,
                      child: KeyedSubtree(
                        key: ValueKey('omni-top-bar-bell-dot'),
                        child: OmniUnreadDot(excludeSemantics: true),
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
