import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:omni_app/app/apps/app_manifest.dart';
import 'package:omni_app/app/apps/app_shell_layout.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/import/application/nk_providers.dart';
import 'package:omni_app/modules/import/data/nk_api.dart';
import 'package:omni_app/modules/import/domain/nk_models.dart';
import 'package:omni_app/modules/import/import_module.dart';
import 'package:omni_app/modules/import/presentation/lot_page.dart';
import 'package:omni_app/modules/import/presentation/pay_page.dart';
import 'package:omni_app/modules/import/presentation/track_page.dart';
import 'package:omni_app/modules/import/routes.dart';
import 'package:omni_app/modules/inventory/application/kho_moi_providers.dart';
import 'package:omni_app/modules/inventory/domain/inventory_models.dart';
import 'package:omni_app/modules/inventory/domain/kho_lot_models.dart';
import 'package:omni_app/modules/inventory/inventory_module.dart';
import 'package:omni_app/security/permissions/access_policy.dart';

/// API Nhập khẩu giả: lô trong bộ nhớ, mỗi lần ghi sửa lô rồi trả lô mới —
/// đọc lại (`lot(id)`) thấy đúng điều đã ghi, như máy chủ.
class FakeNkApi extends NkApi {
  FakeNkApi(List<NkLot> lots, {this.failProc = false})
    : byId = {for (final l in lots) l.id: l},
      super(ApiClient(Dio()));

  final Map<String, NkLot> byId;
  final bool failProc;
  final ships = <(String, Map<String, Object?>)>[];
  final procs = <(String, String, bool)>[];
  final created = <(String, String, String?)>[];
  final deposits = <(String, int, String, String?, String?)>[];
  final returns = <(String, int, String, String?)>[];
  final deleted = <String>[];

  @override
  Future<List<NkLot>> listLots() async => byId.values.toList();

  @override
  Future<NkLot> lot(String id) async => byId[id]!;

  @override
  Future<List<NkStep>> process() async => const [
    NkStep(id: 's1', stage: NkStage.ordered, name: 'Đặt hàng'),
    NkStep(id: 's3', stage: NkStage.departed, name: 'Xuất cảng Nhật'),
  ];

  @override
  Future<List<NkForwarder>> forwarders() async => const [
    NkForwarder(id: 'f1', name: 'Sao Mai'),
    NkForwarder(id: 'f2', name: 'Cũ', off: true),
  ];

  @override
  Future<NkLot> updateShip(String id, Map<String, Object?> changes) async {
    ships.add((id, changes));
    final l = byId[id]!;
    return byId[id] = _copy(
      l,
      stage: changes.containsKey('stage')
          ? NkStage.values.firstWhere((s) => s.key == changes['stage'])
          : null,
      seal: changes['seal'] as String?,
      forwarderId: changes['forwarder_id'] as String?,
    );
  }

  @override
  Future<NkLot> markProc(String id, String key, bool done) async {
    if (failProc) throw StateError('x');
    procs.add((id, key, done));
    return byId[id]!;
  }

  @override
  Future<NkLot> createLot({
    required String code,
    required String supplierId,
    String? eta,
  }) async {
    created.add((code, supplierId, eta));
    return byId['new'] = NkLot(
      id: 'new',
      code: code,
      stage: NkStage.ordered,
      supplierId: supplierId,
      supplierName: 'Tokyo Gakki',
      eta: eta,
    );
  }

  @override
  Future<NkLot> addDeposit(
    String lotId, {
    required int amount,
    required String date,
    String? holder,
    String? accountId,
    String? note,
  }) async {
    deposits.add((lotId, amount, date, holder, accountId));
    final l = byId[lotId]!;
    return byId[lotId] = _copy(
      l,
      deposits: [
        ...l.deposits,
        NkDeposit(
          id: 'd${l.deposits.length + 1}',
          amount: amount,
          date: date,
          held: true,
          holder: holder,
        ),
      ],
    );
  }

  @override
  Future<NkLot> returnDeposit(
    String lotId,
    String depositId, {
    required int returned,
    required String date,
    String? accountId,
    String? reason,
  }) async {
    returns.add((depositId, returned, date, reason));
    final l = byId[lotId]!;
    return byId[lotId] = _copy(
      l,
      deposits: [
        for (final d in l.deposits)
          d.id == depositId
              ? NkDeposit(
                  id: d.id,
                  amount: d.amount,
                  date: d.date,
                  held: false,
                  holder: d.holder,
                  returned: returned,
                  returnedAt: date,
                  reason: reason,
                )
              : d,
      ],
    );
  }

