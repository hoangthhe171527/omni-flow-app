import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/inventory/application/kho_providers.dart';
import 'package:omni_app/modules/inventory/domain/inventory_models.dart';
import 'package:omni_app/modules/notifications/application/push_notifications.dart';
import 'package:omni_app/modules/warranty/application/warranty_providers.dart';
import 'package:omni_app/modules/warranty/presentation/claim_page.dart';
import 'package:omni_app/modules/warranty/presentation/customer_units_section.dart';
import 'package:omni_app/modules/warranty/presentation/warranty_page.dart';
import 'package:omni_app/modules/warranty/presentation/widgets/order_claim_banners.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session_controller.dart';

import '../inventory/fake_inventory_api.dart';

/// Bảo hành (Bản Chính đợt 4B) trên phản hồi như `GET /kho/warranty/*`.
const _boss = {'warranty.read', 'warranty.write', 'warranty.manage'};

Map<String, dynamic> _unit(
  String id, {
  String state = 'in',
  String? until = '2027-12-10',
  int? left = 350,
  Map<String, dynamic>? open,
}) => {
  'id': id,
  'label': 'YAMAHA U1H',
  'serial': 'S-$id',
  'customer_id': 'c1',
  'customer_name': 'Nguyễn Hà',
  'customer_phone': '0903412778',
  'order_id': 'o1',
  'order_code': 'DH-0098',
  'delivered_on': '2026-12-10',
  'warranty_until': until,
  'days_left': left,
  'state': state,
  'open_claim': open,
};

Map<String, dynamic> _claim(
  String status, {
  bool covered = true,
  Map<String, Object?> extra = const {},
  Set<String> can = const {},
}) => {
  'id': 'b1',
  'code': 'BH-0003',
  'rev': 4,
  'status': status,
  'late': false,
  'unit_id': 'u1',
  'unit_label': 'YAMAHA U1H',
  'serial': 'S-u1',
  'order_id': 'o1',
  'order_code': 'DH-0098',
  'customer_id': 'c1',
  'customer_name': 'Nguyễn Hà',
  'customer_phone': '0903412778',
  'opened_on': '2026-12-14',
  'description': 'Phím La kẹt',
  'files': <Object>[],
  'in_warranty': covered,
  'customer_charge': 0,
  'charge_due': 0,
  'technician_fee': 0,
  'fee_due': 0,
  'unit_warranty_until': '2027-12-10',
  'events': [
    {
      'at': '2026-12-14T02:00:00Z',
      'action': 'opened',
      'by_name': 'Trần Minh',
      'amount': null,
    },
  ],
  'can': {for (final c in can) c: true},
  ...extra,
};

