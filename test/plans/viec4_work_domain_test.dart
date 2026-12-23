import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/utils/formatters.dart';
import 'package:omni_app/modules/plans/domain/loose_tasks.dart';
import 'package:omni_app/modules/plans/domain/work_deliveries.dart';
import 'package:omni_app/modules/plans/domain/work_services.dart';
import 'package:omni_app/modules/tasks/domain/task.dart';

/// VIEC-4 — logic thuần của Việc lẻ, Phiếu dịch vụ, Giao hàng và lắp đặt
/// (khớp web `loose-tasks.ts`, `services-page.tsx`, `deliveries-page.tsx` và
/// API `KhoServiceTickets` / `KhoDeliveries`).
void main() {
  const today = '2026-12-08';

  ServiceTicket svc(
    String id, {
    String? date,
    String? time,
    ServiceStatus status = ServiceStatus.fresh,
    int fee = 0,
    ServicePaid? paid,
  }) => ServiceTicket(
    id: id,
    code: 'PDV-$id',
    customerName: 'Khách $id',
    date: date,
    time: time,
    status: status,
    fee: fee,
    paid: paid,
  );

  group('Phiếu dịch vụ', () {
    test(
      'nhóm: chờ thu tiền (kèm tổng) lên đầu, rồi theo ngày, chưa hẹn cuối',
      () {
        final groups = groupServices([
          svc('a', date: '2026-12-09', time: '10:00'),
          svc('b', date: today, time: '14:30'),
          svc('c', date: today, time: '09:00'),
          svc('d', status: ServiceStatus.done, fee: 850000, date: '2026-12-07'),
          svc('e'),
          svc(
            'f',
            status: ServiceStatus.done,
            fee: 500000,
            paid: const ServicePaid(
              amount: 500000,
              date: today,
              accountId: 'x',
            ),
            date: '2026-12-06',
          ),
        ], today);
        expect(groups.map((g) => g.title), [
          'Chờ thu tiền',
          'Chủ nhật · 06/12',
          'Hôm nay · 08/12',
          'Ngày mai · 09/12',
          'Chưa hẹn ngày',
        ]);
        expect(groups.first.sum, 850000);
        // Trong một ngày theo giờ.
        expect(groups[2].rows.map((r) => r.id), ['c', 'b']);
      },
    );

    test('nhãn dòng: Xong chưa thu / Đã thu / tình trạng', () {
      expect(
        serviceRowStatus(svc('a', status: ServiceStatus.done, fee: 1)),
        'Xong · chưa thu',
      );
      expect(serviceRowStatus(svc('a', status: ServiceStatus.done)), 'Xong');
      expect(
        serviceRowStatus(svc('a', status: ServiceStatus.cancelled)),
        'Hủy',
      );
    });

    test(
      'thân gửi đúng tập ô web; phiếu đã thu không gửi tình trạng, số tiền',
      () {
        Map<String, Object?> body({required bool paid, String? cid}) =>
            serviceBody(
              customerId: cid,
              customerName: '  Nguyễn Văn A ',
              kind: ServiceKind.maintenance,
              instrument: ' ',
              date: today,
              time: '09:00',
              assigneeId: null,
              address: '12 Lý Thường Kiệt',
              note: '',
              status: ServiceStatus.done,
              fee: 850000,
              paid: paid,
            );
        final open = body(paid: false);
        expect(open['customer_name'], 'Nguyễn Văn A');
        expect(open['customer_id'], isNull);
        expect(open['kind'], 'maintenance');
        expect(open['instrument'], isNull);
        expect(open['status'], 'done');
        expect(open['fee'], 850000);
        final paid = body(paid: true, cid: 'c1');
        expect(paid.containsKey('status'), isFalse);
        expect(paid.containsKey('fee'), isFalse);
        // Khách trong danh sách: bỏ tên gõ tay (API cũng bỏ).
        expect(paid['customer_name'], isNull);
        expect(paid['customer_id'], 'c1');
      },
    );

    test('lỗi khách trước khi gửi: câu của API', () {
      expect(serviceCustomerError(null, '  '), 'Chọn hoặc ghi tên khách.');
      expect(serviceCustomerError(null, 'An'), isNull);
      expect(serviceCustomerError('c1', ''), isNull);
    });

    test('thu tiền được: quản lý, Xong, có phí, chưa thu', () {
      const manage = ServiceCan(write: true, manage: true);
      final done = svc('a', status: ServiceStatus.done, fee: 1000);
      expect(canCollectService(done, manage), isTrue);
      expect(canCollectService(done, const ServiceCan(write: true)), isFalse);
      expect(canCollectService(svc('a', fee: 1000), manage), isFalse);
      expect(
        canCollectService(svc('a', status: ServiceStatus.done), manage),
        isFalse,
      );
    });

    test('khoá sổ: tháng ≤ locked_through; câu như API', () {
      expect(workMonthLocked('2026-10-31', '2026-10'), isTrue);
      expect(workMonthLocked('2026-11-01', '2026-10'), isFalse);
      expect(workMonthLocked('2026-10-01', null), isFalse);
      expect(
        workPeriodLockedText('2026-10'),
        'Sổ đã khóa đến hết tháng 10/2026. Nhờ admin mở khóa ở Tài chính › '
        'Khóa sổ nếu cần sửa.',
      );
    });

    test('trang API: ô số, người làm, quyền, trang', () {
      final p = ServicePage.fromRaw({
        'data': [
          {
            'id': 's1',
            'code': 'PDV-0042',
            'customer_label': 'Lê Thu Hà',
            'kind': 'maintenance',
            'status': 'done',
            'fee': 850000,
            'material_cost': 120000,
            'paid': null,
          },
        ],
        'meta': {'page': 1, 'last_page': 2},
        'stats': {
          'open': 6,
          'revenue_month': 9350000,
          'unpaid_amount': 1700000,
        },
        'people': [
          {'user_id': 'u1', 'name': 'Tuấn', 'team': 'Đội đàn cơ'},
        ],
        'can': {'write': true, 'manage': false, 'cost': true},
      });
      expect(p.rows.single.customer, 'Lê Thu Hà');
      expect(p.rows.single.kind.label, 'Vệ sinh, bảo dưỡng');
      expect(p.rows.single.materialCost, 120000);
      expect(p.rows.single.unpaid, isTrue);
      expect(p.stats.revenueMonth, 9350000);
      expect(p.people.single.label, 'Tuấn · Đội đàn cơ');
      expect(p.can.cost, isTrue);
      expect(p.hasMore, isTrue);
    });
  });

  group('Giao hàng và lắp đặt', () {
    DeliveryRow row(
      String id, {
      String? date,
      String? time,
      String? promised,
      bool overdue = false,
      String? carrier,
      int fare = 0,
      bool recorded = false,
    }) => DeliveryRow(
      orderId: id,
      code: 'DH-$id',
      customerName: 'Khách $id',
      date: date,
      time: time,
      deliverOn: promised,
      overdue: overdue,
      carrier: carrier,
      fare: fare,
      expenseRecorded: recorded,
      items: const ['YAMAHA U1', 'Ghế đàn'],
      itemsMore: 1,
    );

    test(
      'nhóm Chờ giao: ngày có chuyến (theo giờ), rồi Chưa hẹn (trễ trước)',
      () {
        final g = groupDeliveries(
          [
            row('a', date: today, time: '14:00'),
            row('b', promised: '2026-12-12'),
            row('c', date: today, time: '08:30'),
            row('d', promised: '2026-12-05', overdue: true),
          ],
          today,
          done: false,
        );
        expect(g.map((x) => x.title), ['Hôm nay · 08/12', 'Chưa hẹn']);
        expect(g.first.rows.map((r) => r.orderId), ['c', 'a']);
        expect(g.last.rows.map((r) => r.orderId), ['d', 'b']);
      },
    );

    test('dòng phụ: chuyến đã hẹn / chưa hẹn trễ n ngày', () {
      expect(
        deliveryRowSubtitle(
          row(
            'a',
            date: today,
            time: '14:00',
            carrier: 'Minh Phát',
            fare: 1200000,
          ),
          today,
          Formatters.vnd,
        ),
        '14:00 · Minh Phát · 1.200.000đ',
      );
      expect(
        deliveryRowSubtitle(
          row('d', promised: '2026-12-05', overdue: true),
          today,
          Formatters.vnd,
        ),
        'Hẹn khách 05/12 · trễ 3 ngày',
      );
      expect(row('a').itemsText, 'YAMAHA U1, Ghế đàn +1');
    });

    test('nhà xe: lọc, "Dùng" khi tên mới, làm sạch như API (≤ 200)', () {
      const list = ['Nhà xe Minh Phát', 'Xe tải Minh Long', 'Vận tải Hoàng Hà'];
      expect(filterCarriers(list, 'minh'), list.take(2));
      expect(isNewCarrier(list, 'Minh'), isTrue);
      expect(isNewCarrier(list, 'xe tải minh long'), isFalse);
      expect(cleanCarriers([' A ', '', 'a', 'B']), ['A', 'B']);
      expect(
        cleanCarriers([for (var i = 0; i < 250; i++) 'X$i']),
        hasLength(200),
      );
    });

    test('đơn chia đợt: mã kèm đợt, khoá dòng riêng; đơn thường như cũ', () {
      final b = DeliveryRow.fromJson(const {
        'order_id': 'o1',
        'code': 'DH-0241',
        'batch_no': 2,
        'batch_count': 3,
      });
      expect(b.codeText, 'DH-0241 · đợt 2/3');
      expect(b.rowKey, 'o1-2');
      final whole = DeliveryRow.fromJson(const {
        'order_id': 'o1',
        'code': 'DH-0241',
        'batch_no': null,
      });
      expect(whole.codeText, 'DH-0241');
      expect(whole.rowKey, 'o1');
    });

    test('thân PUT chuyến: đúng tập ô web', () {
      final b = deliveryBody(
        date: today,
        time: '',
        carrier: ' Minh Phát ',
        fare: 0,
        status: DeliveryStatus.scheduled,
        crew: '',
        address: '12 Lý Thường Kiệt',
        note: 'Tầng 4',
      );
      expect(b, {
        'date': today,
        'time': null,
        'carrier': 'Minh Phát',
        'fare': 0,
        'status': 'scheduled',
        'crew': null,
        'address': '12 Lý Thường Kiệt',
        'note': 'Tầng 4',
      });
    });

    test(
      'khoá sổ trước khi gửi: chỉ khi khoản chi đổi và ngày thuộc tháng khoá',
      () {
        final recorded = row(
          'a',
          date: '2026-10-20',
          carrier: 'X',
          fare: 500000,
          recorded: true,
        );
        // Không đổi gì → không chặn.
        expect(
          deliveryLockError(
            before: recorded,
            date: '2026-10-20',
            fare: 500000,
            carrier: 'X',
            today: today,
            lockedThrough: '2026-10',
          ),
          isNull,
        );
        // Đổi cước trong tháng khoá → câu khoá sổ.
        expect(
          deliveryLockError(
            before: recorded,
            date: '2026-10-20',
            fare: 600000,
            carrier: 'X',
            today: today,
            lockedThrough: '2026-10',
          ),
          startsWith('Sổ đã khóa đến hết tháng 10/2026'),
        );
        // Cước 0 → không ghi Sổ chi phí → không chặn.
        expect(
          deliveryLockError(
            before: row('b'),
            date: '2026-10-20',
            fare: 0,
            carrier: '',
            today: today,
            lockedThrough: '2026-10',
          ),
          isNull,
        );
      },
    );
  });

  group('Việc lẻ', () {
    Task task(
      String id, {
      String status = 'todo',
      String? due,
      String? kind,
      List<String> who = const [],
      String? completed,
      String? created,
    }) => Task.fromJson({
      'id': id,
      'title': id,
      'status': status,
      'due_date': ?due,
      'loose_kind': ?kind,
      'assignee_ids': who,
      'completed_at': ?completed,
      'created_at': created ?? '2026-12-01T00:00:00Z',
    });

    test('trạng thái hiển thị như web', () {
      expect(looseStatusOf('done'), LooseStatus.done);
      expect(looseStatusOf('todo'), LooseStatus.todo);
      expect(looseStatusOf('overdue'), LooseStatus.todo);
      expect(looseStatusOf(null), LooseStatus.todo);
      expect(looseStatusOf('waiting'), LooseStatus.doing);
      expect(looseStatusOf('st-custom'), LooseStatus.doing);
    });

    test('lọc tab / người / loại; chưa xong theo hạn, không hạn cuối', () {
      final all = [
        task('a', due: '2026-12-10', kind: 'repair', who: ['u1']),
        task('b', due: '2026-12-05', kind: 'polish'),
        task('c', kind: 'repair'),
        task('d', status: 'done', completed: '2026-12-07T03:00:00Z'),
        task('e', status: 'done', completed: '2026-12-08T03:00:00Z'),
      ];
      expect(filterLooseTasks(all, LooseTab.open).map((t) => t.id), [
        'b',
        'a',
        'c',
      ]);
      expect(filterLooseTasks(all, LooseTab.done).map((t) => t.id), ['e', 'd']);
      expect(
        filterLooseTasks(all, LooseTab.all, kind: 'repair').map((t) => t.id),
        ['a', 'c'],
      );
      expect(
        filterLooseTasks(all, LooseTab.all, assignee: 'u1').map((t) => t.id),
        ['a'],
      );
      final c = looseCounts(all);
      expect((c.open, c.done, c.all), (3, 2, 5));
      expect(isLooseOverdue(all[1], today), isTrue);
      expect(isLooseOverdue(all[0], today), isFalse);
    });

    test('thân POST /tasks như web: không gửi khoá trống', () {
      final b = looseCreateBody(
        title: ' Thay búa ',
        projectId: 'p-loose',
        kind: 'warranty',
        cost: null,
        assigneeId: null,
        due: DateTime(2026, 12, 9),
        priority: 'med',
        status: LooseStatus.todo,
      );
      expect(b, {
        'title': 'Thay búa',
        'project_id': 'p-loose',
        'loose_kind': 'warranty',
        'due_date': '2026-12-09',
        'priority': 'med',
        'status': 'todo',
      });
      expect(
        LooseSummary.fromJson({'open': 8, 'cost_month': 4350000}).costMonth,
        4350000,
      );
      // Thợ: API trả null → ô chi phí không vẽ, không phải 0đ.
      expect(
        LooseSummary.fromJson({'open': 8, 'cost_month': null}).costMonth,
        isNull,
      );
    });
  });
}
