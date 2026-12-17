import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/network/active_tenant.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/inventory/application/order_draft_sync.dart';
import 'package:omni_app/modules/inventory/data/order_draft_api.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

import 'fake_inventory_api.dart';
import 'order_draft_server.dart';

/// Giỏ soạn đơn dùng chung giữa các máy (Bản Chính đợt 4A): gom rồi gửi, máy
/// khác đổi thì áp lại, không mất dòng của bên nào.
void main() {
  late DraftServer server;
  late ProviderContainer c;
  late FakeInventoryApi inventory;

  OrderDraftState state() => c.read(orderDraftProvider);
  OrderDraftController draft() => c.read(orderDraftProvider.notifier);
  Future<void> wait([int ms = 520]) =>
      Future<void>.delayed(Duration(milliseconds: ms));
  DraftPick unit(String id, {int price = 35000000}) => (
    line: DraftLine.unit(id),
    hint: DraftLineInfo(
      kind: DraftKind.unit,
      label: 'Cây $id',
      suggestedPrice: price,
    ),
  );
  List<String?> onServer() => [
    for (final l in server.draft.fields['lines'] as List)
      (l as Map)['unit_id'] as String?,
  ];

  setUp(() {
    server = DraftServer();
    inventory = FakeInventoryApi();
    c = ProviderContainer(
      overrides: [
        apiClientProvider.overrideWith((_) => server.client()),
        inventoryApiProvider.overrideWithValue(inventory),
        sessionProvider.overrideWithValue(const Session.restoring()),
      ],
    )..listen(orderDraftProvider, (_, _) {});
    addTearDown(c.dispose);
  });

  test('thêm hàng hiện ngay bằng gợi ý, gom một lượt gửi', () async {
    await draft().load();
    draft().add([unit('u1')]);
    draft().add([unit('u2', price: 25000000)]);
    draft().apply(DraftOps.customer('c1'));
    expect(state().rows.map((r) => (r.label, r.price)), [
      ('Cây u1', 35000000),
      ('Cây u2', 25000000),
    ]);
    expect(state().dirty, isTrue);
    expect(server.count('PUT /order-draft'), 0);

    await wait();
    expect(server.count('PUT /order-draft'), 1);
    expect(state().dirty, isFalse);
    // Số và tên theo máy chủ.
    expect(state().rows.first.label, 'YAMAHA U1H');
    expect(state().server!.totals.total, 60000000);
    expect(state().server!.customer!.name, 'Nguyễn Hà');
  });

  test('món đã có trong giỏ không thêm lần hai', () async {
    await draft().load();
    draft()
      ..add([unit('u1')])
      ..add([unit('u1')]);
    expect(state().fields.lines, hasLength(1));
  });

  test('máy khác vừa đổi: giữ dòng của cả hai bên và báo dòng mới', () async {
    await draft().load();
    draft().add([unit('u1')]);
    await wait();
    server.draft.change({
      'lines': [
        ...server.draft.fields['lines'] as List,
        {'key': 'web-1', 'unit_id': 'u2'},
      ].cast<Map<String, dynamic>>(),
    });
    draft().apply(
      DraftOps.patch(
        state().fields.lines.single.key,
        (l) => l.copyWith(unitPrice: () => 33000000),
      ),
    );
    await wait();
    expect(onServer(), ['u1', 'u2']);
    expect(state().rows.map((r) => r.price), [33000000, 25000000]);
    expect(state().moved, {'web-1'});
    expect(state().error, isNull);
    draft().dismiss();
    expect(state().moved, isNull);
  });

  test('mất mạng: thao tác còn giữ, có mạng thì gửi tiếp', () async {
    await draft().load();
    server.before = (o) => throw offline(o);
    draft().add([unit('u1')]);
    await wait();
    expect(state().unsaved, isTrue);
    expect(state().refused, isFalse);
    expect(state().rows.single.label, 'Cây u1');

    server.before = null;
    await draft().flush();
    expect(state().unsaved, isFalse);
    expect(onServer(), ['u1']);
  });

  test('máy chủ từ chối nội dung: bỏ thao tác, về bản máy chủ', () async {
    await draft().load();
    draft().add([unit('u1')]);
    await wait();
    server.reject = 'Giá bán không hợp lệ.';
    draft().apply(
      DraftOps.patch(
        state().fields.lines.single.key,
        (l) => l.copyWith(unitPrice: () => -1),
      ),
    );
    await wait();
    expect(state().refused, isTrue);
    expect(state().unsaved, isFalse);
    expect((state().error! as AppException).message, 'Giá bán không hợp lệ.');
    expect(state().dirty, isFalse);
    expect(state().rows.single.price, 35000000);
  });

  test('tạo đơn: mỗi nhóm hàng một đơn, giỏ trống lại', () async {
    await draft().load();
    draft()
      ..apply(DraftOps.customer('c1'))
      ..add([
        unit('u1'),
        (
          line: DraftLine.lotUnit('L1', 'a'),
          hint: const DraftLineInfo(kind: DraftKind.lot, label: 'YUS1'),
        ),
      ])
      ..apply(
        (f) => f.copyWith(deposit: () => const DraftDeposit(amount: 50000000)),
      );
    final s = await draft().flush();
    expect(s.groups.map((g) => (g.lot?.code, g.total, g.deposit)), [
      (null, 35000000, 35000000),
      ('EP 64', 40000000, 15000000),
    ]);
    final before = c.read(inventoryRevisionProvider);
    final orders = await draft().place();
    expect(orders!.map((o) => (o.value, o.waiting)), [
      (35000000, true),
      (40000000, true),
    ]);
    expect(c.read(inventoryRevisionProvider), greaterThan(before));
    expect(state().fields.isEmpty, isTrue);
    expect(state().moved, isNull);
  });

  test('giỏ vừa đổi ở máy khác lúc tạo: không tạo, hiện giỏ mới', () async {
    await draft().load();
    draft()
      ..apply(DraftOps.customer('c1'))
      ..add([unit('u1')]);
    await draft().flush();
    server.draft.change({'customer_id': 'd1'});
    expect(await draft().place(), isNull);
    expect(server.draft.placedAt, isEmpty);
    expect(state().fields.customerId, 'd1');
    expect(state().placed, isNull);
    expect(state().moved, isNotNull);
  });

  test('đã tạo đơn ở máy khác: báo các đơn đó, bỏ thao tác cũ', () async {
    await draft().load();
    draft()
      ..apply(DraftOps.customer('c1'))
      ..add([unit('u1')]);
    final rev = (await draft().flush()).rev;
    await OrderDraftApi(server.client()).place(rev);
    draft().add([unit('u2')]);
    await wait();
    expect(state().placed!.single.code, startsWith('DH-'));
    expect(state().fields.isEmpty, isTrue);
    expect(onServer(), isEmpty);
  });

  test('báo giá vào giỏ: giỏ đang có hàng thì phải chọn thay', () async {
    server.quotes['q1'] = {
      'id': 'q1',
      'customer_id': 'd1',
      'price_mode': 'custom',
      'line_items': [
        {
          'item_ref': {'kind': 'unit', 'id': 'u2'},
          'qty': 1,
          'unit_price': 19000000,
        },
        {
          'item_ref': {'kind': 'lot', 'id': 'L1:b'},
          'qty': 1,
          'unit_price': 35000000,
        },
      ],
    };
    await draft().load();
    draft().add([unit('u1')]);
    await wait();
    await expectLater(
      draft().takeQuote('q1'),
      throwsA(
        isA<RequestRejectedException>().having(
          (e) => e.reason,
          'reason',
          draftInUse,
        ),
      ),
    );
    expect(onServer(), ['u1']);

    await draft().takeQuote('q1', replace: true);
    expect(state().fields.quoteId, 'q1');
    expect(state().fields.priceMode, DraftPrice.custom);
    expect(state().rows.map((r) => r.price), [19000000, 35000000]);
    expect(state().server!.groups, hasLength(2));
  });

  test('lưu thành báo giá rồi trống giỏ', () async {
    await draft().load();
    draft()
      ..apply(DraftOps.customer('c1'))
      ..add([unit('u1')]);
    expect((await draft().saveAsQuote()).no, 'BG-0001');
    expect(inventory.quotes.single['customer_id'], 'c1');
    expect(state().fields.isEmpty, isTrue);
  });

  test('đổi công ty: giỏ cũ không còn trên màn', () async {
    await draft().load();
    draft().add([unit('u1')]);
    await wait();
    c.read(activeTenantIdProvider.notifier).state = 't2';
    expect(state().rows, isEmpty);
    expect(state().server, isNull);
  });

  test('đổi khách: bảng giá theo khách mới, bỏ báo giá và cơ hội cũ', () {
    const f = DraftFields(
      customerId: 'c1',
      priceMode: DraftPrice.retail,
      quoteId: 'q1',
      opportunityId: 'o1',
    );
    final next = DraftOps.customer('d1')(f);
    expect(
      (next.customerId, next.priceMode, next.quoteId, next.opportunityId),
      ('d1', null, null, null),
    );
    expect(DraftOps.customer('c1')(f), same(f));
  });
}
