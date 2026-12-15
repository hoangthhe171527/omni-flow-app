import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:omni_app/app/apps/app_shell_layout.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/module/module_route.dart';
import 'package:omni_app/modules/import/application/nk_providers.dart';
import 'package:omni_app/modules/import/data/nk_api.dart';
import 'package:omni_app/modules/import/domain/nk_forwarders.dart';
import 'package:omni_app/modules/import/domain/nk_models.dart';
import 'package:omni_app/modules/import/import_module.dart';
import 'package:omni_app/modules/import/routes.dart';
import 'package:omni_app/modules/inventory/application/kho_providers.dart';
import 'package:omni_app/modules/inventory/domain/kho_lot_models.dart';

import 'nk_fakes.dart';

/// NK-6: Đại lý hải quan (nk-fwd · nk-fwd-info · nk-fwd-form · nk-fwd-del ·
/// nk-fwd-quotes · nk-quote-form · nk-fwd-detail · nk-bill · nk-bill-pay ·
/// nk-money-del) — phép tính bảng kê, màn, lệnh ghi, menu.
void main() {
  // Hai lô mới của Sao Mai chưa có bảng kê + một lô đang về chưa gán đại lý.
  final extraLots = [
    const NkLot(
      id: 'l65',
      code: 'EP 65',
      stage: NkStage.departed,
      supplierName: 'Osaka Piano',
      units: 18,
      goodsYen: 3600000,
      forwarderId: 'f1',
      orderedAt: '2026-11-20',
    ),
    const NkLot(
      id: 'l67',
      code: 'EP 67',
      stage: NkStage.onBoard,
      supplierName: 'Tokyo Gakki',
      units: 6,
      goodsYen: 2400000,
      container: 'MSKU5521873, TGHU8120041',
      forwarderId: 'f1',
      orderedAt: '2026-11-10',
    ),
    const NkLot(
      id: 'l68',
      code: 'EP 68',
      stage: NkStage.onBoard,
      supplierName: 'Tokyo Gakki',
      eta: '2026-12-20',
    ),
  ];

  const bkOpen = NkBill(
    id: 'bk2',
    no: 'BK-1205',
    date: '2026-12-07',
    amount: 18500000,
    splitBy: NkBillSplitBy.units,
    split: [(lotId: 'l63b', amount: 18500000)],
  );
  const bkPaid = NkBill(
    id: 'bk1',
    no: 'BK-1188',
    date: '2026-11-28',
    amount: 5000000,
    status: 'paid',
    paidAt: '2026-12-02',
    pays: [NkBillPay(accountId: 'a1', amount: 5000000)],
    split: [(lotId: 'l64', amount: 5000000)],
  );
  const bkLocked = NkBill(
    id: 'bk0',
    no: 'BK-1160',
    date: '2026-10-15',
    amount: 7850000,
    status: 'paid',
    paidAt: '2026-10-20',
  );

  const saoMai = NkForwarder(
    id: 'f1',
    name: 'Sao Mai',
    fullName: 'Sao Mai Logistics',
    short: 'Sao Mai',
    tax: '0312456789',
    contact: 'Chị Lan',
    phone: '028 3740 2211',
    email: 'ops@saomai.vn',
    ports: 'Cát Lái',
    staff: 25,
    biz: 'Khai báo hải quan hàng nhập',
    services: ['hq', 'cont'],
    accts: [KhoSupplierAccount(no: '0071001234567', bank: 'Vietcombank')],
    people: [
      NkFwdPerson(
        name: 'Nguyễn Thị Lan',
        role: 'Chứng từ, khai báo',
        phone: '0903 412 778',
        zalo: '0903412778',
      ),
    ],
    quotes: [
      NkQuote(
        id: 'q1',
        title: 'Báo giá 2026',
        date: '2026-01-01',
        valid: '2026-12-31',
        lines: [
          NkQuoteLine(
            name: 'Phí khai báo hải quan',
            unit: 'tờ khai',
            price: 1200000,
          ),
        ],
      ),
      NkQuote(
        id: 'q0',
        title: 'Báo giá 2025',
        date: '2025-01-02',
        valid: '2025-12-31',
      ),
    ],
    bills: [bkOpen, bkPaid, bkLocked],
    unpaid: 18500000,
    lots: 4,
    active: 4,
    costVnd: 253350000,
    perLot: 63337500,
    byLot: {'l64': 23500000},
    waitingCodes: ['EP 65', 'EP 67'],
    feeByLot: {
      'l64': NkServiceFee(vnd: 5000000, status: 'paid'),
      'l63b': NkServiceFee(vnd: 18500000, status: 'planned'),
    },
  );
  const haiAn = NkForwarder(
    id: 'f2',
    name: 'Hải An Express',
    contact: 'Chị Mai',
    quotes: [
      NkQuote(
        id: 'qh',
        title: 'Tháng 11',
        date: '2026-11-01',
        valid: '2026-11-30',
      ),
    ],
  );
  const stopped = NkForwarder(id: 'f3', name: 'Phương Linh', off: true);

  late GoRouter router;

  Future<FakeNkApi> pump(
    WidgetTester t, {
    NkPerms perms = const NkPerms(
      read: true,
      write: true,
      money: true,
      cost: true,
      files: true,
      lotsRead: true,
      fwdDelete: true,
    ),
    String initial = ImportRoutes.forwardersPath,
  }) async {
    t.view.physicalSize = const Size(390, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final api = FakeNkApi([...fakeLots, ...extraLots])
      ..fwds = [saoMai, haiAn, stopped]
      ..fwdSummary = const NkFwdSummary(
        activeLots: 4,
        activeCodes: ['EP 63B', 'EP 64', 'EP 65'],
        year: 2026,
        yearCostVnd: 186400000,
        unassignedLots: 1,
        unassignedCodes: ['EP 68'],
      );
    GoRoute go(ModuleRoute r) => GoRoute(
      path: r.path,
      name: r.name,
      builder: r.builder,
      routes: [for (final c in r.children) go(c)],
    );
    final routes = const ImportModule().routes();
    router = GoRouter(
      initialLocation: initial,
      routes: [
        go(routes.singleWhere((r) => r.name == ImportRoutes.forwarders)),
        go(routes.singleWhere((r) => r.name == ImportRoutes.track)),
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          nkApiProvider.overrideWithValue(api),
          nkPermsProvider.overrideWithValue(perms),
          nkTodayProvider.overrideWithValue('2026-12-07'),
          nkLockedThroughProvider.overrideWithValue('2026-10'),
          khoApiProvider.overrideWithValue(FakeKhoApi()),
          nkPresaleSalesProvider.overrideWith((ref) async => const []),
          nkSuppliersProvider.overrideWith(
            (ref) async => const <KhoSupplier>[],
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await t.pumpAndSettle();
    return api;
  }

  String location() => router.state.uri.toString();

  String statOf(WidgetTester t, String key) =>
      t.widget<Semantics>(find.byKey(ValueKey(key))).properties.label!;

  group('phép tính', () {
    test('chia theo trọng số: làm tròn xuống, dư dồn phần cuối', () {
      expect(nkSplitByWeight(18500000, [12, 24]), [6166666, 12333334]);
      expect(nkSplitByWeight(100, [0, 0]), [0, 0]);
      expect(nkSplitByWeight(1000, [1, 1, 1]), [333, 333, 334]);
    });

    test('số container: số hiệu ISO, không có thì đếm theo dấu phẩy', () {
      expect(nkContainerCount('MSKU5521873, TGHU8120041'), 2);
      expect(nkContainerCount('TGHU 812 004 1'), 1);
      expect(nkContainerCount('A; B\nC'), 3);
      expect(nkContainerCount(null), 0);
    });

    test('đọc đại lý từ API: thống kê, bảng kê, báo giá, nhân sự', () {
      final f = NkForwarder.fromJson({
        'id': 'f1',
        'name': 'Công ty TNHH Sao Mai Logistics',
        'short': 'Sao Mai',
        'off': false,
        'unpaid': 18500000,
        'accts': [
          {'kind': 'company', 'no': '007', 'bank': 'VCB'},
        ],
        'people': [
          {'name': 'Lan', 'phone': '0903', 'zalo': ''},
        ],
        'quotes': [
          {
            'id': 'q',
            'title': null,
            'date': '2026-01-01',
            'valid': '2026-06-30',
            'lines': [
              {'name': 'Phí', 'unit': 'tờ khai', 'price': 1200000},
            ],
          },
        ],
        'bills': [
          {
            'id': 'b',
            'no': 'BK-1',
            'date': '2026-12-07',
            'amount': 18500000,
            'status': 'planned',
            'split_by': 'units',
            'split': [
              {'lot_id': 'l1', 'amount': 18500000},
            ],
          },
        ],
        'stats': {
          'lots': 9,
          'active': 3,
          'received': 6,
          'cost_vnd': 253350000,
          'per_lot': 28150000,
          'by_lot': {'l1': 37253715},
          'fee_by_lot': {
            'l1': {'vnd': 18500000, 'status': 'planned', 'estimate': 0},
          },
          'waiting_codes': ['NK43834'],
        },
      });
      expect(f.name, 'Sao Mai');
      expect(f.fullName, 'Công ty TNHH Sao Mai Logistics');
      expect(f.lots, 9);
      expect(f.perLot, 28150000);
      expect(f.byLot['l1'], 37253715);
      expect(f.feeByLot['l1']?.billed, isTrue);
      expect(f.waitingCodes, ['NK43834']);
      expect(f.bills.single.splitBy, NkBillSplitBy.units);
      expect(f.quotes.single.label, 'Báo giá');
      expect(f.quotes.single.expiredOn('2026-12-07'), isTrue);
      expect(f.contactPhone, '0903');
      expect(f.accts.single.bank, 'VCB');
      expect(f.unpaidBills, 1);
    });

    test('bảng kê: chỉ lô của đại lý, lô đã có bảng kê bị khoá', () {
      final lots = [...fakeLots, ...extraLots];
      final chosen = NkBillPlan.defaults(saoMai, lots);
      expect(chosen, {'l65', 'l67'});
      NkBillPlan plan(NkBillSplitBy by, {Map<String, int> manual = const {}}) =>
          NkBillPlan(
            forwarder: saoMai,
            lots: lots,
            chosen: {...chosen, 'l64'},
            by: by,
            manual: manual,
            amount: 3000000,
          );
      // l64 có bảng kê → không vào phần chia dù có trong tập chọn.
      expect(plan(NkBillSplitBy.equal).parts, [
        (lotId: 'l65', amount: 1500000),
        (lotId: 'l67', amount: 1500000),
      ]);
      expect(plan(NkBillSplitBy.units).parts.map((p) => p.amount), [
        2250000,
        750000,
      ]);
      expect(plan(NkBillSplitBy.value).parts.map((p) => p.amount), [
        1800000,
        1200000,
      ]);
      expect(plan(NkBillSplitBy.container).parts.map((p) => p.amount), [
        0,
        3000000,
      ]);
      final m = plan(NkBillSplitBy.manual, manual: {'l65': 1000000});
      expect(
        m.problem,
        'Tổng phần chia 1.000.000đ chưa bằng tổng phí 3.000.000đ.',
      );
      expect(m.totalLine, '2 lô · đã chia 1.000.000đ · lệch 2.000.000đ');
      final ok = plan(NkBillSplitBy.equal);
      expect(ok.problem, isNull);
      expect(ok.body(date: '2026-12-07', no: ' BK-1205 '), {
        'id': null,
        'no': 'BK-1205',
        'date': '2026-12-07',
        'amount': 3000000,
        'split_by': 'equal',
        'split': [
          {'lot_id': 'l65', 'amount': 1500000},
          {'lot_id': 'l67', 'amount': 1500000},
        ],
      });
    });

    test('ghi đã trả: ngày, khoá sổ, tài khoản, tổng', () {
      Map<String, String> probs(String date, List<NkPayRow> rows) =>
          nkBillPayProblems(
            amount: 18500000,
            paidAt: date,
            today: '2026-12-07',
            lockedThrough: '2026-10',
            rows: rows,
          );
      expect(probs('2026-12-08', [(accountId: 'a1', amount: 18500000)]), {
        'paid_at': 'Ngày trả chưa tới. Ghi khi đã trả thật.',
      });
      expect(
        probs('2026-10-31', [(accountId: 'a1', amount: 18500000)])['paid_at'],
        startsWith('Sổ đã khóa đến hết tháng 10/2026.'),
      );
      expect(probs('2026-12-07', [(accountId: null, amount: 18500000)]), {
        'pays': 'Chọn tài khoản cho từng dòng tiền trả.',
      });
      expect(
        probs('2026-12-07', [
          (accountId: 'a1', amount: 12000000),
          (accountId: 'a2', amount: 6000000),
        ]),
        {'pays': 'Tổng các tài khoản phải bằng 18.500.000đ.'},
      );
      expect(
        probs('2026-12-07', [
          (accountId: 'a1', amount: 12000000),
          (accountId: 'a2', amount: 6500000),
        ]),
        isEmpty,
      );
      expect(nkPaySumLine(18500000, 18000000), 'Còn thiếu 500.000đ');
      expect(nkBillLocked(bkLocked, '2026-10'), isTrue);
      expect(nkBillLocked(bkPaid, '2026-10'), isFalse);
    });

    test('xoá đại lý: gộp lý do còn lô và có bảng kê', () {
      expect(
        nkFwdDeleteBlock(saoMai),
        'Đơn vị đã gắn với 4 lô và có bảng kê phí nên không xóa được. Hãy '
        'tích “Ngừng dùng”.',
      );
      expect(
        nkFwdDeleteBlock(const NkForwarder(id: 'x', name: 'X', lots: 2)),
        startsWith('Đơn vị đã gắn với 2 lô nên'),
      );
      expect(
        nkFwdDeleteBlock(
          const NkForwarder(id: 'x', name: 'X', bills: [bkPaid]),
        ),
        startsWith('Đơn vị đã có bảng kê phí'),
      );
      expect(nkFwdDeleteBlock(haiAn), isNull);
    });

    test('form đại lý: thân như web, bỏ người trống, kiểm email', () {
      const d = NkFwdDraft(
        name: ' Hải An ',
        email: 'sai',
        staff: '25',
        services: ['sea', 'hq'],
        people: [
          NkFwdPerson(),
          NkFwdPerson(name: ' Mai ', zalo: '09'),
        ],
      );
      expect(d.validate(), {'email': 'Email không hợp lệ.'});
      final b = d.body();
      expect(b['name'], 'Hải An');
      expect(b['staff'], 25);
      expect(b['services'], ['hq', 'sea']);
      expect(b['people'], [
        {
          'name': 'Mai',
          'role': '',
          'phone': '',
          'email': '',
          'zalo': '09',
          'note': '',
        },
      ]);
      expect(b['accts'], isEmpty);
      expect(b.containsKey('quotes'), isFalse);
      expect(
        nkQuoteProblems(
          date: '2026-12-07',
          valid: '2026-12-01',
          lines: const [],
          files: 0,
        ),
        {
          'valid': 'Ngày hiệu lực không được trước ngày báo giá.',
          'lines': 'Nhập ít nhất một khoản phí hoặc đính kèm tệp báo giá.',
        },
      );
    });
  });

  group('Danh sách đại lý (nk-fwd)', () {
    testWidgets('thẻ tổng, phân đoạn, dòng như web', (t) async {
      await pump(t);
      expect(find.text('186.400.000đ'), findsOneWidget);
      expect(statOf(t, 'nk-fwd-using'), 'Đang dùng: 2 đại lý');
      expect(statOf(t, 'nk-fwd-active'), 'Lô đang xử lý: 4 lô');
      expect(statOf(t, 'nk-fwd-loose'), 'Chưa gán đại lý: 1 lô');
      expect(find.text('Sao Mai'), findsOneWidget);
      expect(find.text('253.350.000đ'), findsOneWidget);
      expect(
        find.text(
          'Chị Lan · 4 lô đã làm · 4 đang xử lý · Báo giá 2026 · TB '
          '63.337.500đ một lô',
        ),
        findsOneWidget,
      );
      expect(find.text('Còn nợ'), findsOneWidget);
      expect(
        find.text('Chị Mai · 0 lô đã làm · Báo giá hết hiệu lực 30/11'),
        findsOneWidget,
      );
      expect(find.text('Phương Linh'), findsNothing);
      await tapSegment(t, 'nk-fwd-seg', 'Ngừng dùng');
      expect(find.text('Phương Linh'), findsOneWidget);
    });

    testWidgets('chạm "Chưa gán đại lý" → chọn lô → Chi tiết lô', (t) async {
      await pump(t);
      await tapKey(t, 'nk-fwd-loose');
      await tapKey(t, 'nk-fwd-loose-l68');
      expect(location(), '/import/track/l68');
    });

    testWidgets('thiếu kho.cost: không tiền, không nút + khi thiếu nk.write', (
      t,
    ) async {
      await pump(t, perms: const NkPerms(read: true, write: false));
      expect(find.text('186.400.000đ'), findsNothing);
      expect(find.text('253.350.000đ'), findsNothing);
      expect(find.text('Đại lý đang dùng'), findsOneWidget);
      expect(find.byKey(const ValueKey('nk-fwd-add')), findsNothing);
    });

    testWidgets('+ Thêm đại lý: tên bắt buộc, gửi đủ ô, mở hồ sơ mới', (
      t,
    ) async {
      final api = await pump(t);
      await tapKey(t, 'nk-fwd-add');
      expect(find.text('Thêm đại lý hải quan'), findsOneWidget);
      expect(filled(t, 'nk-fwd-save').onPressed, isNull);
      await t.enterText(
        find.byKey(const ValueKey('nk-fwd-name-input')),
        'Hải Phòng Log',
      );
      await t.pump();
      await tapKey(t, 'nk-fwd-svc-sea');
      // Lỗi tên trùng của máy chủ nằm dưới ô tên.
      api.failNext = const ValidationException(
        'x',
        errors: {
          'name': ['Đã có đơn vị tên này.'],
        },
      );
      await tapKey(t, 'nk-fwd-save');
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('nk-fwd-f-name')),
          matching: find.text('Đã có đơn vị tên này.'),
        ),
        findsOneWidget,
      );
      await tapKey(t, 'nk-fwd-save');
      final body = api.fwdSaves.last.$2;
      expect(api.fwdSaves.last.$1, isNull);
      expect(body['name'], 'Hải Phòng Log');
      expect(body['services'], ['hq', 'cont', 'sea']);
      expect(body['people'], isEmpty);
      expect(body['off'], isFalse);
      expect(location(), '/import/forwarders/fw-new');
    });
  });

  group('Hồ sơ đại lý (nk-fwd-info · nk-fwd-quotes)', () {
    testWidgets('Thông tin: MST, liên hệ, tài khoản, nhân sự, lô', (t) async {
      await pump(t, initial: '/import/forwarders/f1');
      expect(find.text('Đang dùng · Cát Lái'), findsOneWidget);
      expect(find.text('0312456789'), findsOneWidget);
      expect(find.text('Vietcombank · 0071001234567'), findsOneWidget);
      expect(
        find.text('Thủ tục hải quan, Kéo container về kho'),
        findsOneWidget,
      );
      expect(find.text('25 người'), findsOneWidget);
      expect(find.text('Nguyễn Thị Lan'), findsOneWidget);
      expect(find.text('Zalo'), findsWidgets);
      expect(
        find.text('Các lô đại lý đã làm · 4'.toUpperCase()),
        findsOneWidget,
      );
      expect(find.text('TB 63.337.500đ một lô'), findsOneWidget);
      // Ba lô gần nhất + "Xem cả 4 lô" mở phân đoạn Lô.
      await tapKey(t, 'nk-fwd-lots-all');
      await tapKey(t, 'nk-fwd-lot-l64');
      expect(location(), '/import/forwarders/f1/l64');
    });

    testWidgets('Báo giá: Đang áp dụng / Hết hiệu lực; xoá hỏi lại', (t) async {
      final api = await pump(t, initial: '/import/forwarders/f1');
      await tapSegment(t, 'nk-fwd-tabs', 'Báo giá');
      expect(find.text('Đang áp dụng'), findsOneWidget);
      expect(find.text('Hết hiệu lực'), findsOneWidget);
      expect(find.text('Phí khai báo hải quan · tờ khai'), findsOneWidget);
      expect(find.text('1.200.000đ'), findsOneWidget);
      await tapKey(t, 'nk-quote-more-1');
      await tapKey(t, 'nk-quote-more-delete');
      expect(find.text('Xóa báo giá Báo giá 2025?'), findsOneWidget);
      await t.tap(find.text('Xóa'));
      await t.pumpAndSettle();
      final quotes = api.fwdSaves.single.$2['quotes']! as List;
      expect(quotes.map((q) => (q as Map)['id']), ['q1']);
    });

    testWidgets('+ Thêm báo giá: tên mặc định theo ngày, dòng phí mẫu', (
      t,
    ) async {
      final api = await pump(t, initial: '/import/forwarders/f1');
      await tapSegment(t, 'nk-fwd-tabs', 'Báo giá');
      await tapKey(t, 'nk-quote-add');
      expect(find.text('Báo giá 07/12/2026'), findsOneWidget);
      await tapKey(t, 'nk-quote-save');
      final quotes = api.fwdSaves.single.$2['quotes']! as List;
      expect(quotes, hasLength(3));
      final added = quotes.last as Map;
      expect(added['title'], 'Báo giá 07/12/2026');
      expect(added['date'], '2026-12-07');
      expect((added['lines'] as List).map((l) => (l as Map)['name']), [
        'Phí khai báo hải quan',
        'Kéo container về kho',
      ]);
    });

    testWidgets('Sửa → Xoá đại lý còn lô + bảng kê: hộp chặn → Ngừng dùng', (
      t,
    ) async {
      final api = await pump(t, initial: '/import/forwarders/f1');
      await tapKey(t, 'nk-fwd-edit');
      await tapKey(t, 'nk-fwd-delete');
      expect(find.text('Không xoá được Sao Mai'), findsOneWidget);
      expect(
        find.text(
          'Đơn vị đã gắn với 4 lô và có bảng kê phí nên không xóa được. Hãy '
          'tích “Ngừng dùng”.',
        ),
        findsOneWidget,
      );
      await tapKey(t, 'nk-fwd-del-stop');
      expect(api.fwdDeletes, isEmpty);
      expect(api.fwdSaves.single.$1, 'f1');
      expect(api.fwdSaves.single.$2['off'], isTrue);
    });

    testWidgets('xoá đại lý chưa có lô: hỏi lại rồi xoá', (t) async {
      final api = await pump(t, initial: '/import/forwarders/f2');
      await tapKey(t, 'nk-fwd-edit');
      await tapKey(t, 'nk-fwd-delete');
      expect(find.text('Xóa Hải An Express?'), findsOneWidget);
      await t.tap(find.text('Xóa'));
      await t.pumpAndSettle();
      expect(api.fwdDeletes, ['f2']);
    });

    testWidgets('thiếu nk.settings: không có Xoá đại lý', (t) async {
      await pump(
        t,
        initial: '/import/forwarders/f2',
        perms: const NkPerms(read: true, write: true),
      );
      await tapKey(t, 'nk-fwd-edit');
      expect(find.byKey(const ValueKey('nk-fwd-delete')), findsNothing);
    });
  });

  group('Bảng kê (nk-fwd-detail · nk-bill · nk-bill-pay · nk-money-del)', () {
    testWidgets('còn nợ, chờ báo phí, Còn nợ / Đã trả', (t) async {
      await pump(t, initial: '/import/forwarders/f1?tab=bills');
      expect(find.text('18.500.000đ'), findsWidgets);
      expect(find.text('Chờ báo phí: EP 65, EP 67'), findsOneWidget);
      expect(find.text('07/12 · BK-1205'), findsOneWidget);
      expect(find.text('EP 63B · theo số cây'), findsOneWidget);
      expect(find.text('EP 64 · trả 02/12'), findsOneWidget);
    });

    testWidgets('Ghi đã trả: bắt chọn tài khoản, gửi ngày + dòng', (t) async {
      final api = await pump(t, initial: '/import/forwarders/f1?tab=bills');
      await tapKey(t, 'nk-bill-bk2');
      await tapKey(t, 'nk-bill-more-pay');
      expect(find.text('Đủ 18.500.000đ'), findsOneWidget);
      expect(
        find.text('Chọn tài khoản cho từng dòng tiền trả.'),
        findsOneWidget,
      );
      expect(filled(t, 'nk-pay-save').onPressed, isNull);
      await tapKey(t, 'nk-pay-acc-0');
      await tapKey(t, 'nk-pay-acc-0-a1');
      // 422 của máy chủ nằm dưới các dòng tài khoản.
      api.failNext = const ValidationException(
        'x',
        errors: {
          'pays': ['Tổng các tài khoản phải bằng 18.500.000 ₫.'],
        },
      );
      await tapKey(t, 'nk-pay-save');
      expect(
        find.text('Tổng các tài khoản phải bằng 18.500.000 ₫.'),
        findsOneWidget,
      );
      await tapKey(t, 'nk-pay-save');
      final (fid, bill, date, pays) = api.billPays.single;
      expect((fid, bill, date), ('f1', 'bk2', '2026-12-07'));
      expect(pays.single.accountId, 'a1');
      expect(pays.single.amount, 18500000);
    });

    testWidgets('Bỏ ghi trả hỏi lại, gửi lại bảng kê Chưa trả', (t) async {
      final api = await pump(t, initial: '/import/forwarders/f1?tab=bills');
      await tapKey(t, 'nk-bill-bk1');
      await tapKey(t, 'nk-bill-more-undo');
      expect(find.text('Bỏ ghi trả bảng kê ngày 28/11/2026?'), findsOneWidget);
      expect(
        find.text('Khoản quay về Chưa trả, Sổ quỹ bỏ dòng chi.'),
        findsOneWidget,
      );
      await t.tap(find.text('Bỏ ghi trả').last);
      await t.pumpAndSettle();
      final (fid, body) = api.billSaves.single;
      expect(fid, 'f1');
      expect(body['id'], 'bk1');
      expect(body['status'], 'planned');
      expect(body['split'], [
        {'lot_id': 'l64', 'amount': 5000000},
      ]);
    });

    testWidgets('Xoá bảng kê nêu số + lô', (t) async {
      final api = await pump(t, initial: '/import/forwarders/f1?tab=bills');
      await tapKey(t, 'nk-bill-bk2');
      await tapKey(t, 'nk-bill-more-delete');
      expect(find.text('Xóa bảng kê phí ngày 07/12/2026?'), findsOneWidget);
      expect(find.text('18.500.000đ · EP 63B'), findsOneWidget);
      await t.tap(find.text('Xoá'));
      await t.pumpAndSettle();
      expect(api.billDeletes, [('f1', 'bk2')]);
    });

    testWidgets('bảng kê đã trả trong tháng khoá sổ: chỉ báo lý do', (t) async {
      await pump(t, initial: '/import/forwarders/f1?tab=bills');
      await tapKey(t, 'nk-bill-bk0');
      expect(find.text('Tháng 10/2026 đã khoá sổ'), findsOneWidget);
      expect(find.byKey(const ValueKey('nk-bill-more-undo')), findsNothing);
    });

    testWidgets('Nhập bảng kê: lô có bảng kê bị khoá, chia đều, ghi công nợ', (
      t,
    ) async {
      final api = await pump(t, initial: '/import/forwarders/f1?tab=bills');
      await tapKey(t, 'nk-bill-add');
      expect(find.text('Nhập bảng kê phí'), findsOneWidget);
      expect(find.text('2/4 chọn'), findsOneWidget);
      expect(find.text('Đã có bảng kê 28/11'), findsOneWidget);
      expect(filled(t, 'nk-bill-save').onPressed, isNull);
      await tapKey(t, 'nk-bill-amount');
      await typeMoney(t, '3000000');
      expect(find.text('2 lô · đã chia 3.000.000đ · lệch 0đ'), findsOneWidget);
      await tapKey(t, 'nk-bill-by-units');
      expect(find.text('2.250.000đ'), findsOneWidget);
      expect(find.text('750.000đ'), findsOneWidget);
      await tapKey(t, 'nk-bill-save');
      final (fid, body) = api.billSaves.single;
      expect(fid, 'f1');
      expect(body['amount'], 3000000);
      expect(body['split_by'], 'units');
      expect(body['split'], [
        {'lot_id': 'l65', 'amount': 2250000},
        {'lot_id': 'l67', 'amount': 750000},
      ]);
    });

    testWidgets('Nhập bảng kê: 422 split hiện dưới mục lô', (t) async {
      final api = await pump(t, initial: '/import/forwarders/f1?tab=bills');
      await tapKey(t, 'nk-bill-add');
      await tapKey(t, 'nk-bill-amount');
      await typeMoney(t, '3000000');
      api.failNext = const ValidationException(
        'x',
        errors: {
          'split': [
            'Lô EP 65 chưa gán đại lý này. Gán đại lý ở Theo dõi lô trước.',
          ],
        },
      );
      await tapKey(t, 'nk-bill-save');
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('nk-bill-split-error')),
          matching: find.text(
            'Lô EP 65 chưa gán đại lý này. Gán đại lý ở Theo dõi lô trước.',
          ),
        ),
        findsOneWidget,
      );
      expect(filled(t, 'nk-bill-save').onPressed, isNotNull);
    });

    testWidgets('thiếu kho.cost: không có phân đoạn Bảng kê', (t) async {
      await pump(
        t,
        initial: '/import/forwarders/f1?tab=bills',
        perms: const NkPerms(read: true, write: true),
      );
      expect(find.byKey(const ValueKey('nk-bill-total')), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('nk-fwd-tabs')),
          matching: find.text('Bảng kê'),
        ),
        findsNothing,
      );
    });

    testWidgets('Chi tiết lô: chạm Phí dịch vụ hải quan mở bảng kê đại lý', (
      t,
    ) async {
      await pump(t, initial: '/import/track/l64');
      await tapKey(t, 'nk-lot-fee');
      expect(location(), '/import/forwarders/f1?tab=bills');
      expect(find.byKey(const ValueKey('nk-bill-total')), findsOneWidget);
    });
  });

  test('menu: Đại lý hải quan ở mục Đối tác; route cũ dưới /import vẫn mở', () {
    // Bản Chính 14/12/2026: Đại lý hải quan là đoạn của mục "Đối tác".
    expect(appItemSpecs['nk_forwarders'], isNull);
    expect(appItemSpecs['nk_partners']!.routeName, ImportRoutes.partners);
    expect(tabLabels['import.partners'], 'Đối tác');
    final r = const ImportModule().routes().singleWhere(
      (r) => r.name == ImportRoutes.forwarders,
    );
    expect(r.path, '/import/forwarders');
    final detail = r.children.single;
    expect(detail.path, ':fwdId');
    expect(detail.children.single.name, 'import.forwarders.lot');
  });
}
