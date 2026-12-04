import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/design/print/print_paper.dart';
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/inventory/domain/inventory_permissions.dart';
import 'package:omni_app/modules/orders/application/orders_providers.dart';
import 'package:omni_app/modules/orders/domain/order_lines.dart';
import 'package:omni_app/modules/orders/domain/order_list.dart';
import 'package:omni_app/modules/orders/domain/order_slip.dart';
import 'package:omni_app/modules/orders/domain/order_units.dart';
import 'package:omni_app/modules/orders/presentation/order_units_page.dart';
import 'package:omni_app/modules/orders/presentation/print/order_slip_pdf.dart';
import 'package:omni_app/modules/orders/presentation/widgets/split_order_sheet.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session_controller.dart';
import 'package:pdf/widgets.dart' as pw;

import '../inventory/fake_inventory_api.dart';

/// Treo D (app): Tách đơn (khay) và phiếu in / chia sẻ đơn.
class _Api extends OrdersApi {
  _Api() : super(ApiClient(Dio()));
  final splits = <Map<String, Object?>>[];

  @override
  Future<String> split(
    String orderId, {
    required List<Map<String, Object>> lines,
    DateTime? holdUntil,
  }) async {
    splits.add({'order': orderId, 'lines': lines, 'hold_until': ?holdUntil});
    return 'o2';
  }
}

final _today = DateTime(2026, 12, 2);

const _lines = [
  OrderLine(
    id: 'l1',
    name: 'YAMAHA U1H',
    kind: OrderLineKind.unit,
    serial: '3156821',
    unitId: 'U1',
    unitPrice: 38500000,
  ),
  OrderLine(
    id: 'l2',
    name: 'KAWAI K-300',
    kind: OrderLineKind.unit,
    serial: '2871140',
    unitId: 'U2',
    unitPrice: 68000000,
  ),
  OrderLine(
    id: 'l3',
    name: 'YAMAHA U3H',
    kind: OrderLineKind.lot,
    unitPrice: 52000000,
  ),
  OrderLine(
    id: 'l4',
    name: 'ROLAND FP-30X',
    kind: OrderLineKind.lotItem,
    quantity: 3,
    unitPrice: 12500000,
  ),
];

OrderUnits _order({
  double paid = 50000000,
  List<OrderLine> lines = _lines,
  OrderStatus status = OrderStatus.processing,
}) => OrderUnits(
  code: 'DH-0241',
  customerName: 'Trường nhạc Hoa Sen',
  customerPhone: '0912 345 678',
  status: status,
  value: 196000000,
  paid: paid,
  hasDeposit: paid > 0,
  holdsStock: true,
  lines: lines,
  units: [
    OrderUnit.fromJson({
      'id': 'U1',
      'label': 'YAMAHA U1H',
      'serial': '3156821',
      'bucket': 'ready',
      'price': 38500000,
    }),
    OrderUnit.fromJson({
      'id': 'U2',
      'label': 'KAWAI K-300',
      'serial': '2871140',
      'bucket': 'in_shop',
      'price': 68000000,
    }),
  ],
);

