import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/customers/domain/customer.dart';
import 'package:omni_app/modules/customers/presentation/widgets/customer_contact.dart';
import 'package:omni_app/modules/customers/presentation/widgets/customer_row.dart';

final _theme = OmniTheme.light(TargetPlatform.android);

Widget host(Widget child) => ProviderScope(
  child: MaterialApp(
    theme: _theme,
    home: Scaffold(body: child),
  ),
);

/// Dòng khách (Bản Chính đợt 4A) và việc mở ứng dụng gọi, Zalo.
void main() {
  Future<void> row(WidgetTester t, Map<String, dynamic> extra) => t.pumpWidget(
    host(
      CustomerRow(
        customer: Customer.fromJson({
          'id': 'c1',
          'display_name': 'Công ty Phím Vàng',
          ...extra,
        }),
        onTap: () {},
      ),
    ),
  );

  testWidgets('tên, tên viết tắt · loại, hạng, số nợ viết đủ', (t) async {
    await row(t, {
      'short_name': 'Phím Vàng',
      'price_tier': 'dealer',
      'debt': 82500000,
      'credit_limit': 300000000,
      'tier': {'code': 'vang', 'name': 'Vàng'},
    });
    expect(find.text('Công ty Phím Vàng'), findsOneWidget);
    expect(find.text('Phím Vàng · Đại lý'), findsOneWidget);
    expect(find.text('82.500.000đ'), findsOneWidget);
    expect(find.text('Vàng'), findsOneWidget);
    expect(find.textContaining('Vượt hạn mức'), findsNothing);
  });

  testWidgets('vượt hạn mức: thêm số tiền vượt', (t) async {
    await row(t, {'debt': 60000000, 'credit_limit': 50000000});
    expect(find.text('Khách lẻ\nVượt hạn mức 10.000.000đ'), findsOneWidget);
  });

  testWidgets('không nợ: không hiện số tiền', (t) async {
    await row(t, {'orders_total': 186000000});
    expect(find.textContaining('000đ'), findsNothing);
  });

  test('chuẩn hoá số: tel giữ + đầu, zalo đổi 0 → 84', () {
    expect(dialNumber(' 0901 234.567 '), '0901234567');
    expect(dialNumber('+84 901-234-567'), '+84901234567');
    expect(zaloNumber('0901 234 567'), '84901234567');
    expect(zaloNumber('+84 901 234 567'), '84901234567');
  });

  test('tiền tố quốc tế 00 → +; zalo bỏ 00', () {
    expect(dialNumber('0084 901 234 567'), '+84901234567');
    expect(dialNumber('001 555 0100'), '+15550100');
    expect(zaloNumber('0084 901 234 567'), '84901234567');
    expect(zaloNumber('+84 0901 234 567'), '84901234567');
  });

  test('tel bỏ số 0 gõ thừa sau +84 / 0084, như zaloNumber', () {
    expect(dialNumber('+84 0901 234 567'), '+84901234567');
    expect(dialNumber('0084 0901 234 567'), '+84901234567');
    expect(dialNumber('+84 901 234 567'), '+84901234567');
    expect(dialNumber('0901 234 567'), '0901234567', reason: 'nội địa giữ 0');
  });

  test('hasPhone cần có chữ số', () {
    Customer withPhone(String phone) =>
        Customer.fromJson({'id': 'c1', 'primary_contact_phone': phone});
    expect(withPhone('0901 234 567').hasPhone, isTrue);
    expect(withPhone('  ').hasPhone, isFalse);
    expect(withPhone('chưa có').hasPhone, isFalse);
    expect(withPhone('-').hasPhone, isFalse);
  });

  group('mở ứng dụng ngoài', () {
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final calls = <MethodCall>[];

    setUp(() {
      calls.clear();
      TestWidgetsFlutterBinding.ensureInitialized();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return false;
          });
    });
    tearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    Future<void> open(WidgetTester t, Uri uri, String error) async {
      await t.pumpWidget(
        host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => launchWithToast(context, uri, error),
              child: const Text('mở'),
            ),
          ),
        ),
      );
      await t.tap(find.text('mở'));
      await t.pumpAndSettle();
    }

    testWidgets('không mở được → báo câu dễ hiểu', (t) async {
      await open(
        t,
        Uri.parse('tel:${dialNumber('0901 234 567')}'),
        'Không mở được ứng dụng gọi điện.',
      );
      expect(find.text('Không mở được ứng dụng gọi điện.'), findsOneWidget);
      expect((calls.single.arguments as Map)['url'], 'tel:0901234567');
    });
  });
}
