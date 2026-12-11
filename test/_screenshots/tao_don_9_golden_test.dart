// Ảnh chụp màn THẬT cho "Tạo đơn 9 bổ sung" app — soát bằng mắt so với
// artifact UtmaPq5rFSWZqMFMMxcipk (đã duyệt 11/12/2026), không phải bài kiểm
// hồi quy (tag `screenshots`, bị bỏ qua mặc định). Chạy tay:
//
//   flutter test test/_screenshots/tao_don_9_golden_test.dart \
//     --run-skipped --update-goldens [--dart-define=GOLDEN_VARIANT=toi]
@Tags(['screenshots'])
library;

import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/inventory/application/kho_providers.dart';
import 'package:omni_app/modules/inventory/domain/inventory_models.dart';
import 'package:omni_app/modules/inventory/domain/inventory_permissions.dart';
import 'package:omni_app/modules/inventory/domain/kho_models.dart';
import 'package:omni_app/modules/inventory/presentation/widgets/sell_sheet.dart';
import 'package:omni_app/modules/orders/application/orders_providers.dart';
import 'package:omni_app/modules/orders/domain/order_lines.dart';
import 'package:omni_app/modules/orders/domain/order_list.dart';
import 'package:omni_app/modules/orders/domain/order_units.dart';
import 'package:omni_app/modules/orders/presentation/order_units_page.dart';
import 'package:omni_app/modules/settings/application/appearance_providers.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

import '../modules/inventory/fake_inventory_api.dart';
import '../support/fixed_background.dart';

