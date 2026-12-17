import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/demo/demo_backend.dart';
import 'package:omni_app/demo/modules/order_draft_demo.dart';

/// Máy chủ giỏ cho test: đúng `DemoOrderDraft` của bản demo với vài món cố
/// định, đi qua `ApiClient` thật nên kiểm cả JSON và lỗi 409.
///
/// Hàng: cây `u1` (sỉ 30tr, lẻ 35tr, sàn 28tr), `u2` (sỉ 20tr, lẻ 25tr), cây
/// chỉ bán lẻ `u3`; ghế `i1` còn 8, dành bán lẻ 2; lô `L1` có cây `a`, `b` và
/// hàng mới `n1` còn 4.
class DraftServer {
  DraftServer({DemoRoutes? routes}) {
    draft = DemoOrderDraft(
      goods: _goods,
      customer: (id) => customers[id],
      quote: (id) => quotes[id],
    )..register(routes ?? this.routes);
    adapter = _Tap(DemoApiAdapter(this.routes, latency: Duration.zero), this);
  }

  final routes = DemoRoutes();
  late final DemoOrderDraft draft;
  late final HttpClientAdapter adapter;

  /// Lượt đã gọi, `PUT /order-draft`…
  final calls = <String>[];

  /// Gọi ngay trước khi máy chủ xử lý; ném [DioException] để giả mất mạng.
  void Function(RequestOptions o)? before;

  /// Câu 422 trả cho mọi lượt ghi giỏ; null = nhận.
  String? reject;

  /// Cây đã có đơn khác giữ.
  final held = <String>{};

  final customers = <String, Map<String, dynamic>>{
    'c1': {'id': 'c1', 'name': 'Nguyễn Hà', 'price_tier': 'retail'},
    'd1': {
      'id': 'd1',
      'name': 'Phím Vàng',
      'price_tier': 'dealer',
      'discount_pct': 2,
      'credit_limit': 50000000,
      'debt': 30000000,
    },
  };
  final quotes = <String, Map<String, dynamic>>{};

  ApiClient client() => ApiClient(
    Dio(BaseOptions(baseUrl: 'http://api.test'))..httpClientAdapter = adapter,
  );

  int count(String call) => calls.where((c) => c == call).length;

  Map<String, dynamic>? _goods(Map<String, dynamic> l, {bool dealer = false}) {
    Map<String, dynamic> unit(String name, int ws, int rt, {int? floor}) => {
      'kind': 'unit',
      'state': held.contains(l['unit_id']) ? 'held' : 'ok',
      'name': name,
      'serial': 'SR-${l['unit_id']}',
      'ws': ws,
      'rt': rt,
      'floor': floor,
      'cost': ws - 5000000,
      'category': 'Upright',
      'refurb_tpl': 'piano',
    };
    if (l['lot_id'] == 'L1') {
      return {
        'kind': 'lot',
        'name': l['nid'] == null ? 'YAMAHA YUS1' : 'Ghế lô',
        'lot': {'id': 'L1', 'code': 'EP 64', 'eta': '2026-12-28'},
        'ws': l['nid'] == null ? 36000000 : 900000,
        'rt': l['nid'] == null ? 40000000 : 1200000,
        'available': l['nid'] == null ? null : 4,
      };
    }
    return switch (l['unit_id'] ?? l['item_id']) {
      'u1' => unit('YAMAHA U1H', 30000000, 35000000, floor: 28000000),
      'u2' => unit('KAWAI KU-1', 20000000, 25000000),
      'u3' => {
        ...unit('YAMAHA U3H', 32000000, 36000000),
        if (dealer) 'state': 'retail_only',
      },
      'i1' => {
        'kind': 'item',
        'name': 'Ghế piano',
        'state': (l['qty'] as int? ?? 1) > (dealer ? 6 : 8) ? 'short' : 'ok',
        'available': dealer ? 6 : 8,
        'ws': 1000000,
        'rt': 1500000,
      },
      _ => null,
    };
  }
}

class _Tap implements HttpClientAdapter {
  _Tap(this.inner, this.server);

  final HttpClientAdapter inner;
  final DraftServer server;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    server.calls.add(
      '${options.method} ${options.uri.path.replaceFirst('/api/v1', '')}',
    );
    server.before?.call(options);
    if (server.reject case final message? when options.method == 'PUT') {
      return ResponseBody.fromString(
        jsonEncode({'success': false, 'message': message}),
        422,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    return inner.fetch(options, requestStream?.cast(), cancelFuture);
  }

  @override
  void close({bool force = false}) {}
}

DioException offline(RequestOptions o) =>
    DioException.connectionError(requestOptions: o, reason: 'mất mạng');
