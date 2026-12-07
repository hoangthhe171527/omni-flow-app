import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/inventory/application/kho_moi_providers.dart';
import 'package:omni_app/modules/inventory/domain/inventory_permissions.dart';
import 'package:omni_app/modules/inventory/domain/kho_moi_models.dart';
import 'package:omni_app/modules/inventory/presentation/kho_unit_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session_controller.dart';

/// "Xoá cây" cuối màn Sửa thông tin (KH-21, KHO-2 artifact kho-unit-edit2 +
/// kho-confirm-del, như web `canDeleteUnit`): chỉ người có `kho.adjust`, cây
/// còn bán chỉ có phiếu nhập lẻ; hỏi lại nêu cây + hệ quả rồi `DELETE
/// /kho/units/{id}`; 422 / 403 hiện câu của server, ở lại màn sửa; bấm hai
/// lần chỉ gửi một lượt.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  const nlOnly = [
    {'id': 'r1', 'doc_id': 'd1', 'doc_type': 'NL', 'doc_code': 'NL-1'},
  ];

  test('deletable: còn bán + một chứng từ NL', () {
    KhoUnitDetail detail(String sale, List<Map<String, String>> ledger) =>
        KhoUnitDetail.fromJson({'id': 'u', 'sale': sale, 'ledger': ledger});
    expect(detail('available', nlOnly).deletable, isTrue);
    expect(detail('reserved', nlOnly).deletable, isFalse);
    expect(detail('available', const []).deletable, isFalse);
    expect(
      detail('available', const [
        {'id': 'r1', 'doc_id': 'd1', 'doc_type': 'NL'},
        {'id': 'r2', 'doc_id': 'd2', 'doc_type': 'CK'},
      ]).deletable,
      isFalse,
    );
    expect(
      detail('available', const [
        {'id': 'r1', 'doc_id': 'd1', 'doc_type': 'NK'},
      ]).deletable,
      isFalse,
    );
  });

  Future<_Server> pump(
    WidgetTester t, {
    bool adjust = true,
    List<Map<String, String>> ledger = nlOnly,
    int deleteCode = 200,
    String deleteMessage = '',
    Completer<void>? gate,
  }) async {
    t.view.physicalSize = const Size(390, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final server = _Server(
      adjust: adjust,
      ledger: ledger,
      deleteCode: deleteCode,
      deleteMessage: deleteMessage,
      gate: gate,
    );
    final dio = Dio(BaseOptions(baseUrl: 'http://api.test'))
      ..httpClientAdapter = server;
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          khoMoiApiProvider.overrideWithValue(KhoMoiApi(ApiClient(dio))),
          khoMoiPermsProvider.overrideWithValue(
            KhoMoiPerms(read: true, adjust: adjust),
          ),
          inventoryPermsProvider.overrideWithValue(
            const InventoryPerms(read: true),
          ),
          accessProvider.overrideWithValue(AccessPolicy({'tasks.read'})),
        ],
        child: const MaterialApp(home: KhoUnitPage(unitId: 'u2')),
      ),
    );
    await t.pumpAndSettle();
    return server;
  }

  Future<void> openEdit(WidgetTester t) async {
    await t.tap(find.byKey(const ValueKey('kho-unit-more')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('kho-unit-edit')));
    await t.pumpAndSettle();
  }

  Future<void> tapDelete(WidgetTester t) async {
    final row = find.byKey(const ValueKey('kho-edit-delete'));
    await t.ensureVisible(row);
    await t.pumpAndSettle();
    await t.tap(row);
    await t.pumpAndSettle();
  }

  Future<void> openDelete(WidgetTester t) async {
    await openEdit(t);
    await tapDelete(t);
  }

  testWidgets('hỏi lại → Xoá cây → DELETE /kho/units/u2', (t) async {
    final server = await pump(t);
    await openDelete(t);
    expect(find.text('Xoá cây YAMAHA U1H 3156821?'), findsOneWidget);
    await t.tap(find.text('Xoá cây').last);
    await t.pumpAndSettle();
    expect(server.deletes, ['/kho/units/u2']);
    expect(find.text('Đã xoá cây YAMAHA U1H 3156821.'), findsOneWidget);
  });

  testWidgets('bấm Huỷ ở hộp hỏi lại: không gửi', (t) async {
    final server = await pump(t);
    await openDelete(t);
    await t.tap(find.text('Huỷ'));
    await t.pumpAndSettle();
    expect(server.deletes, isEmpty);
  });

  testWidgets('không quyền điều chỉnh kho: không có Sửa thông tin / Xoá', (
    t,
  ) async {
    await pump(t, adjust: false);
    await t.tap(find.byKey(const ValueKey('kho-unit-more')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('kho-unit-edit')), findsNothing);
    expect(find.byKey(const ValueKey('kho-edit-delete')), findsNothing);
  });

  testWidgets('cây đã qua phiếu khác: không có Xoá cây', (t) async {
    await pump(
      t,
      ledger: const [
        {'id': 'r1', 'doc_id': 'd1', 'doc_type': 'NL'},
        {'id': 'r2', 'doc_id': 'd2', 'doc_type': 'CK'},
      ],
    );
    await openEdit(t);
    expect(find.byKey(const ValueKey('kho-edit-save')), findsOneWidget);
    expect(find.byKey(const ValueKey('kho-edit-delete')), findsNothing);
  });

  testWidgets('422 (cây đã có sổ chuyển động): hiện câu server, ở lại màn', (
    t,
  ) async {
    const msg = 'Cây đã có chứng từ khác, lập phiếu điều chỉnh thay vì xoá.';
    final server = await pump(t, deleteCode: 422, deleteMessage: msg);
    await openDelete(t);
    await t.tap(find.text('Xoá cây').last);
    await t.pumpAndSettle();
    expect(server.deletes, ['/kho/units/u2']);
    expect(find.text(msg), findsOneWidget);
    // Ở lại màn sửa.
    expect(find.byKey(const ValueKey('kho-edit-save')), findsOneWidget);
  });

  testWidgets('403: hiện câu server', (t) async {
    const msg = 'Bạn không có quyền điều chỉnh kho.';
    await pump(t, deleteCode: 403, deleteMessage: msg);
    await openDelete(t);
    await t.tap(find.text('Xoá cây').last);
    await t.pumpAndSettle();
    expect(find.text(msg), findsOneWidget);
  });

  testWidgets('bấm hai lần khi lượt đầu chưa xong: chỉ một DELETE', (t) async {
    final gate = Completer<void>();
    final server = await pump(
      t,
      deleteCode: 422,
      deleteMessage: 'x',
      gate: gate,
    );
    await openDelete(t);
    await t.tap(find.text('Xoá cây').last);
    await t.pump();
    // Lượt đầu còn treo: dòng Xoá cây khoá, chạm không hỏi, không gửi thêm.
    await t.tap(find.byKey(const ValueKey('kho-edit-delete')));
    await t.pumpAndSettle();
    expect(find.text('Xoá cây YAMAHA U1H 3156821?'), findsNothing);
    gate.complete();
    await t.pumpAndSettle();
    expect(server.deletes, ['/kho/units/u2']);
  });
}

