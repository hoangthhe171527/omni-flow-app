import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/plans/domain/ep_refurb.dart';

void main() {
  group('shortCustomerName', () {
    test('người: chữ đầu + tên', () {
      expect(shortCustomerName('Nguyễn Thanh Hùng'), 'NT.Hùng');
      expect(shortCustomerName('  Lan  '), 'Lan');
      expect(shortCustomerName(null), '');
    });

    test('công ty: bỏ tiền tố pháp lý, giữ 2 từ cuối', () {
      expect(shortCustomerName('Công ty TNHH Âm nhạc Sao Mai'), 'Sao Mai');
    });
  });

  group('dueInfo / isUrgent', () {
    const today = '2026-11-29';

    test('chữ đếm chỉ khi còn ≤ 3 ngày', () {
      expect(dueInfo('2026-12-10', today)!.label, isNull);
      expect(dueInfo('2026-12-02', today)!.label, 'Còn 3 ngày');
      expect(dueInfo('2026-11-30', today)!.label, 'Ngày mai');
      expect(dueInfo('2026-11-29', today)!.label, 'Hôm nay');
      expect(dueInfo('2026-11-27', today)!.label, 'Trễ 2 ngày');
      expect(dueInfo('2026-11-30', today)!.date, '30/11');
      expect(dueInfo(null, today), isNull);
    });

    test('gấp = chưa duyệt và hạn ≤ 1 ngày', () {
      const soon = EpRow(id: '1', title: 'x', dueDate: '2026-11-30');
      const later = EpRow(id: '2', title: 'x', dueDate: '2026-12-05');
      const done = EpRow(
        id: '3',
        title: 'x',
        dueDate: '2026-11-28',
        done: true,
      );
      expect(isUrgent(soon, today), isTrue);
      expect(isUrgent(later, today), isFalse);
      expect(isUrgent(done, today), isFalse);
    });
  });

  test('vnToday theo giờ Việt Nam', () {
    expect(vnToday(DateTime.utc(2026, 11, 29, 18)), '2026-11-30');
    expect(vnToday(DateTime.utc(2026, 11, 29, 16, 59)), '2026-11-29');
  });

  test('EpRow.fromJson đọc ep, cây, đơn, tên người', () {
    final r = EpRow.fromJson({
      'id': 't1',
      'title': 'Tân trang',
      'status': 'todo',
      'due_date': '2026-12-01T00:00:00Z',
      'unit': {
        'id': 'u1',
        'maker': 'ROLAND',
        'model': 'HP704',
        'serial': 'S1',
        'customer_name': 'Trần Văn An',
      },
      'ep': {
        'request': 'k2',
        'mark': {'st': 'ready', 'by': 'p1', 'at': '2026-11-29T01:00:00Z'},
        'note': 'Thiếu ghế',
        'reopen_count': 1,
      },
      'ep_names': {'p1': 'Minh'},
      'ep_order': {'id': 'o1', 'code': 'DH-7', 'ready': 1, 'total': 3},
      'photo_count': 2,
    });
    expect(r.name, 'ROLAND HP704');
    expect(r.request, EpRequest.k2);
    expect(r.mark, EpMark.ready);
    expect(r.markByName, 'Minh');
    expect(r.dueDate, '2026-12-01');
    expect(r.order!.code, 'DH-7');
    expect(r.photoCount, 2);
    expect(r.done, isFalse);
    // Giá trị lạ → mặc định an toàn.
    final bad = EpRow.fromJson({
      'id': 't2',
      'title': 'Việc',
      'ep': {'request': 'zzz', 'mark': 'oops'},
    });
    expect(bad.request, EpRequest.dung);
    expect(bad.mark, EpMark.todo);
    expect(bad.name, 'Việc');
  });

  test('filterEpRows: phạm vi + tìm', () {
    const rows = [
      EpRow(id: '1', title: 'a', maker: 'ROLAND', mark: EpMark.todo),
      EpRow(id: '2', title: 'b', maker: 'KAWAI', mark: EpMark.ready),
      EpRow(
        id: '3',
        title: 'c',
        maker: 'CASIO',
        mark: EpMark.missing,
        customerName: 'Hùng',
      ),
    ];
    List<String> ids(EpFilter f, [String q = '']) =>
        filterEpRows(rows, f, q).map((r) => r.id).toList();
    expect(ids(EpFilter.all), ['1', '2', '3']);
    expect(ids(EpFilter.todo), ['1']);
    expect(ids(EpFilter.ready), ['2']);
    // Lỗi và Không thấy là hai bộ lọc riêng (không gộp "Có vấn đề").
    expect(ids(EpFilter.missing), ['3']);
    expect(ids(EpFilter.error), isEmpty);
    expect(ids(EpFilter.all, 'hùng'), ['3']);
    expect(ids(EpFilter.all, 'kawai'), ['2']);
  });

  group('Đợt 3b DD-03 / DD-08', () {
    test('flag_confirmed chỉ có hiệu lực khi trùng tình trạng hiện tại', () {
      EpRow row(String st, Object? cf) => EpRow.fromJson({
        'id': 't',
        'title': 'x',
        'ep': {
          'mark': {'st': st},
          'flag_confirmed': cf,
        },
      });
      final ok = row('error', {'st': 'error', 'at': '2026-12-03T02:00:00Z'});
      expect(ok.flagChecked, isTrue);
      expect(ok.awaitingCheck, isFalse);
      // Thợ đổi sang Không thấy sau khi admin xác nhận Lỗi → phải xác nhận lại.
      final stale = row('missing', {'st': 'error'});
      expect(stale.flagChecked, isFalse);
      expect(stale.awaitingCheck, isTrue);
      expect(row('error', null).awaitingCheck, isTrue);
      // Chờ duyệt cũng là "chờ admin kiểm tra"; Chờ làm thì không.
      expect(row('ready', null).awaitingCheck, isTrue);
      expect(row('todo', null).awaitingCheck, isFalse);
    });

    test('counts: check / unchecked; thiếu khoá = API trước 3b', () {
      final c = EpCounts.fromJson(const {'all': 3, 'check': 2, 'unchecked': 1});
      expect(c.check, 2);
      expect(c.unchecked, 1);
      expect(c.dot3b, isTrue);
      expect(EpCounts.fromJson(const {'all': 3}).dot3b, isFalse);
    });

    test('lọc Chờ admin kiểm tra', () {
      const rows = [
        EpRow(id: '1', title: 'a', mark: EpMark.todo),
        EpRow(id: '2', title: 'b', mark: EpMark.ready),
        EpRow(id: '3', title: 'c', mark: EpMark.error),
        EpRow(id: '4', title: 'd', mark: EpMark.error, flagConfirmedAt: ''),
      ];
      expect(filterEpRows(rows, EpFilter.check, '').map((r) => r.id), [
        '2',
        '3',
      ]);
    });
  });
}