Future<void> _loadAppFont() async {
  final loader = FontLoader('Be Vietnam Pro');
  for (final f in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    final bytes = File('assets/fonts/BeVietnamPro-$f.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
  final icons = File(
    'D:/_tools/flutter/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
  );
  if (icons.existsSync()) {
    final iconLoader = FontLoader('MaterialIcons');
    final bytes = icons.readAsBytesSync();
    iconLoader.addFont(Future.value(ByteData.view(bytes.buffer)));
    await iconLoader.load();
  }
  final lucide = File(
    '${Platform.environment['LOCALAPPDATA']}/Pub/Cache/hosted/pub.dev/'
    'lucide_icons_flutter-4.0.3/assets/lucide.ttf',
  );
  if (lucide.existsSync()) {
    final l = FontLoader('packages/lucide_icons_flutter/Lucide');
    final bytes = lucide.readAsBytesSync();
    l.addFont(Future.value(ByteData.view(bytes.buffer)));
    await l.load();
  }
}

const _variant = String.fromEnvironment('GOLDEN_VARIANT');
final _dark = _variant.contains('toi');
final _suffix = _variant.isEmpty ? '' : '-$_variant';

const _units = [
  InventoryUnit(
    id: 'u-1',
    lotId: 'l1',
    maker: 'KAWAI',
    model: 'KS-2F',
    serial: 'KS2F-7231',
    listPrice: 35500000,
    place: UnitPlace.inStock,
    cost: 22000000,
    floor: 30000000,
  ),
  InventoryUnit(
    id: 'u-2',
    lotId: 'l1',
    maker: 'YAMAHA',
    model: 'U3H',
    serial: 'U3-4410282',
    listPrice: 28000000,
    place: UnitPlace.inStock,
    cost: 21900000,
    floor: 30000000,
  ),
  InventoryUnit(
    id: 'u-3',
    lotId: 'l1',
    maker: 'YAMAHA',
    model: 'U1H',
    serial: 'U1-3920114',
    listPrice: 28600000,
    place: UnitPlace.inStock,
    cost: 20500000,
    floor: 24000000,
  ),
];

const _dung = InventoryCustomer(
  id: 'c1',
  name: 'Anh Dũng Hoàng',
  phone: '0903 412 778',
);

class _Kho extends KhoApi {
  _Kho() : super(ApiClient(Dio()));
  @override
  Future<List<KhoUnit>> unitsBySerials(List<String> serials) async => const [
    KhoUnit(
      id: 'u-9',
      serial: 'B1-7720',
      brand: 'YAMAHA',
      model: 'B1',
      rt: 32000000,
    ),
    KhoUnit(
      id: 'u-8',
      serial: 'C3-1102',
      brand: 'KAWAI',
      model: 'K300',
      rt: 52000000,
    ),
    KhoUnit(
      id: 'u-7',
      serial: 'B7-1',
      brand: 'YAMAHA',
      model: 'B1',
      sale: KhoSale.reserved,
    ),
  ];
}

final _order = OrderUnits(
  code: 'DH-2612-009',
  customerName: 'Anh Dũng Hoàng',
  value: 93800000,
  paid: 20000000,
  status: OrderStatus.processing,
  units: [
    OrderUnit.fromJson(const {
      'id': 'u-1',
      'label': 'KAWAI KS-2F',
      'serial': 'KS2F-7231',
      'bucket': 'ready',
      'intact': true,
      'location': 'Kho chính',
      'price': 35500000,
    }),
    OrderUnit.fromJson(const {
      'id': 'u-2',
      'label': 'YAMAHA U3H',
      'serial': 'U3-4410282',
      'bucket': 'not_in_shop',
      'price': 28000000,
    }),
  ],
  lines: [
    OrderLine.fromJson(const {
      'id': 'ln-2',
      'name': 'Phí vận chuyển nội thành',
      'kind': 'free',
      'quantity': 1,
      'unit_price': 500000,
    }),
    OrderLine.fromJson(const {
      'id': 'ln-3',
      'name': 'Ghế đàn',
      'kind': 'free',
      'quantity': 2,
      'unit_price': 600000,
    }),
  ],
);

void main() {
  setUpAll(() async {
    await _loadAppFont();
    await initializeDateFormatting('vi_VN');
  });

  Widget app(Widget home) => ProviderScope(
    overrides: [
      backgroundProvider.overrideWith(() => FixedBackground(null)),
      sessionProvider.overrideWithValue(
        const Session(
          status: SessionStatus.authenticated,
          user: SessionUser(id: 'u-1', fullName: 'Hằng Ni', email: 'h@x.vn'),
        ),
      ),
      accessProvider.overrideWithValue(
        AccessPolicy(const {'orders.write', 'orders.read.all', 'orders.cost'}),
      ),
      inventoryApiProvider.overrideWithValue(
        FakeInventoryApi(customers: const [_dung])
          ..credit = (debt: 20000000, limit: 40000000),
      ),
      inventoryPermsProvider.overrideWithValue(
        const InventoryPerms(read: true, reserve: true, sell: true),
      ),
      khoPermsProvider.overrideWithValue(
        const KhoPerms(read: true, write: true, cost: true),
      ),
      sellQuoteAllowedProvider.overrideWithValue(true),
      khoMetaProvider.overrideWith((ref) async => const KhoMeta()),
      khoApiProvider.overrideWithValue(_Kho()),
      orderUnitsProvider('o1').overrideWith((ref) async => _order),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: _dark
          ? OmniTheme.dark(TargetPlatform.iOS)
          : OmniTheme.light(TargetPlatform.iOS),
      locale: const Locale('vi'),
      home: home,
    ),
  );

  final sellHome = Builder(
    builder: (context) => Scaffold(
      body: Center(
        child: TextButton(
          onPressed: () => openSellSheet(context, units: _units),
          child: const Text('mở'),
        ),
      ),
    ),
  );

  Future<void> shoot(
    WidgetTester t,
    Widget w,
    String name,
    Future<void> Function() act,
  ) async {
    t.view.physicalSize = const Size(780, 1688);
    t.view.devicePixelRatio = 2.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(w);
    await t.pumpAndSettle();
    await act();
    await t.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/td9-$name$_suffix.png'),
    );
  }

  Future<void> tap(WidgetTester t, String key) async {
    final f = find.byKey(ValueKey(key));
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> keypad(WidgetTester t, String digits) async {
    for (var i = 0; i < 12; i++) {
      await t.tap(find.byKey(const ValueKey('inv-key-del')));
    }
    for (final d in digits.split('')) {
      await t.tap(find.byKey(ValueKey('inv-key-$d')));
    }
    await t.pump();
    await t.tap(find.byKey(const ValueKey('inv-keypad-done')));
    await t.pumpAndSettle();
  }

  /// Tấm bán đã chọn khách, cây 2 giá dưới sàn, một dòng khác, Nguyên kiện.
  Future<void> openFilled(WidgetTester t) async {
    await t.tap(find.text('mở'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('inv-cust-c1')));
    await t.pumpAndSettle();
    await tap(t, 'inv-sell-price-u-1');
    await t.tap(find.byKey(const ValueKey('sell-unit-intact')));
    await t.pumpAndSettle();
    await tap(t, 'sell-unit-done');
    await tap(t, 'inv-sell-add-extra');
    await t.enterText(
      find.byKey(const ValueKey('extra-line-name-input')),
      'Phí vận chuyển nội thành',
    );
    await tap(t, 'extra-line-price');
    await keypad(t, '500000');
    await tap(t, 'extra-line-save');
  }

  testWidgets(
    'ban',
    (t) => shoot(t, app(sellHome), 'ban', () async {
      await openFilled(t);
      await t.ensureVisible(find.byKey(const ValueKey('inv-sell-units')));
    }),
  );

  testWidgets(
    'ban2',
    (t) => shoot(t, app(sellHome), 'ban2', () async {
      await openFilled(t);
      await tap(t, 'inv-sell-vat');
      await t.tap(find.text('Đã gồm VAT'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const ValueKey('inv-sell-total')));
    }),
  );

  testWidgets(
    'cay',
    (t) => shoot(t, app(sellHome), 'cay', () async {
      await openFilled(t);
      await tap(t, 'inv-sell-price-u-1');
      await tap(t, 'sell-unit-price');
      await keypad(t, '28000000');
    }),
  );

  testWidgets(
    'serial',
    (t) => shoot(t, app(sellHome), 'serial', () async {
      await openFilled(t);
      await tap(t, 'inv-sell-paste');
      await t.enterText(
        find.byKey(const ValueKey('sell-paste-input')),
        'B1-7720\nC3-1102\nB7-1\nZZ-9',
      );
      await t.pumpAndSettle();
      await tap(t, 'sell-paste-check');
    }),
  );

  testWidgets(
    'dong',
    (t) => shoot(t, app(sellHome), 'dong', () async {
      await t.tap(find.text('mở'));
      await t.pumpAndSettle();
      await tap(t, 'inv-sell-add-extra');
      await t.enterText(
        find.byKey(const ValueKey('extra-line-name-input')),
        'Ghế đàn',
      );
      await tap(t, 'extra-line-price');
      await keypad(t, '600000');
    }),
  );

  testWidgets(
    'xn',
    (t) => shoot(t, app(sellHome), 'xn', () async {
      await openFilled(t);
      await tap(t, 'inv-sell-save');
    }),
  );

  testWidgets(
    'don',
    (t) => shoot(
      t,
      app(
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const OrderUnitsPage(orderId: 'o1'),
                  ),
                ),
                child: const Text('mở'),
              ),
            ),
          ),
        ),
      ),
      'don',
      () async {
        await t.tap(find.text('mở'));
        await t.pumpAndSettle();
        await t.ensureVisible(find.byKey(const ValueKey('order-group-extras')));
      },
    ),
  );
}
