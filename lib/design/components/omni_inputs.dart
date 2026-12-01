import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../platform/omni_motion_scope.dart';
import '../platform/omni_platform.dart';
import '../tokens/tokens.dart';
import 'omni_tinted_buttons.dart';
import 'omni_glass.dart';
import 'omni_sheet_draft.dart';

/// Labelled form field wrapper — one place for the label, hint, error and
/// required marker so no two forms disagree.
class OmniField extends StatelessWidget {
  const OmniField({
    super.key,
    required this.label,
    required this.child,
    this.required = false,
    this.error,
    this.hint,
  });

  final String label;
  final Widget child;
  final bool required;
  final String? error;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            // Nhãn dài (sheet trong viên kính hẹp hơn 16) xuống dòng, không tràn.
            Flexible(
              child: Text(
                label,
                // 14/600 màu chữ chính — nhãn của mọi biểu mẫu trong bộ Orbit.
                style: OmniType.body.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (required)
              Text(
                ' *',
                style: OmniType.caption.copyWith(
                  color: OmniColors.dangerTextOf(context),
                ),
              ),
          ],
        ),
        const SizedBox(height: OmniSpacing.sm),
        OmniFocusGlow(child: child),
        if (error != null) ...[
          const SizedBox(height: 5),
          Row(
            children: [
              Icon(
                LucideIcons.circleAlert,
                size: OmniIconSize.xs,
                color: OmniColors.dangerTextOf(context),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  error!,
                  style: OmniType.micro.copyWith(
                    color: OmniColors.dangerTextOf(context),
                  ),
                ),
              ),
            ],
          ),
        ] else if (hint != null) ...[
          const SizedBox(height: 5),
          Text(
            hint!,
            style: OmniType.micro.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ],
    );
  }
}

