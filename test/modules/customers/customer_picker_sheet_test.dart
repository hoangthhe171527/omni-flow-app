import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/network/api_envelope.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/customers/application/customers_providers.dart';
import 'package:omni_app/modules/customers/data/customers_api.dart';
import 'package:omni_app/modules/customers/domain/customer.dart';
import 'package:omni_app/modules/customers/presentation/customer_picker_sheet.dart';
import 'package:omni_app/security/permissions/resource_access.dart';

/// Ô chọn khách dùng chung (artifact 7FvNhmrzXnHLsgHNd2dR3k): chỉ chọn trong
/// danh sách khách Bán hàng, tạo mới ngay trong sheet (chỉ người có quyền tạo
/// khách), "Không chọn khách" trả khách rỗng, đóng sheet trả null.
void main() {
  late _FakeCustomers api;
  Customer? result;
  var popped = false;

  Future<void> open(WidgetTester tester, {bool canCreate = true}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    api = _FakeCustomers();
    result = null;
    popped = false;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          customersApiProvider.overrideWithValue(api),
          customerAccessProvider.overrideWithValue(
            ResourceAccess(canCreate: canCreate),
          ),
        ],
        child: MaterialApp(
          theme: OmniTheme.light(TargetPlatform.iOS),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () async {
                    result = await showModalBottomSheet<Customer>(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => const CustomerPickerSheet(
                        title: 'Chọn khách',
                        allowCreate: true,
                        allowClear: true,
                        selectedId: 'k2',
                      ),
                    );
                    popped = true;
                  },
                  child: const Text('mở'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('mở'));
    await tester.pumpAndSettle();
  }

  testWidgets('chọn một khách trong danh sách', (tester) async {
    await open(tester);
    expect(find.text('0901 111 222'), findsOneWidget);
    await tester.tap(find.byKey(const Key('customer-picker-k1')));
    await tester.pumpAndSettle();
    expect(result?.id, 'k1');
    expect(result?.name, 'Phạm Thu Hà');
  });

  testWidgets('Không chọn khách trả khách rỗng', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('customer-picker-clear')));
    await tester.pumpAndSettle();
    expect(popped, isTrue);
    expect(result?.id, '');
  });

  testWidgets('tạo khách mới: tên trống báo lỗi, tạo xong được chọn ngay', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('customer-picker-create')));
    await tester.pumpAndSettle();
    expect(find.text('Khách mới'), findsOneWidget);
    await tester.tap(find.byKey(const Key('customer-picker-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Nhập tên khách.'), findsOneWidget);
    expect(api.created, isEmpty);

    await tester.enterText(
      find.byKey(const Key('customer-picker-name')),
      'Lê Minh',
    );
    await tester.enterText(
      find.byKey(const Key('customer-picker-phone')),
      '0909000111',
    );
    await tester.tap(find.byKey(const Key('customer-picker-submit')));
    await tester.pumpAndSettle();
    expect(api.created, [('Lê Minh', '0909000111')]);
    expect(result?.id, 'new');
    expect(result?.name, 'Lê Minh');
  });

  testWidgets('tạo khách bị API từ chối: lỗi cạnh ô tên, không đóng sheet', (
    tester,
  ) async {
    await open(tester);
    api.reject = true;
    await tester.tap(find.byKey(const Key('customer-picker-create')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('customer-picker-name')),
      'Lê Minh',
    );
    await tester.tap(find.byKey(const Key('customer-picker-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Tên khách đã có.'), findsOneWidget);
    expect(popped, isFalse);
  });

  testWidgets('không có quyền tạo khách: chỉ chọn, không có Tạo khách mới', (
    tester,
  ) async {
    await open(tester, canCreate: false);
    expect(find.byKey(const Key('customer-picker-create')), findsNothing);
    expect(find.byKey(const Key('customer-picker-k1')), findsOneWidget);
  });
}

class _FakeCustomers implements CustomersApi {
  final created = <(String, String)>[];
  bool reject = false;

  @override
  Future<Paged<Customer>> list({
    Map<String, dynamic> query = const {},
    int page = 1,
    int perPage = 20,
  }) async => Paged(
    items: [
      Customer.fromJson({
        'id': 'k1',
        'display_name': 'Phạm Thu Hà',
        'primary_contact_phone': '0901 111 222',
      }),
      Customer.fromJson({'id': 'k2', 'display_name': 'Nguyễn Nam'}),
    ],
    pagination: const ApiPagination.empty(),
  );

  @override
  Future<Customer> quickCreate({
    required String name,
    String phone = '',
  }) async {
    if (reject) {
      throw const ValidationException(
        'Dữ liệu không hợp lệ.',
        errors: {
          'legal_name': ['Tên khách đã có.'],
        },
      );
    }
    created.add((name, phone));
    return Customer(id: 'new', name: name, phone: phone);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
