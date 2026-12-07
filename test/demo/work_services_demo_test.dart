import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/demo/demo_app.dart';
import 'package:omni_app/demo/demo_backend.dart';
import 'package:omni_app/modules/plans/data/plans_api.dart';
import 'package:omni_app/modules/plans/data/work_services_api.dart';
import 'package:omni_app/modules/plans/domain/loose_tasks.dart';
import 'package:omni_app/modules/plans/domain/work_deliveries.dart';
import 'package:omni_app/modules/plans/domain/work_services.dart';

/// Máy chủ demo VIEC-4: ba màn mở được với dữ liệu thật qua đúng lớp API của
/// app; lượt ghi hiện lại ở lượt đọc sau; lỗi như API (409 xoá, khoá sổ).
void main() {
  late WorkServicesApi api;
  late PlansApi plans;

  setUp(() {
    final dio = Dio(BaseOptions(baseUrl: 'http://demo.local'))
      ..httpClientAdapter = DemoApiAdapter(
        buildDemoRoutes(),
        latency: Duration.zero,
      );
    final client = ApiClient(dio);
    api = WorkServicesApi(client);
    plans = PlansApi(client);
  });

  test(
    'Việc lẻ: kế hoạch hệ thống có việc, bốn ô số, tạo việc vào bảng',
    () async {
      final id = await api.loosePlanId();
      expect(id, isNotEmpty);
      final board = await loadAllTasksInPlan(plans, id);
      expect(board.tasks.where((t) => t.looseKind != null), isNotEmpty);
      final s = await api.looseSummary();
      expect(s.open, greaterThan(0));
      expect(s.overdue, greaterThan(0));
      final created = await api.createLooseTask(
        looseCreateBody(
          title: 'Thử',
          projectId: id,
          kind: 'repair',
          cost: 100000,
          assigneeId: null,
          due: null,
          priority: 'med',
          status: LooseStatus.todo,
        ),
      );
      final after = await loadAllTasksInPlan(plans, id);
      final t = after.tasks.firstWhere((x) => x.id == created);
      expect(t.looseKind, 'repair');
      expect(t.cost, 100000);
    },
  );

  test(
    'Phiếu dịch vụ: đọc, tạo, thu tiền (khoá sổ), xoá bị chặn 409',
    () async {
      final all = await api.services(tab: ServiceTab.all);
      expect(all.rows, isNotEmpty);
      expect(all.can.manage, isTrue);
      expect(all.rows.any((r) => r.unpaid), isTrue);
      final open = await api.services(tab: ServiceTab.open);
      expect(open.rows.every((r) => r.status.open), isTrue);

      final made = await api.createService({
        'customer_name': 'Khách thử',
        'kind': 'tuning',
        'status': 'new',
        'fee': 0,
      });
      expect((await api.service(made.id)).customer, 'Khách thử');

      final unpaid = all.rows.firstWhere((r) => r.unpaid);
      await expectLater(
        api.collect(unpaid.id, accountId: 'ma-cash', date: '2026-10-15'),
        throwsA(
          isA<ValidationException>().having(
            (e) => e.firstFor('date'),
            'date',
            startsWith('Sổ đã khóa'),
          ),
        ),
      );
      final paid = await api.collect(
        unpaid.id,
        accountId: 'ma-cash',
        date: '2026-12-01',
      );
      expect(paid.paid, isNotNull);

      final withMaterials = all.rows.firstWhere(
        (r) => (r.materialCost ?? 0) > 0 && r.paid == null,
        orElse: () => all.rows.first,
      );
      await expectLater(
        api.deleteService(withMaterials.id),
        throwsA(isA<RequestRejectedException>()),
      );
      expect(await api.moneyAccounts(), isNotEmpty);
    },
  );

  test(
    'Giao hàng: bảng, lưu chuyến (nhà xe mới vào danh sách), nhà xe',
    () async {
      final page = await api.deliveries(tab: DeliveryTab.pending);
      expect(page.rows, isNotEmpty);
      expect(page.rows.any((r) => r.overdue), isTrue);
      expect(page.carriers, isNotEmpty);
      final done = await api.deliveries(tab: DeliveryTab.done);
      expect(done.rows.every((r) => r.shipped), isTrue);

      final row = page.rows.firstWhere((r) => r.date == null);
      await api.saveDelivery(
        row.orderId,
        deliveryBody(
          date: '2026-12-20',
          time: '09:00',
          carrier: 'Nhà xe Thử',
          fare: 500000,
          status: DeliveryStatus.scheduled,
          crew: '',
          address: '',
          note: '',
        ),
      );
      final again = await api.deliveries(tab: DeliveryTab.pending);
      final saved = again.rows.firstWhere((r) => r.orderId == row.orderId);
      expect(saved.carrier, 'Nhà xe Thử');
      expect(saved.expenseRecorded, isTrue);
      expect(again.carriers, contains('Nhà xe Thử'));

      final kept = await api.saveCarriers(['A', 'a', ' B ']);
      expect(kept, ['A', 'B']);
    },
  );
}
