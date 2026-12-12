import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../tokens/tokens.dart';

/// Chọn nhiều ngày trong một hàng nút tròn 44 (artifact Bán hàng Đợt 3 `lap`:
/// "Làm vào các ngày" T2 … CN). Đang chọn = nền mực đặc, chữ nền — cùng kiểu
/// với viên lọc đang chọn ([OmniPill]); chưa chọn = nền xám nhạt. Các nút chia
/// đều bề ngang, mỗi nút đúng 44 × 44 (vùng chạm chuẩn).
class OmniDayPicker extends StatelessWidget {
  const OmniDayPicker({
    super.key,
    required this.days,
    required this.selected,
    required this.onToggle,
  });

  /// Các ngày theo thứ tự hiển thị: giá trị, nhãn ngắn trên nút, nhãn đọc.
  final List<({int value, String label, String semantics})> days;
  final Set<int> selected;

  /// Null = khoá (đang lưu).
  final ValueChanged<int>? onToggle;

  static const size = 44.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        for (final d in days)
          Semantics(
            button: true,
            selected: selected.contains(d.value),
            label: d.semantics,
            excludeSemantics: true,
            child: Material(
              key: ValueKey('day-${d.value}'),
              color: selected.contains(d.value)
                  ? scheme.onSurface
                  : scheme.surfaceContainerHighest,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onToggle == null
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        onToggle!(d.value);
                      },
                child: SizedBox.square(
                  dimension: size,
                  child: Center(
                    child: Text(
                      d.label,
                      style: OmniType.chip.copyWith(
                        fontWeight: selected.contains(d.value)
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: selected.contains(d.value)
                            ? theme.scaffoldBackgroundColor
                            : scheme.onSurface,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
