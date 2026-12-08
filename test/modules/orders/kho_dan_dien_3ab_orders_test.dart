import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/modules/inventory/presentation/widgets/sell_sheet.dart';
import 'package:omni_app/modules/orders/application/orders_providers.dart';
import 'package:omni_app/modules/orders/domain/order_list.dart';
import 'package:omni_app/modules/orders/domain/order_units.dart';
import 'package:omni_app/modules/orders/presentation/order_units_page.dart';

/// Đơn hàng theo Kho Đợt 3a (API #202) và Đàn điện Đợt 3b (API #204):
/// đơn không cây sẵn sàng giao, đợt thu "Thu cũ đổi mới", 422 khách đại lý,
/// "Yêu cầu với đàn điện" và cờ Lỗi / Không thấy đã xác nhận trên dòng cây.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  group('3a KH-10: sẵn sàng giao khi đơn không có cây', () {
    test('Đã chốt, không cây, không dòng chờ → Sẵn sàng giao', () {
      const o = OrderUnits(
        code: 'DH-1',
        customerName: 'A',
        units: [],
        status: OrderStatus.processing,
      );
      expect(o.ready, isTrue);
      expect(o.stage, OrderStage.ready);
    });

    test('còn dòng chờ hàng → chưa sẵn sàng', () {
      const o = OrderUnits(
        code: 'DH-1',
        customerName: 'A',
        units: [],
        status: OrderStatus.processing,
        pending: [
          OrderPendingLine(
            lineId: 'l1',
            name: 'YAMAHA U1',
            kind: OrderPendingKind.lot,
          ),
        ],
      );
      expect(o.ready, isFalse);
    });

    test('đơn Mới không cây → không phải Sẵn sàng giao', () {
      const o = OrderUnits(code: 'DH-1', customerName: 'A', units: []);
      expect(o.ready, isFalse);
      expect(o.stage, OrderStage.newOrder);
    });

    test('danh sách: units_progress.ready = true khi total = 0', () {
      final r = OrderRow.fromJson(const {
        'id': 'o1',
        'code': 'DH-1',
        'status': 'processing',
        'units_progress': {'total': 0, 'done': 0, 'ready': true},
      });
      expect(r.stage, OrderStage.ready);
    });
  });

  group('3a KH-25: đợt thu trade_in', () {
    test('đọc nhãn + mã phiếu mua; không chọn được khi ghi thu', () {
      final p = OrderPayment.fromJson(const {
        'id': 'p1',
        'amount': 5000000,
        'method': 'trade_in',
        'source': {
          'type': 'kho_purchase',
          'id': 'k1',
          'code': 'PM-0028',
          'pay_id': 'x',
        },
      });
      expect(p.method, PaymentMethod.tradeIn);
      expect(p.method.label, 'Thu cũ đổi mới');
      expect(p.sourceCode, 'PM-0028');
      expect(p.fromKho, isTrue);
      expect(PaymentMethod.recordable, isNot(contains(PaymentMethod.tradeIn)));
      // Đợt thu thường: không nguồn.
      final cash = OrderPayment.fromJson(const {
        'id': 'p2',
        'amount': 1,
        'method': 'cash',
        'source': null,
      });
      expect(cash.fromKho, isFalse);
      expect(cash.sourceCode, isNull);
    });
  });

  group('3a KH-11: 422 khách đại lý', () {
    test('ghép mọi câu của unit_ids và items.N.qty', () {
      const e = ValidationException(
        'Cây A chỉ bán lẻ. (and 2 more errors)',
        errors: {
          'unit_ids': ['Cây A chỉ bán lẻ.', 'Cây B chỉ bán lẻ.'],
          'items.0.qty': ['Mã X chỉ còn 1 chiếc cho đại lý.'],
        },
      );
      expect(
        sellErrorText(e),
        'Cây A chỉ bán lẻ.\nCây B chỉ bán lẻ.\nMã X chỉ còn 1 chiếc cho đại lý.',
      );
    });

    test('422 trường khác / 403 / lỗi lạ: câu của server hoặc câu chung', () {
      const other = ValidationException(
        'Khách không hợp lệ.',
        errors: {
          'customer_id': ['Khách không hợp lệ.'],
        },
      );
      expect(sellErrorText(other), 'Khách không hợp lệ.');
      expect(
        sellErrorText(const ForbiddenException('Bạn không có quyền.')),
        'Bạn không có quyền.',
      );
      expect(sellErrorText(StateError('x')), 'Không lưu được. Thử lại sau.');
    });
  });

  group('3b: đàn điện trên đơn', () {
    test('ep_fault: chỉ cờ Lỗi / Không thấy; ghi chú sau nhãn', () {
      final u = OrderUnit.fromJson(const {
        'id': 'u1',
        'label': 'ROLAND HP704',
        'bucket': 'issue',
        'ep_fault': {'st': 'error', 'note': 'loa rè', 'task_id': 't9'},
      });
      expect(u.epFault?.text, 'Lỗi: loa rè');
      expect(u.taskId, 't9');
      expect(
        OrderUnitEpFault.parse(const {'st': 'missing', 'note': ''})?.text,
        'Không thấy',
      );
      expect(OrderUnitEpFault.parse(const {'st': 'ready'}), isNull);
      expect(OrderUnitEpFault.parse(null), isNull);
    });

    test('summary.ep → "2 dựng đàn · 1 chưa chọn"', () {
      final s = OrderEpSummary.parse(const {
        'dung': 2,
        'k2': 0,
        'kall': 0,
        'none': 1,
      });
      expect(s?.text, '2 dựng đàn · 1 chưa chọn');
      expect(s?.total, 3);
      expect(OrderEpSummary.parse(null), isNull);
    });
  });

  testWidgets(
    'chi tiết đơn: Yêu cầu với đàn điện, dòng Lỗi đã xác nhận, đợt thu cũ đổi mới',
    (t) async {
      t.view.physicalSize = const Size(390, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final order = OrderUnits(
        code: 'DH-3',
        customerName: 'Phạm Minh Đức',
        value: 30000000,
        paid: 5000000,
        status: OrderStatus.processing,
        epSummary: const OrderEpSummary(counts: {'dung': 2}, none: 1),
        payments: [
          OrderPayment.fromJson(const {
            'id': 'p1',
            'amount': 5000000,
            'paid_at': '2026-12-03',
            'method': 'trade_in',
            'source': {'type': 'kho_purchase', 'code': 'PM-0028'},
          }),
        ],
        units: [
          OrderUnit.fromJson(const {
            'id': 'u1',
            'label': 'ROLAND HP704',
            'serial': 'Z123',
            'bucket': 'issue',
            'ep_fault': {'st': 'error', 'note': 'loa rè'},
          }),
        ],
      );
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            orderUnitsProvider('o1').overrideWith((ref) async => order),
          ],
          child: const MaterialApp(home: OrderUnitsPage(orderId: 'o1')),
        ),
      );
      await t.pumpAndSettle();

      expect(find.text('Z123 · Lỗi: loa rè'), findsOneWidget);
      final ep = find.byKey(const ValueKey('order-ep-request'));
      await t.scrollUntilVisible(ep, 200);
      expect(find.text('Yêu cầu với đàn điện'), findsOneWidget);
      expect(find.text('2 dựng đàn · 1 chưa chọn'), findsOneWidget);
      expect(find.textContaining('Thu cũ đổi mới · PM-0028'), findsOneWidget);
    },
  );

  testWidgets('đơn không có đàn điện: không có dòng Yêu cầu', (t) async {
    t.view.physicalSize = const Size(390, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    const order = OrderUnits(
      code: 'DH-4',
      customerName: 'B',
      units: [],
      status: OrderStatus.processing,
      epSummary: OrderEpSummary(),
    );
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          orderUnitsProvider('o1').overrideWith((ref) async => order),
        ],
        child: const MaterialApp(home: OrderUnitsPage(orderId: 'o1')),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('order-ep-request')), findsNothing);
    expect(find.byKey(const ValueKey('order-stage')), findsOneWidget);
    expect(find.text('Sẵn sàng giao'), findsWidgets);
  });
}
