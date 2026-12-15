import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/net/idempotency.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/demo/demo_app.dart';
import 'package:omni_app/demo/demo_backend.dart';
import 'package:omni_app/modules/plans/data/ep_refurb_api.dart';
import 'package:omni_app/modules/plans/domain/ep_refurb.dart';

/// VIEC-3 Đàn điện: phép tính thuần (lọc tách Lỗi / Không thấy, lọc cột,
/// chia lượt duyệt, nhóm đơn, cây khoá), Idempotency-Key của
/// `POST /tasks/ep/confirm`, và vòng ghi → đọc trên máy chủ demo.
void main() {
  group('domain', () {
    const rows = [
      EpRow(id: '1', title: 'a', maker: 'ROLAND', model: 'HP704'),
      EpRow(
        id: '2',
        title: 'b',
        maker: 'KAWAI',
        mark: EpMark.ready,
        photoCount: 0,
        lotCode: 'NK-1',
      ),
      EpRow(id: '3', title: 'c', maker: 'CASIO', mark: EpMark.error),
      EpRow(id: '4', title: 'd', maker: 'KORG', mark: EpMark.missing),
      EpRow(
        id: '5',
        title: 'e',
        maker: 'YAMAHA',
        mark: EpMark.ready,
        photoCount: 2,
        dueDate: '2026-12-01',
      ),
    ];

    test('Lỗi và Không thấy là hai bộ lọc, hai số đếm', () {
      List<String> ids(EpFilter f) =>
          filterEpRows(rows, f, '').map((r) => r.id).toList();
      expect(ids(EpFilter.error), ['3']);
      expect(ids(EpFilter.missing), ['4']);
      expect(ids(EpFilter.check), ['2', '3', '4', '5']);
      final c = EpCounts.fromJson(const {
        'all': 5,
        'issue': 2,
        'error': 1,
        'missing': 1,
        'check': 4,
      });
      expect(c.countOf(EpFilter.error, rows), 1);
      expect(c.countOf(EpFilter.missing, rows), 1);
      // API cũ chưa tách: đếm từ dòng đang mở.
      final old = EpCounts.fromJson(const {'all': 5, 'issue': 2});
      expect(old.error, isNull);
      expect(old.countOf(EpFilter.error, rows), 1);
      expect(old.countOf(EpFilter.missing, rows), 1);
      expect(EpFilter.values.map((f) => f.label), [
        'Tất cả',
        'Chờ admin kiểm tra',
        'Chờ làm',
        'Chờ duyệt',
        'Lỗi',
        'Không thấy',
        'Đã xong tháng này',
      ]);
    });

    test('mark gửi đúng giá trị API (error ≠ missing)', () {
      expect(EpMark.values.map((m) => m.name), [
        'todo',
        'ready',
        'error',
        'missing',
      ]);
      expect(EpMark.error.label, 'Lỗi');
      expect(EpMark.missing.label, 'Không thấy');
    });

    test('lọc cột: bỏ tích giá trị + sắp xếp ổn định', () {
      const v = EpColView();
      expect(v.active, isFalse);
      final hidden = v.withHide(EpCol.lot, {'—'});
      expect(hidden.apply(rows).map((r) => r.id), ['2']);
      expect(hidden.touches(EpCol.lot), isTrue);
      final desc = v.sorted(EpCol.unit, desc: true);
      expect(desc.apply(rows).map((r) => r.name).first, 'YAMAHA');
      // Hẹn giao sắp theo ngày thật; trống cuối.
      final due = v.sorted(EpCol.due);
      expect(due.apply(rows).first.id, '5');
      final vals = epColValues(rows, EpCol.status);
      expect(vals, contains(('Chờ duyệt', 2)));
      expect(vals, contains(('Lỗi', 1)));
      expect(vals, contains(('Không thấy', 1)));
    });

    test('chia lượt duyệt: cây Chờ duyệt thiếu ảnh không gửi', () {
      final s = splitApprovable(rows);
      expect(s.noPhoto, 1);
      expect(s.ids, ['1', '3', '4', '5']);
      expect(rows.where(canApproveNow).map((r) => r.id), ['5']);
      expect(positionBetween(null, 2000), 1000);
      expect(positionBetween(1000, 2000), 1500);
    });

    test('nhóm "Ưu tiên cả đơn": đơn, không có thì khách', () {
      const a = EpRow(
        id: 'a',
        title: 'a',
        order: EpOrderRef(id: 'o1', ready: 0, total: 2),
      );
      const b = EpRow(id: 'b', title: 'b', customerId: 'c1');
      const c = EpRow(id: 'c', title: 'c');
      expect(epGroupKey(a), 'o:o1');
      expect(epGroupKey(b), 'c:c1');
      expect(epGroupKey(c), isNull);
    });

    test('cây cho Tạo việc: khoá + gom theo đơn', () {
      final list = [
        EpCandidate.fromJson(const {
          'id': 'u1',
          'maker': 'ROLAND',
          'model': 'HP704',
          'order': {'id': 'o1', 'code': 'DH-1', 'customer_name': 'Hà'},
          'ep_request': 'k2',
          'open_task_id': 't1',
        }),
        EpCandidate.fromJson(const {
          'id': 'u2',
          'maker': 'KAWAI',
          'model': 'CA48A',
          'order': {'id': 'o1', 'code': 'DH-1', 'deliver_on': '2026-12-08'},
        }),
        EpCandidate.fromJson(const {
          'id': 'u3',
          'maker': 'CASIO',
          'model': 'AP',
          'done_task_id': 't9',
        }),
      ];
      expect(list[0].locked, isTrue);
      expect(list[0].lockText, 'đã có việc');
      expect(list[0].request, EpRequest.k2);
      expect(list[1].deliverOn, '2026-12-08');
      expect(list[2].lockText, 'đã duyệt, mở lại ở tab Đã duyệt');
      final g = epGroupByOrder(list);
      expect(g, hasLength(1));
      expect(g.single.units.map((u) => u.id), ['u1', 'u2']);
      expect(g.single.customer, 'Hà');
    });

    test('lịch sử: câu theo web, bỏ dòng không phải ep_*', () {
      expect(
        EpHistoryEntry.fromJson(const {
          'type': 'ep_mark',
          'user_name': 'Tuấn',
          'to': 'error',
        })!.text,
        'Tuấn đánh dấu Lỗi',
      );
      expect(
        EpHistoryEntry.fromJson(const {
          'type': 'ep_mark',
          'to': 'missing',
        })!.text,
        'Ai đó đánh dấu Không thấy',
      );
      expect(EpHistoryEntry.fromJson(const {'type': 'status'}), isNull);
    });
  });

  group('API', () {
    test(
      'confirm gửi Idempotency-Key; hết giờ bấm lại dùng lại khoá',
      () async {
        final rec = _Recorder(timeouts: 1);
        final api = EpRefurbApi(
          ApiClient(
            Dio(BaseOptions(baseUrl: 'http://x'))..httpClientAdapter = rec,
          ),
          IdempotencyKeys(),
        );
        await expectLater(api.confirm(['t1']), throwsA(isA<AppException>()));
        final res = await api.confirm(['t1']);
        expect(res.confirmed, 1);
        expect(rec.keys, hasLength(2));
        expect(rec.keys.first, isNotNull);
        expect(rec.keys.first, rec.keys.last);
        // Lượt mới sau khi có trả lời: khoá mới.
        await api.confirm(['t1']);
        expect(rec.keys.last, isNot(rec.keys.first));
      },
    );
  });

  group('demo', () {
    late EpRefurbApi api;

    setUp(() {
      final dio = Dio(BaseOptions(baseUrl: 'http://demo.local'))
        ..httpClientAdapter = DemoApiAdapter(
          buildDemoRoutes(),
          latency: Duration.zero,
        );
      api = EpRefurbApi(ApiClient(dio), IdempotencyKeys());
    });

    test(
      'đọc: số Lỗi / Không thấy riêng, đủ dòng, mã kế hoạch, cây tạo việc',
      () async {
        final open = await api.list();
        expect(open.rows, isNotEmpty);
        expect(
          open.counts.error,
          open.rows.where((r) => r.mark == EpMark.error).length,
        );
        expect(open.counts.missing, 1);
        expect(open.counts.check, isNotNull);
        final done = await api.list(done: true);
        expect(done.rows.every((r) => r.done), isTrue);
        expect(open.projectId, isNotEmpty);
        final cands = await api.candidates('');
        expect(cands.any((c) => c.locked), isTrue);
        expect(cands.any((c) => !c.locked), isTrue);
      },
    );

    test('báo Lỗi kèm lý do: lý do giữ lại, cờ chưa xác nhận', () async {
      final row = (await api.list()).rows.firstWhere(
        (r) => r.mark == EpMark.todo,
      );
      await api.update(row.id, mark: EpMark.error, note: 'Phím Đô kẹt');
      final back = (await api.list()).rows.firstWhere((r) => r.id == row.id);
      expect(back.mark, EpMark.error);
      expect(back.note, 'Phím Đô kẹt');
      expect(back.awaitingCheck, isTrue);
      // Xác nhận cờ (không duyệt): Lỗi đã xác nhận.
      final res = await api.confirm([row.id]);
      expect(res.flagConfirmed, 1);
      final checked = (await api.list()).rows.firstWhere((r) => r.id == row.id);
      expect(checked.flagChecked, isTrue);
      expect(checked.done, isFalse);
      // Lịch sử ghi đúng tình trạng.
      final hist = await api.history(row.id);
      expect(hist.map((h) => h.text), contains(endsWith('đánh dấu Lỗi')));
    });

    test('mở lại cây đã giao: 422 kèm câu của API', () async {
      final delivered = (await api.list(
        done: true,
      )).rows.firstWhere((r) => r.delivered);
      await expectLater(
        api.reopen(delivered.id, ''),
        throwsA(
          isA<ValidationException>().having(
            (e) => e.message,
            'message',
            'Cây đã giao cho khách, không mở lại được.',
          ),
        ),
      );
    });

    test('tạo việc + hạn: cây mới hiện ở danh sách mở', () async {
      final cand = (await api.candidates('')).firstWhere((c) => !c.locked);
      final res = await api.fromUnits({cand.id: EpRequest.k2}, EpRequest.dung);
      expect(res.created, 1);
      await api.setDue(res.taskIds.single, '2026-12-20');
      final row = (await api.list()).rows.firstWhere(
        (r) => r.id == res.taskIds.single,
      );
      expect(row.request, EpRequest.k2);
      expect(row.dueDate, '2026-12-20');
      expect(
        (await api.candidates('')).firstWhere((c) => c.id == cand.id).locked,
        isTrue,
      );
      // Bỏ khỏi danh sách rồi hoàn tác.
      await api.remove(row.id);
      expect((await api.list()).rows.any((r) => r.id == row.id), isFalse);
      await api.restore(row.id);
      expect((await api.list()).rows.any((r) => r.id == row.id), isTrue);
    });
  });
}

/// Máy chủ giả ghi lại header; [timeouts] lượt đầu hết giờ.
class _Recorder implements HttpClientAdapter {
  _Recorder({this.timeouts = 0});

  int timeouts;
  final calls = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls.add(options);
    if (timeouts > 0) {
      timeouts--;
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.receiveTimeout,
      );
    }
    return ResponseBody.fromString(
      jsonEncode({
        'success': true,
        'data': <Object>[],
        'meta': {'confirmed': 1, 'flag_confirmed': 0, 'skipped': <Object>[]},
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}

  List<String?> get keys => [
    for (final c in calls) c.headers[idempotencyHeader] as String?,
  ];
}
