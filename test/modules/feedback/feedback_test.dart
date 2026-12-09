import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/config/app_config.dart';
import 'package:omni_app/core/nav/reported_screen.dart';
import 'package:omni_app/core/nav/screen_menu.dart';
import 'package:omni_app/core/net/idempotency.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/feedback/application/feedback_providers.dart';
import 'package:omni_app/modules/feedback/data/feedback_api.dart';
import 'package:omni_app/modules/feedback/domain/feedback_models.dart';
import 'package:omni_app/modules/feedback/domain/feedback_screen.dart';
import 'package:omni_app/modules/feedback/feedback.dart';
import 'package:omni_app/modules/feedback/presentation/feedback_detail_page.dart';
import 'package:omni_app/modules/feedback/presentation/feedback_list_page.dart';
import 'package:omni_app/modules/notifications/application/push_notifications.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

/// Góp ý và báo lỗi trên app (`08-GOP-Y.md` §2, artifact "Giữ hàng, bảng lô,
/// góp ý" § 3 › App): lọc danh sách, thân gửi (Idempotency-Key + context),
/// nút theo `can`, nhãn Agent, liên kết sâu từ thông báo.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  group('mô hình', () {
    test(
      'nhãn Agent: có PR thì "Agent · PR #123", người thường không nhãn',
      () {
        final withPr = FeedbackComment.fromJson({
          'id': 'c1',
          'kind': 'comment',
          'body': 'Đã sửa',
          'actor_kind': 'agent',
          'pr_url': 'https://github.com/x/y/pull/123',
        });
        expect(withPr.byAgent, isTrue);
        expect(withPr.agentBadge, 'Agent · PR #123');

        final noPr = FeedbackComment.fromJson({
          'id': 'c2',
          'actor_kind': 'agent',
        });
        expect(noPr.agentBadge, 'Agent');

        final user = FeedbackComment.fromJson({
          'id': 'c3',
          'actor_kind': 'user',
          'pr_url': 'https://github.com/x/y/pull/9',
        });
        expect(user.agentBadge, isNull);
      },
    );

    test('nhãn màn "Báo lỗi màn này": module › tiêu đề, không lặp', () {
      expect(
        ReportedScreen.labelOf(
          section: 'Kho hàng',
          title: 'Nhận hàng',
          url: '/x',
        ),
        'Kho hàng › Nhận hàng',
      );
      expect(
        ReportedScreen.labelOf(section: 'Nhân sự', title: 'Nhân sự', url: '/x'),
        'Nhân sự',
      );
      expect(ReportedScreen.labelOf(url: '/kho/in'), '/kho/in');
    });

    test('bộ lọc → tham số GET /feedback', () {
      const q = FeedbackQuery(
        status: 'dang_lam',
        priority: 'gap',
        q: ' #27 ',
        mine: true,
      );
      expect(q.toQuery(page: 2), {
        'status': 'dang_lam',
        'priority': 'gap',
        'q': '#27',
        'mine': 1,
        'page': 2,
        'per_page': 50,
      });
      expect(const FeedbackQuery().toQuery(), {'page': 1, 'per_page': 50});
    });

    test('meta: số đếm theo trạng thái, ưu tiên thiếu thì 3 mức mặc định', () {
      final m = FeedbackListMeta.fromJson({
        'counts': {'all': 27, 'moi': 4, 'mine': 5},
      });
      expect(m.countOf('all'), 27);
      expect(m.countOf('da_sua'), 0);
      expect(m.priorities.map((p) => p.key), ['gap', 'binh_thuong', 'thap']);
    });
  });

  group('gửi góp ý (POST /feedback)', () {
    test('thân JSON có screen + context, header Idempotency-Key', () async {
      final server = _Server();
      final api = FeedbackApi(ApiClient(server.dio), IdempotencyKeys());
      final body = feedbackCreateBody(
        title: '  Nút Lưu bị che ',
        description: 'Bàn phím che nút Lưu.',
        screen: const FeedbackScreen(
          kind: FeedbackScreenKind.item,
          app: 'stock',
          item: 'kho_in',
          label: 'Kho › Nhập kho',
          url: '/kho/in',
        ),
        priority: 'gap',
        context: const FeedbackDraftContext(
          client: 'app',
          version: AppConfig.appVersion,
          platform: 'iOS',
          viewport: '390x844',
        ),
      );
      await api.create(body);

      final req = server.requests.single;
      expect(req.method, 'POST');
      expect(req.path, '/feedback');
      expect(req.headers[idempotencyHeader], isA<String>());
      expect((req.headers[idempotencyHeader] as String).length, 36);
      expect(req.body, {
        'title': 'Nút Lưu bị che',
        'description': 'Bàn phím che nút Lưu.',
        // Đủ sáu trường (trống = null).
        'screen': {
          'kind': 'item',
          'app': 'stock',
          'item': 'kho_in',
          'label': 'Kho › Nhập kho',
          'url': '/kho/in',
          'record': null,
        },
        'priority': 'gap',
        'context': {
          'client': 'app',
          'version': AppConfig.appVersion,
          'platform': 'iOS',
          'viewport': '390x844',
        },
      });
    });

    testWidgets('sheet "Báo lỗi màn này" màn ngoài menu: giữ nhãn + link như '
        'phiếu cũ, gửi kèm context của máy', (t) async {
      final server = _Server();
      await _pumpApp(
        t,
        server,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => showFeedbackCreateSheet(
                  context,
                  screen: const ReportedScreen(
                    label: 'Kho hàng › Nhận hàng',
                    url: '/kho/in',
                  ),
                ),
                child: const Text('báo'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('báo'));
      await t.pumpAndSettle();

      expect(find.text('Gửi góp ý'), findsOneWidget);
      expect(find.text('Kho hàng › Nhận hàng'), findsOneWidget);
      // Chưa có tiêu đề: không gửi, báo dưới ô.
      await t.tap(find.byKey(const ValueKey('feedback-submit')));
      await t.pumpAndSettle();
      expect(server.requests, isEmpty);
      expect(find.text('Nhập tiêu đề.'), findsOneWidget);

      await t.enterText(
        find.byKey(const ValueKey('feedback-title')),
        'Nút Lưu bị che',
      );
      await t.tap(find.byKey(const ValueKey('feedback-priority-gap')));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('feedback-submit')));
      await t.pumpAndSettle();

      expect(server.requests.map((r) => '${r.method} ${r.path}'), [
        'POST /feedback',
      ]);
      final req = server.requests.single;
      expect(req.headers[idempotencyHeader], isNotNull);
      final b = req.body as Map;
      expect(b['title'], 'Nút Lưu bị che');
      expect(b['priority'], 'gap');
      // Không khớp màn nào của menu (cây rỗng): `kind: null` + nhãn + link.
      expect(b['screen'], {
        'kind': null,
        'app': null,
        'item': null,
        'label': 'Kho hàng › Nhận hàng',
        'url': '/kho/in',
        'record': null,
      });
      expect(b['context'], {
        'client': 'app',
        'version': AppConfig.appVersion,
        'platform': isA<String>(),
        'viewport': '390x844',
      });
      // Sheet đóng sau khi gửi.
      expect(find.byKey(const ValueKey('feedback-submit')), findsNothing);
    });
  });

  group('danh sách', () {
    testWidgets('chip trạng thái có số đếm; chạm chip / lọc ưu tiên, Của '
        'tôi → gửi đúng tham số', (t) async {
      final server = _Server();
      await _pumpApp(t, server, home: const FeedbackListPage());

      expect(find.text('Góp ý và báo lỗi'), findsOneWidget);
      expect(find.text('Bảng lô không thấy cột giá bên phải'), findsOneWidget);
      // Số đếm của meta.counts (không theo bộ lọc).
      expect(find.text('27'), findsOneWidget);
      expect(find.text('18'), findsOneWidget);
      expect(find.text('Gửi góp ý'), findsOneWidget);
      expect(server.lastList, {'page': '1', 'per_page': '50'});

      await t.tap(find.byKey(const ValueKey('feedback-status-moi')));
      await t.pumpAndSettle();
      expect(server.lastList['status'], 'moi');

      await t.tap(find.byKey(const ValueKey('feedback-filter')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('feedback-filter-priority-gap')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('feedback-filter-mine')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('feedback-filter-done')));
      await t.pumpAndSettle();

      expect(server.lastList, {
        'status': 'moi',
        'priority': 'gap',
        'mine': '1',
        'page': '1',
        'per_page': '50',
      });
      // Bộ lọc đang bật hiện thành viên gỡ được.
      expect(
        find.byKey(const ValueKey('feedback-active-priority')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('feedback-active-mine')),
        findsOneWidget,
      );
    });
  });

  group('chọn màn theo menu (luật web screen.ts)', () {
    test('thân gửi đủ ba kiểu, nhãn theo tên hiện tại trong menu', () {
      Map<String, dynamic>? body(FeedbackScreenPick pick, {String? record}) =>
          feedbackScreenPayload(
            pick: pick,
            menu: _menu,
            url: ' /import/lots/abc ',
            record: record,
          )?.toJson();

      expect(body(const PickScreenItem('import', 'nk_lots'), record: 'NK1'), {
        'kind': 'item',
        'app': 'import',
        'item': 'nk_lots',
        'label': 'Nhập khẩu › Lô hàng',
        'url': '/import/lots/abc',
        'record': 'NK1',
      });
      expect(body(const PickScreenApp('import')), {
        'kind': 'app',
        'app': 'import',
        'item': null,
        'label': 'Nhập khẩu',
        'url': '/import/lots/abc',
        'record': null,
      });
      expect(body(const PickScreenOther()), {
        'kind': 'other',
        'app': null,
        'item': null,
        'label': 'Khác / không rõ màn',
        'url': '/import/lots/abc',
        'record': null,
      });
      // Bản ghi ≤ 100 ký tự.
      final long = body(
        const PickScreenItem('import', 'nk_lots'),
        record: 'x' * 150,
      );
      expect((long!['record'] as String).length, 100);
    });

    test('đường dẫn → mục: tiền tố dài nhất; "/" chỉ khớp đúng; bỏ tiền tố '
        'bản sao tab; đang xem bản ghi → mã', () {
      final deep = feedbackScreenForPath(_menu, '/import/lots/new?x=1')!;
      expect(deep.pick, const PickScreenItem('import', 'nk_lots_new'));
      expect(deep.detail, isFalse);

      final lot = feedbackScreenForPath(_menu, '/import/lots/abc%20d')!;
      expect(lot.pick, const PickScreenItem('import', 'nk_lots'));
      expect(lot.detail, isTrue);
      // Tiêu đề thanh trên khác tên màn → là mã bản ghi.
      expect(
        feedbackRecordOf('/import/lots/abc', lot.item, 'NK2611-07 · 92 cây'),
        'NK2611-07',
      );
      // Tiêu đề trùng tên màn → đoạn cuối đường dẫn (đã giải mã).
      expect(
        feedbackRecordOf('/import/lots/abc%20d', lot.item, 'Lô hàng'),
        'abc d',
      );

      final clone = feedbackScreenForPath(_menu, '/a/import/lots')!;
      expect(clone.pick, const PickScreenItem('import', 'nk_lots'));
      expect(clone.detail, isFalse);

      expect(
        feedbackScreenForPath(_menu, '/')!.pick,
        const PickScreenItem('home', 'dashboard'),
      );
      // "/" không là tiền tố của mọi đường dẫn.
      expect(feedbackScreenForPath(_menu, '/settings/account'), isNull);
      expect(feedbackScreenForPath(_menu, '/importx'), isNull);
    });

    test('không khớp mục nào → phiếu cũ {kind: null, label, url}', () {
      expect(feedbackScreenForPath(_menu, '/settings/account'), isNull);
      expect(
        feedbackScreenPayload(
          pick: null,
          menu: _menu,
          url: '/settings/account',
          record: 'bỏ qua',
          looseLabel: 'Cài đặt › Tài khoản',
        )!.toJson(),
        {
          'kind': null,
          'app': null,
          'item': null,
          'label': 'Cài đặt › Tài khoản',
          'url': '/settings/account',
          'record': null,
        },
      );
      expect(feedbackScreenPayload(pick: null, menu: _menu), isNull);
    });

    test('so màn khi sửa: đổi nhãn đã lưu không tính là đổi màn', () {
      const saved = FeedbackScreen(
        kind: FeedbackScreenKind.item,
        app: 'import',
        item: 'nk_lots',
        label: 'Nhập khẩu › Lô (tên cũ)',
      );
      final now = feedbackScreenPayload(
        pick: feedbackPickOf(saved),
        menu: _menu,
      );
      expect(feedbackSameScreen(now, saved), isTrue);
      expect(
        feedbackSameScreen(
          feedbackScreenPayload(pick: const PickScreenOther(), menu: _menu),
          saved,
        ),
        isFalse,
      );
    });

    test('lọc màn → tham số GET /feedback; "Khác" không kèm màn', () {
      const q = FeedbackQuery(app: 'import', item: 'nk_lots');
      expect(q.toQuery(), {
        'app': 'import',
        'item': 'nk_lots',
        'page': 1,
        'per_page': 50,
      });
      final other = q.withScreen(app: feedbackNoAppFilter, item: 'nk_lots');
      expect(other.item, isNull);
      expect(other.toQuery(), {'app': 'other', 'page': 1, 'per_page': 50});
      expect(q.withScreen().toQuery(), {'page': 1, 'per_page': 50});
      expect(
        FeedbackListMeta.fromJson({
          'screen_counts': {
            'apps': {'import': 3},
            'items': {'nk_lots': 2},
            'other': 4,
          },
        }).screenCounts.item('nk_lots'),
        2,
      );
    });

    test('không bao giờ hiện khoá thô', () {
      // Màn không còn trong menu, phiếu không lưu nhãn.
      const gone = FeedbackScreen(
        kind: FeedbackScreenKind.item,
        app: 'sales',
        item: 'sales_quotes',
      );
      final v = feedbackScreenView(gone, _menu)!;
      expect(v.text, 'Không còn trong menu');
      expect(v.short, 'Không còn trong menu');
      expect(v.text, isNot(contains('sales_quotes')));
      // Còn nhãn đã lưu → nhãn đó.
      final kept = feedbackScreenView(
        const FeedbackScreen(
          kind: FeedbackScreenKind.item,
          app: 'sales',
          item: 'sales_quotes',
          label: 'Bán hàng › Báo giá',
        ),
        _menu,
      )!;
      expect(kept.text, 'Bán hàng › Báo giá');
      expect(kept.short, 'Báo giá');
      // Còn trong menu → tên hiện tại, không phải nhãn đã lưu.
      final live = feedbackScreenView(
        const FeedbackScreen(
          kind: FeedbackScreenKind.item,
          app: 'import',
          item: 'nk_lots',
          label: 'Nhập khẩu › Lô (tên cũ)',
          record: 'NK1',
        ),
        _menu,
      )!;
      expect(live.text, 'Nhập khẩu › Lô hàng');
      expect(live.short, 'Lô hàng');
      expect(live.record, 'NK1');
      expect(
        feedbackFilterLabels(
          const FeedbackQuery(app: 'sales', item: 'sales_quotes'),
          _menu,
        ),
        ('Không còn trong menu', 'Không còn trong menu'),
      );
      expect(feedbackFilterLabels(const FeedbackQuery(app: 'other'), _menu), (
        'Khác / không rõ màn',
        null,
      ));
    });

    testWidgets('"Báo lỗi màn này" trong menu: tự điền Ứng dụng › Màn + Bản '
        'ghi; gửi kind item', (t) async {
      final server = _Server();
      await _pumpSheet(
        t,
        server,
        screen: const ReportedScreen(
          label: 'Nhập khẩu › NK2611-07',
          url: '/a/import/lots/abc',
          title: 'NK2611-07',
        ),
      );
      expect(find.text('Nhập khẩu › Lô hàng'), findsOneWidget);
      expect(find.text('NK2611-07'), findsOneWidget);

      await t.enterText(find.byKey(const ValueKey('feedback-title')), 'Lệch');
      await t.tap(find.byKey(const ValueKey('feedback-submit')));
      await t.pumpAndSettle();
      expect((server.requests.single.body as Map)['screen'], {
        'kind': 'item',
        'app': 'import',
        'item': 'nk_lots',
        'label': 'Nhập khẩu › Lô hàng',
        'url': '/a/import/lots/abc',
        'record': 'NK2611-07',
      });
    });

    testWidgets('bộ chọn một cột trong cùng khay: ứng dụng → "Cả Nhập khẩu"; '
        'tìm → Khác; ✕ bỏ màn', (t) async {
      final server = _Server();
      await _pumpSheet(t, server);
      expect(find.text('Chọn màn'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('feedback-screen')));
      await t.pumpAndSettle();
      // Gốc: ứng dụng có số màn + "Khác / không rõ màn".
      expect(
        find.byKey(const ValueKey('feedback-screen-app-import')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('feedback-submit')), findsNothing);
      await t.tap(find.byKey(const ValueKey('feedback-screen-app-import')));
      await t.pumpAndSettle();
      expect(find.text('Đơn mua'.toUpperCase()), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('feedback-screen-whole-import')));
      await t.pumpAndSettle();
      // Về form, dòng Màn hình là tên ứng dụng.
      expect(find.byKey(const ValueKey('feedback-submit')), findsOneWidget);
      expect(find.text('Nhập khẩu'), findsOneWidget);

      // Mở lại: vào thẳng ứng dụng đang chọn; ‹ về gốc; tìm.
      await t.tap(find.byKey(const ValueKey('feedback-screen')));
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('feedback-screen-whole-import')),
        findsOneWidget,
      );
      await t.tap(find.byKey(const ValueKey('feedback-screen-back')));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('feedback-screen-search-field')),
        'theo doi',
      );
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('feedback-screen-hit-import-nk_track')),
        findsOneWidget,
      );
      expect(find.text('1 màn khớp'.toUpperCase()), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('feedback-screen-other')));
      await t.pumpAndSettle();
      expect(find.text('Khác / không rõ màn'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('feedback-screen-clear')));
      await t.pumpAndSettle();
      expect(find.text('Chọn màn'), findsOneWidget);

      await t.enterText(find.byKey(const ValueKey('feedback-title')), 'Chung');
      await t.tap(find.byKey(const ValueKey('feedback-submit')));
      await t.pumpAndSettle();
      // Không chọn màn: không gửi `screen`.
      expect(
        (server.requests.single.body as Map).containsKey('screen'),
        isFalse,
      );
    });

    testWidgets('422 screen.item → câu dưới ô Màn hình, sheet giữ nguyên', (
      t,
    ) async {
      var retried = 0;
      final server = _Server(
        createErrors: {
          'screen.item': ['The selected screen.item is invalid.'],
        },
      );
      await _pumpSheet(
        t,
        server,
        menu: ScreenMenu(apps: _menu.apps, retry: () => retried++),
        screen: const ReportedScreen(label: 'x', url: '/import/lots'),
      );
      await t.enterText(find.byKey(const ValueKey('feedback-title')), 'Lỗi');
      await t.tap(find.byKey(const ValueKey('feedback-submit')));
      await t.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('feedback-screen')),
          matching: find.textContaining('không còn trong menu của bạn'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('feedback-submit')), findsOneWidget);
      expect(retried, 1, reason: 'tải lại cây màn để bộ chọn bỏ màn đó');
    });

    testWidgets('danh sách: tên màn theo menu + mã; lọc Ứng dụng › Màn có số '
        'đếm → app/item', (t) async {
      final server = _Server(
        listScreen: {
          'kind': 'item',
          'app': 'import',
          'item': 'nk_lots',
          'label': 'Nhập khẩu › Lô (cũ)',
          'url': '/import/lots/1',
          'record': 'NK2611-07',
        },
      );
      await _pumpApp(t, server, home: const FeedbackListPage(), menu: _menu);
      expect(find.textContaining('Lô hàng · NK2611-07'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('feedback-filter')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('feedback-filter-app-import')));
      await t.pumpAndSettle();
      // Số cạnh màn: meta.screen_counts.items.
      final lots = find.byKey(const ValueKey('feedback-filter-item-nk_lots'));
      expect(
        find.descendant(of: lots, matching: find.text('2')),
        findsOneWidget,
      );
      await t.ensureVisible(lots);
      await t.pumpAndSettle();
      await t.tap(lots);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('feedback-filter-done')));
      await t.pumpAndSettle();
      expect(server.lastList, {
        'app': 'import',
        'item': 'nk_lots',
        'page': '1',
        'per_page': '50',
      });
      expect(find.byKey(const ValueKey('feedback-active-app')), findsOneWidget);
      // Gỡ ứng dụng là gỡ cả màn.
      await t.tap(find.byKey(const ValueKey('feedback-active-app')));
      await t.pumpAndSettle();
      expect(server.lastList, {'page': '1', 'per_page': '50'});
    });
  });

  group('chi tiết: nút theo can', () {
    Future<_Server> pumpDetail(
      WidgetTester t,
      Map<String, dynamic> can, {
      String status = 'dang_lam',
    }) async {
      final server = _Server(detailCan: can, detailStatus: status);
      await _pumpApp(t, server, home: const FeedbackDetailPage(id: 't27'));
      return server;
    }

    testWidgets('người xử lý Mới: Nhận việc → POST status dang_lam', (t) async {
      final s = await pumpDetail(t, {
        'start': true,
        'comment': true,
      }, status: 'moi');
      expect(find.byKey(const ValueKey('feedback-start')), findsOneWidget);
      expect(find.byKey(const ValueKey('feedback-fix')), findsNothing);
      expect(find.byKey(const ValueKey('feedback-verify')), findsNothing);
      await t.tap(find.byKey(const ValueKey('feedback-start')));
      await t.pumpAndSettle();
      final post = s.requests.lastWhere((r) => r.method == 'POST');
      expect(post.path, '/feedback/t27/status');
      expect(post.body, {'status': 'dang_lam'});
    });

    testWidgets('người xử lý Đang làm: Đã sửa kèm lời nhắn + PR', (t) async {
      final s = await pumpDetail(t, {
        'fix': true,
        'attach_pr': true,
        'comment': true,
      });
      expect(find.byKey(const ValueKey('feedback-start')), findsNothing);
      await t.tap(find.byKey(const ValueKey('feedback-fix')));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('feedback-fix-note')),
        'Ghim cột',
      );
      await t.enterText(
        find.byKey(const ValueKey('feedback-fix-pr')),
        'https://github.com/x/y/pull/123',
      );
      await t.tap(find.byKey(const ValueKey('feedback-fix-confirm')));
      await t.pumpAndSettle();
      final post = s.requests.lastWhere((r) => r.method == 'POST');
      expect(post.path, '/feedback/t27/status');
      expect(post.body, {
        'status': 'da_sua',
        'comment': 'Ghim cột',
        'pr_url': 'https://github.com/x/y/pull/123',
      });
    });

    testWidgets('người báo Đã sửa: Mở lại | Đã kiểm tra cùng hàng', (t) async {
      final s = await pumpDetail(t, {
        'verify': true,
        'reopen': true,
        'comment': true,
        'edit': false,
      }, status: 'da_sua');
      final reopen = find.byKey(const ValueKey('feedback-reopen'));
      final verify = find.byKey(const ValueKey('feedback-verify'));
      expect(reopen, findsOneWidget);
      expect(verify, findsOneWidget);
      // Hai lựa chọn ngang hàng: cùng cỡ, cùng hàng.
      expect(t.getSize(reopen), t.getSize(verify));
      expect(t.getTopLeft(reopen).dy, t.getTopLeft(verify).dy);
      expect(find.byKey(const ValueKey('feedback-edit')), findsNothing);

      await t.tap(verify);
      await t.pumpAndSettle();
      expect(
        s.requests.lastWhere((r) => r.method == 'POST').path,
        '/feedback/t27/verify',
      );
    });

    testWidgets('chỉ xem (không can nào): không khay đáy, không ô trả lời', (
      t,
    ) async {
      await pumpDetail(t, const {});
      expect(find.byKey(const ValueKey('feedback-detail-dock')), findsNothing);
      expect(find.byKey(const ValueKey('feedback-reply')), findsNothing);
      expect(find.byKey(const ValueKey('feedback-edit')), findsNothing);
    });

    testWidgets('của mình khi Mới: có Sửa', (t) async {
      await pumpDetail(t, {'edit': true, 'comment': true}, status: 'moi');
      expect(find.byKey(const ValueKey('feedback-edit')), findsOneWidget);
    });

    testWidgets('trao đổi: dòng trợ lý AI mang nhãn "Agent · PR #123"', (
      t,
    ) async {
      await pumpDetail(t, {'comment': true});
      expect(find.text('Agent · PR #123'), findsOneWidget);
      expect(find.text('Giao trợ lý AI sửa, ưu tiên Gấp.'), findsOneWidget);
      // Bốn bước tiến độ.
      for (final s in FeedbackStatus.all) {
        expect(find.byKey(ValueKey('feedback-step-$s')), findsOneWidget);
      }
    });

    testWidgets('trả lời → POST comments {body}', (t) async {
      final s = await pumpDetail(t, {'comment': true});
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('feedback-reply')),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('feedback-detail')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await t.enterText(
        find.byKey(const ValueKey('feedback-reply')),
        '  Còn lệch ở máy Android  ',
      );
      await t.pump();
      await t.ensureVisible(find.byKey(const ValueKey('feedback-reply-bar')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('feedback-reply-send')));
      await t.pumpAndSettle();
      final post = s.requests.lastWhere((r) => r.method == 'POST');
      expect(post.path, '/feedback/t27/comments');
      expect(post.body, {'body': 'Còn lệch ở máy Android'});
    });
  });

  group('liên kết sâu', () {
    test('push `type: feedback` → mở góp ý theo ticket_id', () {
      final i = PushIntent.fromData({
        'type': 'feedback',
        'ticket_id': 't27',
        'status': 'da_sua',
      });
      expect(i?.target, PushTarget.feedback);
      expect(i?.id, 't27');
      // Không lọt sang nhánh Nhân sự (so theo chỉ số enum).
      expect(i!.target.isHr, isFalse);
      expect(i.target.worksChannel, isTrue);
      expect(PushIntent.fromData({'type': 'feedback'}), isNull);
    });

    test('chuông FEEDBACK_STATUS / FEEDBACK_REPLY → góp ý', () {
      final a = PushIntent.feedbackFromInApp(
        wireType: 'FEEDBACK_REPLY',
        entityType: 'feedback',
        entityId: 't27',
        metadata: const {'type': 'feedback', 'ticket_id': 't27'},
      );
      expect(a?.target, PushTarget.feedback);
      expect(a?.id, 't27');
      final b = PushIntent.feedbackFromInApp(
        wireType: 'FEEDBACK_STATUS',
        entityType: 'feedback',
        entityId: 't9',
      );
      expect(b?.id, 't9');
      expect(
        PushIntent.feedbackFromInApp(
          wireType: 'TASK_ASSIGNED',
          entityType: 'task',
          entityId: 'x',
        ),
        isNull,
      );
    });

    testWidgets('route feedback.detail mở chi tiết theo id', (t) async {
      final server = _Server();
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: Text('gốc')),
          ),
          GoRoute(
            path: '/feedback/:id',
            name: FeedbackRoutes.detail,
            builder: (_, s) =>
                FeedbackDetailPage(id: s.pathParameters['id'] ?? ''),
          ),
        ],
      );
      addTearDown(router.dispose);
      await _pumpApp(t, server, router: router);
      router.pushNamed(FeedbackRoutes.detail, pathParameters: {'id': 't27'});
      await t.pumpAndSettle();
      expect(find.text('#27'), findsOneWidget);
      expect(server.requests.first.path, '/feedback/t27');
    });
  });
}

