import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/core/network/api_envelope.dart';
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/inventory/domain/inventory_permissions.dart';
import 'package:omni_app/modules/quotes/application/quotes_providers.dart';
import 'package:omni_app/modules/quotes/domain/quote.dart';
import 'package:omni_app/modules/quotes/presentation/quote_detail_page.dart';
import 'package:omni_app/modules/quotes/presentation/quotes_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

import '../inventory/order_draft_server.dart';

/// Báo giá trên app (Bản Chính đợt 2): danh sách theo trạng thái máy chủ đếm,
/// chi tiết sửa món / gia hạn / ghi khách trả lời / lên đơn, theo quyền.
final _today = DateTime(2026, 12, 17);

Map<String, dynamic> _unit(
  String id,
  String name,
  int price, {
  String state = 'ok',
}) => {
  'id': 'l-$id',
  'item_ref': {'kind': 'unit', 'id': id},
  'name': name,
  'serial': 'SR-$id',
  'qty': 1,
  'unit_price': price,
  'availability': {'state': state},
};

Map<String, dynamic> _quote({
  String id = 'q1',
  String status = 'sent',
  List<Map<String, dynamic>>? lines,
  Map<String, dynamic> extra = const {},
}) {
  final items = lines ?? [_unit('u1', 'YAMAHA U3H', 35500000)];
  return {
    'id': id,
    'quote_no': 'BG-$id',
    'status': status,
    'customer_name': 'Nguyễn Thị Lan',
    'price_mode': 'retail',
    'vat_mode': 'none',
    'total_amount': items.fold<int>(
      0,
      (s, l) => s + (l['qty'] as int) * (l['unit_price'] as int),
    ),
    'line_items': items,
    'valid_until': '2026-12-20T00:00:00Z',
    'created_at': '2026-12-13T03:00:00Z',
    ...extra,
  };
}

class _Api extends QuotesApi {
  _Api(this.rows) : super(ApiClient(Dio()));

  final List<Map<String, dynamic>> rows;
  final calls = <(String, Object?)>[];
  Object? fail;

  @override
  Future<Paged<Quote>> list({
    QuoteStatus? status,
    String? search,
    int page = 1,
    int perPage = 50,
  }) async {
    final hit = [
      for (final r in rows)
        if (status == null || r['status'] == status.name) Quote.fromJson(r),
    ];
    return Paged(
      items: hit.take(perPage).toList(),
      pagination: ApiPagination(
        currentPage: 1,
        lastPage: hit.length > perPage ? 2 : 1,
        perPage: perPage,
        total: hit.length,
      ),
    );
  }

  @override
  Future<Quote> get(String id) async =>
      Quote.fromJson(rows.firstWhere((r) => r['id'] == id));

  Quote _hit(String name, [Object? body]) {
    calls.add((name, body));
    if (fail case final e?) throw e;
    return Quote.fromJson(rows.first);
  }

  @override
  Future<Quote> update(String id, Map<String, Object?> body) async {
    final q = _hit('update', body);
    rows.first.addAll(body.cast<String, dynamic>());
    return q;
  }

  @override
  Future<Quote> approve(String id) async => _hit('approve');

  @override
  Future<Quote> reject(String id, String reason) async {
    final q = _hit('reject', reason);
    rows.first.addAll({'status': 'rejected', 'rejected_reason': reason});
    return q;
  }
}

const _all = {
  'crm.quotes.read.all',
  'crm.quotes.create',
  'crm.quotes.update',
  'crm.quotes.delete',
  'crm.quotes.approve',
  'orders.read',
};

