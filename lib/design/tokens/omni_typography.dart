import 'package:flutter/material.dart';

abstract final class OmniType {
  /// Be Vietnam Pro — font giao diện của mọi màn (giao diện mới GĐ1), thiết kế
  /// cho tiếng Việt nên dấu xếp gọn ở mọi cỡ chữ.
  ///
  /// Đóng gói các độ đậm 400/500/600/700/800 trong `assets/fonts`, không tải
  /// lúc chạy.
  static const String family = 'Be Vietnam Pro';

  /// Phông của chữ "Viomni" cạnh logo ([wordmark]): nay trùng [family], chỉ
  /// khác chữ thường ở độ đậm 800. Tên riêng để thương hiệu đổi độc lập.
  static const String brandFamily = family;

  /// Counts and money use tabular figures so numbers never jitter as they
  /// update in place (unread badges, pipeline totals, message timestamps).
  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  // Mọi `height` dưới đây ≥ 1,4: tiếng Việt xếp dấu cả trên lẫn dưới thân
  // chữ (ế, ộ, ữ, ặ), dòng khít hơn thì dấu của dòng dưới chạm chân dòng
  // trên. `type_scale_test.dart` giữ sàn này.

  /// Tiêu đề màn đăng nhập (30, SemiBold).
  static const TextStyle displayLg = TextStyle(
    fontFamily: family,
    fontSize: 30,
    fontWeight: FontWeight.w600,
    height: 1.4,
    letterSpacing: -0.45,
  );

  /// Tiêu đề LỚN của màn gốc mỗi tab ("Việc của tôi", "Tất cả") và của màn
  /// chọn không gian làm việc: 24/600, chữ khít −0,015em.
  static const TextStyle largeTitle = TextStyle(
    fontFamily: family,
    fontSize: 24,
    fontWeight: FontWeight.w600,
    height: 1.4,
    letterSpacing: -0.36,
  );

  /// Lời chào màn Ứng dụng (`greeting` 26/600 của Chuẩn Mobile UI), căn giữa.
  static const TextStyle greeting = TextStyle(
    fontFamily: family,
    fontSize: 26,
    fontWeight: FontWeight.w600,
    height: 1.4,
    letterSpacing: -0.5,
  );

  /// Tiêu đề thanh trên của màn ĐẨY VÀO (có nút quay lại): 17/24, SemiBold.
  static const TextStyle navTitle = TextStyle(
    fontFamily: family,
    fontSize: 17,
    fontWeight: FontWeight.w600,
    height: 24 / 17,
  );

  /// Chữ "Viomni" cạnh logo. Cỡ do chỗ đặt quyết định (22 ở thanh bên, 34 ở
  /// màn mở app) qua `copyWith(fontSize:)` bên trong `lib/design`.
  static const TextStyle wordmark = TextStyle(
    fontFamily: brandFamily,
    fontSize: 22,
    fontWeight: FontWeight.w800,
    height: 1.4,
    letterSpacing: -0.44,
  );

  /// Tên ở đầu màn chi tiết (khách hàng, cơ hội): 20/28.
  static const TextStyle title = TextStyle(
    fontFamily: family,
    fontSize: 20,
    fontWeight: FontWeight.w600,
    height: 1.4,
    letterSpacing: -0.2,
  );

  /// Mục, tên thẻ, tên team: 16/22.
  static const TextStyle section = TextStyle(
    fontFamily: family,
    fontSize: 16,
    fontWeight: FontWeight.w600,
    height: 1.4,
  );

  /// Nhãn trên một nhóm trường hoặc một khối: 13/600 chữ phụ, viết thường.
  /// Bản cũ là 12/700 IN HOA giãn chữ — kiểu "tài liệu", không phải "ứng dụng".
  static const TextStyle overline = TextStyle(
    fontFamily: family,
    fontSize: 13,
    fontWeight: FontWeight.w600,
    height: 1.4,
  );

  static const TextStyle bodyStrong = TextStyle(
    fontFamily: family,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    height: 22 / 15,
  );

  /// Thân: 15/22.
  static const TextStyle body = TextStyle(
    fontFamily: family,
    fontSize: 15,
    fontWeight: FontWeight.w400,
    height: 22 / 15,
  );

  /// Thân gọn 14: dòng kế hoạch, ô tìm của tab Việc (`Main.dc.html` đặt cỡ
  /// gốc 14). Độ đậm đổi qua copyWith.
  static const TextStyle bodySm = TextStyle(
    fontFamily: family,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    height: 1.4,
  );

