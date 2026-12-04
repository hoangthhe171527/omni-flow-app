import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/customers/application/customers_providers.dart';
import 'package:omni_app/modules/customers/presentation/widgets/customer_filter_panel.dart';
import 'package:omni_app/security/permissions/access_scope.dart';
import 'package:omni_app/security/permissions/resource_access.dart';

/// Ô tìm của tab Khách theo thanh tìm chung (01/12/2026, PR "thanh tìm chung
/// kiểu Messenger"): kết quả do lớp tìm của `OmniSearchScreen` dựng, ô KHÔNG
/// đổi bộ lọc danh sách — "Huỷ" trả về đúng chỗ cuộn. Bộ lọc bị đặt lại từ nơi
/// khác (dựng lại khi quyền đổi) thì nút lọc trong viên về "chưa lọc", và chữ
/// đang gõ không chảy vào bộ lọc.
void main() {
  late ProviderContainer container;

  Future<Finder> pumpRow(WidgetTester tester) async {
    container = ProviderContainer(
      overrides: [
        customerAccessProvider.overrideWithValue(
          const ResourceAccess(readScope: AccessScope.all),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: OmniTheme.light(TargetPlatform.android),
          home: Scaffold(
            appBar: CustomerSearchRow(
              filtersOpen: false,
              onOpenFilters: (_) {},
            ),
          ),
        ),
      ),
    );
    return find.descendant(
      of: find.byType(CustomerSearchRow),
      matching: find.byType(TextField),
    );
  }

  String text(WidgetTester tester, Finder field) =>
      tester.widget<TextField>(field).controller!.text;

  testWidgets('gõ vào ô tìm → bộ lọc danh sách giữ nguyên', (tester) async {
    final field = await pumpRow(tester);
    await tester.enterText(field, 'lan');
    await tester.pump(const Duration(milliseconds: 400));

    expect(text(tester, field), 'lan');
    expect(container.read(customerFilterProvider).search, '');
  });

  testWidgets('bộ lọc đặt lại từ ngoài khi đang gõ → nút lọc về chưa lọc, '
      'chữ gõ không vào bộ lọc', (tester) async {
    final field = await pumpRow(tester);
    container
        .read(customerFilterProvider.notifier)
        .setQuick(CustomerQuickFilter.vip);
    await tester.pump();
    expect(find.byKey(const Key('customer-filter-count')), findsOneWidget);

    await tester.enterText(field, 'lan anh');
    await tester.pump(const Duration(milliseconds: 100));

    container.invalidate(customerFilterProvider);
    // Riverpod dựng lại ở khung hình kế (vsync qua microtask).
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final filter = container.read(customerFilterProvider);
    expect(filter.quick, CustomerQuickFilter.all);
    expect(filter.search, '');
    expect(find.byKey(const Key('customer-filter-count')), findsNothing);
  });
}