void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  Future<_Server> pump(
    WidgetTester t,
    Widget home, {
    Set<String> perms = _boss,
    void Function(_Server)? setUp,
  }) async {
    t.view.physicalSize = const Size(390, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final s = _Server();
    setUp?.call(s);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          warrantyApiProvider.overrideWithValue(WarrantyApi(ApiClient(s.dio))),
          inventoryApiProvider.overrideWithValue(FakeInventoryApi()),
          khoMoneyAccountsProvider.overrideWith(
            (ref) async => const [
              MoneyAccount(id: 'a1', name: 'Vietcombank'),
              MoneyAccount(id: 'a2', name: 'Tiền mặt'),
            ],
          ),
          inventoryTodayProvider.overrideWithValue(DateTime(2026, 12, 18, 9)),
          accessProvider.overrideWithValue(AccessPolicy(perms)),
        ],
        child: MaterialApp(home: home),
      ),
    );
    await t.pumpAndSettle();
    return s;
  }

  Finder key(String k) => find.byKey(ValueKey(k));
  Finder inKey(String k, String text) =>
      find.descendant(of: key(k), matching: find.textContaining(text));
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> typeMoney(WidgetTester t, String row, String digits) async {
    await tap(t, key(row));
    for (final d in digits.split('')) {
      await t.tap(find.widgetWithText(InkWell, d).last);
      await t.pump();
    }
    await tap(t, find.text('Xong'));
  }

  group('danh sách', () {
    testWidgets('đàn đã bán: ba số, số đếm từng viên, hạn từng cây', (t) async {
      final s = await pump(
        t,
        const WarrantyPage(),
        setUp: (s) => s.units = [
          _unit('u1'),
          _unit(
            'u2',
            state: 'soon',
            until: '2026-12-30',
            left: 12,
            open: {'id': 'b1', 'code': 'BH-0003'},
          ),
        ],
      );
      expect(inKey('warranty-summary', '12 gần hết'), findsOneWidget);
      expect(inKey('warranty-summary', '1 quá hẹn'), findsOneWidget);
      expect(inKey('warranty-unit-tabs', '64'), findsOneWidget);
      expect(find.text('65 CÂY'), findsOneWidget);
      expect(inKey('warranty-unit-u2', '30/12/2026'), findsOneWidget);
      expect(inKey('warranty-unit-u2', 'BH-0003 đang mở'), findsOneWidget);

      await tap(t, find.text('Gần hết').first);
      expect(s.lastQuery('/kho/warranty/units')['state'], 'soon');
    });

    testWidgets('yêu cầu: số tiền khách khi hết bảo hành, phí thợ tháng này', (
      t,
    ) async {
      await pump(
        t,
        const WarrantyPage(claims: true),
        setUp: (s) => s.claims = [
          _claim(
            'done',
            covered: false,
            extra: {'customer_charge': 900000, 'charge_due': 900000},
          ),
        ],
      );
      expect(
        inKey('warranty-claim-b1', 'Hết bảo hành, chưa thu 900.000'),
        findsOneWidget,
      );
      expect(find.textContaining('Phí thợ tháng này 800.000'), findsOneWidget);
      expect(key('warranty-filter'), findsOneWidget);
    });

    testWidgets('lọc theo thợ', (t) async {
      final s = await pump(t, const WarrantyPage(claims: true));
      await tap(t, key('warranty-filter'));
      await tap(t, find.text('Thợ Long'));
      expect(s.lastQuery('/kho/warranty/claims')['assignee_id'], 't1');
    });

    testWidgets('chỉ có quyền xem: không nút tạo, không lọc thợ, không phí', (
      t,
    ) async {
      await pump(
        t,
        const WarrantyPage(claims: true),
        perms: {'warranty.read'},
        setUp: (s) => s
          ..fee = false
          ..claims = [_claim('new')],
      );
      expect(key('warranty-create'), findsNothing);
      expect(key('warranty-filter'), findsNothing);
      expect(find.textContaining('Phí thợ'), findsNothing);
    });

    testWidgets('lỗi tải không hiện thành màn trống', (t) async {
      await pump(
        t,
        const WarrantyPage(),
        setUp: (s) => s.fail['/kho/warranty/units'] = (500, const {}),
      );
      expect(find.textContaining('Chưa có'), findsNothing);
      expect(find.text('Thử lại'), findsOneWidget);
    });
  });

  group('chi tiết yêu cầu', () {
    testWidgets(
      'Nhận xử lý: thiếu thợ thì báo, chọn xong gửi kèm bản đang xem',
      (t) async {
        final s = await pump(
          t,
          const ClaimPage(claimId: 'b1'),
          setUp: (s) => s.claim = _claim('new', can: {'assign', 'reject'}),
        );
        await tap(t, key('claim-do-assign'));
        await tap(t, key('claim-save'));
        expect(find.text('Chọn thợ.'), findsOneWidget);
        expect(s.writes, isEmpty);

        expect(inKey('claim-due', '20/12/2026'), findsOneWidget);
        await tap(t, key('claim-tech-t1'));
        await tap(t, key('claim-save'));
        final (path, body) = s.writes.single;
        expect(path, 'POST /kho/warranty/claims/b1/assign');
        expect(body, {'rev': 4, 'assignee_id': 't1', 'due_on': '2026-12-20'});
      },
    );

    testWidgets('Hoàn tất còn bảo hành: không thu khách', (t) async {
      final s = await pump(
        t,
        const ClaimPage(claimId: 'b1'),
        setUp: (s) => s.claim = _claim('in_progress', can: {'complete'}),
      );
      await tap(t, key('claim-do-complete'));
      await tap(t, key('claim-save'));
      expect(find.text('Nhập kết quả sửa.'), findsOneWidget);
      expect(key('claim-charge'), findsOneWidget);
      expect(key('claim-out-reason'), findsNothing);

      await t.enterText(key('claim-result'), 'Thay nỉ');
      await typeMoney(t, 'claim-fee', '300000');
      await tap(t, key('claim-save'));
      expect(s.writes.single.$2, {
        'rev': 4,
        'result': 'Thay nỉ',
        'technician_fee': 300000,
      });
    });

    testWidgets('Hoàn tất hết bảo hành: gửi tiền thu khách', (t) async {
      final s = await pump(
        t,
        const ClaimPage(claimId: 'b1'),
        setUp: (s) => s.claim = _claim(
          'in_progress',
          covered: false,
          can: {'complete'},
          extra: {'customer_charge': 900000},
        ),
      );
      await tap(t, key('claim-do-complete'));
      await t.enterText(key('claim-result'), 'Thay dây');
      await tap(t, key('claim-save'));
      expect(s.writes.single.$2['customer_charge'], 900000);
    });

    testWidgets('Thu tiền: lỗi ngày hiện dưới ô, tấm còn mở', (t) async {
      final s = await pump(
        t,
        const ClaimPage(claimId: 'b1'),
        setUp: (s) => s
          ..claim = _claim(
            'done',
            covered: false,
            can: {'collect', 'reopen'},
            extra: {'customer_charge': 900000, 'charge_due': 900000},
          )
          ..fail['/kho/warranty/claims/b1/collect'] = (
            422,
            {
              'success': false,
              'message': 'Tháng đã khoá sổ.',
              'errors': {
                'date': ['Tháng đã khoá sổ.'],
              },
            },
          ),
      );
      expect(key('claim-reopen'), findsOneWidget);
      expect(inKey('claim-charge-row', 'Chưa thu'), findsOneWidget);
      await tap(t, key('claim-do-collect'));
      await tap(t, key('claim-save'));
      expect(find.text('Chọn tài khoản.'), findsOneWidget);

      await tap(t, key('claim-account-a2'));
      await tap(t, key('claim-save'));
      expect(s.writes.single.$2, {
        'rev': 4,
        'account_id': 'a2',
        'date': '2026-12-18',
      });
      expect(inKey('claim-date', 'Tháng đã khoá sổ.'), findsOneWidget);
    });

    testWidgets('người khác vừa đổi (409): báo rồi đóng tấm, đọc lại', (
      t,
    ) async {
      final s = await pump(
        t,
        const ClaimPage(claimId: 'b1'),
        setUp: (s) => s
          ..claim = _claim('new', can: {'reject'})
          ..fail['/kho/warranty/claims/b1/reject'] = (
            409,
            {'success': false, 'message': 'Yêu cầu vừa được cập nhật.'},
          ),
      );
      final reads = s.reads('/kho/warranty/claims/b1');
      await tap(t, key('claim-reject'));
      await t.enterText(key('claim-reason'), 'Trùng');
      await tap(t, key('claim-save'));
      expect(find.text('Yêu cầu vừa được cập nhật.'), findsOneWidget);
      expect(key('claim-reason'), findsNothing);
      expect(s.reads('/kho/warranty/claims/b1'), greaterThan(reads));
    });

    testWidgets('còn cả tiền thu và phí thợ: hai nút đáy', (t) async {
      await pump(
        t,
        const ClaimPage(claimId: 'b1'),
        setUp: (s) => s.claim = _claim(
          'done',
          covered: false,
          can: {'collect', 'pay_fee'},
          extra: {
            'customer_charge': 900000,
            'charge_due': 900000,
            'technician_fee': 300000,
            'fee_due': 300000,
          },
        ),
      );
      expect(key('claim-do-payFee'), findsOneWidget);
      expect(key('claim-do-collect'), findsOneWidget);
      expect(key('claim-reopen'), findsNothing);
    });

    testWidgets('không được xem phí: không có dòng Phí trả thợ', (t) async {
      await pump(
        t,
        const ClaimPage(claimId: 'b1'),
        perms: {'warranty.read'},
        setUp: (s) => s.claim = _claim('in_progress')..remove('technician_fee'),
      );
      expect(key('claim-fee-row'), findsNothing);
      expect(key('claim-dock'), findsNothing);
    });
  });

  group('tạo yêu cầu', () {
    testWidgets('cây hết hạn: báo tính tiền, gửi báo giá', (t) async {
      final s = await pump(
        t,
        const WarrantyPage(),
        setUp: (s) => s.units = [
          _unit('u1', state: 'out', until: '2026-12-01', left: -17),
        ],
      );
      await tap(t, key('warranty-unit-u1'));
      await tap(t, key('warranty-unit-create'));
      expect(
        find.text('Hết hạn từ 01/12/2026. Sửa có tính tiền khách.'),
        findsOneWidget,
      );
      await tap(t, key('claim-create-save'));
      expect(find.text('Nhập mô tả lỗi.'), findsOneWidget);

      await t.enterText(key('claim-create-fault'), 'Đứt dây');
      await typeMoney(t, 'claim-create-charge', '500000');
      await tap(t, key('claim-create-save'));
      final (path, body) = s.writes.single;
      expect(path, 'POST /kho/warranty/claims');
      expect(body, {
        'unit_id': 'u1',
        'description': 'Đứt dây',
        'files': <Object>[],
        'customer_charge': 500000,
      });
    });

    testWidgets('chọn cây đang có yêu cầu mở: chỉ mở yêu cầu đó', (t) async {
      await pump(
        t,
        const WarrantyPage(),
        setUp: (s) => s.units = [
          _unit('u1', open: {'id': 'b1', 'code': 'BH-0003'}),
        ],
      );
      await tap(t, key('warranty-create'));
      await tap(t, key('claim-create-save'));
      expect(find.text('Chọn cây cần bảo hành.'), findsOneWidget);
      await tap(t, key('claim-create-unit'));
      await tap(t, key('sold-unit-u1'));
      expect(find.textContaining('BH-0003 chưa đóng'), findsOneWidget);
      expect(key('claim-create-open'), findsOneWidget);
      expect(key('claim-create-save'), findsNothing);
      expect(key('claim-create-fault'), findsNothing);
    });

    testWidgets('cây còn hạn: không hỏi báo giá, lỗi chọn cây hiện dưới ô', (
      t,
    ) async {
      final s = await pump(
        t,
        const WarrantyPage(),
        setUp: (s) => s
          ..units = [_unit('u1')]
          ..fail['/kho/warranty/claims'] = (
            422,
            {
              'success': false,
              'message': 'Cây đang có yêu cầu mở.',
              'errors': {
                'unit_id': ['Cây đang có yêu cầu mở.'],
              },
            },
          ),
      );
      await tap(t, key('warranty-unit-u1'));
      await tap(t, key('warranty-unit-create'));
      expect(key('claim-create-charge'), findsOneWidget);
      expect(key('claim-create-out-reason'), findsNothing);
      await t.enterText(key('claim-create-fault'), 'Kêu');
      await tap(t, key('claim-create-save'));
      expect(s.writes.single.$2.containsKey('customer_charge'), isFalse);
      expect(
        inKey('claim-create-unit', 'Cây đang có yêu cầu mở.'),
        findsOneWidget,
      );
    });
  });

  testWidgets('băng ở đơn: chỉ yêu cầu chưa đóng', (t) async {
    final s = await pump(
      t,
      const Scaffold(body: OrderClaimBanners(orderId: 'o1')),
      setUp: (s) => s.claims = [
        _claim('in_progress'),
        {..._claim('done'), 'id': 'b2'},
      ],
    );
    expect(key('order-claim-b1'), findsOneWidget);
    expect(key('order-claim-b2'), findsNothing);
    expect(s.lastQuery('/kho/warranty/claims')['order_id'], 'o1');
  });

  testWidgets('đơn: không có quyền bảo hành thì không gọi API', (t) async {
    final s = await pump(
      t,
      const Scaffold(body: OrderClaimBanners(orderId: 'o1')),
      perms: const {'orders.read'},
    );
    expect(s.reads('/kho/warranty/claims'), 0);
  });

  testWidgets('hồ sơ khách: cây đã giao, không lặp tên khách', (t) async {
    final s = await pump(
      t,
      Scaffold(
        body: SingleChildScrollView(child: warrantyCustomerUnits.body('c1')),
      ),
      setUp: (s) => s.units = [_unit('u1')],
    );
    expect(s.lastQuery('/kho/warranty/units')['customer_id'], 'c1');
    expect(find.text('65 CÂY ĐÃ GIAO'), findsOneWidget);
    expect(find.textContaining('Nguyễn Hà'), findsNothing);
  });

  test('thông báo bảo hành mở đúng yêu cầu, đi kênh Công việc', () {
    final p = PushIntent.fromData({'type': 'kho_warranty', 'claim_id': 'b1'});
    expect((p?.target, p?.id), (PushTarget.warranty, 'b1'));
    expect(p!.target.worksChannel, isTrue);
    expect(p.target.isHr, isFalse);
    expect(PushIntent.fromData({'type': 'kho_warranty'}), isNull);
    final bell = PushIntent.orderFromInApp(
      entityType: 'kho_warranty',
      entityId: 'b1',
    );
    expect((bell?.target, bell?.id), (PushTarget.warranty, 'b1'));
  });
}