  final costAdds = <(String, Map<String, Object?>)>[];
  final costEdits = <(String, String, Map<String, Object?>)>[];
  final costDeletes = <String>[];
  bool failCost = false;

  @override
  Future<NkLot> addCost(String lotId, Map<String, Object?> body) async {
    if (failCost) throw StateError('x');
    costAdds.add((lotId, body));
    final l = byId[lotId]!;
    return byId[lotId] = _copy(
      l,
      costs: [
        ...l.costs,
        NkCost(
          cid: 'new',
          name: body['name']! as String,
          jpy: (body['jpy'] as int?) ?? 0,
          vnd: (body['vnd'] as int?) ?? 0,
        ),
      ],
    );
  }

  @override
  Future<NkLot> updateCost(
    String lotId,
    String cid,
    Map<String, Object?> changes,
  ) async {
    if (failCost) throw StateError('x');
    costEdits.add((lotId, cid, changes));
    final l = byId[lotId]!;
    return byId[lotId] = _copy(
      l,
      costs: [
        for (final c in l.costs)
          c.cid != cid
              ? c
              : NkCost(
                  cid: c.cid,
                  name: c.name,
                  jpy: c.jpy,
                  vnd: (changes['vnd'] as int?) ?? c.vnd,
                  status: changes['status'] == 'paid'
                      ? NkCostStatus.paid
                      : c.status,
                  date: (changes['date'] as String?) ?? c.date,
                  dueDate: c.dueDate,
                  cat: c.cat,
                ),
      ],
    );
  }

  @override
  Future<NkLot> deleteCost(String lotId, String cid) async {
    costDeletes.add(cid);
    final l = byId[lotId]!;
    return byId[lotId] = _copy(
      l,
      costs: [
        for (final c in l.costs)
          if (c.cid != cid) c,
      ],
    );
  }

  @override
  Future<NkLot> deleteDeposit(String lotId, String depositId) async {
    deleted.add(depositId);
    final l = byId[lotId]!;
    return byId[lotId] = _copy(
      l,
      deposits: [
        for (final d in l.deposits)
          if (d.id != depositId) d,
      ],
    );
  }
}

NkLot _copy(
  NkLot l, {
  NkStage? stage,
  String? seal,
  String? forwarderId,
  List<NkDeposit>? deposits,
  List<NkCost>? costs,
}) => NkLot(
  id: l.id,
  code: l.code,
  stage: stage ?? l.stage,
  supplierName: l.supplierName,
  eta: l.eta,
  etd: l.etd,
  ata: l.ata,
  vessel: l.vessel,
  bl: l.bl,
  port: l.port,
  container: l.container,
  seal: seal ?? l.seal,
  forwarderId: forwarderId ?? l.forwarderId,
  receivedAt: l.receivedAt,
  units: l.units,
  proc: l.proc,
  dueYen: l.dueYen,
  rate: l.rate,
  supplierId: l.supplierId,
  closed: l.closed,
  goodsYen: l.goodsYen,
  paidYen: l.paidYen,
  deposits: deposits ?? l.deposits,
  customsStatus: l.customsStatus,
  costs: costs ?? l.costs,
);

/// Tài khoản tiền giả cho Ghi cược / Hoàn cược.
class _FakeKhoMoiApi extends KhoMoiApi {
  _FakeKhoMoiApi() : super(ApiClient(Dio()));

  @override
  Future<List<MoneyAccount>> moneyAccounts() async => const [
    MoneyAccount(id: 'a1', name: 'Vietcombank'),
  ];
}

const _proc = NkProc(
  done: 2,
  total: 3,
  currentStep: 's3',
  items: [
    NkProcItem(
      key: 's1|Tạo lô trên phần mềm',
      stepId: 's1',
      doc: 'Tạo lô trên phần mềm',
      done: true,
      auto: true,
      source: 'auto',
      at: '2026-11-20',
    ),
    NkProcItem(
      key: 's1|Sale Contract',
      stepId: 's1',
      doc: 'Sale Contract',
      done: false,
      auto: false,
    ),
    NkProcItem(
      key: 's3|Ngày xuất cảng (ETD)',
      stepId: 's3',
      doc: 'Ngày xuất cảng (ETD)',
      done: true,
      auto: true,
      source: 'auto',
      at: '2026-11-24',
    ),
  ],
);