  /// Chữ người dùng đã nhập trong mọi ô tìm kiếm: 16/400 thẳng (thanh tìm
  /// chung 01/12/2026, `t-input`) — 16 là ngưỡng iOS không tự phóng khi focus.
  static const TextStyle search = TextStyle(
    fontFamily: family,
    fontSize: 16,
    fontWeight: FontWeight.w400,
    fontStyle: FontStyle.normal,
    height: 1.4,
  );

  /// Gợi ý trong ô tìm: cùng cỡ [search], chữ THẲNG (bỏ nghiêng 01/12/2026);
  /// phân biệt với chữ đã gõ bằng màu `muted` (≥ 4,8:1).
  static const TextStyle searchHint = TextStyle(
    fontFamily: family,
    fontSize: 16,
    fontWeight: FontWeight.w400,
    fontStyle: FontStyle.normal,
    height: 1.4,
  );

  /// Phụ, mô tả: 13/18.
  static const TextStyle caption = TextStyle(
    fontFamily: family,
    fontSize: 13,
    fontWeight: FontWeight.w400,
    height: 1.4,
  );

  /// Cỡ nhỏ nhất của app, và 12 là SÀN, không phải điểm xuất phát để bớt.
  ///
  /// Từng là 11. Đây là style của `labelSmall` — dòng phụ của mọi dòng việc,
  /// giờ trên thẻ, nhãn điều hướng — và tiếng Việt xếp dấu cả trên lẫn dưới
  /// thân chữ: ở 11px, "Hằng" và "Hắng" đọc như nhau ở khoảng cách một cánh
  /// tay ngoài xưởng. `type_scale_test.dart` giữ sàn này.
  /// Nhãn mục thanh tab (11, dưới icon 26) — hướng iOS chuẩn 26/11/2026.
  static const TextStyle tabLabel = TextStyle(
    fontFamily: family,
    fontSize: 11,
    fontWeight: FontWeight.w500,
    height: 1.2,
  );

  /// Nội dung dòng thông báo / dòng hai tầng (13.5) — bảng thông báo 26/11.
  static const TextStyle rowBody = TextStyle(
    fontFamily: family,
    fontSize: 13.5,
    fontWeight: FontWeight.w400,
    height: 1.35,
  );

  static const TextStyle micro = TextStyle(
    fontFamily: family,
    fontSize: 12,
    fontWeight: FontWeight.w500,
    height: 1.4,
  );

  /// Ngăn chuyển ứng dụng (`app_switcher.dart`): nhãn ô ứng dụng 11,5, đầu
  /// ngăn 22, dòng chức năng 16 — giữ đúng cỡ cũ, chỉ dời về token.
  static final TextStyle switcherTile = micro.copyWith(fontSize: 11.5);
  static final TextStyle switcherHeading = title.copyWith(fontSize: 22);
  static final TextStyle switcherItem = body.copyWith(fontSize: 16);

  /// Chữ trong chip lọc và nút phân đoạn: 14, độ đậm đổi theo trạng thái chọn
  /// qua copyWith.
  static const TextStyle chip = TextStyle(
    fontFamily: family,
    fontSize: 14,
    fontWeight: FontWeight.w500,
    height: 1.4,
  );

  /// Ô nhập liệu và ô tìm kiếm. 16 là ngưỡng iOS Safari/WebView không tự
  /// phóng to khi focus, và là cỡ tay gõ đọc lại được thứ mình vừa gõ.
  static const TextStyle input = TextStyle(
    fontFamily: family,
    fontSize: 16,
    fontWeight: FontWeight.w400,
    height: 1.4,
  );

  /// Dòng chính của một hàng danh sách (tên hội thoại, tên khách hàng): 16,
  /// to hơn thân một bậc để mắt quét cột tên trước, nhưng không phải tiêu đề.
  /// Trạng thái đọc/chưa đọc đổi độ đậm qua copyWith.
  ///
  /// Chuẩn Mobile UI `row-title`: 15/600 (Đợt 0, thay 16/500).
  static const TextStyle listTitle = TextStyle(
    fontFamily: family,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    height: 1.4,
  );

  /// Tiền cuối dòng (`row-money` 15/600). Không bao giờ cắt, rút gọn hay thu
  /// nhỏ cho vừa — hẹp thì xếp hai dòng.
  static const TextStyle money = TextStyle(
    fontFamily: family,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    height: 22 / 15,
    fontFeatures: tabular,
  );

  /// Số chính của khối tổng (`money-hero` 32/700).
  static const TextStyle moneyHero = TextStyle(
    fontFamily: family,
    fontSize: 32,
    fontWeight: FontWeight.w700,
    height: 1.4,
    letterSpacing: -0.96,
    fontFeatures: tabular,
  );

  /// Số tiền lớn giữa sheet tiền — Ghi thu, bàn phím số (`money-sheet` 40/700).
  static const TextStyle moneySheet = TextStyle(
    fontFamily: family,
    fontSize: 40,
    fontWeight: FontWeight.w700,
    height: 1.4,
    letterSpacing: -1.2,
    fontFeatures: tabular,
  );

