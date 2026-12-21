import 'package:flutter/material.dart';

import '../../design/tokens/tokens.dart';
import '../shell/tab_icons.dart';
import 'app_shell_layout.dart';

/// Tông + icon của từng ứng dụng — khớp 1:1 web (`use-app-shell` `APP_ICONS`
/// / `APP_TONES`). Ứng dụng web chưa khai báo thì theo mặc định của web: lưới
/// 4 ô, tông xanh. Dùng chung cho màn Chọn ứng dụng, đầu thanh trên, ngăn
/// chức năng và sheet Chọn ứng dụng — một ứng dụng một màu ở mọi chỗ.
OmniHue appHueOf(String key) => switch (key) {
  homeAppKey => OmniHue.blue,
  'sales' => OmniHue.red,
  'stock' => OmniHue.orange,
  'import' => OmniHue.blue,
  'work' => OmniHue.violet,
  'finance' => OmniHue.teal,
  // Nhân sự chưa từng được khai: rơi vào mặc định (lưới 4 ô, xanh) trông như
  // nút "Tất cả" và trùng màu Bàn làm việc.
  'hr' => OmniHue.sky,
  'system' => OmniHue.neutral,
  _ => OmniHue.blue,
};

/// Icon ĐẶC (Phosphor Fill, cùng bộ với thanh tab) cho ô ứng dụng.
IconData appGlyphOf(String key) => switch (key) {
  homeAppKey => OmniFillIcons.desktop,
  'sales' => OmniFillIcons.shoppingBag,
  'stock' => OmniFillIcons.package,
  'import' => OmniFillIcons.boat,
  'work' => OmniFillIcons.kanban,
  'finance' => OmniFillIcons.wallet,
  'hr' => OmniFillIcons.usersThree,
  'system' => OmniFillIcons.gearSix,
  _ => OmniFillIcons.squaresFour,
};

/// "Công ty Sao Mai" → "SM": bỏ tiền tố loại hình, lấy chữ đầu hai từ.
String companyInitials(String name) {
  var words = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.length > 2 &&
      words[0].toLowerCase() == 'công' &&
      words[1].toLowerCase() == 'ty') {
    words = words.sublist(2);
  }
  return words.take(2).map((w) => w.characters.first).join().toUpperCase();
}

/// Ô ứng dụng kiểu màn hình chính iOS: nền màu ĐẶC dải trên → dưới theo tông,
/// lớp sáng mảnh ở nửa trên, icon đặc trắng. Tương phản cao: thêm viền mực.
///
/// Cỡ theo chỗ đặt: [AppSolidIcon.grid] 58 (màn Chọn ứng dụng), [card] 46
/// (thẻ ngăn chức năng), [lead] 30 (đầu thanh trên), [mini] 24 (dòng Gần đây).
class AppSolidIcon extends StatelessWidget {
  const AppSolidIcon({
    super.key,
    required this.appKey,
    this.size = grid,
    this.selected,
  });

  final String appKey;
  final double size;

  /// Trong lưới chọn: `true` = ứng dụng đang mở (vòng mực quanh ô), `false` =
  /// chừa đúng chỗ của vòng để các ô thẳng hàng; `null` = không vòng.
  final bool? selected;

  static const double grid = 58;
  static const double tile = 52;
  static const double card = 46;
  static const double lead = 30;
  static const double mini = 24;

  @override
  Widget build(BuildContext context) {
    final hue = appHueOf(appKey);
    final (top, bottom) = OmniFeatureTones.solid(hue);
    final scheme = Theme.of(context).colorScheme;
    final contrast = MediaQuery.highContrastOf(context);
    // Bo theo tỉ lệ ô 58 bo 16 (siêu elip iOS).
    final radius = BorderRadius.circular(size * 16 / 58);
    final icon = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, bottom],
        ),
        border: contrast ? Border.all(color: scheme.onSurface) : null,
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: .22),
            Colors.white.withValues(alpha: 0),
          ],
          stops: const [0, .45],
        ),
      ),
      child: Icon(
        appGlyphOf(appKey),
        size: size * 28 / 58,
        color: Colors.white,
      ),
    );
    final ring = selected;
    if (ring == null) return icon;
    // Vòng mực 2 cách ô 2 (D12: mực = đang chọn).
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 16 / 58 + 4),
        border: Border.all(
          color: ring ? scheme.onSurface : Colors.transparent,
          width: 2,
        ),
      ),
      child: Padding(padding: const EdgeInsets.all(2), child: icon),
    );
  }
}
