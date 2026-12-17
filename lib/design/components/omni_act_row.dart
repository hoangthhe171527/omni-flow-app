import 'package:flutter/material.dart';

import '../tokens/tokens.dart';
import 'omni_card.dart';
import 'omni_glass.dart';

/// Hàng nút tắt dưới khối đầu của một hồ sơ (Gọi, Nhắn, Nhắc hẹn…): các nút
/// rộng bằng nhau, tối đa bốn nút.
class OmniActRow extends StatelessWidget {
  const OmniActRow({super.key, required this.buttons});

  final List<Widget> buttons;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (var i = 0; i < buttons.length; i++) ...[
        if (i > 0) const SizedBox(width: 8),
        Expanded(child: buttons[i]),
      ],
    ],
  );
}

/// Nút viên thuốc cao 36 trong vùng chạm 44 (spec phong cách iOS §3.2):
/// [primary] = bậc Phụ (nền xanh nhạt, chữ xanh), còn lại bậc Nhẹ (nền xám
/// đặc, chữ mực).
class OmniActButton extends StatelessWidget {
  const OmniActButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = onTap != null;
    final foreground = primary ? scheme.primary : scheme.onSurface;
    final dark = Theme.of(context).brightness == Brightness.dark;

    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: OmniRadius.pillAll,
        child: SizedBox(
          height: 44,
          child: Center(
            child: Opacity(
              opacity: enabled ? 1 : 0.45,
              child: Container(
                height: 36,
                alignment: Alignment.center,
                decoration: primary
                    ? BoxDecoration(
                        color: scheme.primary.withValues(
                          alpha: dark ? .16 : .10,
                        ),
                        borderRadius: OmniRadius.pillAll,
                      )
                    : OmniGlass.buttonDecoration(context),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 16, color: foreground),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: OmniType.chip.copyWith(color: foreground),
                      ),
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

/// Nút thẻ trắng, icon trên chữ dưới: hàng có bốn nút hoặc nhãn hai từ mà
/// [OmniActButton] một dòng không đủ chỗ. Nhãn dài xuống dòng, không cắt.
class OmniActTile extends StatelessWidget {
  const OmniActTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: OmniCard(
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
        child: SizedBox(
          width: double.infinity,
          child: Column(
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(height: 4),
              Text(
                label,
                textAlign: TextAlign.center,
                style: OmniType.caption.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