void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  group('Tách đơn', () {
    Future<_Api> pump(
      WidgetTester t,
      OrderUnits d, {
      Set<String> perms = const {'orders.write', 'orders.read.all'},
    }) async {
      t.view.physicalSize = const Size(390, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final api = _Api();
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            orderUnitsProvider('o1').overrideWith((ref) async => d),
            ordersApiProvider.overrideWithValue(api),
            inventoryApiProvider.overrideWithValue(FakeInventoryApi()),
            inventoryPermsProvider.overrideWithValue(
              const InventoryPerms(read: true, reserve: true),
            ),
            inventoryTodayProvider.overrideWithValue(_today),
            accessProvider.overrideWithValue(AccessPolicy(perms)),
          ],
          child: const MaterialApp(home: OrderUnitsPage(orderId: 'o1')),
        ),
      );
      await t.pumpAndSettle();
      return api;
    }

    Future<void> openSheet(WidgetTester t) async {
      await t.tap(find.byKey(const ValueKey('order-more')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('order-split')));
      await t.pumpAndSettle();
    }

    FilledButton submit(WidgetTester t) =>
        t.widget<FilledButton>(find.byKey(const ValueKey('split-submit')));

    testWidgets('cây nguyên chiếc, hàng mới chọn số lượng, body gửi đúng', (
      t,
    ) async {
      final api = await pump(t, _order());
      await openSheet(t);
      expect(find.text('Tách đơn'), findsWidgets);
      expect(submit(t).onPressed, isNull);

      // Cây: chọn là đi nguyên chiếc, không có ô số lượng.
      await t.tap(find.byKey(const ValueKey('split-line-l1')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('split-qty-l1')), findsNothing);
      // Cây đặt trước theo lô: cũng nguyên chiếc.
      await t.tap(find.byKey(const ValueKey('split-line-l3')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('split-qty-l3')), findsNothing);
      // Hàng mới chờ lô ×3: mặc định 1, bấm + thành 2.
      await t.tap(find.byKey(const ValueKey('split-line-l4')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('split-qty-l4')), findsOneWidget);
      await t.tap(
        find.descendant(
          of: find.byKey(const ValueKey('split-qty-l4')),
          matching: find.byTooltip('Thêm'),
        ),
      );
      await t.pumpAndSettle();

      // 38,5 + 52 + 2 × 12,5 = 115,5 triệu sang đơn mới; còn 80,5 triệu.
      expect(find.text('3 dòng · 115.500.000 ₫'), findsOneWidget);
      expect(find.text('2 dòng · 80.500.000 ₫'), findsOneWidget);
      expect(find.text('50.000.000 ₫'), findsWidgets);
      // Đơn mới chưa cọc mà giữ hàng: Giữ đến mặc định +7 ngày.
      expect(find.byKey(const ValueKey('split-hold-until')), findsOneWidget);
      expect(find.text('09/12/2026'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('split-submit')));
      await t.pumpAndSettle();
      expect(api.splits.single, {
        'order': 'o1',
        'lines': [
          {'line_id': 'l1'},
          {'line_id': 'l3'},
          {'line_id': 'l4', 'quantity': 2},
        ],
        'hold_until': DateTime(2026, 12, 9),
      });
      expect(find.text('Đã tách thành đơn mới'), findsOneWidget);
    });

    testWidgets('đơn này còn ít hơn số đã thu: chữ đỏ, nút tắt', (t) async {
      final api = await pump(t, _order());
      await openSheet(t);
      for (final id in ['l1', 'l2', 'l3']) {
        await t.tap(find.byKey(ValueKey('split-line-$id')));
        await t.pumpAndSettle();
      }
      expect(find.byKey(const ValueKey('split-below-paid')), findsOneWidget);
      expect(
        find.text(
          'Đơn này còn 37.500.000 ₫, ít hơn số đã thu 50.000.000 ₫. '
          'Bỏ bớt dòng.',
        ),
        findsOneWidget,
      );
      expect(submit(t).onPressed, isNull);
      // Bỏ một cây → đủ tiền, nút bật lại.
      await t.tap(find.byKey(const ValueKey('split-line-l2')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('split-below-paid')), findsNothing);
      expect(submit(t).onPressed, isNotNull);
      expect(api.splits, isEmpty);
    });

    testWidgets('không quyền giá: chỉ số dòng, không tiền', (t) async {
      await pump(
        t,
        _order(
          lines: [
            for (final l in _lines)
              OrderLine(
                id: l.id,
                name: l.name,
                kind: l.kind,
                quantity: l.quantity,
                serial: l.serial,
                unitId: l.unitId,
              ),
          ],
        ),
      );
      await openSheet(t);
      await t.tap(find.byKey(const ValueKey('split-line-l1')));
      await t.pumpAndSettle();
      final sheet = find.byType(SplitOrderSheet);
      Finder inSheet(Finder f) => find.descendant(of: sheet, matching: f);
      expect(inSheet(find.text('1 dòng')), findsOneWidget);
      expect(inSheet(find.text('3 dòng')), findsOneWidget);
      expect(inSheet(find.textContaining('₫')), findsNothing);
    });

    testWidgets('đơn đã giao hoặc API cũ (không lines): không Tách đơn', (
      t,
    ) async {
      await pump(t, _order(status: OrderStatus.delivered));
      await t.tap(find.byKey(const ValueKey('order-more')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('order-split')), findsNothing);
      expect(find.byKey(const ValueKey('order-print')), findsOneWidget);
    });
  });

  group('OrderSplitPlan', () {
    test('một dòng cây không tách được; hàng mới ×3 tách được', () {
      expect(OrderSplitPlan.possible([_lines.first]), isFalse);
      expect(OrderSplitPlan.possible([_lines.last]), isTrue);
      expect(OrderSplitPlan.possible(const []), isFalse);
    });

    test('chọn đủ số lượng của dòng → đi nguyên dòng, không gửi quantity', () {
      var p = const OrderSplitPlan(lines: _lines, picked: {});
      p = p.toggle(_lines[3]).withQty(_lines[3], 3);
      expect(p.body, [
        {'line_id': 'l4'},
      ]);
      expect(p.stayCount, 3);
    });
  });

  group('Phiếu in', () {
    PrintFonts fonts() {
      pw.Font font(String f) => pw.Font.ttf(
        ByteData.sublistView(File('assets/fonts/$f').readAsBytesSync()),
      );
      return PrintFonts(
        base: font('BeVietnamPro-Regular.ttf'),
        bold: font('BeVietnamPro-SemiBold.ttf'),
      );
    }

    test('dòng có serial, khách có SĐT, tiền đủ số', () {
      final slip = OrderSlip.of(
        _order(),
        company: 'Viomni Demo',
        date: DateTime(2026, 12, 1),
      );
      expect(slip.customerPhone, '0912 345 678');
      expect(slip.lines.first.detail, 'Serial 3156821');
      expect(slip.lines[1].detail, 'Serial 2871140');
      expect(slip.lines[3].detail, 'Hàng mới chờ lô · 12.500.000/chiếc');
      expect(OrderSlip.qty(slip.lines[3].qty), '3');
      expect(slip.lines[3].amount, 37500000);
      expect(slip.priced, isTrue);
      expect(OrderSlip.vnd(slip.remaining), '146.000.000 ₫');
      expect(slip.initial, 'V');
      expect(slip.fileName, 'DH-0241.pdf');
    });

    test('API cũ (không lines): in cây + serial từ /units', () {
      final slip = OrderSlip.of(
        _order(lines: const []),
        company: '',
        date: _today,
      );
      expect(slip.lines.map((l) => l.detail), [
        'Serial 3156821',
        'Serial 2871140',
      ]);
      expect(slip.company, 'Viomni');
    });

    test('dựng PDF A5 một trang có phông tiếng Việt', () async {
      final slip = OrderSlip.of(
        _order(),
        company: 'Viomni Demo',
        date: DateTime(2026, 12, 1),
      );
      final bytes = await buildOrderSlipPdf(
        slip,
        fonts: fonts(),
        compress: false,
      );
      final raw = latin1.decode(bytes);
      expect(raw.startsWith('%PDF'), isTrue);
      expect(RegExp(r'/Count 1\b').hasMatch(raw), isTrue);
      // Phông nhúng (không dùng Helvetica — thiếu dấu tiếng Việt).
      expect(raw.contains('/FontFile2'), isTrue);
      expect(raw.contains('/Helvetica'), isFalse);
      // A5 dọc: 420 × 595 pt.
      expect(
        RegExp(r'/MediaBox\s*\[0 0 419\.5\d* 595\.2\d*\]').hasMatch(raw),
        isTrue,
      );
    });
  });
}