  static TextTheme textTheme(Color onSurface, Color onSurfaceMuted) {
    return TextTheme(
      displayLarge: displayLg.copyWith(color: onSurface),
      titleLarge: title.copyWith(color: onSurface),
      titleMedium: section.copyWith(color: onSurface),
      titleSmall: bodyStrong.copyWith(color: onSurface),
      bodyLarge: body.copyWith(color: onSurface),
      bodyMedium: body.copyWith(color: onSurfaceMuted),
      bodySmall: caption.copyWith(color: onSurfaceMuted),
      labelLarge: bodyStrong.copyWith(color: onSurface),
      labelMedium: caption.copyWith(color: onSurfaceMuted),
      labelSmall: micro.copyWith(color: onSurfaceMuted),
    );
  }
}

/// The messaging screens speak THREE type sizes and no more.
///
/// Before this the thread used four different sizes below 12 (10, 10, 10, 11)
/// for the same class of information, and `micro` — the style all of them went
/// through — is w600, so every scrap of metadata was tiny AND bold. Meta is
/// supposed to recede; small bold text reads as noise, not as hierarchy.
///
/// Sizes are deliberately a little larger than a Latin-only app would use, and
/// the line-height is at least 1.4 rather than the usual 1.3–1.35: Vietnamese
/// stacks diacritics both above and below the x-height (ế, ộ, ữ, ằ), and tighter
/// leading makes consecutive lines collide.
abstract final class OmniChatType {
  /// The message itself — the only thing on the screen meant to be read.
  static const TextStyle message = TextStyle(
    fontFamily: OmniType.family,
    fontSize: 15.5,
    fontWeight: FontWeight.w400,
    height: 1.45,
  );

  /// The person you are talking to, in the app bar.
  static const TextStyle peer = TextStyle(
    fontFamily: OmniType.family,
    fontSize: 17,
    fontWeight: FontWeight.w600,
    height: 1.4,
  );

  /// EVERY piece of metadata: timestamps, the day separator, the app bar
  /// subtitle, delivery state. One size, one weight, deliberately not bold.
  static const TextStyle meta = TextStyle(
    fontFamily: OmniType.family,
    fontSize: 11.5,
    fontWeight: FontWeight.w500,
    height: 1.4,
  );

  /// Emoji trong lưới chọn của composer (`ChatEmojiPanel`) — một glyph để
  /// chạm, không phải chữ để đọc, nên nằm ngoài thang trên. Cỡ này vừa một ô
  /// của lưới 8 cột trên màn 360dp mà vẫn chạm được. Không theo cỡ chữ hệ
  /// thống (nơi dùng đặt `TextScaler.noScaling`).
  static const TextStyle emoji = TextStyle(fontSize: 28, height: 1.1);

  /// Emoji trên thanh cảm xúc của menu bấm giữ (`Thread.dc.html` `.rx`): một
  /// glyph trong nút 44×44.
  static const TextStyle reaction = TextStyle(fontSize: 20, height: 1.2);

  /// Viên cảm xúc nội bộ dưới bong bóng ("❤️ 2"): sàn đọc được 12.
  static const TextStyle reactionChip = TextStyle(
    fontFamily: OmniType.family,
    fontSize: 12,
    fontWeight: FontWeight.w500,
    height: 1.4,
  );
}

/// Màn gọi thoại toàn màn (nền tối, `CallScreen`) và sheet xin quyền micro:
/// hai bậc lớn không có trong [OmniType]. Chữ nhỏ hơn trên các màn đó dùng
/// thẳng [OmniType] (`bodySm`, `chip`, `caption`).
abstract final class OmniCallType {
  /// Tên người đang gọi giữa màn: 28/600, tối đa hai dòng.
  static const TextStyle name = TextStyle(
    fontFamily: OmniType.family,
    fontSize: 28,
    fontWeight: FontWeight.w600,
    height: 34 / 28,
  );

  /// Trạng thái cuộc gọi dưới tên ("Đang đổ chuông…", đồng hồ): 16, số đều
  /// để đồng hồ không nhảy.
  static const TextStyle status = TextStyle(
    fontFamily: OmniType.family,
    fontSize: 16,
    fontWeight: FontWeight.w400,
    height: 22 / 16,
    fontFeatures: OmniType.tabular,
  );

  /// Tiêu đề sheet "Cần micro để gọi": 18/600.
  static const TextStyle sheetTitle = TextStyle(
    fontFamily: OmniType.family,
    fontSize: 18,
    fontWeight: FontWeight.w600,
    height: 1.4,
  );
}
