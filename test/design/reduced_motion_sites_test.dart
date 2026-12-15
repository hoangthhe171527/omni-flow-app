import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/design/components/components.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/design/tokens/omni_motion.dart';
import 'package:omni_app/modules/settings/presentation/widgets/account_menu_button.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

/// Các chỗ từng tự chạy hiệu ứng bất kể cài đặt "giảm chuyển động".
///
/// `OmniMotion` đã có và bảng dự án đã nghe nó (`reduced_motion_test.dart`),
/// nhưng hai chỗ thêm sau từng ghi cứng thời lượng: avatar chéo mờ khi đổi
/// ảnh, và khung xương nhấp nháy mãi (Dòng việc đã bỏ 15/12/2026). Đây là
/// cài đặt trợ năng thật — có người chóng mặt vì chuyển cảnh — và hệ điều hành
/// đã hỏi họ rồi; app chỉ việc nghe.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  Widget reduced(Widget child, {required bool disabled}) => MediaQuery(
    data: MediaQueryData(disableAnimations: disabled),
    child: child,
  );

  group('khung xương', () {
    Color? colourOf(WidgetTester tester) {
      final box = tester.widget<Container>(
        find.descendant(
          of: find.byType(OmniSkeletonBox),
          matching: find.byType(Container),
        ),
      );

      return (box.decoration as BoxDecoration?)?.color;
    }

    Widget host({required bool disabled}) => reduced(
      MaterialApp(
        theme: OmniTheme.light(TargetPlatform.android),
        home: const Scaffold(body: OmniSkeletonBox(height: 40)),
      ),
      disabled: disabled,
    );

    testWidgets('bình thường thì nhấp nháy', (tester) async {
      await tester.pumpWidget(host(disabled: false));
      final before = colourOf(tester);
      await tester.pump(const Duration(milliseconds: 400));

      expect(colourOf(tester), isNot(before));
    });

    testWidgets('khi tắt hiệu ứng thì đứng yên', (tester) async {
      // Nhấp nháy là chuyển động: một mảng sáng tối đều đặn khắp màn hình,
      // đúng thứ cài đặt này nhắm tới.
      await tester.pumpWidget(host(disabled: true));
      final before = colourOf(tester);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      expect(colourOf(tester), before);
    });
  });

  group('avatar ở góc phải', () {
    final session = Session(
      status: SessionStatus.authenticated,
      user: const SessionUser(
        id: 'u-1',
        fullName: 'Hằng Ni',
        email: 'hangni@tnp.vn',
      ),
      tenant: const SessionTenant(id: 't-1', name: 'Xưởng piano TNP'),
    );

    Widget host({required bool disabled}) => ProviderScope(
      overrides: [sessionProvider.overrideWithValue(session)],
      child: reduced(
        MaterialApp(
          theme: OmniTheme.light(TargetPlatform.android),
          home: const Scaffold(body: AccountMenuButton()),
        ),
        disabled: disabled,
      ),
    );

    testWidgets('bình thường thì chéo mờ theo thang chung', (tester) async {
      await tester.pumpWidget(host(disabled: false));

      final switcher = tester.widget<AnimatedSwitcher>(
        find.byType(AnimatedSwitcher),
      );
      expect(switcher.duration, OmniDuration.base);
    });

    testWidgets('khi tắt hiệu ứng thì đổi ảnh tức thì', (tester) async {
      await tester.pumpWidget(host(disabled: true));

      final switcher = tester.widget<AnimatedSwitcher>(
        find.byType(AnimatedSwitcher),
      );
      expect(switcher.duration, Duration.zero);
    });
  });
}
