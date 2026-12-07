import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/core/utils/formatters.dart';
import 'package:omni_app/demo/demo_app.dart';
import 'package:omni_app/demo/demo_backend.dart';
import 'package:omni_app/modules/inventory/domain/kho_inbound.dart';
import 'package:omni_app/modules/plans/data/work_materials_api.dart';
import 'package:omni_app/modules/plans/domain/work_materials.dart';

/// Máy chủ demo VIEC-5: Vật tư xưởng mở được qua đúng lớp API của app; nhập /
/// xuất / sửa hiện lại ở lượt đọc sau; lỗi như API (không đủ tồn, khoá sổ,
/// tên trùng). Kèm lọc nguồn phiếu mua ở sổ Nhập kho (`source`, API #278).
void main() {
  late WorkMaterialsApi api;
  late ApiClient client;

  setUp(() {
    final dio = Dio(BaseOptions(baseUrl: 'http://demo.local'))
      ..httpClientAdapter = DemoApiAdapter(
        buildDemoRoutes(),
        latency: Duration.zero,
      );
    client = ApiClient(dio);
    api = WorkMaterialsApi(client);
  });

  test('đọc: sắp hết, lượt gần đây đủ ba kiểu dùng, phiếu để chọn', () async {
    final d = await api.list();
    expect(d.materials, isNotEmpty);
    expect(d.stats.low, greaterThan(0));
    expect(d.stats.value, greaterThan(0));
    expect(d.services, isNotEmpty);
    expect(d.moves.map((m) => m.use).toSet(), containsAll(MaterialUse.values));
    expect(d.moves.any((m) => m.unitLabel != null), isTrue);
    expect(d.moves.any((m) => m.serviceLabel != null), isTrue);
  });

  test('nhập mới, xuất, sửa; quá tồn và khoá sổ trả 422 theo ô', () async {
    final t = VnTime.today();
    final today =
        '${t.year}-${t.month.toString().padLeft(2, '0')}-'
        '${t.day.toString().padLeft(2, '0')}';
    final mv = await api.receive(
      materialInBody(
        name: 'Búa thử',
        unit: 'bộ',
        min: 1,
        qty: 4,
        date: today,
        money: true,
        price: 100000,
        note: 'Hàng thử',
      ),
    );
    expect(mv.isIn, isTrue);
    final d = await api.list();
    final m = d.materials.firstWhere((x) => x.name == 'Búa thử');
    expect((m.qty, m.avg, m.unit), (4, 100000, 'bộ'));
    expect(d.moves.first.note, 'Hàng thử');

    await expectLater(
      api.issue(
        materialOutBody(
          materialId: m.id,
          qty: 9,
          date: today,
          use: MaterialUse.other,
        ),
      ),
      throwsA(
        isA<ValidationException>().having(
          (e) => e.errors['qty']?.first,
          'qty',
          'Búa thử chỉ còn 4 bộ.',
        ),
      ),
    );
    await expectLater(
      api.issue(
        materialOutBody(
          materialId: m.id,
          qty: 1,
          date: '2026-10-15',
          use: MaterialUse.other,
        ),
      ),
      throwsA(
        isA<ValidationException>().having(
          (e) => e.errors.keys,
          'keys',
          contains('date'),
        ),
      ),
    );
    final out = await api.issue(
      materialOutBody(
        materialId: m.id,
        qty: 1,
        date: today,
        use: MaterialUse.service,
        serviceId: d.services.first.id,
      ),
    );
    expect(out.serviceLabel, d.services.first.label);
    expect((await api.list()).byId(m.id)?.qty, 3);

    await expectLater(
      api.update(
        m.id,
        materialInfoBody(name: d.materials.first.name, unit: 'bộ', min: 1),
      ),
      throwsA(isA<ValidationException>()),
    );
    final saved = await api.update(
      m.id,
      materialInfoBody(name: 'Búa thử 2', unit: '', min: 2),
    );
    expect((saved.name, saved.unit, saved.min), ('Búa thử 2', 'cái', 2));
  });

  test('sổ Nhập kho: lọc Thu mua ở máy chủ (source)', () async {
    const q = KhoInQuery(source: KhoInSource.buyback);
    final res = await client.get(
      '/kho/docs',
      query: {...q.params, 'per_page': 100},
    );
    final docs = res.list.map(KhoInDoc.fromJson).toList();
    expect(docs, isNotEmpty);
    expect(docs.every((x) => x.source == KhoInSource.buyback), isTrue);
  });
}
