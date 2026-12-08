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
import 'package:omni_app/modules/inventory/domain/kho_moi_models.dart';
import 'package:omni_app/modules/inventory/presentation/kho_unit_edit_page.dart';

/// Sửa thông tin cây (treo D #50–#52): ẩn giá vốn khi không quyền, khoá
/// hãng / model / serial khi đã giao, chỉ gửi trường đổi, serial trùng hiện
/// dưới ô. Rà soát Kho 03/12/2026: sửa Ngày về kho, lịch dừng ở hôm nay, 422
/// `received_at` dưới ô (KH-32); cây đang giữ khoá nút gạt Dành bán lẻ (KH-22).
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  KhoUnit unit({
    KhoSale sale = KhoSale.available,
    String? lotId,
    bool costFinal = true,
    String? receivedAt = '2026-11-20',
  }) => KhoUnit(
    id: 'u2',
    brand: 'YAMAHA',
    model: 'U1H',
    serial: '3156821',
    color: 'Đen bóng',
    size: '121',
    pedal: '3',
    // API phản chiếu thuộc tính cũ vào `attrs` (Đợt 3c §2); app chỉ đọc đây.
    attrs: const {'color': 'Đen bóng', 'size': '121', 'pedal': '3'},
    rt: 38500000,
    ws: 32000000,
    floor: 30000000,
    cost: 24180000,
    sale: sale,
    lotId: lotId,
    lotText: lotId == null ? null : 'EP 63',
    costFinal: costFinal,
    receivedAt: receivedAt,
    note: 'Đàn mới về',
  );

  Future<_Server> pump(
    WidgetTester t,
    KhoUnit u, {
    bool cost = false,
    _Server? server,
  }) async {
    t.view.physicalSize = const Size(390, 2000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final s = server ?? _Server();
    final dio = Dio(BaseOptions(baseUrl: 'http://api.test'))
      ..httpClientAdapter = s;
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          khoMoiApiProvider.overrideWithValue(KhoMoiApi(ApiClient(dio))),
          khoMoiPermsProvider.overrideWithValue(
            KhoMoiPerms(read: true, adjust: true, cost: cost),
          ),
          inventoryTodayProvider.overrideWithValue(
            DateTime(2026, 11, 30, 16, 20),
          ),
        ],
        child: MaterialApp(home: KhoUnitEditPage(unit: u)),
      ),
    );
    await t.pumpAndSettle();
    return s;
  }

  TextField input(WidgetTester t, String key) =>
      t.widget<TextField>(find.byKey(ValueKey('kho-edit-$key-input')));

  FilledButton save(WidgetTester t) =>
      t.widget<FilledButton>(find.byKey(const ValueKey('kho-edit-save')));

  testWidgets('không quyền giá vốn: không nhóm Giá vốn; giá sàn chỉ xem', (
    t,
  ) async {
    await pump(t, unit());
    expect(find.byKey(const ValueKey('kho-edit-group-cost')), findsNothing);
    expect(find.text('GIÁ VỐN'), findsNothing);
    expect(find.text('Giá sàn 30.000.000đ theo Danh mục hàng.'), findsOne);
    expect(input(t, 'rt').controller!.text, '38.500.000');
  });

  testWidgets('có quyền giá vốn: nhóm Giá vốn; lô tạm tính thì khoá', (
    t,
  ) async {
    await pump(t, unit(lotId: 'lot63', costFinal: false), cost: true);
    expect(find.byKey(const ValueKey('kho-edit-group-cost')), findsOneWidget);
    expect(input(t, 'cost').enabled, isFalse);
    expect(find.byKey(const ValueKey('kho-edit-cost_note')), findsNothing);
    expect(
      find.text('Tạm tính theo lô EP 63. Chốt giá vốn ở Lô hàng.'),
      findsOneWidget,
    );
  });

  testWidgets('cây đã giao: khoá hãng, model, serial', (t) async {
    await pump(t, unit(sale: KhoSale.delivered));
    for (final k in ['brand', 'model', 'serial']) {
      expect(input(t, k).enabled, isFalse, reason: k);
    }
    expect(input(t, 'color').enabled, isTrue);
    expect(find.text('Đã giao: không sửa hãng, model, serial.'), findsOne);
  });

  testWidgets('chỉ gửi trường đổi; chưa đổi thì Lưu tắt', (t) async {
    final s = await pump(t, unit(), cost: true);
    expect(save(t).onPressed, isNull);

    await t.enterText(
      find.byKey(const ValueKey('kho-edit-color-input')),
      'Trắng',
    );
    await t.enterText(
      find.byKey(const ValueKey('kho-edit-rt-input')),
      '39000000',
    );
    await t.tap(find.byKey(const ValueKey('kho-edit-retail-switch')));
    await t.pumpAndSettle();
    expect(input(t, 'rt').controller!.text, '39.000.000');
    expect(save(t).onPressed, isNotNull);

    await t.tap(find.byKey(const ValueKey('kho-edit-save')));
    await t.pumpAndSettle();
    expect(s.puts.single.$1, '/kho/units/u2');
    expect(s.puts.single.$2, {
      'attrs': {'color': 'Trắng'},
      'rt': 39000000,
      'retail_only': true,
    });
  });

  testWidgets('serial trùng: lỗi máy chủ hiện dưới ô serial', (t) async {
    final s = _Server(
      fail: {
        'serial': ['Serial 2871140 đã có trong tồn kho.'],
      },
    );
    await pump(t, unit(), server: s);
    await t.enterText(
      find.byKey(const ValueKey('kho-edit-serial-input')),
      '2871140',
    );
    await t.pump();
    await t.tap(find.byKey(const ValueKey('kho-edit-save')));
    await t.pumpAndSettle();
    expect(s.puts.single.$2, {'serial': '2871140'});
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('kho-edit-serial')),
        matching: find.text('Serial 2871140 đã có trong tồn kho.'),
      ),
      findsOneWidget,
    );
    // Vẫn ở màn sửa.
    expect(find.byKey(const ValueKey('kho-edit-save')), findsOneWidget);
  });

  testWidgets('Ngày về kho: lịch dừng ở hôm nay, chỉ gửi received_at', (
    t,
  ) async {
    final s = await pump(t, unit());
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('kho-edit-received_at')),
        matching: find.text('20/11/2026'),
      ),
      findsOneWidget,
    );
    await t.tap(find.byKey(const ValueKey('kho-edit-received_at-input')));
    await t.pumpAndSettle();
    final cal = t.widget<CalendarDatePicker>(find.byType(CalendarDatePicker));
    expect(cal.lastDate, DateTime(2026, 11, 30));
    expect(cal.initialDate, DateTime(2026, 11, 20));
    await t.tap(
      find.descendant(
        of: find.byType(CalendarDatePicker),
        matching: find.text('18'),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('omni-date-done')));
    await t.pumpAndSettle();
    expect(find.text('18/11/2026'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('kho-edit-save')));
    await t.pumpAndSettle();
    expect(s.puts.single.$2, {'received_at': '2026-11-18'});
  });

  testWidgets('422 received_at: câu máy chủ hiện dưới ô Ngày về kho', (
    t,
  ) async {
    const msg = 'Tháng 10/2026 đã khoá sổ — không đổi ngày phiếu vào kỳ này.';
    final s = _Server(
      fail: {
        'received_at': [msg],
      },
    );
    await pump(t, unit(), server: s);
    await t.tap(find.byKey(const ValueKey('kho-edit-received_at-input')));
    await t.pumpAndSettle();
    await t.tap(
      find.descendant(
        of: find.byType(CalendarDatePicker),
        matching: find.text('2'),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('omni-date-done')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('kho-edit-save')));
    await t.pumpAndSettle();
    expect(s.puts.single.$2, {'received_at': '2026-11-02'});
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('kho-edit-received_at')),
        matching: find.text(msg),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('kho-edit-save')), findsOneWidget);
  });

  testWidgets('cây đang giữ cho đơn: khoá nút gạt Dành bán lẻ', (t) async {
    await pump(t, unit(sale: KhoSale.reserved));
    final sw = t.widget<Switch>(
      find.byKey(const ValueKey('kho-edit-retail-switch')),
    );
    expect(sw.onChanged, isNull);
    expect(find.text('Đang giữ cho đơn, chưa đổi được'), findsOneWidget);
    // Chạm vẫn không đổi, Lưu vẫn tắt.
    await t.tap(find.byKey(const ValueKey('kho-edit-retail-switch')));
    await t.pumpAndSettle();
    expect(save(t).onPressed, isNull);
  });

  testWidgets('cây còn bán: nút gạt Dành bán lẻ bật / tắt được', (t) async {
    await pump(t, unit());
    final sw = t.widget<Switch>(
      find.byKey(const ValueKey('kho-edit-retail-switch')),
    );
    expect(sw.onChanged, isNotNull);
    expect(find.text('Đang giữ cho đơn, chưa đổi được'), findsNothing);
  });
}

class _Server implements HttpClientAdapter {
  _Server({this.fail});

  /// Lỗi 422 theo trường trả cho PUT; null = lưu được.
  final Map<String, List<String>>? fail;
  final puts = <(String, Object?)>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path.replaceFirst('/api/v1', '');
    if (options.method == 'PUT') puts.add((path, options.data));
    final err = fail;
    final (int code, Object body) = err != null && options.method == 'PUT'
        ? (
            422,
            {
              'success': false,
              'message': err.values.first.first,
              'errors': err,
            },
          )
        : (
            200,
            {
              'success': true,
              'data': {'id': 'u2', 'brand': 'YAMAHA', 'model': 'U1H'},
            },
          );
    return ResponseBody.fromString(
      jsonEncode(body),
      code,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
