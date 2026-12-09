import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/net/idempotency.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/claude/application/mcp_providers.dart';
import 'package:omni_app/modules/claude/claude.dart';
import 'package:omni_app/modules/claude/data/mcp_api.dart';
import 'package:omni_app/modules/claude/domain/mcp_models.dart';
import 'package:omni_app/modules/claude/presentation/claude_connection_page.dart';
import 'package:omni_app/modules/notifications/application/push_notifications.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

/// Kết nối Claude trên app (MCP Đợt 4, hợp đồng `03-KHOA-VA-DUYET.md` §4–§5,
/// artifact "Kết nối Claude" § 7): thân duyệt / từ chối, trạng thái `da_doi`
/// khoá nút Duyệt, hết hạn, liên kết sâu từ chuông / đẩy, dòng Tài khoản.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  final now = DateTime.utc(2026, 12, 9, 2);

  group('mô hình đề xuất', () {
    test('tham số hiện bản đã che (xem_truoc), số tiền tách ra hiện lớn', () {
      final p = McpProposal.fromJson(
        _proposal('p1', thamSo: {'so_tien': 1, 'tai_khoan': 'VCB 1234567890'}),
      );
      expect(p.amount, 2450000);
      expect(p.params.map((x) => (x.label, x.value)), [
        ('Lô', 'NK2612-04'),
        ('Tài khoản', 'VCB ••0011'),
      ]);
      expect(p.domainLabel, 'Tài chính');
      expect(p.viaKey, isTrue);
      expect(p.proposer?.name, 'Trần Minh Anh');
    });

    test('hết hạn: còn "cho" nhưng quá giờ → het_han, nút tắt', () {
      final p = McpProposal.fromJson(_proposal('p1'));
      final before = now;
      final after = DateTime.utc(2026, 12, 12, 3);
      expect(p.remainingAt(before), 'còn 68 giờ');
      expect(p.remainingAt(DateTime.utc(2026, 12, 11, 22, 10)), 'còn 20 phút');
      expect(p.canApproveAt(before), isTrue);
      expect(p.statusAt(after), McpProposalStatus.hetHan);
      expect(p.canApproveAt(after), isFalse);
      expect(p.canRejectAt(after, 'u-me'), isFalse);
      expect(p.remainingAt(after), isNull);
    });

    test('da_doi (bản ghi đích đã đổi) không duyệt, không từ chối được', () {
      final p = McpProposal.fromJson(_proposal('p1', status: 'da_doi'));
      expect(p.canApproveAt(now), isFalse);
      expect(p.canRejectAt(now, 'u-me'), isFalse);
      expect(p.statusAt(now), McpProposalStatus.daDoi);
    });

    test('người đề xuất không duyệt được (miền bị trừ) vẫn rút được', () {
      final p = McpProposal.fromJson(
        _proposal('p1', canApprove: false, proposer: 'u-me'),
      );
      expect(p.canApproveAt(now), isFalse);
      expect(p.canRejectAt(now, 'u-me'), isTrue);
      expect(p.canRejectAt(now, 'u-khac'), isFalse);
    });

    test('tóm tắt dòng Tài khoản', () {
      McpProposal pending(bool forMe) =>
          McpProposal.fromJson(_proposal('x', canApprove: forMe));
      expect(
        McpStatus(
          info: const McpConnectionInfo(enabled: true),
          keys: const [McpKey(id: 'k', name: 'A', status: 'hoat_dong')],
          pending: [pending(true), pending(true), pending(false)],
        ).summary,
        'Đang bật · 1 khoá · 2 chờ duyệt',
      );
      expect(
        const McpStatus(info: McpConnectionInfo(enabled: true)).summary,
        'Đang bật',
      );
      expect(
        const McpStatus(info: McpConnectionInfo(enabled: false)).summary,
        'Đang tắt',
      );
      expect(
        McpStatus(
          info: McpConnectionInfo(enabled: false, stoppedAt: now),
        ).summary,
        'Đã tắt khẩn cấp',
      );
    });
  });

  group('thân duyệt / từ chối', () {
    test(
      'duyệt: POST /mcp/de-xuat/{id}/duyet, thân rỗng, Idempotency-Key',
      () async {
        final s = _Server();
        await McpApi(ApiClient(s.dio), IdempotencyKeys()).approve('p1');
        final req = s.requests.single;
        expect(req.method, 'POST');
        expect(req.path, '/mcp/de-xuat/p1/duyet');
        expect(req.body, isEmpty);
        expect((req.headers[idempotencyHeader] as String).length, 36);
      },
    );

    test('từ chối: {ly_do} đã cắt; trống → {}; tối đa 500 ký tự', () async {
      final s = _Server();
      final api = McpApi(ApiClient(s.dio), IdempotencyKeys());
      await api.reject('p1', reason: '  Sai lô  ');
      await api.reject('p2', reason: '   ');
      expect(s.requests[0].path, '/mcp/de-xuat/p1/tu-choi');
      expect(s.requests[0].body, {'ly_do': 'Sai lô'});
      expect(s.requests[0].headers[idempotencyHeader], isA<String>());
      expect(s.requests[1].body, isEmpty);
      expect((mcpRejectBody('x' * 600)['ly_do'] as String).length, 500);
    });
  });

  group('liên kết sâu', () {
    test('đẩy mcp_de_xuat → sheet duyệt theo de_xuat_id', () {
      final i = PushIntent.fromData({
        'type': 'mcp_de_xuat',
        'de_xuat_id': 'p1',
        'kind': 'de_xuat_moi',
      });
      expect(i?.target, PushTarget.mcpProposal);
      expect(i?.id, 'p1');
      expect(i!.target.isHr, isFalse);
      expect(i.target.isMcp, isTrue);
      expect(i.target.worksChannel, isTrue);
      expect(PushIntent.fromData({'type': 'mcp_de_xuat'}), isNull);
    });

    test('đẩy mcp_khoa → màn Kết nối Claude (id không bắt buộc)', () {
      final i = PushIntent.fromData({'type': 'mcp_khoa', 'khoa_id': 'k1'});
      expect(i?.target, PushTarget.mcpKey);
      expect(i?.id, 'k1');
      expect(
        PushIntent.fromData({'type': 'mcp_khoa'})?.target,
        PushTarget.mcpKey,
      );
    });

    test('chuông MCP_PROPOSAL / MCP_KEY_EXPIRING', () {
      final a = PushIntent.mcpFromInApp(
        wireType: 'MCP_PROPOSAL',
        entityType: 'mcp_de_xuat',
        entityId: 'p9',
        metadata: const {'type': 'mcp_de_xuat', 'de_xuat_id': 'p1'},
      );
      expect(a?.target, PushTarget.mcpProposal);
      expect(a?.id, 'p1');
      final b = PushIntent.mcpFromInApp(
        wireType: 'MCP_PROPOSAL',
        entityType: 'mcp_de_xuat',
        entityId: 'p9',
      );
      expect(b?.id, 'p9');
      expect(
        PushIntent.mcpFromInApp(wireType: 'MCP_PROPOSAL'),
        isNull,
        reason: 'không mở sheet rỗng',
      );
      final k = PushIntent.mcpFromInApp(
        wireType: 'MCP_KEY_EXPIRING',
        entityType: 'mcp_khoa',
        entityId: 'k1',
      );
      expect(k?.target, PushTarget.mcpKey);
      expect(
        PushIntent.mcpFromInApp(
          wireType: 'FEEDBACK_REPLY',
          entityType: 'feedback',
          entityId: 'x',
        ),
        isNull,
      );
    });

    testWidgets('route claude.connection?de_xuat= mở sẵn sheet duyệt', (
      t,
    ) async {
      final s = _Server();
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: Text('gốc')),
          ),
          GoRoute(
            path: ClaudeRoutes.connectionPath,
            name: ClaudeRoutes.connection,
            builder: (_, st) => ClaudeConnectionPage(
              openProposalId:
                  st.uri.queryParameters[ClaudeRoutes.proposalQuery],
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await _pump(t, s, router: router);
      router.pushNamed(
        ClaudeRoutes.connection,
        queryParameters: {ClaudeRoutes.proposalQuery: 'p1'},
      );
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('mcp-proposal-sheet')), findsOneWidget);
      expect(s.requests.any((r) => r.path == '/mcp/de-xuat/p1'), isTrue);
      // Màn dưới: danh sách chờ bạn duyệt.
      expect(
        find.byKey(const ValueKey('claude-pending'), skipOffstage: false),
        findsOneWidget,
      );
    });
  });

  group('sheet duyệt', () {
    Future<_Server> open(WidgetTester t, _Server s, {DateTime? clock}) async {
      await _pump(
        t,
        s,
        clock: clock,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showMcpProposalSheet(context, 'p1'),
                child: const Text('mở'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('mở'));
      await t.pumpAndSettle();
      return s;
    }

    testWidgets('chờ duyệt: tóm tắt, tham số, người đề xuất; Duyệt → POST', (
      t,
    ) async {
      final s = await open(t, _Server());
      expect(find.text('Duyệt đề xuất'), findsOneWidget);
      expect(find.text('Tài chính · còn 68 giờ'), findsOneWidget);
      expect(find.text('Ghi chi phí vận chuyển'), findsOneWidget);
      expect(find.textContaining('2.450.000'), findsOneWidget);
      expect(find.text('VCB ••0011'), findsOneWidget);
      expect(find.text('Trần Minh Anh'), findsOneWidget);
      expect(find.byKey(const ValueKey('mcp-reject')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('mcp-approve')));
      await t.pumpAndSettle();
      expect(
        s.requests.where((r) => r.method == 'POST').single.path,
        '/mcp/de-xuat/p1/duyet',
      );
      // Đã duyệt → sheet đóng, toast.
      expect(find.byKey(const ValueKey('mcp-proposal-sheet')), findsNothing);
      expect(find.textContaining('Đã duyệt'), findsOneWidget);
    });

    testWidgets('bản ghi đã đổi (da_doi): banner, không nút Duyệt', (t) async {
      await open(t, _Server(status: 'da_doi'));
      expect(find.byKey(const ValueKey('mcp-proposal-banner')), findsOneWidget);
      expect(
        find.textContaining('Bản ghi đã đổi', findRichText: true),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('mcp-approve')), findsNothing);
      expect(find.byKey(const ValueKey('mcp-reject')), findsNothing);
    });

    testWidgets('409 lúc duyệt → đọc lại, hiện trạng thái mới từ API', (
      t,
    ) async {
      final s = _Server(approveConflict: true);
      await open(t, s);
      await t.tap(find.byKey(const ValueKey('mcp-approve')));
      await t.pumpAndSettle();
      expect(
        find.textContaining('Bản ghi đã đổi', findRichText: true),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('mcp-approve')), findsNothing);
      expect(find.textContaining('Bản ghi đã bị sửa'), findsOneWidget);
    });

    testWidgets('quá hạn khi đang mở (đồng hồ) → banner hết hạn, không nút', (
      t,
    ) async {
      await open(t, _Server(), clock: DateTime.utc(2026, 12, 12, 3));
      expect(
        find.textContaining('Đã hết hạn', findRichText: true),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('mcp-approve')), findsNothing);
    });

    testWidgets('của mình ở Tài chính: chỉ "Rút đề xuất"', (t) async {
      await open(t, _Server(canApprove: false, proposer: 'u-me'));
      expect(find.byKey(const ValueKey('mcp-approve')), findsNothing);
      expect(find.text('Rút đề xuất'), findsOneWidget);
      expect(find.textContaining('cần người khác duyệt'), findsOneWidget);
    });

    testWidgets('Từ chối kèm lý do → POST tu-choi {ly_do}', (t) async {
      final s = await open(t, _Server());
      await t.tap(find.byKey(const ValueKey('mcp-reject')));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('mcp-reject-reason')),
        ' Sai lô ',
      );
      await t.tap(find.text('Từ chối').last);
      await t.pumpAndSettle();
      final post = s.requests.where((r) => r.method == 'POST').single;
      expect(post.path, '/mcp/de-xuat/p1/tu-choi');
      expect(post.body, {'ly_do': 'Sai lô'});
    });
  });
}

