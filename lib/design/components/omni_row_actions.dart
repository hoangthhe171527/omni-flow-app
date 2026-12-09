import 'package:flutter/material.dart';

import '../tokens/tokens.dart';
import 'omni_top_bar.dart' show OmniBesideSearch;

/// Header sạch (duyệt 09/12/2026, artifact 1zezcFKyQnKTmjWJQf1dL3): thanh trên
/// chỉ có ‹ · tên màn (màn gốc thêm chuông + tài khoản). Thao tác của cả màn
/// xuống hàng NGAY DƯỚI thanh trên — chung hàng với ô tìm / chip / phân đoạn
/// nếu có — thành icon trơn 44 ở cuối hàng; từ hai thao tác thì gom vào ⋮.
abstract final class OmniRowActions {
  /// Phần thừa hai bên của icon trong ô chạm 44: kéo icon cuối hàng sang phải
  /// cho mép icon thẳng lề nội dung (như nút trên thanh trên).
  static const double slack = (44 - OmniIconSize.md) / 2;

  /// [main] giãn hết chỗ, [actions] nối đuôi; icon cuối thẳng lề phải.
  static Widget trail(Widget main, List<Widget> actions) => Row(
    children: [
      Expanded(child: main),
      const SizedBox(width: OmniSpacing.xs),
      Transform.translate(
        offset: const Offset(slack, 0),
        // ⋯ thành ⋮ khi đứng cạnh hàng điều khiển ([OmniMoreIcon]).
        child: OmniBesideSearch(
          child: Row(mainAxisSize: MainAxisSize.min, children: actions),
        ),
      ),
    ],
  );
}

/// Icon trơn 44 cho hàng dưới thanh trên (không nền, không viên).
class OmniRowIcon extends StatelessWidget {
  const OmniRowIcon({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.dot = false,
  });

  final Widget icon;
  final String tooltip;
  final VoidCallback? onPressed;

  /// Chấm nhỏ báo trạng thái (vd đang lọc).
  final bool dot;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final button = IconButton(
      tooltip: tooltip,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      // Ô chạm đúng 44 (chuẩn vùng chạm): không để Material nới lên 48 làm
      // hàng 44 dưới thanh trên tràn.
      style: const ButtonStyle(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
      color: scheme.onSurface,
      iconSize: OmniIconSize.md,
      onPressed: onPressed,
      icon: icon,
    );
    if (!dot) return button;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        button,
        PositionedDirectional(
          top: OmniSpacing.sm,
          end: OmniSpacing.sm,
          child: IgnorePointer(
            child: Container(
              width: OmniSpacing.sm,
              height: OmniSpacing.sm,
              decoration: BoxDecoration(
                color: scheme.error,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Hàng 44 ngay dưới thanh trên ([OmniAppBar.bottom]) cho màn không có ô tìm:
/// [leading] bên trái (giãn), [actions] cuối hàng.
class OmniActionRow extends StatelessWidget implements PreferredSizeWidget {
  const OmniActionRow({super.key, this.leading, required this.actions});

  final Widget? leading;
  final List<Widget> actions;

  static const double height = 44;

  @override
  Size get preferredSize => const Size.fromHeight(height);

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: OmniRowActions.trail(leading ?? const SizedBox.shrink(), actions),
  );
}