/// Thanh hành động đáy của form và màn chi tiết — khay nổi nền đặc + bóng
/// (bớt kính mờ 26/11/2026; trước là viên kính `.actbar.glass`): cách mép 12,
/// bo 32, đệm 7.
///
/// Nút trong thanh là nút VIỀN (gu người dùng: không nút tô đặc): nút chính
/// (FilledButton) viền + chữ màu chủ đạo, nút phụ (OutlinedButton) viền nhạt
/// chữ phụ; cao 50, dạng viên thuốc. Nút phụ ôm chữ của nó, nút chính cuối
/// hàng chiếm phần còn lại — chia đều làm chữ nút phụ gãy dòng ở màn 390dp.
class OmniActionBar extends StatelessWidget {
  const OmniActionBar({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Nút đáy 50 (lõi 50–56); khay = 50 + 2×7 → bo 32 theo thang.
    const height = 50.0;
    // Nền đặc: Tối dùng `accent-fill` + chữ trắng, không `scheme.primary`
    // (xanh chữ, chữ đen trên nó).
    final fill = OmniColors.byBrightness(
      context,
      scheme.primary,
      OmniColors.primaryFillOf(context),
    );
    const onFill = OmniColors.primaryForeground;
    final label = OmniType.body.copyWith(fontWeight: FontWeight.w600);

    Color tone(Set<WidgetState> s, Color on) => s.contains(WidgetState.disabled)
        ? scheme.onSurface.withValues(alpha: .38)
        : on;

    final primary = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, height)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 18),
      ),
      shape: const WidgetStatePropertyAll(StadiumBorder()),
      elevation: const WidgetStatePropertyAll(0),
      textStyle: WidgetStatePropertyAll(label),
      backgroundColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.disabled)
            ? scheme.onSurface.withValues(alpha: .10)
            : fill,
      ),
      foregroundColor: WidgetStateProperty.resolveWith((s) => tone(s, onFill)),
      overlayColor: WidgetStatePropertyAll(onFill.withValues(alpha: .12)),
    );
    final secondary = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, height)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 18),
      ),
      shape: const WidgetStatePropertyAll(StadiumBorder()),
      elevation: const WidgetStatePropertyAll(0),
      textStyle: WidgetStatePropertyAll(label),
      backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
      foregroundColor: WidgetStateProperty.resolveWith(
        (s) => tone(s, scheme.onSurfaceVariant),
      ),
      overlayColor: WidgetStatePropertyAll(
        scheme.onSurface.withValues(alpha: .06),
      ),
      side: WidgetStatePropertyAll(
        BorderSide(width: 1, color: scheme.outlineVariant),
      ),
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        12,
        8,
        12,
        14 + MediaQuery.paddingOf(context).bottom,
      ),
      child: OmniGlass(
        opaque: true,
        radius: OmniRadius.xxl,
        padding: const EdgeInsets.all(7),
        child: FilledButtonTheme(
          data: FilledButtonThemeData(style: primary),
          child: OutlinedButtonTheme(
            data: OutlinedButtonThemeData(style: secondary),
            child: Row(
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  if (i == children.length - 1)
                    Expanded(child: children[i])
                  else
                    children[i],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Consistent modal sheet — used for assign, labels, filters, stage change.
///
/// Nơi DUY NHẤT trong app gọi `showModalBottomSheet`. Module gọi hàm này và
/// nhận hình thức đúng nền tảng mà không phải biết nền tảng là gì.
Future<T?> showOmniSheet<T>({
  required BuildContext context,
  required Widget Function(BuildContext context) builder,
  bool expand = false,
  Color? backgroundColor,
  Color? barrierColor,
  double? maxHeight,
  double? radius,
  bool? showDragHandle,
  AnimationStyle? animationStyle,
  // Mặc định mở ở navigator gốc: màn trong tab nằm ở navigator lồng, còn
  // thanh tab kính vẽ bên ngoài nó — sheet mở trong tab bị thanh tab đè lên
  // đáy. Chỉ truyền `false` khi sheet thật sự phải nằm dưới thanh tab.
  bool useRootNavigator = true,
  // Sheet có ô nhập bọc thân bằng [OmniSheetGuard]: kéo xuống đi qua gác
  // (`maybePop`) thay cho kéo của Flutter (gọi thẳng `Navigator.pop`, bỏ qua
  // `PopScope`) — đang nhập thì sheet nảy lại hoặc lưu nháp, không mất chữ.
  bool guardInput = false,
}) {
  final apple = isApple(context);
  final fill = backgroundColor ?? Theme.of(context).colorScheme.surface;

  // Sheet nền đặc (spec phong cách iOS 25/11/2026 §3.4): sát mép dưới, bo
  // trên 32, không nhoè. Tấm Material của sheet để trong suốt;
  // [OmniGlassSheet] vẽ nền, bo và thanh kéo.
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: useRootNavigator,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    barrierColor: barrierColor,
    constraints: maxHeight == null
        ? null
        : BoxConstraints(maxHeight: maxHeight),
    // Giảm chuyển động: sheet hiện ngay, không trượt lên.
    sheetAnimationStyle: OmniMotion.enabled(context)
        ? animationStyle
        : AnimationStyle.noAnimation,
    showDragHandle: false,
    enableDrag: !guardInput,
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: OmniGlassSheet(
        fill: fill,
        radius: radius ?? OmniGlassSheet.defaultRadius,
        // iOS luôn có thanh kéo — dấu hiệu người dùng iPhone đọc để biết sheet
        // kéo xuống đóng được. Trên Android nút back đã nói điều đó.
        handle: showDragHandle ?? apple,
        expand: expand,
        dragToClose: guardInput,
        child: builder(context),
      ),
    ),
  );
}

/// Tấm chứa nội dung của [showOmniSheet].
///
/// Phong cách iOS 25/11/2026 (spec §3.4): nền ĐẶC, sát mép dưới, bo trên
/// [defaultRadius], bóng mảnh hướng lên — không nhoè, không viền sáng. Lớp phủ
/// phía sau vẫn có thể mờ; bản thân sheet thì không. Giữ tên để mọi chỗ gọi
/// không phải sửa.
class OmniGlassSheet extends StatelessWidget {
  const OmniGlassSheet({
    super.key,
    required this.fill,
    required this.child,
    this.radius = defaultRadius,
    this.handle = false,
    this.expand = false,
    this.dragToClose = false,
  });

  /// Bo trên của sheet (thang bo góc: sheet 32).
  static const double defaultRadius = 32;

  final Color fill;
  final double radius;
  final bool handle;
  final bool expand;

  /// Kéo xuống đi qua gác nhập ([OmniSheetDragToClose]) — `guardInput`.
  final bool dragToClose;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final solid = MediaQuery.highContrastOf(context);
    final shape = BorderRadius.vertical(top: Radius.circular(radius));
    final sheet = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? .36 : .10),
            blurRadius: 30,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      child: Material(
        key: const Key('omni-glass-sheet'),
        color: fill,
        shape: RoundedRectangleBorder(
          borderRadius: shape,
          side: solid
              ? BorderSide(color: Theme.of(context).colorScheme.outline)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (handle)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: OmniSheetHandle(gap: 2),
              )
            else
              // Không thanh kéo (Android/web): chừa mép trên để tiêu đề không
              // nằm trong đường cong bo góc.
              const SizedBox(height: 14),
            // Nút chính trong sheet là nền đặc màu chính (OmniTintedButtons).
            Flexible(
              fit: expand ? FlexFit.tight : FlexFit.loose,
              child: OmniTintedButtons(child: child),
            ),
            // Sát mép dưới: chừa vùng an toàn (thanh Home) bên trong sheet.
            SizedBox(height: MediaQuery.paddingOf(context).bottom),
          ],
        ),
      ),
    );

    final body = dragToClose ? OmniSheetDragToClose(child: sheet) : sheet;
    return expand ? FractionallySizedBox(heightFactor: 0.9, child: body) : body;
  }
}