/// Cây màn mẫu (tầng app dựng từ `GET /apps` + `railEntriesOf`).
final _menu = ScreenMenu(
  apps: const [
    ScreenMenuApp(
      key: 'home',
      name: 'Bàn làm việc',
      sections: [
        ScreenMenuSection(
          key: 'dashboard',
          items: [
            ScreenMenuItem(
              app: 'home',
              key: 'dashboard',
              label: 'Trang chủ',
              to: '/',
            ),
          ],
        ),
      ],
    ),
    ScreenMenuApp(
      key: 'import',
      name: 'Nhập khẩu',
      sections: [
        ScreenMenuSection(
          key: 'group:overview',
          label: 'Tổng quan',
          items: [
            ScreenMenuItem(
              app: 'import',
              key: 'nk_track',
              label: 'Theo dõi lô hàng',
              to: '/import/track',
              section: 'Tổng quan',
            ),
          ],
        ),
        ScreenMenuSection(
          key: 'group:purchase',
          label: 'Đơn mua',
          items: [
            ScreenMenuItem(
              app: 'import',
              key: 'nk_lots',
              label: 'Lô hàng',
              to: '/import/lots',
              section: 'Đơn mua',
            ),
            ScreenMenuItem(
              app: 'import',
              key: 'nk_lots_new',
              label: 'Tạo lô',
              to: '/import/lots/new',
              section: 'Đơn mua',
            ),
          ],
        ),
      ],
    ),
  ],
  // Như tầng app: bỏ tiền tố `/a` của bản sao tab.
  canonicalPath: (p) => p.startsWith('/a/') ? p.substring(2) : p,
);