void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  Future<_Api> pump(
    WidgetTester t,
    Widget home,
    List<Map<String, dynamic>> rows, {
    Set<String> perms = _all,
    InventoryPerms kho = const InventoryPerms(
      read: true,
      reserve: true,
      sell: true,
    ),
    DraftServer? draft,
  }) async {
    t.view.physicalSize = const Size(390, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final api = _Api(rows);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          quotesApiProvider.overrideWithValue(api),
          apiClientProvider.overrideWith(
            (_) => (draft ?? DraftServer()).client(),
          ),
          sessionProvider.overrideWithValue(const Session.restoring()),
          accessProvider.overrideWithValue(AccessPolicy(perms)),
          inventoryPermsProvider.overrideWithValue(kho),
          inventoryTodayProvider.overrideWithValue(_today),
        ],
        child: MaterialApp(home: home),
      ),
    );
    await t.pumpAndSettle();
    return api;
  }

  Future<void> tap(WidgetTester t, String key) async {
    await t.tap(find.byKey(ValueKey(key)));
    await t.pumpAndSettle();
  }

  group('Quote', () {
    test('hạn còn lại tính theo ngày; đã có kết quả thì không ghi', () {
      Quote q(String until, [String status = 'sent']) =>
          Quote.fromJson(_quote(status: status, extra: {'valid_until': until}));
      expect(q('2026-12-20').left(_today), 'Còn 3 ngày');
      expect(q('2026-12-17').left(_today), 'Hết hạn hôm nay');
      expect(q('2026-12-10', 'expired').left(_today), 'Hết hạn 10/12');
      expect(q('2026-12-20', 'accepted').left(_today), isNull);
    });

    test('báo giá cũ chỉ có description và tổng tiền vẫn đọc được', () {
      final old = Quote.fromJson({
        'id': 'q',
        'title': 'Báo giá đàn',
        'status': 'lạ',
        'total_amount': 1000,
        'line_items': [
          {'description': 'Đàn cũ', 'qty': 0},
        ],
      });
      expect(old.status, QuoteStatus.draft);
      expect(old.lines.single.name, 'Đàn cũ');
      expect(old.lines.single.qty, 1);
      expect(old.lines.single.gone, isFalse);
    });

    test('sửa một món giữ nguyên trường app không biết, bỏ tình trạng kho', () {
      final l = QuoteLine({
        ..._unit('u1', 'YAMAHA U3H', 1),
        'ep_request': 'k2',
      });
      expect(l.copyWith(unitPrice: 5).body, {
        'id': 'l-u1',
        'item_ref': {'kind': 'unit', 'id': 'u1'},
        'name': 'YAMAHA U3H',
        'serial': 'SR-u1',
        'qty': 1,
        'unit_price': 5,
        'ep_request': 'k2',
      });
    });

    test('sao bản mới: không mang số, hạn, id dòng', () {
      final body = Quote.fromJson(_quote()).copyBody();
      expect(body.keys, isNot(contains('quote_no')));
      expect(body.keys, isNot(contains('valid_until')));
      final line = (body['line_items']! as List).single as Map;
      expect(line.containsKey('id'), isFalse);
      expect(line.containsKey('availability'), isFalse);
      expect(line['item_ref'], {'kind': 'unit', 'id': 'u1'});
    });
  });

  testWidgets('danh sách: số đếm, tổng đang chờ, món đã bán', (t) async {
    await pump(t, const QuotesPage(), [
      _quote(extra: {'owner_name': 'Trung Nguyên'}),
      _quote(
        id: 'q2',
        lines: [
          _unit('u2', 'YAMAHA U1A', 27500000, state: 'sold'),
          _unit('u3', 'YAMAHA U3H', 32500000),
        ],
        extra: {'unavailable_count': 1, 'owner_name': 'Minh Anh'},
      ),
      _quote(
        id: 'q3',
        status: 'accepted',
        extra: {
          'order_id': 'o1',
          'order_code': 'DH-0148',
          'owner_name': 'Trung Nguyên',
        },
      ),
    ]);
    expect(find.bySemanticsLabel('Tất cả, 3'), findsOneWidget);
    expect(find.bySemanticsLabel('Đã gửi, 2'), findsOneWidget);
    // 35.500.000 + 60.000.000 (báo giá đã đồng ý không còn chờ).
    expect(find.text('95.500.000 ₫'), findsOneWidget);
    expect(
      find.text(
        'BG-q1 · Lập 13/12 · YAMAHA U3H\nHạn 20/12 (còn 3 ngày) · Trung Nguyên',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'BG-q2 · Lập 13/12 · YAMAHA U1A và 1\u00a0món\n1 món đã bán\nHạn 20/12 (còn 3 ngày) · Minh Anh',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'BG-q3 · Lập 13/12 · YAMAHA U3H\nĐã lên đơn DH-0148 · Trung Nguyên',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('quotes-create')), findsOneWidget);
  });

  testWidgets('danh sách: thiếu quyền tạo hoặc quyền xem kho → không nút +', (
    t,
  ) async {
    await pump(t, const QuotesPage(), [], perms: const {'crm.quotes.read.own'});
    expect(find.byKey(const ValueKey('quotes-create')), findsNothing);
    expect(find.text('Chưa có báo giá nào'), findsOneWidget);
    expect(find.text('Soạn báo giá'), findsNothing);

    await pump(t, const QuotesPage(), [], kho: const InventoryPerms());
    expect(find.byKey(const ValueKey('quotes-create')), findsNothing);
  });

  const detail = QuoteDetailPage(quoteId: 'q1');

  DraftServer drafts() =>
      DraftServer()..quotes['q1'] = {..._quote(), 'customer_id': 'c1'};

  testWidgets('chuyển thành đơn: hàng vào đơn đang soạn, báo giá chưa đổi', (
    t,
  ) async {
    final draft = drafts();
    final api = await pump(t, detail, [_quote()], draft: draft);
    expect(find.text('Chuyển thành đơn'), findsOneWidget);
    await tap(t, 'quote-convert');
    expect(draft.draft.fields['quote_id'], 'q1');
    expect(draft.draft.fields['customer_id'], 'c1');
    expect(draft.draft.fields['lines'], hasLength(1));
    expect(api.calls, isEmpty);
  });

  testWidgets('đang soạn đơn khác: hỏi trước khi thay, Giữ lại thì không đổi', (
    t,
  ) async {
    final draft = drafts()
      ..draft.change({
        'lines': [
          {'key': 'k', 'unit_id': 'u2'},
        ],
      });
    await pump(t, detail, [_quote()], draft: draft);
    await tap(t, 'quote-convert');
    expect(find.text('Thay đơn đang soạn?'), findsOneWidget);
    await t.tap(find.text('Giữ lại'));
    await t.pumpAndSettle();
    expect(draft.draft.fields['quote_id'], isNull);

    await tap(t, 'quote-convert');
    await t.tap(find.text('Thay bằng BG-q1'));
    await t.pumpAndSettle();
    expect(draft.draft.fields['quote_id'], 'q1');
  });

  testWidgets('đã thành đơn: nút Mở đơn, khoá sửa món', (t) async {
    await pump(t, detail, [
      _quote(
        status: 'accepted',
        extra: {'order_id': 'o1', 'order_code': 'DH-0148'},
      ),
    ]);
    expect(find.text('Mở DH-0148'), findsOneWidget);
    expect(find.byKey(const ValueKey('quote-line-add')), findsNothing);
  });

  testWidgets('không có quyền bán: không nút Chuyển thành đơn', (t) async {
    await pump(t, detail, [_quote()], kho: const InventoryPerms(read: true));
    expect(find.byKey(const ValueKey('quote-convert')), findsNothing);
  });

  testWidgets('có món đã bán: băng đỏ, bỏ món là hết', (t) async {
    final api = await pump(t, detail, [
      _quote(
        lines: [
          _unit('u2', 'YAMAHA U1A', 27500000, state: 'sold'),
          _unit('u3', 'YAMAHA U3H', 32500000),
        ],
      ),
    ]);
    expect(find.byKey(const ValueKey('quote-gone')), findsOneWidget);
    expect(find.text('SR-u2\nĐã có người mua'), findsOneWidget);

    await tap(t, 'quote-line-0');
    await tap(t, 'quote-line-remove');
    final (name, body) = api.calls.single;
    expect(name, 'update');
    final lines = (body! as Map)['line_items'] as List;
    expect(lines, hasLength(1));
    expect((lines.single as Map)['name'], 'YAMAHA U3H');
    expect((lines.single as Map).containsKey('availability'), isFalse);
    expect(find.byKey(const ValueKey('quote-gone')), findsNothing);
  });

  testWidgets('món duy nhất: không có nút bỏ món', (t) async {
    await pump(t, detail, [_quote()]);
    await tap(t, 'quote-line-0');
    expect(find.byKey(const ValueKey('quote-line-price')), findsOneWidget);
    expect(find.byKey(const ValueKey('quote-line-remove')), findsNothing);
  });

  testWidgets('hết hạn: gia hạn 7 ngày kể từ hôm nay', (t) async {
    final api = await pump(t, detail, [
      _quote(status: 'expired', extra: {'valid_until': '2026-12-10'}),
    ]);
    await tap(t, 'quote-renew');
    expect(api.calls.single.$1, 'update');
    expect(api.calls.single.$2, {'valid_until': '2026-12-24'});
  });

  testWidgets('khách từ chối: bắt buộc lý do, rồi nút Soạn lại', (t) async {
    final api = await pump(t, detail, [_quote()]);
    await tap(t, 'quote-more');
    await tap(t, 'quote-menu-reject');
    await tap(t, 'quote-reject-save');
    expect(find.text('Nhập lý do khách từ chối.'), findsOneWidget);
    expect(api.calls, isEmpty);

    await t.enterText(
      find.byKey(const ValueKey('quote-reject-reason')),
      ' Giá cao ',
    );
    await tap(t, 'quote-reject-save');
    expect(api.calls.single, ('reject', 'Giá cao'));
    expect(find.byKey(const ValueKey('quote-rejected')), findsOneWidget);
    expect(find.byKey(const ValueKey('quote-redo')), findsOneWidget);
  });

  testWidgets('máy chủ từ chối: báo đúng câu, báo giá giữ nguyên', (t) async {
    // Báo giá vừa bị xoá ở máy khác.
    await pump(t, detail, [_quote()]);
    await tap(t, 'quote-convert');
    expect(find.text('Không tìm thấy báo giá.'), findsOneWidget);
    expect(find.byKey(const ValueKey('quote-convert')), findsOneWidget);
  });

  testWidgets('chỉ đọc: không nút đáy, không sửa món, ⋮ chỉ bản in', (t) async {
    await pump(t, detail, [_quote()], perms: const {'crm.quotes.read.all'});
    expect(find.byKey(const ValueKey('quote-dock')), findsNothing);
    expect(find.byKey(const ValueKey('quote-line-add')), findsNothing);
    await tap(t, 'quote-line-0');
    expect(find.byKey(const ValueKey('quote-line-price')), findsNothing);
    await tap(t, 'quote-more');
    expect(find.byKey(const ValueKey('quote-menu-print')), findsOneWidget);
    for (final id in ['approve', 'reject', 'convert', 'copy', 'delete']) {
      expect(find.byKey(ValueKey('quote-menu-$id')), findsNothing);
    }
  });
}
