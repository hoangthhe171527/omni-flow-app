import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/app/apps/app_manifest.dart';
import 'package:omni_app/app/apps/app_shell_layout.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/import/application/nk_providers.dart';
import 'package:omni_app/modules/import/data/nk_api.dart';
import 'package:omni_app/modules/import/domain/nk_models.dart';
import 'package:omni_app/modules/import/import_module.dart';
import 'package:omni_app/modules/import/presentation/track_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';

/// API Nhập khẩu giả: lô trong bộ nhớ, ghi lại mọi lần ghi.
class FakeNkApi extends NkApi {
  FakeNkApi(this.lots, {this.failProc = false}) : super(ApiClient(Dio()));

  final List<NkLot> lots;
  final bool failProc;
  final ships = <(String, Map<String, Object?>)>[];
  final procs = <(String, String, bool)>[];

  @override
  Future<List<NkLot>> listLots() async => lots;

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
    return lots.firstWhere((l) => l.id == id);
  }

  @override
  Future<NkLot> markProc(String id, String key, bool done) async {
    if (failProc) throw StateError('x');
    procs.add((id, key, done));
    return lots.firstWhere((l) => l.id == id);
  }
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
  ),
];

void main() {
  Future<FakeNkApi> pump(
    WidgetTester t, {
    NkPerms perms = const NkPerms(read: true, write: true),
    bool failProc = false,
  }) async {
    t.view.physicalSize = const Size(390, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final api = FakeNkApi(_lots, failProc: failProc);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          nkApiProvider.overrideWithValue(api),
          nkPermsProvider.overrideWithValue(perms),
          nkTodayProvider.overrideWithValue('2026-11-30'),
        ],
        child: const MaterialApp(home: TrackPage()),
      ),
    );
    await t.pumpAndSettle();
    return api;
  }

  group('Theo dõi lô', () {
    testWidgets('nhóm Đang về theo ETA, trễ hẹn có nhãn, lô cũ ẩn', (t) async {
      await pump(t);
      expect(find.text('ĐANG VỀ · 3 LÔ'), findsOneWidget);
      expect(find.text('Trễ hẹn'), findsOneWidget);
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
    });
  });

  group('Khay lô', () {
    Future<FakeNkApi> openLot(
      WidgetTester t, {
      NkPerms? perms,
      bool failProc = false,
    }) async {
      final api = await pump(
        t,
        perms: perms ?? const NkPerms(read: true, write: true),
        failProc: failProc,
      );
      await t.tap(find.text('EP 64'));
      await t.pumpAndSettle();
      expect(find.text('Lô EP 64'), findsOneWidget);
      return api;
    }

    FilledButton save(WidgetTester t) =>
        t.widget<FilledButton>(find.byKey(const ValueKey('nk-sheet-save')));

    testWidgets(
      'việc tự động: xám, không bấm được, đọc "tự động từ dữ liệu lô"',
      (t) async {
        final api = await openLot(t);
        final handle = t.ensureSemantics();
        expect(
          find.bySemanticsLabel(RegExp('tự động từ dữ liệu lô')),
          findsNWidgets(2),
        );
        handle.dispose();
        expect(find.text('tự động · 24/11'), findsOneWidget);
        await t.tap(
          find.byKey(const ValueKey('nk-proc-s3|Ngày xuất cảng (ETD)')),
        );
        await t.pumpAndSettle();
        expect(save(t).onPressed, isNull);
        expect(api.procs, isEmpty);
        expect(find.text('3. XUẤT CẢNG NHẬT'), findsNothing);
        expect(
          find.text('2. XUẤT CẢNG NHẬT · ĐANG Ở BƯỚC NÀY'),
          findsOneWidget,
        );
      },
    );

    testWidgets('tick việc tay + đổi chặng → Lưu gửi đúng', (t) async {
      final api = await openLot(t);
      expect(save(t).onPressed, isNull);
      await t.tap(find.text('Sale Contract'));
      await t.pumpAndSettle();
      expect(find.text('3/3'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('nk-sheet-stage')));
      await t.pumpAndSettle();
      // "Đã về kho" không chọn được trên app.
      expect(
        find.byKey(const ValueKey('nk-sheet-stage-received')),
        findsNothing,
      );
      await t.tap(find.byKey(const ValueKey('nk-sheet-stage-at_port')));
      await t.pumpAndSettle();
      expect(find.text('Đã về cảng'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('nk-sheet-save')));
      await t.pumpAndSettle();
      expect(api.ships.single.$1, 'l64');
      expect(api.ships.single.$2, {'stage': 'at_port'});
      expect(api.procs, [('l64', 's1|Sale Contract', true)]);
      expect(find.text('Lô EP 64'), findsNothing);
      expect(find.text('Đã lưu lô EP 64'), findsOneWidget);
    });

    testWidgets('trả trước + tỉ lệ tạm, ô trống "Thêm", Mở lô (artifact)', (
      t,
    ) async {
      await openLot(t);
      expect(find.text('Tokyo Gakki · 54 cây'), findsOneWidget);
      expect(find.text('Trả trước NCC'), findsOneWidget);
      expect(find.text('50.000 ¥'), findsOneWidget);
      expect(find.text('186,00'), findsOneWidget);
      expect(find.text('Cây, chi phí'), findsOneWidget);
      // ETD, ATA, B/L, cảng trống, đại lý chưa chọn → "Thêm" màu hành động.
      expect(find.text('Thêm'), findsNWidgets(5));
      expect(find.text('Chưa có'), findsNothing);
      expect(find.text('TGHU 812 004 1'), findsOneWidget);
    });

    testWidgets('Container · seal: chọn ô, sửa seal → Lưu gửi seal', (t) async {
      final api = await openLot(t);
      await t.tap(find.byKey(const ValueKey('nk-sheet-container')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('nk-sheet-pick-seal')));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('nk-sheet-input-seal')),
        'SL-778',
      );
      await t.pump();
      await t.tap(find.text('Xong'));
      await t.pumpAndSettle();
      expect(find.text('TGHU 812 004 1 · SL-778'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('nk-sheet-save')));
      await t.pumpAndSettle();
      expect(api.ships.single.$2, {'seal': 'SL-778'});
    });

    testWidgets('thiếu kho.cost: không có dòng tiền', (t) async {
      await pump(t);
      await t.tap(find.text('EP 63B'));
      await t.pumpAndSettle();
      expect(find.text('Còn trả NCC'), findsNothing);
      expect(find.text('Trả trước NCC'), findsNothing);
      expect(find.text('Tỉ lệ tạm'), findsNothing);
      expect(find.text('Mở lô'), findsOneWidget);
    });

    testWidgets('đại lý ngừng dùng không hiện để chọn', (t) async {
      final api = await openLot(t);
      await t.tap(find.byKey(const ValueKey('nk-sheet-forwarder')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('nk-sheet-fwd-f2')), findsNothing);
      await t.tap(find.byKey(const ValueKey('nk-sheet-fwd-f1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('nk-sheet-save')));
      await t.pumpAndSettle();
      expect(api.ships.single.$1, 'l64');
      expect(api.ships.single.$2, {'forwarder_id': 'f1'});
    });

    testWidgets('lưu lỗi: khay ở lại, báo lỗi', (t) async {
      await openLot(t, failProc: true);
      await t.tap(find.text('Sale Contract'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('nk-sheet-save')));
      await t.pumpAndSettle();
      expect(find.text('Lô EP 64'), findsOneWidget);
      expect(find.text('Không lưu được. Thử lại sau.'), findsOneWidget);
    });

    testWidgets('chỉ xem: không có nút Lưu, không tick được', (t) async {
      final api = await openLot(
        t,
        perms: const NkPerms(read: true, write: false),
      );
      expect(find.byKey(const ValueKey('nk-sheet-save')), findsNothing);
      // Ô trống chỉ xem: "Chưa có" xám, không có "Thêm".
      expect(find.text('Thêm'), findsNothing);
      expect(find.text('Chưa có'), findsWidgets);
      await t.tap(find.text('Sale Contract'));
      await t.pumpAndSettle();
      expect(find.text('2/3'), findsOneWidget);
      expect(api.procs, isEmpty);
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

    test('thiếu quyền: không có ứng dụng, mục web cũng ẩn', () {
      expect(layout({'kho.read'}).apps, isEmpty);
    });
  });
}
