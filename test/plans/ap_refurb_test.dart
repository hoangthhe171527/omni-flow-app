import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/plans/domain/ap_refurb.dart';
import 'package:omni_app/modules/plans/domain/plan.dart';
import 'package:omni_app/modules/plans/domain/progress_board.dart';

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
    String? section,
    String? confirmedAt,
  }) => {
    'id': id,
    'title': title,
    'status': stage == 'confirmed' ? 'done' : 'todo',
    'assignee_names': assignees,
    'due_date': ?due,
    'section_id': ?section,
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
      if (confirmedAt != null) 'confirmed': {'by': 'u1', 'at': confirmedAt},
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

  test('tìm không dấu theo đàn, serial, khách — không theo thợ', () {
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
    expect(r.matches('tam'), isFalse);
    expect(r.matches('kawai'), isFalse);
  });

  test('ApFilter: tìm chung + khách + chưa có khách + trễ hạn + sắp xếp', () {
    final today = DateTime.utc(2026, 12, 14);
    final rows = [
      ApRow.fromJson(row('a', customer: 'Đặng Hoài Bảo', due: '2026-12-10')),
      ApRow.fromJson(row('b', customer: 'Nguyễn Nam', done: 9)),
      ApRow.fromJson(row('c', due: '2026-12-12')),
    ];
    const none = ApFilter();
    expect(none.active, isFalse);
    expect(none.apply(rows, today).map((r) => r.id), ['a', 'c', 'b']);

    const byCustomer = ApFilter(customer: 'Nguyễn Nam');
    expect(byCustomer.active, isTrue);
    expect(byCustomer.sheetCount, 1);
    expect(byCustomer.apply(rows, today).map((r) => r.id), ['b']);

    const noCustomer = ApFilter(customer: ApFilter.noCustomer);
    expect(noCustomer.apply(rows, today).map((r) => r.id), ['c']);

    const late = ApFilter(lateOnly: true, customer: 'Đặng Hoài Bảo');
    expect(late.sheetCount, 2);
    expect(late.apply(rows, today).map((r) => r.id), ['a']);

    expect(
      const ApFilter(query: 'nguyen').apply(rows, today).map((r) => r.id),
      ['b'],
    );
    expect(const ApFilter(sort: ApSort.near).apply(rows, today).first.id, 'b');
    final cleared = byCustomer.copyWith(clearCustomer: true, lateOnly: true);
    expect(cleared.customer, isNull);
    expect(cleared.lateOnly, isTrue);
  });

  test('apColumns: kế hoạch chưa có nhóm → năm chặng API tính', () {
    final rows = [
      ApRow.fromJson(row('a', stage: 'todo', done: 0)),
      ApRow.fromJson(row('b')),
      ApRow.fromJson(row('c', stage: 'confirmed', done: 10)),
    ];
    final r = apColumns(const [], null, rows, DateTime.utc(2026, 12, 14));
    expect(r.columns.map((c) => c.section.id), [
      'stage:todo',
      'stage:doing',
      'stage:near',
      'stage:done',
      'stage:confirmed',
    ]);
    expect(r.columns.last.section.approval, isTrue);
    expect([for (final c in r.columns) c.rows.length], [1, 1, 0, 0, 1]);
  });

  test('apColumns: theo nhóm thật; nhóm xoá → luật tiến độ / duyệt; '
      'duyệt chỉ giữ N ngày', () {
    const sections = [
      PlanSection(
        id: 's1',
        name: 'Chưa làm',
        progressBy: SectionProgressBy.count,
        progressMin: 0,
        progressMax: 0,
      ),
      PlanSection(
        id: 's2',
        name: 'Đang làm',
        progressBy: SectionProgressBy.count,
        progressMin: 1,
        progressMax: 9,
      ),
      PlanSection(id: 's3', name: 'Xong', progressBy: SectionProgressBy.all),
      PlanSection(id: 's4', name: 'Đã duyệt', approval: true, visibleDays: 30),
    ];
    final rows = [
      ApRow.fromJson(row('a', section: 's2', done: 0)),
      ApRow.fromJson(row('b', section: 'gone', done: 10, stage: 'done')),
      ApRow.fromJson(
        row(
          'c',
          section: 'gone',
          stage: 'confirmed',
          done: 10,
          confirmedAt: '2026-12-01T08:00:00Z',
        ),
      ),
      ApRow.fromJson(
        row(
          'd',
          section: 's4',
          stage: 'confirmed',
          done: 10,
          confirmedAt: '2026-10-01',
        ),
      ),
    ];
    final today = DateTime.utc(2026, 12, 14);
    final progress = apColumns(sections, BoardMode.progress, rows, today);
    expect(
      [for (final c in progress.columns) c.rows.map((r) => r.id)],
      [
        <String>[],
        ['a'],
        ['b'],
        ['c'],
      ],
    );
    // Bảng tự do: việc ở nhóm đã xoá về nhóm đầu.
    final free = apColumns(sections, BoardMode.free, rows, today);
    expect(free.columns.first.rows.map((r) => r.id), ['b']);
  });

  test('luật tiến độ: xong hết thắng khoảng, dòng luật, kiểm hở / chồng', () {
    const sections = [
      PlanSection(
        id: 's1',
        name: 'Chưa làm',
        progressBy: SectionProgressBy.count,
        progressMin: 0,
        progressMax: 0,
      ),
      PlanSection(
        id: 's2',
        name: 'Đang làm',
        progressBy: SectionProgressBy.percent,
        progressMin: 10,
        progressMax: 100,
      ),
      PlanSection(id: 's3', name: 'Xong', progressBy: SectionProgressBy.all),
      PlanSection(id: 's4', name: 'Duyệt', approval: true, visibleDays: 30),
    ];
    expect(stageIndexFor(sections, 0, 10), 0);
    expect(stageIndexFor(sections, 5, 10), 1);
    expect(stageIndexFor(sections, 10, 10), 2);
    expect(approvalSectionOf(sections)?.id, 's4');
    expect(stageRuleLine(sections[0], BoardMode.progress), '0 việc xong');
    expect(stageRuleLine(sections[1], BoardMode.progress), '10–100% việc con');
    expect(stageRuleLine(sections[1], BoardMode.free), 'Chuyển tay');
    expect(stageRuleLine(sections[3], BoardMode.progress), '30 ngày gần nhất');
    expect(stageIssues(sections, BoardMode.progress), isEmpty);

    // Bỏ "Chưa làm": 0 việc xong không nhóm nào nhận.
    final gap = stageIssues(sections.sublist(1), BoardMode.progress);
    expect(gap.whereType<StageGap>(), hasLength(1));
    // Hai khoảng chồng nhau + min > max + hai nhóm duyệt.
    final bad = stageIssues([
      ...sections,
      withRange(withStageRule(sections[0], StageRule.count), min: 0, max: 3),
      withRange(sections[1], min: 50, max: 20),
      const PlanSection(id: 's9', name: 'Duyệt 2', approval: true),
    ], BoardMode.progress);
    expect(bad.whereType<StageOverlap>(), isNotEmpty);
    expect(bad.whereType<MinOverMax>(), hasLength(1));
    expect(bad.whereType<ManyApproval>(), hasLength(1));
    expect(bad.where((i) => i.blocking), isNotEmpty);
  });

  test('PlanSection: giữ khoá lạ (ap_role) và luật khi đổi tên', () {
    final s = PlanSection.fromJson({
      'id': 's1',
      'name': 'Đang làm',
      'order': 1,
      'progress_by': 'count',
      'progress_min': 1,
      'progress_max': 9,
      'ap_role': 'doing',
    });
    expect(s.extra, {'ap_role': 'doing'});
    final renamed = s.copyWith(name: 'Đang sửa');
    expect(renamed.toJson(3), {
      'ap_role': 'doing',
      'id': 's1',
      'name': 'Đang sửa',
      'order': 3,
      'progress_by': 'count',
      'progress_min': 1,
      'progress_max': 9,
    });
    final approval = withStageRule(s, StageRule.approval);
    expect(approval.approval, isTrue);
    expect(approval.visibleDays, 30);
    expect(approval.progressBy, isNull);
    expect(approval.extra, {'ap_role': 'doing'});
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