class _Server implements HttpClientAdapter {
  _Server({
    required this.adjust,
    required this.ledger,
    required this.deleteCode,
    required this.deleteMessage,
    this.gate,
  });
  final bool adjust;
  final List<Map<String, String>> ledger;
  final int deleteCode;
  final String deleteMessage;
  final Completer<void>? gate;
  final deletes = <String>[];

  Object? _get(String path) => switch (path) {
    '/kho/meta' => {
      'warehouses': [
        {'id': 'w1', 'name': 'Kho chính'},
      ],
      'kinds': [
        {'id': 'k-up', 'name': 'Piano Upright cũ', 'tracking': 'unit'},
      ],
      'can': {'write': true, 'adjust': adjust},
      'doc_types': [],
    },
    '/kho/units/u2' => {
      'id': 'u2',
      'serial': '3156821',
      'kind_id': 'k-up',
      'brand': 'YAMAHA',
      'model': 'U1H',
      'warehouse_id': 'w1',
      'received_at': '2026-11-28',
      'sale': 'available',
      'rt': 38500000,
      'ws': 32000000,
      'work': [],
      'ledger': ledger,
    },
    '/kho/reports/card' => {'rows': [], 'closing_qty': 1},
    _ => throw StateError('Chưa giả lập: GET $path'),
  };

  ResponseBody _json(Object body, int code) => ResponseBody.fromString(
    jsonEncode(body),
    code,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path.replaceFirst('/api/v1', '');
    if (options.method == 'DELETE') {
      deletes.add(path);
      if (gate != null) await gate!.future;
      if (deleteCode != 200) {
        return _json({
          'success': false,
          'message': deleteMessage,
          if (deleteCode == 422)
            'errors': {
              'unit': [deleteMessage],
            },
        }, deleteCode);
      }
      return _json({
        'success': true,
        'data': {'deleted': true},
      }, 200);
    }
    return _json({'success': true, 'data': _get(path)}, 200);
  }

  @override
  void close({bool force = false}) {}
}
