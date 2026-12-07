import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../tokens/tokens.dart';

/// Dấu tích tròn kiểu iOS cho dòng chọn nhiều (kit `.nk-tick`: Nhập kho chọn
/// cây, Mở bán trước chọn sale): đặc màu hành động + ✓ khi chọn, vòng viền khi
/// chưa; [danger] viền đỏ (cây báo thiếu). Chỉ là hình — dòng chứa nó lo vùng
/// chạm và nhãn trợ năng.
class OmniCheckMark extends StatelessWidget {
  const OmniCheckMark({
    super.key,
    required this.checked,
    this.danger = false,
    this.enabled = true,
  });

  final bool checked;
  final bool danger;
  final bool enabled;

  /// Đường kính dấu tích.
  static const double size = 22;

  @override
  Widget build(BuildContext context) {
    final fill = OmniColors.primaryFillOf(context);
    final border = checked
        ? fill
        : danger
        ? OmniColors.dangerTextOf(context)
        : OmniColors.controlBorderOf(context);
    return Opacity(
      opacity: enabled ? 1 : .45,
      child: AnimatedContainer(
        duration: OmniDuration.fast,
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: checked ? fill : Colors.transparent,
          border: Border.all(color: border, width: 2),
        ),
        child: checked
            ? Icon(
                LucideIcons.check,
                size: OmniIconSize.xs,
                // Chữ / dấu trên nền nút chính luôn trắng (`primaryFillOf`).
                color: Colors.white,
              )
            : null,
      ),
    );
  }
}
