import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../design/components/components.dart';

/// Một đoạn của mục menu Nhập khẩu (Bản Chính 14/12/2026): khoá trong URL
/// (`?seg=`) + nhãn + số đếm (null = không ghi số).
class NkSeg {
  const NkSeg(this.key, this.label, [this.count]);

  final String key;
  final String label;
  final int? count;
}

/// Mục menu Nhập khẩu có thẻ (Lô hàng · Chi phí lô · Đối tác · Báo cáo): màn
/// con đọc [NkHub] để lấy tên mục, mục tab, tiền tố màn con và đặt bộ chọn
/// đoạn ngay dưới thanh trên. Thiếu [NkHub] (route cũ) thì màn giữ y như cũ.
class NkHub extends InheritedWidget {
  const NkHub({
    super.key,
    required this.title,
    required this.tabRoute,
    required this.seg,
    this.subPrefix = '',
    required super.child,
  });

  /// Tên mục (tiêu đề thanh trên).
  final String title;

  /// Tên route của mục tab (quyết định nút ‹ hay nút tài khoản).
  final String tabRoute;

  /// Bộ chọn đoạn.
  final Widget seg;

  /// Tiền tố đường dẫn màn con của đoạn đang mở (`fwd/`, `lots/`): hai đoạn
  /// cùng một nhánh không giành nhau `:id`.
  final String subPrefix;

  static NkHub? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<NkHub>();

  static String titleOr(BuildContext context, String fallback) =>
      of(context)?.title ?? fallback;

  static String tabOr(BuildContext context, String fallback) =>
      of(context)?.tabRoute ?? fallback;

  static String sub(BuildContext context, String path) =>
      '${of(context)?.subPrefix ?? ''}$path';

  /// Thân màn có bộ chọn đoạn ở đầu (đứng yên khi cuộn).
  static Widget wrap(BuildContext context, Widget body) {
    final hub = of(context);
    if (hub == null) return body;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: hub.seg,
        ),
        Expanded(child: body),
      ],
    );
  }

  @override
  bool updateShouldNotify(NkHub old) =>
      old.title != title ||
      old.tabRoute != tabRoute ||
      old.subPrefix != subPrefix ||
      old.seg != seg;
}

/// Chỉ số đoạn đang mở từ `?seg=` (không có / lạ = đoạn đầu).
int nkSegIndex(List<NkSeg> segs, String? key) {
  final i = segs.indexWhere((s) => s.key == key);
  return i < 0 ? 0 : i;
}

/// Bộ chọn đoạn của mục: đổi đoạn = thay `?seg=` của chính route (đoạn đầu
/// không ghi), nên nút ‹ của hệ thống và đường dẫn chia sẻ giữ đúng đoạn.
class NkSegBar extends StatelessWidget {
  const NkSegBar({super.key, required this.segs, required this.index});

  final List<NkSeg> segs;
  final int index;

  @override
  Widget build(BuildContext context) {
    final counts = segs.map((s) => s.count).toList();
    return OmniSegmented(
      key: const ValueKey('nk-hub-seg'),
      compact: true,
      labels: [for (final s in segs) s.label],
      counts: counts.any((c) => c != null) ? counts : null,
      index: index,
      onChanged: (i) {
        if (i == index) return;
        final path = GoRouterState.of(context).matchedLocation;
        final uri = Uri(
          path: path,
          queryParameters: i == 0 ? null : {'seg': segs[i].key},
        );
        GoRouter.of(context).go(uri.toString());
      },
    );
  }
}