final _lots = [
  const NkLot(
    id: 'l63b',
    code: 'EP 63B',
    stage: NkStage.atPort,
    supplierName: 'Kyushu Musical',
    eta: '2026-11-28',
    port: 'Cát Lái',
    units: 12,
    proc: _proc,
  ),
  const NkLot(
    id: 'l64',
    code: 'EP 64',
    stage: NkStage.onBoard,
    supplierName: 'Tokyo Gakki',
    eta: '2026-12-06',
    vessel: 'WAN HAI 316',
    container: 'TGHU 812 004 1',
    units: 54,
    proc: _proc,
    dueYen: -50000,
    rate: 186,
    goodsYen: 4200000,
    costs: [
      NkCost(
        cid: 'k1',
        name: 'Đặt cọc 30%',
        jpy: 1440000,
        vnd: 233856000,
        status: NkCostStatus.paid,
        date: '2026-11-12',
        cat: 'goods',
      ),
      NkCost(
        cid: 'k2',
        name: 'Còn lại khi nhận B/L',
        jpy: 1250000,
        dueDate: '2026-12-08',
        cat: 'goods',
      ),
      NkCost(
        cid: 'k3',
        name: 'Bảng kê Sao Mai',
        vnd: 5000000,
        status: NkCostStatus.paid,
        date: '2026-11-28',
        cat: 'service',
        lock: NkCostLock.bill,
      ),
    ],
    customsStatus: 'declared',
    deposits: [
      NkDeposit(
        id: 'd1',
        amount: 5000000,
        date: '2026-11-25',
        held: true,
        holder: 'Sao Mai',
      ),
    ],
  ),
  const NkLot(
    id: 'l66',
    code: 'EP 66',
    stage: NkStage.ordered,
    supplierName: 'Tokyo Gakki',
  ),
  const NkLot(
    id: 'l63',
    code: 'EP 63',
    stage: NkStage.received,
    supplierName: 'Tokyo Gakki',
    receivedAt: '2026-11-20',
  ),
  const NkLot(
    id: 'l50',
    code: 'EP 50',
    stage: NkStage.received,
    supplierName: 'Osaka Piano',
    receivedAt: '2026-09-01',
    closed: true,
  ),
];