class _Server {
  List<Map<String, dynamic>> units = [];
  List<Map<String, dynamic>> claims = [];
  Map<String, dynamic>? claim;

  /// Người xem được phí thợ.
  bool fee = true;

  /// Đường dẫn → mã lỗi + thân trả về.
  final fail = <String, (int, Map<String, dynamic>)>{};
  final writes = <(String, Map<String, dynamic>)>[];
  final _reads = <(String, Map<String, dynamic>)>[];

  int reads(String path) => _reads.where((r) => r.$1 == path).length;
  Map<String, dynamic> lastQuery(String path) =>
      _reads.lastWhere((r) => r.$1 == path).$2;

  late final Dio dio = Dio(BaseOptions(baseUrl: 'http://t'))
    ..httpClientAdapter = _Adapter(_reply);

  (int, Object) _reply(RequestOptions o) {
    final path = o.path.replaceFirst('/api/v1', '');
    if (o.method == 'GET') {
      _reads.add((path, o.queryParameters));
    } else {
      writes.add((
        '${o.method} $path',
        Map<String, dynamic>.from(o.data as Map),
      ));
    }
    if (fail[path] case final f? when o.method != 'GET' || f.$1 >= 500) {
      return f;
    }
    Map<String, Object?> page(List<Object> rows, int total) => {
      'success': true,
      'data': rows,
      'meta': {'page': 1, 'per_page': 50, 'total': total, 'last_page': 1},
      'counts': {'all': total, 'in': 64, 'soon': 1, 'new': 2},
    };
    return (
      200,
      switch (path) {
        '/kho/warranty/summary' => {
          'success': true,
          'data': {
            'sold': 65,
            'covered': 64,
            'soon': 12,
            'new': 2,
            'in_progress': 3,
            'late': 1,
            if (fee) 'technician_fee_month': 800000,
          },
        },
        '/kho/warranty/units' => page(units, 65),
        '/kho/warranty/claims' when o.method == 'GET' => page(
          claims,
          claims.length,
        ),
        '/kho/warranty/technicians' => {
          'success': true,
          'data': [
            {'user_id': 't1', 'name': 'Thợ Long', 'team': 'Xưởng', 'open': 2},
          ],
        },
        _ => {'success': true, 'data': claim ?? _claim('new')},
      },
    );
  }
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this.reply);

  final (int, Object) Function(RequestOptions) reply;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final (status, body) = reply(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