Map<String, dynamic> _proposal(
  String id, {
  String status = 'cho',
  bool canApprove = true,
  String proposer = 'u-minh-anh',
  Map<String, dynamic>? thamSo,
}) => {
  'id': id,
  'trang_thai': status,
  'thao_tac': {
    'id': 'finance.expenses.create',
    'mo_ta': 'Ghi chi phí vận chuyển',
    'hang': 'ghi_quan_trong',
    'mien': 'finance',
  },
  // Bản che: số tài khoản chỉ còn 4 số.
  'xem_truoc': {
    'tham_so': {
      'so_tien': 2450000,
      'lo': 'NK2612-04',
      'tai_khoan': 'VCB ••0011',
    },
  },
  'tham_so': thamSo ?? {'so_tien': 2450000, 'lo': 'NK2612-04'},
  'ly_do': 'Hoá đơn vận chuyển gửi qua email sáng 09/12.',
  'nguoi_de_xuat': {'id': proposer, 'ten': 'Trần Minh Anh'},
  'khoa_id': 'k1',
  'che_do': 'tu_dong',
  'het_han': '2026-12-11T22:30:00Z',
  'tao_luc': '2026-12-09T00:15:00Z',
  'duyet_duoc': canApprove,
};

Future<void> _pump(
  WidgetTester t,
  _Server server, {
  Widget? home,
  GoRouter? router,
  DateTime? clock,
}) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        mcpApiProvider.overrideWithValue(
          McpApi(ApiClient(server.dio), IdempotencyKeys()),
        ),
        mcpClockProvider.overrideWithValue(
          () => clock ?? DateTime.utc(2026, 12, 9, 2),
        ),
        sessionProvider.overrideWithValue(
          const Session(
            status: SessionStatus.authenticated,
            user: SessionUser(id: 'u-me', fullName: 'Tôi', email: 't@x.vn'),
            policy: AccessPolicy({'mcp.use'}),
          ),
        ),
      ],
      child: router != null
          ? MaterialApp.router(theme: OmniTheme.light(), routerConfig: router)
          : MaterialApp(theme: OmniTheme.light(), home: home),
    ),
  );
  await t.pumpAndSettle();
}

