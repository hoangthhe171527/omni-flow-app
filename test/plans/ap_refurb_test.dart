import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/plans/domain/ap_refurb.dart';

/// Đàn cơ theo tiến độ — đọc bảng `GET /tasks/ap`, luật chặng (cùng API/web),
/// tên đàn bỏ đuôi khách, lọc không dấu, trễ hạn, câu báo xác nhận.
void main() {
  Map<String, dynamic> row(
    String id, {
    String title = 'YAMAHA U3H',
    String stage = 'doing',
    int done = 3,
    int total = 10,
    String? customer,
    Map<String, dynamic>? unit,
    String? due,
    List<String> assignees = const [],
  }) => {
    'id': id,
    'title': title,
    'status': stage == 'confirmed' ? 'done' : 'todo',
    'assignee_names': assignees,
    'due_date': ?due,
    'unit': ?unit,
    'checklist': [
      for (var i = 0; i < total; i++)
        {'id': 's$i', 'title': 'Bước $i', 'done': i < done},
    ],
    'ap': {
      'stage': stage,
      'done': done,
      'total': total,
      'customer': customer,
      'customer_source': customer == null ? null : 'customer',
      'customer_id': customer == null ? null : 'k1',
    },
  };

  test('đọc bảng: dòng, số đếm từng chặng, cây cũ, số ngày', () {
    final b = ApBoard.fromJson({
      'data': [
        row('a', stage: 'todo', done: 0),
        row('b'),
        row('c', stage: 'done', done: 10),
        {'title': 'không id'},
      ],
      'meta': {
        'project_id': 'p1',
        'counts': {
          'todo': 1,
          'doing': 1,
          'near': 0,
          'done': 1,
          'confirmed': 0,
          'confirmed_older': 7,
        },
        'recent_days': 30,
      },
    });
    expect(b.projectId, 'p1');
    expect(b.rows.map((r) => r.id), ['a', 'b', 'c']);
    expect(b.of(ApStage.doing).single.id, 'b');
    expect(b.countOf(ApStage.done), 1);
    expect(b.confirmedOlder, 7);
    expect(b.recentDays, 30);
    expect(b.rows[1].task.subtasks.length, 10);
  });

  test('chặng theo tỉ lệ (đề xuất 1): 0 · <80% · 80–99% · 100% · xác nhận', () {
    ApStage s(int d, int t, {bool c = false}) => apStageOf(d, t, confirmed: c);
    expect(s(0, 10), ApStage.todo);
    expect(s(1, 10), ApStage.doing);
    expect(s(7, 10), ApStage.doing);
    expect(s(8, 10), ApStage.near);
    expect(s(9, 10), ApStage.near);
    expect(s(10, 10), ApStage.done);
    expect(s(4, 6), ApStage.doing); // 66%
    expect(s(5, 6), ApStage.near); // 83%
    expect(s(0, 0), ApStage.todo); // không việc con: Chưa làm
    expect(s(3, 10, c: true), ApStage.confirmed);
    expect(ApStage.parse('lạ'), ApStage.todo);
  });

  test('xác nhận được: đủ việc con, hoặc không có việc con', () {
    ApRow r(String stage, int done, int total) =>
        ApRow.fromJson(row('x', stage: stage, done: done, total: total));
    expect(r('done', 10, 10).confirmable, isTrue);
    expect(r('todo', 0, 0).confirmable, isTrue);
    expect(r('todo', 0, 10).confirmable, isFalse);
    expect(r('near', 9, 10).confirmable, isFalse);
    expect(r('confirmed', 10, 10).confirmable, isFalse);
  });

  test('tên đàn: cây trong kho trước; bỏ đuôi chỉ khi trùng khách', () {
    final unit = ApRow.fromJson(
      row(
        'u',
        unit: {
          'id': 'k1',
          'maker': 'KAWAI',
          'model': 'BL51',
          'serial': 'K101294',
        },
      ),
    );
    expect(unit.piano.name, 'KAWAI BL51');
    expect(unit.piano.serial, 'K101294');

    final same = ApRow.fromJson(
      row(
        's',
        title: 'KAWAI BL51 K101294 - Nguyễn Nam',
        customer: 'nguyễn nam',
      ),
    );
    expect(same.piano.name, 'KAWAI BL51 K101294');
    expect(same.ap.customerId, 'k1');
    expect(same.ap.fromOrder, isFalse);

    final other = ApRow.fromJson(
      row('o', title: 'KAWAI BL51 K101294 - Nguyễn Nam'),
    );
    expect(other.piano.name, 'KAWAI BL51 K101294 - Nguyễn Nam');
  });

  test('lọc không dấu theo đàn, serial, khách, thợ', () {
    final r = ApRow.fromJson(
      row(
        'f',
        customer: 'Đặng Hoài Bảo',
        assignees: ['Nguyễn Văn Tâm'],
        unit: {'id': 'k', 'maker': 'YAMAHA', 'model': 'U1H', 'serial': '1523'},
      ),
    );
    expect(r.matches(''), isTrue);
    expect(r.matches('dang hoai'), isTrue);
    expect(r.matches('u1h 1523'), isTrue);
    expect(r.matches('tam'), isTrue);
    expect(r.matches('kawai'), isFalse);
  });

  test('trễ hạn theo ngày; đã xác nhận không tính', () {
    final today = DateTime.utc(2026, 12, 14);
    expect(ApRow.fromJson(row('l', due: '2026-12-11')).lateDays(today), 3);
    expect(ApRow.fromJson(row('n', due: '2026-12-20')).lateDays(today), 0);
    expect(ApRow.fromJson(row('z')).lateDays(today), 0);
    expect(
      ApRow.fromJson(
        row('c', stage: 'confirmed', due: '2026-12-01'),
      ).lateDays(today),
      0,
    );
  });

  test('câu báo xác nhận theo kết quả API', () {
    ApConfirmResult res(
      int n, {
      List<String> skipped = const [],
      bool? kpi,
      String? reason,
    }) => (
      confirmed: n,
      skippedReasons: skipped,
      kpiCounted: kpi,
      kpiReason: reason,
    );
    expect(apConfirmText(res(1, kpi: true)).text, 'Đã xác nhận 1 cây');
    expect(
      apConfirmText(res(1, kpi: false, reason: 'no_team')).text,
      contains('chưa có đội tính cột Đã xác nhận'),
    );
    expect(
      apConfirmText(res(0, skipped: ['confirmed'])).text,
      'Cây này đã được xác nhận rồi',
    );
    expect(apConfirmText(res(0, skipped: ['locked'])).warn, isTrue);
    expect(
      apConfirmText(res(0, skipped: ['not_finished'])).text,
      'Cây chưa hoàn thiện đủ việc con',
    );
  });
}