/// Sheet chia nhóm của màn Việc (`Board.dc.html` menu kế hoạch,
/// `TaskDetail.dc.html` nhãn): bo trên 12, lớp phủ mực .4, trượt 380ms
/// [OmniCurves.sheet], cao tối đa 740, thanh kéo vẽ trong nội dung
/// ([OmniSheetHandle]).
Future<T?> showOmniViecSheet<T>({
  required BuildContext context,
  required Widget Function(BuildContext context) builder,
  Color? backgroundColor,
  bool guardInput = false,
}) => showOmniSheet<T>(
  context: context,
  builder: builder,
  backgroundColor: backgroundColor,
  guardInput: guardInput,
  barrierColor: OmniColors.ink.withValues(alpha: 0.28),
  maxHeight: 740,
  showDragHandle: false,
  animationStyle: const AnimationStyle(
    duration: OmniDuration.sheet,
    curve: OmniCurves.sheet,
    reverseDuration: OmniDuration.base,
  ),
);

/// Thanh kéo 36×4 của [showOmniViecSheet] (`#C9D2DE`), cách nội dung [gap].
class OmniSheetHandle extends StatelessWidget {
  const OmniSheetHandle({super.key, this.gap = 10});

  final double gap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: gap),
    child: Center(
      child: Container(
        key: const Key('sheet-handle'),
        width: 36,
        height: 4,
        decoration: BoxDecoration(
          color: OmniColors.controlBorderOf(context),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    ),
  );
}

/// Vầng sáng 4dp quanh ô nhập đang focus (`MLogin.dc.html`: viền màu chính
/// 1.5 và `box-shadow: 0 0 0 4px #E3F8F6`).
///
/// InputDecoration không vẽ được bóng, nên vầng sáng nằm ở widget bọc ngoài và
/// nghe focus của cả cây con — không cần FocusNode riêng cho từng ô. Chỉ thêm
/// một lớp nhận diện "đang gõ ở đây", không thay viền: viền focus vẫn do theme
/// vẽ, nên ô nào không bọc cũng không mất gì.
class OmniFocusGlow extends StatefulWidget {
  const OmniFocusGlow({
    super.key,
    required this.child,
    this.borderRadius = OmniRadius.mdAll,
  });

  final Widget child;
  final BorderRadius borderRadius;

  @override
  State<OmniFocusGlow> createState() => _OmniFocusGlowState();
}

class _OmniFocusGlowState extends State<OmniFocusGlow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final glow = dark
        ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.18)
        : OmniColors.accentSoft;

    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: AnimatedContainer(
        duration: OmniMotion.of(context).fast,
        decoration: BoxDecoration(
          borderRadius: widget.borderRadius,
          boxShadow: _focused
              ? [BoxShadow(color: glow, spreadRadius: 4)]
              : const [],
        ),
        child: widget.child,
      ),
    );
  }
}

/// Ô nhập nằm TRONG một dòng của [OmniGroupSection] (Chuẩn Mobile UI —
/// FormField kiểu "trong nhóm thẻ"): bỏ nền và viền của theme — dòng đã là
/// thẻ, ranh giới ô do vạch chia của nhóm đảm nhiệm. Giữ mọi thứ khác của
/// [base] (gợi ý, hậu tố…); đệm dọc mặc định 6.
InputDecoration omniBareDecoration([
  InputDecoration base = const InputDecoration(),
]) => base.copyWith(
  filled: false,
  isDense: true,
  border: InputBorder.none,
  enabledBorder: InputBorder.none,
  focusedBorder: InputBorder.none,
  errorBorder: InputBorder.none,
  focusedErrorBorder: InputBorder.none,
  disabledBorder: InputBorder.none,
  contentPadding:
      base.contentPadding ?? const EdgeInsets.symmetric(vertical: 6),
);

/// Một ô của form trong nhóm thẻ (Chuẩn Mobile UI — FormField): nhãn nhỏ
/// 13/600 phía trên (dấu * đỏ khi bắt buộc), ô nhập [child] (dùng
/// [omniBareDecoration]), rồi lỗi đỏ ([error]) hoặc gợi ý xám ([hint]) ngay
/// dưới ô. Đặt trong [OmniGroupSection] với `dividerIndent: 14`.
class OmniGroupField extends StatelessWidget {
  const OmniGroupField({
    super.key,
    required this.label,
    required this.child,
    this.required = false,
    this.error,
    this.hint,
  });

  final String label;
  final Widget child;
  final bool required;
  final String? error;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final note = error ?? hint;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              text: label,
              children: [
                if (required)
                  TextSpan(
                    text: ' *',
                    style: TextStyle(color: OmniColors.dangerTextOf(context)),
                  ),
              ],
            ),
            style: OmniType.caption.copyWith(
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          child,
          if (note != null)
            Padding(
              padding: EdgeInsets.only(top: error != null ? 4 : 2),
              child: Text(
                note,
                style: OmniType.caption.copyWith(
                  color: error != null
                      ? OmniColors.dangerTextOf(context)
                      : scheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
