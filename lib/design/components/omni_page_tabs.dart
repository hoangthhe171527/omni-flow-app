import 'package:flutter/material.dart';

import '../../core/nav/shell_tab_routes.dart';
import 'omni_segmented.dart';

/// Thẻ ở đầu màn có thẻ (Bản Chính đợt 6D, web `ShellPageTabs`): Đơn hàng ·
/// Đơn đặt trước, Khách hàng · Hoạt động, Tồn kho · Tồn lâu, Hàng · Kho,
/// Nhập–xuất–tồn · Thẻ kho · Luồng hàng. Đặt vào [OmniAppBar.tabs]; đổi thẻ là
/// đổi màn trong khung ứng dụng (không đẩy lớp, không có ‹).
class OmniPageTabs extends StatelessWidget implements PreferredSizeWidget {
  const OmniPageTabs({super.key, required this.tabs, required this.index});

  final List<ShellPageTab> tabs;
  final int index;

  /// Thẻ của màn [routeName], null khi màn không thuộc nhóm thẻ nào trong
  /// ứng dụng đang mở (không khung ứng dụng, người xem chỉ thấy một màn…)
  /// hoặc màn được đẩy lên từ màn khác (có ‹): thẻ chỉ ở gốc tab.
  static OmniPageTabs? of(BuildContext context, String routeName) {
    if (ModalRoute.of(context)?.canPop ?? false) return null;
    final tabs = ShellTabRoutes.tabsOf(context, routeName);
    final i = tabs.indexWhere((t) => t.routeName == routeName);
    if (tabs.length < 2 || i < 0) return null;
    return OmniPageTabs(tabs: tabs, index: i);
  }

  @override
  Size get preferredSize => const Size.fromHeight(36);

  @override
  Widget build(BuildContext context) => OmniSegmented(
    key: const ValueKey('page-tabs'),
    compact: true,
    labels: [for (final t in tabs) t.label],
    index: index,
    onChanged: (i) {
      if (i == index) return;
      ShellTabRoutes.open(context, tabs[i].routeName);
    },
  );
}