/// Mở sheet Gửi góp ý trên một màn trống.
Future<void> _pumpSheet(
  WidgetTester t,
  _Server server, {
  ReportedScreen? screen,
  ScreenMenu? menu,
}) async {
  await _pumpApp(
    t,
    server,
    menu: menu ?? _menu,
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: FilledButton(
            onPressed: () => showFeedbackCreateSheet(context, screen: screen),
            child: const Text('mở'),
          ),
        ),
      ),
    ),
  );
  await t.tap(find.text('mở'));
  await t.pumpAndSettle();
}

Future<void> _pumpApp(
  WidgetTester t,
  _Server server, {
  Widget? home,
  GoRouter? router,
  ScreenMenu? menu,
}) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final overrides = [
    if (menu != null) screenMenuProvider.overrideWithValue(menu),
    feedbackApiProvider.overrideWithValue(
      FeedbackApi(ApiClient(server.dio), IdempotencyKeys()),
    ),
    sessionProvider.overrideWithValue(
      const Session(
        status: SessionStatus.authenticated,
        policy: AccessPolicy({'feedback.report', 'feedback.manage'}),
        apiCapabilities: {'feedback.core'},
      ),
    ),
  ];
  await t.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: router != null
          ? MaterialApp.router(theme: OmniTheme.light(), routerConfig: router)
          : MaterialApp(theme: OmniTheme.light(), home: home),
    ),
  );
  await t.pumpAndSettle();
}