class _Req {
  _Req(this.method, this.path, this.headers, this.body);
  final String method;
  final String path;
  final Map<String, dynamic> headers;
  final Object? body;
}

class _Server implements HttpClientAdapter {
  _Server({
    this.status = 'cho',
    this.canApprove = true,
    this.proposer = 'u-minh-anh',
    this.approveConflict = false,
  });

  String status;
  final bool canApprove;
  final String proposer;
  final bool approveConflict;
  final requests = <_Req>[];

  late final dio = Dio(BaseOptions(baseUrl: 'http://api.test'))
    ..httpClientAdapter = this;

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
    requests.add(_Req(options.method, path, options.headers, body));
    var code = 200;
    Object json;
    if (path == '/mcp/ket-noi') {
      json = {
        'success': true,
        'data': {
          'ket_noi_claude': true,
          'quyen': {'mcp_use': true, 'mcp_manage': false},
        },
      };
    } else if (path == '/mcp/khoa') {
      json = {'success': true, 'data': const []};
    } else if (options.method == 'GET' && path == '/mcp/de-xuat') {
      json = {
        'success': true,
        'data': [_proposal('p1', status: status, canApprove: canApprove)],
      };
    } else if (path.endsWith('/duyet')) {
      if (approveConflict) {
        status = 'da_doi';
        code = 409;
        json = {
          'type': 'about:blank',
          'title': 'Conflict',
          'status': 409,
          'detail':
              'Bản ghi đã bị sửa sau lúc Claude đề xuất — đề xuất chuyển "đã đổi, xem lại", không chạy.',
          'message':
              'Bản ghi đã bị sửa sau lúc Claude đề xuất — đề xuất chuyển "đã đổi, xem lại", không chạy.',
          'success': false,
          'ma_loi': 'trung',
          'trang_thai': 'da_doi',
        };
      } else {
        status = 'da_duyet';
        json = {
          'success': true,
          'data': {
            ..._proposal('p1', status: 'da_duyet', canApprove: false),
            'ket_qua': {'ma': 'ok'},
          },
        };
      }
    } else if (path.endsWith('/tu-choi')) {
      status = 'tu_choi';
      json = {
        'success': true,
        'data': _proposal('p1', status: 'tu_choi', canApprove: false),
      };
    } else {
      json = {
        'success': true,
        'data': _proposal(
          'p1',
          status: status,
          canApprove: canApprove,
          proposer: proposer,
        ),
      };
    }
    return ResponseBody.fromString(
      jsonEncode(json),
      code,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