void main() {
  const full = NkPerms(
    read: true,
    write: true,
    money: true,
    createLot: true,
    payEdit: true,
    files: true,
  );

  Future<FakeNkApi> pump(
    WidgetTester t, {
    NkPerms perms = full,
    bool failProc = false,
  }) async {
    t.view.physicalSize = const Size(390, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final api = FakeNkApi(_lots, failProc: failProc);
    final router = GoRouter(
      initialLocation: '/t',
      routes: [
        GoRoute(
          path: '/t',
          name: ImportRoutes.track,
          builder: (_, s) => const TrackPage(),
          routes: [
            GoRoute(
              path: ImportRoutes.lotPath,
              name: ImportRoutes.lot,
              builder: (_, s) => NkLotPage(lotId: s.pathParameters['lotId']!),
              routes: [
                GoRoute(
                  path: ImportRoutes.payPath,
                  name: ImportRoutes.pay,
                  builder: (_, s) =>
                      NkPayPage(lotId: s.pathParameters['lotId']!),
                ),
              ],
            ),
          ],
        ),
        GoRoute(
          path: '/kho/:lotId',
          name: InventoryRoutes.khoLot,
          builder: (_, s) =>
              Scaffold(body: Text('Lô Kho ${s.pathParameters['lotId']}')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          nkApiProvider.overrideWithValue(api),
          nkPermsProvider.overrideWithValue(perms),
          nkTodayProvider.overrideWithValue('2026-11-30'),
          khoMoiApiProvider.overrideWithValue(_FakeKhoMoiApi()),
          khoSuppliersProvider.overrideWith(
            (ref) async => const [
              KhoSupplier(id: 's1', name: 'Tokyo Gakki'),
              KhoSupplier(id: 's2', name: 'Ngừng', off: true),
            ],
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await t.pumpAndSettle();
    return api;
  }

  Future<void> tapKey(WidgetTester t, String key) async {
    final f = find.byKey(ValueKey(key));
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> typeMoney(WidgetTester t, String digits) async {
    for (final d in digits.split('')) {
      await t.tap(find.byKey(ValueKey('inv-key-$d')));
    }
    await t.pump();
    await t.tap(find.byKey(const ValueKey('inv-keypad-done')));
    await t.pumpAndSettle();
  }

  group('Theo dõi lô', () {
    testWidgets('nhóm Đang về theo ETA, trễ hẹn có nhãn, lô cũ ẩn', (t) async {
      await pump(t);
      expect(find.text('ĐANG VỀ · 3 LÔ'), findsOneWidget);
      // Nhãn trên dòng EP 63B + ô thống kê của thẻ tổng.
      expect(find.text('Trễ hẹn'), findsNWidgets(2));
      expect(find.text('28/11'), findsOneWidget);
      // Lô chưa có ETA: gạch ngang, xuống cuối.
      final y63b = t.getTopLeft(find.text('EP 63B')).dy;
      final y64 = t.getTopLeft(find.text('EP 64')).dy;
      final y66 = t.getTopLeft(find.text('EP 66')).dy;
      expect(y63b < y64 && y64 < y66, isTrue);
      // Về kho > 30 ngày ẩn tới khi bấm "Hiện thêm".
      expect(find.text('EP 63'), findsOneWidget);
      expect(find.text('EP 50'), findsNothing);
      await t.tap(find.byKey(const ValueKey('nk-track-more')));
      await t.pumpAndSettle();
      expect(find.text('EP 50'), findsOneWidget);
    });

    testWidgets('chip chặng lọc và đếm đúng', (t) async {
      await pump(t);
      // Viên thuốc: nhãn + số xám (nhãn trợ năng "Trên tàu, 1").
      expect(find.bySemanticsLabel('Tất cả, 3'), findsOneWidget);
      expect(find.bySemanticsLabel('Trên tàu, 1'), findsOneWidget);
      expect(find.bySemanticsLabel('Thông quan, 0'), findsOneWidget);
      final onShip = find.byKey(const ValueKey('nk-stage-on_board'));
      await t.ensureVisible(onShip);
      await t.pumpAndSettle();
      await t.tap(onShip);
      await t.pumpAndSettle();
      expect(find.text('EP 64'), findsOneWidget);
      expect(find.text('EP 63B'), findsNothing);
      expect(find.text('EP 63'), findsNothing);
    });

    testWidgets('tìm theo nhà cung cấp', (t) async {
      await pump(t);
      await t.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('nk-track-search')),
          matching: find.byType(EditableText),
        ),
        'kyushu',
      );
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(find.text('EP 63B'), findsOneWidget);
      expect(find.text('EP 64'), findsNothing);
    });

    testWidgets('không quyền: báo, không gọi API', (t) async {
      await pump(t, perms: const NkPerms(read: false, write: false));
      expect(find.text('Chưa có quyền xem lô nhập khẩu'), findsOneWidget);
      expect(find.byKey(const ValueKey('nk-track-total')), findsNothing);
    });

    testWidgets('thẻ tổng; tiền trên dòng thay vạch chặng; Chờ chốt', (
      t,
    ) async {
      await pump(t);
      expect(find.text('66 cây'), findsOneWidget);
      String stat(String key) => t
          .widget<Text>(
            find
                .descendant(
                  of: find.byKey(ValueKey(key)),
                  matching: find.byType(Text),
                )
                .first,
          )
          .data!;
      expect(stat('nk-total-late'), '1 lô');
      // EP 63 về kho chưa chốt; EP 50 đã chốt không tính.
      expect(stat('nk-total-close'), '1 lô');
      expect(stat('nk-total-owing'), '0 lô');
      expect(find.byKey(const ValueKey('nk-row-close-l63')), findsOneWidget);
      expect(find.byKey(const ValueKey('nk-row-close-l50')), findsNothing);
      expect(find.text('Trả trước 50.000 ¥'), findsOneWidget);
      expect(find.byKey(const ValueKey('nk-row-due-l63b')), findsNothing);
    });
  });

  group('Chi tiết lô (màn đẩy)', () {
    Future<FakeNkApi> openLot(
      WidgetTester t, {
      NkPerms perms = full,
      bool failProc = false,
      String code = 'EP 64',
    }) async {
      final api = await pump(t, perms: perms, failProc: failProc);
      await t.tap(find.text(code));
      await t.pumpAndSettle();
      expect(find.text('Lô $code'), findsOneWidget);
      return api;
    }

    testWidgets('Trả trước NCC là số chính; tiền hàng, tỉ lệ, việc xong', (
      t,
    ) async {
      await openLot(t);
      expect(find.text('Tokyo Gakki · 54 cây'), findsOneWidget);
      expect(find.text('Trả trước NCC'), findsOneWidget);
      expect(find.text('50.000 ¥'), findsOneWidget);
      expect(find.text('4.200.000 ¥'), findsOneWidget);
      expect(find.text('186,00'), findsOneWidget);
      expect(find.text('2/3'), findsOneWidget);
      expect(find.text('3 khoản · còn 1'), findsOneWidget);
      expect(find.text('Đã khai'), findsOneWidget);
      // ETD, ATA, B/L, cảng trống, đại lý chưa chọn → "Thêm" màu hành động.
      expect(find.text('Thêm'), findsNWidgets(6), reason: '5 ô + Thêm cược');
      expect(find.text('TGHU 812 004 1'), findsOneWidget);
    });

    testWidgets('việc tự động: không bấm được, đọc "tự động từ dữ liệu lô"', (
      t,
    ) async {
      final api = await openLot(t);
      final handle = t.ensureSemantics();
      expect(
        find.bySemanticsLabel(RegExp('tự động từ dữ liệu lô')),
        findsNWidgets(2),
      );
      handle.dispose();
      expect(find.text('tự động · 24/11'), findsOneWidget);
      await tapKey(t, 'nk-proc-s3|Ngày xuất cảng (ETD)');
      expect(api.procs, isEmpty);
      expect(
        find.textContaining(
          RegExp('2. Xuất cảng Nhật · đang ở bước này', caseSensitive: false),
        ),
        findsOneWidget,
      );
    });

    testWidgets('tick việc tay ghi ngay, không cần Lưu', (t) async {
      final api = await openLot(t);
      await t.tap(find.text('Sale Contract'));
      await t.pumpAndSettle();
      expect(api.procs, [('l64', 's1|Sale Contract', true)]);
      expect(find.text('Lô EP 64'), findsOneWidget);
    });

    testWidgets('đổi chặng: không có Đã về kho; ghi → đọc lại thấy chặng mới', (
      t,
    ) async {
      final api = await openLot(t);
      await tapKey(t, 'nk-lot-stage');
      expect(find.byKey(const ValueKey('nk-lot-stage-received')), findsNothing);
      await t.tap(find.byKey(const ValueKey('nk-lot-stage-at_port')));
      await t.pumpAndSettle();
      expect(api.ships.single.$1, 'l64');
      expect(api.ships.single.$2, {'stage': 'at_port'});
      expect(find.text('Đã về cảng'), findsWidgets);
    });

    testWidgets('Container · seal: sửa seal → gửi seal, hiện ngay', (t) async {
      final api = await openLot(t);
      await tapKey(t, 'nk-lot-container');
      await t.tap(find.byKey(const ValueKey('nk-lot-pick-seal')));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('nk-lot-input-seal')),
        'SL-778',
      );
      await t.pump();
      await t.tap(find.text('Lưu'));
      await t.pumpAndSettle();
      expect(api.ships.single.$2, {'seal': 'SL-778'});
      expect(find.text('TGHU 812 004 1 · SL-778'), findsOneWidget);
    });

    testWidgets('đại lý ngừng dùng không hiện để chọn', (t) async {
      final api = await openLot(t);
      await tapKey(t, 'nk-lot-forwarder');
      expect(find.byKey(const ValueKey('nk-lot-fwd-f2')), findsNothing);
      await t.tap(find.byKey(const ValueKey('nk-lot-fwd-f1')));
      await t.pumpAndSettle();
      expect(api.ships.single.$2, {'forwarder_id': 'f1'});
      expect(find.text('Sao Mai'), findsWidgets);
    });

    testWidgets('ghi lỗi: ở lại màn, báo lỗi', (t) async {
      await openLot(t, failProc: true);
      await t.tap(find.text('Sale Contract'));
      await t.pumpAndSettle();
      expect(find.text('Lô EP 64'), findsOneWidget);
      expect(find.text('Không lưu được. Thử lại sau.'), findsOneWidget);
    });

    testWidgets('chỉ xem: "Chưa có" xám, không tick, không thêm cược', (
      t,
    ) async {
      final api = await openLot(
        t,
        perms: const NkPerms(read: true, write: false),
      );
      expect(find.text('Thêm'), findsNothing);
      expect(find.text('Chưa có'), findsWidgets);
      expect(find.byKey(const ValueKey('nk-deposit-add')), findsNothing);
      await t.tap(find.text('Sale Contract'));
      await t.pumpAndSettle();
      await tapKey(t, 'nk-deposit-d1');
      expect(find.text('Hoàn cược'), findsNothing);
      expect(api.procs, isEmpty);
    });

    testWidgets('lô không có tiền: chỉ chặng; Mở lô sang lô Kho', (t) async {
      await openLot(t, code: 'EP 63B');
      expect(find.text('Còn trả NCC'), findsNothing);
      expect(find.text('Trả trước NCC'), findsNothing);
      expect(find.text('Cược vỏ container'), findsNothing);
      expect(find.text('Chặng'), findsWidgets);
      await tapKey(t, 'nk-lot-open-kho');
      expect(find.text('Lô Kho l63b'), findsOneWidget);
    });

    testWidgets('Ghi cược: bàn phím số, tài khoản → gửi đủ, dòng mới hiện', (
      t,
    ) async {
      final api = await openLot(t);
      await tapKey(t, 'nk-deposit-add');
      final save = find.byKey(const ValueKey('nk-deposit-save'));
      expect(t.widget<FilledButton>(save).onPressed, isNull);
      await t.tap(find.byKey(const ValueKey('nk-deposit-amount')));
      await t.pumpAndSettle();
      await typeMoney(t, '2000000');
      expect(find.text('Ghi cược · 2.000.000đ'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('nk-deposit-account')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('nk-deposit-account-a1')));
      await t.pumpAndSettle();
      await t.tap(save);
      await t.pumpAndSettle();
      expect(api.deposits.single, ('l64', 2000000, '2026-11-30', null, 'a1'));
      expect(find.byKey(const ValueKey('nk-deposit-d2')), findsOneWidget);
      expect(find.text('2.000.000đ'), findsOneWidget);
    });

    testWidgets('Hoàn cược: hoàn thiếu → hiện phần trừ, gửi số hoàn + lý do', (
      t,
    ) async {
      final api = await openLot(t);
      await tapKey(t, 'nk-deposit-d1');
      expect(find.text('Ghi hoàn · 5.000.000đ'), findsOneWidget);
      expect(find.byKey(const ValueKey('nk-return-deducted')), findsNothing);
      await t.tap(find.byKey(const ValueKey('nk-return-amount')));
      await t.pumpAndSettle();
      for (var i = 0; i < 7; i++) {
        await t.tap(find.byKey(const ValueKey('inv-key-del')));
      }
      await typeMoney(t, '4500000');
      expect(find.text('trừ 500.000đ thành khoản chi của lô'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('nk-return-reason')));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).last, 'Móp vỏ');
      await t.tap(find.text('Xong'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('nk-return-save')));
      await t.pumpAndSettle();
      expect(api.returns.single, ('d1', 4500000, '2026-11-30', 'Móp vỏ'));
      expect(find.text('Đã hoàn'), findsOneWidget);
      // Đã hoàn: không mở lại khay hoàn.
      await tapKey(t, 'nk-deposit-d1');
      expect(find.text('Hoàn cược'), findsNothing);
    });

    testWidgets('Hoàn cược quá số cược: báo, giữ số cũ', (t) async {
      final api = await openLot(t);
      await tapKey(t, 'nk-deposit-d1');
      await t.tap(find.byKey(const ValueKey('nk-return-amount')));
      await t.pumpAndSettle();
      await typeMoney(t, '0');
      expect(find.text('Số hoàn không quá số cược.'), findsOneWidget);
      expect(find.text('Ghi hoàn · 5.000.000đ'), findsOneWidget);
      expect(api.returns, isEmpty);
    });

    testWidgets('Xoá cược: hỏi lại rồi xoá', (t) async {
      final api = await openLot(t);
      await tapKey(t, 'nk-deposit-d1');
      await t.tap(find.byKey(const ValueKey('nk-deposit-delete')));
      await t.pumpAndSettle();
      expect(find.text('Xoá cược 5.000.000đ?'), findsOneWidget);
      await t.tap(find.text('Xoá cược').last);
      await t.pumpAndSettle();
      expect(api.deleted, ['d1']);
      expect(find.text('Chưa có cược'), findsOneWidget);
    });

    testWidgets('ghi được việc nhưng thiếu kho.cost: không thêm, không hoàn', (
      t,
    ) async {
      await openLot(t, perms: const NkPerms(read: true, write: true));
      expect(find.byKey(const ValueKey('nk-deposit-add')), findsNothing);
      await tapKey(t, 'nk-deposit-d1');
      expect(find.text('Hoàn cược'), findsNothing);
    });
  });

  group('Thanh toán lô (NK-B)', () {
    Future<FakeNkApi> openPay(WidgetTester t, {NkPerms perms = full}) async {
      final api = await pump(t, perms: perms);
      await t.tap(find.text('EP 64'));
      await t.pumpAndSettle();
      await tapKey(t, 'nk-lot-pay');
      expect(find.text('Thanh toán lô'), findsWidgets);
      expect(find.byKey(const ValueKey('nk-pay-hero')), findsOneWidget);
      return api;
    }

    Future<void> tapSegment(WidgetTester t, String key, String label) async {
      await t.tap(
        find.descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.text(label),
        ),
      );
      await t.pumpAndSettle();
    }

    testWidgets('số chính, hai nhóm có tổng, khoản ¥ đã trả có tỉ lệ', (
      t,
    ) async {
      await openPay(t);
      expect(find.text('Trả trước NCC'), findsOneWidget);
      expect(find.text('50.000 ¥'), findsOneWidget);
      expect(find.text('1 khoản chưa trả'), findsOneWidget);
      expect(find.text('2.690.000 ¥'), findsOneWidget, reason: 'tổng ¥');
      expect(find.text('5.000.000đ'), findsWidgets);
      expect(find.text('Trả 12/11 · 162,40 đ/¥'), findsOneWidget);
      expect(find.text('Hạn 08/12'), findsOneWidget);
      expect(find.text('Trả 28/11 · Từ bảng kê'), findsOneWidget);
    });

    testWidgets('khoản từ bảng kê: không mở khay, báo sửa ở đâu', (t) async {
      final api = await openPay(t);
      await tapKey(t, 'nk-cost-k3');
      expect(find.byKey(const ValueKey('nk-cost-save')), findsNothing);
      expect(find.text('Sửa ở Bảng kê của đại lý.'), findsOneWidget);
      expect(api.costEdits, isEmpty);
    });

    testWidgets('Chưa trả → Đã trả: ngày hôm nay, tài khoản, số đ → chỉ gửi '
        'trường đổi; đọc lại thấy Đã trả', (t) async {
      final api = await openPay(t);
      await tapKey(t, 'nk-cost-k2');
      final save = find.byKey(const ValueKey('nk-cost-save'));
      expect(
        t.widget<FilledButton>(save).onPressed,
        isNull,
        reason: 'chưa đổi',
      );
      expect(find.text('≈ 232.500.000đ theo 186,00 đ/¥'), findsOneWidget);
      await tapSegment(t, 'nk-cost-status', 'Đã trả');
      expect(find.text('Hôm nay, 30/11'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('nk-cost-vnd')));
      await t.pumpAndSettle();
      await typeMoney(t, '230000000');
      expect(find.text('Đã trả 230.000.000đ · 184,00 đ/¥'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('nk-cost-account')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('nk-cost-account-a1')));
      await t.pumpAndSettle();
      await t.tap(save);
      await t.pumpAndSettle();
      expect(api.costEdits.single.$2, 'k2');
      expect(api.costEdits.single.$3, {
        'vnd': 230000000,
        'status': 'paid',
        'date': '2026-11-30',
        'account_id': 'a1',
      });
      expect(find.text('Đã trả hết'), findsOneWidget);
    });

    testWidgets('thêm khoản chi phí: tên + số tiền → POST đủ, dòng mới hiện', (
      t,
    ) async {
      final api = await openPay(t);
      await tapKey(t, 'nk-pay-add');
      await tapSegment(t, 'nk-cost-kind', 'Chi phí ₫');
      final save = find.byKey(const ValueKey('nk-cost-save'));
      expect(t.widget<FilledButton>(save).onPressed, isNull);
      await t.tap(find.byKey(const ValueKey('nk-cost-name')));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('nk-cost-name-input')),
        'Cước biển',
      );
      await t.pump();
      await t.tap(find.text('Xong'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('nk-cost-amount')));
      await t.pumpAndSettle();
      await typeMoney(t, '18500000');
      await t.tap(save);
      await t.pumpAndSettle();
      expect(api.costAdds.single.$2, {
        'name': 'Cước biển',
        'vnd': 18500000,
        'status': 'planned',
      });
      expect(find.byKey(const ValueKey('nk-cost-new')), findsOneWidget);
    });

    testWidgets('xoá khoản: hỏi lại rồi xoá', (t) async {
      final api = await openPay(t);
      await tapKey(t, 'nk-cost-k2');
      await tapKey(t, 'nk-cost-delete');
      expect(find.text('Xoá khoản "Còn lại khi nhận B/L"?'), findsOneWidget);
      await t.tap(find.text('Xoá khoản').last);
      await t.pumpAndSettle();
      expect(api.costDeletes, ['k2']);
      expect(find.byKey(const ValueKey('nk-cost-k2')), findsNothing);
    });

    testWidgets('ghi lỗi: ở lại màn, báo lỗi', (t) async {
      final api = await openPay(t);
      api.failCost = true;
      await tapKey(t, 'nk-cost-k2');
      await tapSegment(t, 'nk-cost-status', 'Đã trả');
      await t.tap(find.byKey(const ValueKey('nk-cost-save')));
      await t.pumpAndSettle();
      expect(find.text('Không lưu được. Thử lại sau.'), findsOneWidget);
      expect(find.byKey(const ValueKey('nk-pay-hero')), findsOneWidget);
    });

    testWidgets('chỉ xem tiền (thiếu kho.write / finance.expenses): không +, '
        'không mở khay', (t) async {
      await openPay(
        t,
        perms: const NkPerms(read: true, write: true, money: true),
      );
      expect(find.byKey(const ValueKey('nk-pay-add')), findsNothing);
      await tapKey(t, 'nk-cost-k2');
      expect(find.byKey(const ValueKey('nk-cost-save')), findsNothing);
    });
  });

  group('Lô mới', () {
    testWidgets('mã + nhà cung cấp (ẩn NCC ngừng) → tạo, mở chi tiết', (
      t,
    ) async {
      final api = await pump(t);
      await t.tap(find.byKey(const ValueKey('nk-track-new')));
      await t.pumpAndSettle();
      final save = find.byKey(const ValueKey('nk-new-save'));
      expect(t.widget<FilledButton>(save).onPressed, isNull);
      await t.tap(find.byKey(const ValueKey('nk-new-code')));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('nk-new-code-input')),
        ' EP 68 ',
      );
      await t.pump();
      await t.tap(find.text('Xong'));
      await t.pumpAndSettle();
      expect(t.widget<FilledButton>(save).onPressed, isNull);
      await t.tap(find.byKey(const ValueKey('nk-new-supplier')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('nk-new-supplier-s2')), findsNothing);
      await t.tap(find.byKey(const ValueKey('nk-new-supplier-s1')));
      await t.pumpAndSettle();
      await t.tap(save);
      await t.pumpAndSettle();
      expect(api.created.single, ('EP 68', 's1', null));
      expect(find.text('Lô EP 68'), findsOneWidget);
    });

    testWidgets('thiếu kho.write: không có nút +', (t) async {
      await pump(t, perms: const NkPerms(read: true, write: true));
      expect(find.byKey(const ValueKey('nk-track-new')), findsNothing);
    });
  });

  group('Khung ứng dụng Nhập khẩu', () {
    const module = ImportModule();
    final manifest = AppManifest(
      shell: true,
      apps: const [
        ManifestApp(
          key: 'import',
          name: 'Nhập khẩu',
          order: 4,
          enabled: true,
          items: [
            ManifestItem('nk_track'),
            ManifestItem('nk_process'),
            ManifestItem('nk_lots'),
            ManifestItem('nk_suppliers'),
            ManifestItem('nk_customs'),
          ],
        ),
      ],
    );

    AppShellLayout layout(Set<String> perms) {
      final policy = AccessPolicy(perms);
      final entries = module.navEntries();
      return buildAppShellLayout(
        manifest: manifest,
        declared: entries,
        visible: [
          for (final e in entries)
            if (e.access.isSatisfiedBy(policy)) e,
        ],
        routes: {for (final r in module.routes()) r.name: r},
        allowed: (r) => r.access.isSatisfiedBy(policy),
        supports: (_) => true,
      );
    }

    test(
      'Quy trình, Hải quan chỉ ở "Thêm" dạng mở trên web; tab là Theo dõi',
      () {
        final app = layout({'nk.read', 'kho.read'}).apps.single;
        expect(app.tabs.map((i) => i.key), ['nk_track']);
        expect(app.more.map((i) => i.key), ['nk_process', 'nk_customs']);
        expect(app.more.every((i) => i.isWeb), isTrue);
        expect(app.more.first.webUrl, endsWith('/import/process'));
        expect(app.first?.key, 'nk_track');
      },
    );

    test('Lô hàng, Nhà cung cấp mở màn Kho trên app (như web)', () {
      const inv = InventoryModule();
      final policy = AccessPolicy({'nk.read', 'kho.read'});
      final entries = [...module.navEntries(), ...inv.navEntries()];
      final routes = [...module.routes(), ...inv.routes()];
      final app = buildAppShellLayout(
        manifest: manifest,
        declared: entries,
        visible: [
          for (final e in entries)
            if (e.access.isSatisfiedBy(policy)) e,
        ],
        routes: {for (final r in routes) r.name: r},
        allowed: (r) => r.access.isSatisfiedBy(policy),
        supports: (_) => true,
      ).apps.single;
      final byKey = {for (final i in app.items) i.key: i};
      expect(byKey['nk_lots']?.entry.routeName, 'kho.lots');
      expect(byKey['nk_suppliers']?.entry.routeName, 'kho.suppliers');
      expect(byKey['nk_lots']?.isWeb, isFalse);
    });

    test('thiếu quyền: không có ứng dụng, mục web cũng ẩn', () {
      expect(layout({'kho.read'}).apps, isEmpty);
    });
  });
}