class _Req {
  _Req(this.method, this.path, this.query, this.headers, this.body);
  final String method;
  final String path;
  final Map<String, dynamic> query;
  final Map<String, dynamic> headers;
  final Object? body;
}

class _Server implements HttpClientAdapter {
  _Server({
    this.detailCan = const {},
    this.detailStatus = 'dang_lam',
    this.listScreen,
    this.createErrors,
  });

  final Map<String, dynamic> detailCan;
  final String detailStatus;

  /// `screen` của dòng danh sách (null = nhãn cũ).
  final Map<String, dynamic>? listScreen;

  /// Có thì POST /feedback trả 422 với các lỗi này.
  final Map<String, List<String>>? createErrors;
  final requests = <_Req>[];

  late final dio = Dio(BaseOptions(baseUrl: 'http://api.test'))
    ..httpClientAdapter = this;

  Map<String, String> get lastList => requests
      .lastWhere((r) => r.method == 'GET' && r.path == '/feedback')
      .query
      .map((k, v) => MapEntry(k, '$v'));

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path.replaceFirst('/api/v1', '');
    final body = options.data is String
        ? jsonDecode(options.data as String)
        : options.data;
    requests.add(
      _Req(
        options.method,
        path,
        options.uri.queryParameters,
        options.headers,
        body,
      ),
    );
    final Object? json;
    if (options.method == 'GET' && path == '/feedback') {
      json = {
        'success': true,
        'data': [
          {
            ..._summary('t27', 27, 'Bảng lô không thấy cột giá bên phải'),
            'screen': ?listScreen,
          },
        ],
        'meta': {
          'total': 1,
          'page': 1,
          'per_page': 50,
          'last_page': 1,
          'counts': {
            'all': 27,
            'moi': 4,
            'dang_lam': 2,
            'da_sua': 3,
            'da_kiem_tra': 18,
            'mine': 5,
          },
          'priorities': [
            {'key': 'gap', 'label': 'Gấp'},
            {'key': 'binh_thuong', 'label': 'Bình thường'},
            {'key': 'thap', 'label': 'Thấp'},
          ],
          'can_manage': true,
          'screen_counts': {
            'apps': {'import': 3, 'stock': 1},
            'items': {'nk_lots': 2, 'nk_track': 1},
            'other': 4,
          },
        },
      };
    } else if (options.method == 'POST' && path.endsWith('/comments')) {
      json = {
        'success': true,
        'data': {'id': 'c9', 'kind': 'comment', 'body': 'ok'},
      };
    } else if (options.method == 'POST' &&
        path == '/feedback' &&
        createErrors != null) {
      return ResponseBody.fromString(
        jsonEncode({
          'success': false,
          'message': 'Dữ liệu chưa hợp lệ.',
          'errors': createErrors,
        }),
        422,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    } else if (options.method == 'POST' && path == '/feedback') {
      json = {'success': true, 'data': _detail('t28', 28, 'moi', const {})};
    } else {
      json = {
        'success': true,
        'data': _detail('t27', 27, detailStatus, detailCan),
        'meta': const {},
      };
    }
    return ResponseBody.fromString(
      jsonEncode(json),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Map<String, dynamic> _summary(String id, int n, String title) => {
  'id': id,
  'number': n,
  'title': title,
  'screen': {'label': 'Nhập khẩu › Lô hàng › NK2611-07', 'url': '/nk/lots/1'},
  'priority': 'gap',
  'priority_label': 'Gấp',
  'status': 'dang_lam',
  'status_label': 'Đang làm',
  'reporter': {'user_id': 'u1', 'name': 'Minh Anh'},
  'comment_count': 2,
  'attachment_count': 0,
  'agent_touched': true,
  'created_at': '2026-12-08T02:14:00Z',
  'last_activity_at': '2026-12-08T03:02:00Z',
};

Map<String, dynamic> _detail(
  String id,
  int n,
  String status,
  Map<String, dynamic> can,
) {
  const order = ['moi', 'dang_lam', 'da_sua', 'da_kiem_tra'];
  final at = order.indexOf(status);
  return {
    ..._summary(id, n, 'Bảng lô không thấy cột giá bên phải'),
    'status': status,
    'status_label': FeedbackStatus.labelOf(status),
    'description': 'Bảng chỉ thấy tới cột Giá Invoice.',
    'context': {'client': 'web', 'version': 'f3ab2d3'},
    'handler': {'user_id': 'u2', 'name': 'Quốc Bảo'},
    'attachments': const [],
    'timeline': [
      for (final (i, s) in order.indexed)
        {
          'status': s,
          'label': FeedbackStatus.labelOf(s),
          'state': i < at
              ? 'done'
              : i == at
              ? 'current'
              : 'todo',
          'at': i <= at ? '2026-12-08T03:02:00Z' : null,
        },
    ],
    'reopened_count': 0,
    'can': can,
    'comments': [
      {
        'id': 'c1',
        'kind': 'comment',
        'body': 'Giao trợ lý AI sửa, ưu tiên Gấp.',
        'author': {'user_id': 'u2', 'name': 'Quốc Bảo'},
        'actor_kind': 'user',
        'created_at': '2026-12-08T02:58:00Z',
      },
      {
        'id': 'c2',
        'kind': 'comment',
        'body': 'Đã sửa: tiêu đề dính, STT · Model · Serial đứng yên.',
        'author': {'user_id': 'u2', 'name': 'Quốc Bảo'},
        'actor_kind': 'agent',
        'pr_url': 'https://github.com/viomni/omni-flow/pull/123',
        'created_at': '2026-12-08T08:40:00Z',
      },
    ],
    'comments_total': 2,
  };
}
