import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../tokens/tokens.dart';

/// Bộ đếm `−  n  +` trong khay viên thuốc nền đặc (số lượng cây ở Kho, "Mỗi
/// N tuần" của Lặp lại). [large]: nút 52 và số cỡ `moneyHero` cho màn chỉ có
/// một con số (Điểm KPI, artifact viec-diem: "Bước −/+ to dễ bấm").
///
/// Nút luôn có vùng chạm ≥ 44; hết ngưỡng [min] / [max] thì nút mờ, không
/// bấm được.
class OmniStepper extends StatelessWidget {
  const OmniStepper({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.suffix,
    this.large = false,
    this.decrementLabel = 'Bớt',
    this.incrementLabel = 'Thêm',
  });

  final int value;
  final int min;
  final int max;

  /// null = chỉ đọc (cả hai nút mờ).
  final ValueChanged<int>? onChanged;
  final String? suffix;
  final bool large;
  final String decrementLabel;
  final String incrementLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final hit = large ? 52.0 : 44.0;
    final dot = large ? 44.0 : 32.0;
    Widget btn(IconData icon, String tip, int next, bool enabled) {
      final on = enabled && onChanged != null;
      return IconButton(
        tooltip: tip,
        onPressed: on ? () => onChanged!(next) : null,
        constraints: BoxConstraints.tightFor(width: hit, height: hit),
        padding: EdgeInsets.zero,
        icon: Container(
          width: dot,
          height: dot,
          // Nút tròn nền đặc trên khay xám (không kính trên nội dung).
          decoration: BoxDecoration(
            color: scheme.surface,
            shape: BoxShape.circle,
          ),
          child: Icon(
            icon,
            size: large ? OmniIconSize.lg : 17,
            color: on
                ? scheme.onSurface
                : scheme.onSurface.withValues(alpha: .35),
          ),
        ),
      );
    }

    final text = suffix == null ? '$value' : '$value$suffix';
    return Container(
      padding: EdgeInsets.symmetric(horizontal: large ? 4 : 2),
      decoration: BoxDecoration(
        color: scheme.onSurface.withValues(alpha: dark ? .08 : .05),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          btn(LucideIcons.minus, decrementLabel, value - 1, value > min),
          ConstrainedBox(
            constraints: BoxConstraints(minWidth: large ? 88 : 32),
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: (large ? OmniType.moneyHero : OmniType.bodyStrong)
                  .copyWith(
                    color: scheme.onSurface,
                    fontFeatures: OmniType.tabular,
                  ),
            ),
          ),
          btn(LucideIcons.plus, incrementLabel, value + 1, value < max),
        ],
      ),
    );
  }
}
