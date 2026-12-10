import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/demo/demo_app.dart';
import 'package:omni_app/demo/demo_backend.dart';
import 'package:omni_app/modules/hr/data/pay_items_api.dart';
import 'package:omni_app/modules/hr/domain/pay_items.dart';
import 'package:omni_app/modules/kpi/data/kpi_api.dart';

/// Máy chủ demo của đợt tách hoa hồng / KPI / phụ cấp: màn Phụ cấp & khoản
/// lương, Chỉ tiêu & hoa hồng, KPI đội thợ mở được trên bản web demo — đi qua
/// đúng lớp API của app, nên demo lệch hợp đồng API #310 là báo đỏ ở đây.
void main() {
  late PayItemsApi pay;
  late KpiApi kpi;

  setUp(() {
    final dio = Dio(BaseOptions(baseUrl: 'http://demo.local'))
      ..httpClientAdapter = DemoApiAdapter(
        buildDemoRoutes(),
        latency: Duration.zero,
      );
    final client = ApiClient(dio);
    pay = PayItemsApi(client);
    kpi = KpiApi(client);
  });

  test('người nhận phụ cấp có tên + bộ phận (dạng {period, people})', () async {
    final people = await pay.people();
    expect(people, isNotEmpty);
    expect(people.every((p) => p.name.isNotEmpty), isTrue);
    expect(people.every((p) => p.unitId != null), isTrue);

    final items = await pay.items();
    final names = {for (final p in people) p.membershipId: p.name};
    for (final it in items) {
      for (final a in it.assign.people) {
        expect(names[a.membershipId], isNotNull, reason: it.name);
      }
    }

    final units = await pay.units();
    final heads = headcountByUnit(
      {for (final it in items) ...it.assign.unitIds},
      people,
      units,
    );
    for (final it in items) {
      for (final u in it.assign.unitIds) {
        expect(units.any((x) => x.id == u), isTrue, reason: it.name);
        expect(heads[u] ?? 0, greaterThan(0), reason: it.name);
      }
    }
  });

  test('thêm, sửa, tính thử, xoá một khoản', () async {
    final body = {
      'name': 'Phụ cấp ăn trưa',
      'kind': 'cong',
      'calc': 'fixed',
      'value': 600000,
      'cond': 'none',
      'enabled': true,
      'assign': {'org_unit_ids': <String>[], 'people': <Object>[]},
    };
    final made = await pay.save(null, body);
    expect(made.name, 'Phụ cấp ăn trưa');
    final edited = await pay.save(made.id, {...body, 'value': 700000});
    expect(edited.value, 700000);

    final now = await pay.preview();
    expect(now.people, greaterThan(0));

    await pay.delete(made.id);
    expect((await pay.items()).any((x) => x.id == made.id), isFalse);
  });

  test('mẫu hoa hồng: sửa đúng phiên bản; phiên bản cũ → 409', () async {
    final templates = await kpi.templates();
    final t = templates.firstWhere((x) => x.id == 'tpl-hh-ban-hang');
    final saved = await kpi.updateTemplate(t.id, t.raw, t.version);
    expect(saved.version, t.version + 1);

    await expectLater(
      kpi.updateTemplate(t.id, t.raw, t.version),
      throwsA(
        isA<RequestRejectedException>().having((e) => e.code, 'code', '409'),
      ),
    );
  });

  test('bộ phận có thành viên để chọn nhóm bán hàng', () async {
    final units = await kpi.units();
    expect(units, isNotEmpty);
    expect(units.any((u) => u.memberIds.isNotEmpty), isTrue);
  });
}
