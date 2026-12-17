import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/components/components.dart';

/// Thanh trên khi chọn nhiều đơn: ✕ · "N đã chọn" · Cả trang / Bỏ chọn.
class OrdersSelectBar extends StatelessWidget implements PreferredSizeWidget {
  const OrdersSelectBar({
    super.key,
    required this.count,
    required this.all,
    required this.onExit,
    required this.onToggleAll,
  });

  final int count;

  /// Mọi đơn đang hiện đã được chọn.
  final bool all;
  final VoidCallback onExit;
  final VoidCallback onToggleAll;

  @override
  Size get preferredSize => const OmniTopBar().preferredSize;

  @override
  Widget build(BuildContext context) => OmniTopBar(
    key: const ValueKey('orders-selectbar'),
    semanticsTitle: '$count đã chọn',
    onBack: onExit,
    backIcon: LucideIcons.x,
    showBell: false,
    showAccount: false,
    actions: [
      OmniGlassAction(
        child: TextButton(
          key: const ValueKey('orders-pick-all'),
          onPressed: onToggleAll,
          child: Text(all ? 'Bỏ chọn' : 'Cả trang'),
        ),
      ),
    ],
  );
}
