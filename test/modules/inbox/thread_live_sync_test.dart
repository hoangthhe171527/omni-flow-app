import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/config/app_config.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/core/network/api_envelope.dart';
import 'package:omni_app/modules/inbox/application/thread_controller.dart';
import 'package:omni_app/modules/inbox/data/inbox_api.dart';
import 'package:omni_app/modules/inbox/domain/message.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

/// Hộp thư mượt — Đợt 2 (API #185): sự kiện mang cả tin, seq, `after_seq`,
/// `around`, `read_at`. Giờ trong bài dựng theo giờ VN cố định (UTC+7), không
/// phụ thuộc múi giờ máy chạy.
void main() {
  late _FakeApi api;
  late ProviderContainer container;

  setUp(() {
    api = _FakeApi();
    container = ProviderContainer(
      overrides: [
        inboxApiProvider.overrideWithValue(api),
        sessionProvider.overrideWithValue(
          const Session(
            status: SessionStatus.authenticated,
            user: SessionUser(id: 'u1', fullName: 'Kiệt', email: 'k@x.vn'),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    // Phiên sống sẵn như trong app (bộ điều khiển không tự dựng phiên).
    container.read(sessionProvider);
  });

  ThreadController ctl() => container.read(threadProvider('c1').notifier);
  ThreadState st() => container.read(threadProvider('c1')).requireValue;
  Future<void> load() async {
    container.listen(threadProvider('c1'), (_, _) {});
    await container.read(threadProvider('c1').future);
  }

  group('chèn thẳng từ sự kiện (a)', () {
    test('message.created mang message → vào luồng, 0 request', () async {
      api.newest = [_msg('m1', seq: 1, minute: 0)];
      await load();
      final before = api.calls.length;

      final handled = ctl().applyEvent('message.created', {
        'message': _json('m2', seq: 2, minute: 1, from: 'customer'),
      });

      expect(handled, isTrue);
      expect(st().messages.map((m) => m.id), ['m1', 'm2']);
      expect(api.calls.length, before, reason: 'không tải lại trang tin');
    });

    test(
      'thiếu message (tin > 8 KB) → false: người gọi tải lại như cũ',
      () async {
        api.newest = [_msg('m1', seq: 1, minute: 0)];
        await load();
        expect(
          ctl().applyEvent('message.created', {'message_id': 'm2'}),
          isFalse,
        );
        expect(st().messages, hasLength(1));
      },
    );

    test('tin của hội thoại khác → false, không chèn', () async {
      api.newest = [_msg('m1', seq: 1, minute: 0)];
      await load();
      final json = _json('x9', seq: 2, minute: 1)..['conversation_id'] = 'c2';
      expect(ctl().applyEvent('message.created', {'message': json}), isFalse);
      expect(st().messages, hasLength(1));
    });

    test('sự kiện cập nhật cho tin CHƯA tải: bỏ qua, không chèn', () async {
      api.newest = [_msg('m5', seq: 5, minute: 5)];
      await load();
      final handled = ctl().applyEvent('message.updated', {
        'message': _json('m1', seq: 1, minute: 0),
      });
      expect(handled, isTrue);
      expect(st().messages.map((m) => m.id), ['m5']);
    });

    test('trạng thái không lùi: Đã xem giữ khi bản "sent" về muộn', () async {
      api.newest = [
        _msg('m1', seq: 1, minute: 0, status: 'read', readAt: _vn(10, 42)),
      ];
      await load();
      ctl().applyEvent('message.status', {
        'message': _json('m1', seq: 1, minute: 0, status: 'sent'),
      });
      final m = st().messages.single;
      expect(m.status, DeliveryStatus.read);
      expect(m.readAt, _vn(10, 42), reason: 'read_at đã biết không bị xoá');
    });

    test('trạng thái tiến: sent → delivered vá tại chỗ', () async {
      api.newest = [_msg('m1', seq: 1, minute: 0, status: 'sent')];
      await load();
      ctl().applyEvent('message.status', {
        'message': _json('m1', seq: 1, minute: 0, status: 'delivered'),
      });
      expect(st().messages.single.status, DeliveryStatus.delivered);
    });
  });

  group('khớp bản lạc quan bằng client_message_id (b)', () {
    test('realtime về TRƯỚC phản hồi POST: một tin, một bong bóng', () async {
      api.newest = [_msg('m1', seq: 1, minute: 0)];
      await load();
      api.sendGate = _Gate();
      final sending = ctl().send('Dạ em gửi ạ');
      final draft = st().pending.single;
      expect(draft.status, DeliveryStatus.queued);

      ctl().applyEvent('message.created', {
        'message': _json(
          'srv-2',
          seq: 2,
          minute: 2,
          clientId: draft.clientId,
          agentId: 'u1',
        ),
      });
      expect(st().pending, isEmpty, reason: 'mục hàng chờ đã có bản server');
      expect(st().visible.map((m) => m.id), ['m1', 'srv-2']);

      // POST trả về sau: vẫn đúng một bong bóng, trạng thái không lùi.
      api.sendGate!.open(
        _msg(
          'srv-2',
          seq: 2,
          minute: 2,
          status: 'queued',
          clientId: draft.clientId,
        ),
      );
      await sending;
      expect(st().visible.map((m) => m.id), ['m1', 'srv-2']);
      expect(
        st().messages.last.isMineFor('u1'),
        isTrue,
        reason: 'bản server của tin máy này gửi là của tôi (dù thiếu agent_id)',
      );
    });

    test(
      'trùng client_message_id hai lần (created rồi sent): không nhân đôi',
      () async {
        api.newest = [_msg('m1', seq: 1, minute: 0)];
        await load();
        for (final event in ['message.created', 'message.sent']) {
          ctl().applyEvent(event, {
            'message': _json('srv-2', seq: 2, minute: 2, clientId: 'k-1'),
          });
        }
        expect(st().visible.map((m) => m.id), ['m1', 'srv-2']);
      },
    );

    test(
      'gửi lỗi: bong bóng "failed" + lý do, Gửi lại cùng client_message_id',
      () async {
        api.newest = const [];
        await load();
        api.sendError = const NetworkException('Mất mạng');
        await ctl().send('Chào chị');
        final failed = st().pending.single;
        expect(failed.status, DeliveryStatus.failed);
        expect(failed.error, 'Mất mạng');

        api.sendError = null;
        await ctl().retry(failed);
        expect(api.sentClientIds, hasLength(2));
        expect(
          api.sentClientIds.toSet(),
          hasLength(1),
          reason: 'bong bóng chưa có id server: Gửi lại dùng lại khoá cũ',
        );
      },
    );
  });

  group('tin của mình theo agent_id (c)', () {
    test('agent_id == tôi → của tôi; không agent_id → không phải', () {
      final mine = Message.fromJson(_json('a', agentId: 'u1'));
      final other = Message.fromJson(_json('b', agentId: 'u2'));
      final none = Message.fromJson(_json('c'));
      expect(mine.isMineFor('u1'), isTrue);
      expect(other.isMineFor('u1'), isFalse);
      expect(none.isMineFor('u1'), isFalse);
      expect(none.isMineFor(null), isFalse);
      expect(Message.optimistic(text: 'x').isMineFor(null), isTrue);
    });

    test('đọc seq / read_at / agent_id; seq dạng chuỗi vẫn hiểu', () {
      final m = Message.fromJson(
        _json('a', seq: 7, agentId: 'u1')..['read_at'] = '2026-12-02T03:42:00Z',
      );
      expect(m.seq, 7);
      expect(m.readAt, DateTime.utc(2026, 12, 2, 3, 42));
      expect(m.agentId, 'u1');
      expect(Message.fromJson(_json('b')..['seq'] = '12').seq, 12);
      expect(Message.fromJson(_json('c')..['seq'] = null).seq, isNull);
    });
  });

  group('bù khoảng hụt after_seq (d)', () {
    test('seq nhảy xa → after_seq từ seq cũ, lặp theo has_more', () async {
      api.newest = [_msg('m1', seq: 1, minute: 0)];
      await load();
      api.afterSeqPages = {
        1: SeqPage(
          messages: [
            _msg('m2', seq: 2, minute: 1),
            _msg('m3', seq: 3, minute: 2),
          ],
          hasMore: true,
          nextAfterSeq: 3,
        ),
        3: SeqPage(
          messages: [_msg('m4', seq: 4, minute: 3)],
          hasMore: false,
          nextAfterSeq: 4,
        ),
      };

      ctl().applyEvent('message.created', {
        'message': _json('m5', seq: 5, minute: 4, from: 'customer'),
      });
      await _drain();

      expect(api.afterSeqCalls, [1, 3]);
      expect(st().messages.map((m) => m.id), ['m1', 'm2', 'm3', 'm4', 'm5']);
    });

    test(
      'hở số (seq 1 → 3, không có tin 2): không lỗi, không thêm gì',
      () async {
        api.newest = [_msg('m1', seq: 1, minute: 0)];
        await load();
        api.afterSeqPages = {1: const SeqPage(messages: [], hasMore: false)};
        ctl().applyEvent('message.created', {
          'message': _json('m3', seq: 3, minute: 2),
        });
        await _drain();
        expect(api.afterSeqCalls, [1]);
        expect(st().messages.map((m) => m.id), ['m1', 'm3']);
      },
    );

    test('seq liền (n+1): không gọi bù', () async {
      api.newest = [_msg('m1', seq: 1, minute: 0)];
      await load();
      ctl().applyEvent('message.created', {
        'message': _json('m2', seq: 2, minute: 1),
      });
      await _drain();
      expect(api.afterSeqCalls, isEmpty);
    });

    test('nối lại: bù từ seq lớn nhất, dừng ở trần số trang', () async {
      api.newest = [_msg('m1', seq: 1, minute: 0)];
      await load();
      api.endlessAfterSeq = true;
      await ctl().fillGap();
      expect(api.afterSeqCalls, hasLength(ThreadController.gapFillMaxPages));
      expect(api.afterSeqCalls.first, 1);
    });

    test(
      'con trỏ không tiến (next ≤ cursor): dừng, không lặp vô hạn',
      () async {
        api.newest = [_msg('m1', seq: 4, minute: 0)];
        await load();
        api.afterSeqPages = {
          4: const SeqPage(messages: [], hasMore: true, nextAfterSeq: 4),
        };
        await ctl().fillGap();
        expect(api.afterSeqCalls, [4]);
      },
    );

    test('luồng chưa có seq (API cũ) → tải trang mới nhất như cũ', () async {
      api.newest = [_msg('m1', minute: 0)];
      await load();
      final newestCalls = api.newestCalls;
      await ctl().fillGap();
      expect(api.afterSeqCalls, isEmpty);
      expect(api.newestCalls, newestCalls + 1);
    });

    test('bù lỗi mạng: giữ tin đang có', () async {
      api.newest = [_msg('m1', seq: 1, minute: 0)];
      await load();
      api.afterSeqError = const NetworkException('rớt');
      await expectLater(ctl().fillGap(), throwsA(isA<NetworkException>()));
      expect(st().messages.map((m) => m.id), ['m1']);
    });
  });

  group('tìm trong hội thoại: around (e)', () {
    test(
      'tin chưa có → trang quanh nó thay cửa sổ, tải mới hơn bằng after_seq',
      () async {
        api.newest = [_msg('m90', seq: 90, minute: 50)];
        await load();
        api.around = (id) => AroundPage(
          messages: [
            _msg('m12', seq: 12, minute: 12),
            _msg('m11', seq: 11, minute: 11),
            _msg('m10', seq: 10, minute: 10),
          ],
          anchorId: id,
          hasMore: true,
          nextBefore: 'b10',
          hasNewer: true,
          nextAfterSeq: 12,
        );

        expect(await ctl().jumpTo('m11'), isTrue);
        expect(st().messages.map((m) => m.id), ['m10', 'm11', 'm12']);
        expect(st().hasNewer, isTrue);

        // Tin realtime lúc đang ở cửa sổ giữa: không chèn (sẽ hở).
        ctl().applyEvent('message.created', {
          'message': _json('m91', seq: 91, minute: 51),
        });
        expect(st().messages.map((m) => m.id), ['m10', 'm11', 'm12']);

        api.afterSeqPages = {
          12: SeqPage(
            messages: [_msg('m13', seq: 13, minute: 13)],
            hasMore: false,
          ),
        };
        await ctl().loadNewer();
        expect(st().messages.map((m) => m.id), ['m10', 'm11', 'm12', 'm13']);
        expect(st().hasNewer, isFalse);
      },
    );

    test('tin đã có trên màn → true, không request', () async {
      api.newest = [_msg('m1', seq: 1, minute: 0)];
      await load();
      expect(await ctl().jumpTo('m1'), isTrue);
      expect(api.aroundCalls, isEmpty);
    });

    test(
      'around 404 (tin không thuộc hội thoại) → false, cửa sổ giữ nguyên',
      () async {
        api.newest = [_msg('m1', seq: 1, minute: 0)];
        await load();
        api.around = (_) => throw const NotFoundException('Không thấy');
        expect(await ctl().jumpTo('zz'), isFalse);
        expect(st().messages.map((m) => m.id), ['m1']);
        expect(st().hasNewer, isFalse);
      },
    );

    test('API cũ bỏ qua around (trả trang mới nhất) → false', () async {
      api.newest = [_msg('m1', seq: 1, minute: 0)];
      await load();
      api.around = (id) => AroundPage(
        messages: [_msg('m1', seq: 1, minute: 0)],
        anchorId: id,
        hasMore: false,
        hasNewer: false,
      );
      expect(await ctl().jumpTo('m-old'), isFalse);
    });

    test('rời cửa sổ tìm → dựng lại từ trang mới nhất', () async {
      api.newest = [_msg('m90', seq: 90, minute: 50)];
      await load();
      api.around = (id) => AroundPage(
        messages: [_msg('m11', seq: 11, minute: 11)],
        anchorId: id,
        hasMore: false,
        hasNewer: true,
        nextAfterSeq: 11,
      );
      await ctl().jumpTo('m11');
      await ctl().backToLatest();
      expect(st().messages.map((m) => m.id), ['m90']);
      expect(st().hasNewer, isFalse);
    });
  });

  group('Đã xem từ read_at (f)', () {
    test(
      'conversation.read có read_at → tin đi trước mốc thành Đã xem + giờ',
      () async {
        api.newest = [
          _msg('m1', seq: 1, minute: 0, status: 'sent'),
          _msg('m2', seq: 2, minute: 30, status: 'delivered'),
          _msg('c3', seq: 3, minute: 31, from: 'customer'),
        ];
        await load();
        // Mốc 10:20 giờ VN: m1 (10:00) đã xem, m2 (10:30) chưa.
        expect(ctl().applyRead({'read_at': '2026-12-02T03:20:00Z'}), isTrue);
        final byId = {for (final m in st().messages) m.id: m};
        expect(byId['m1']!.status, DeliveryStatus.read);
        expect(byId['m1']!.readAt, DateTime.utc(2026, 12, 2, 3, 20));
        expect(byId['m2']!.status, DeliveryStatus.delivered);
        expect(byId['c3']!.status, isNot(DeliveryStatus.read));
      },
    );

    test('không có read_at → false (đường cũ: tải lại)', () async {
      api.newest = [_msg('m1', seq: 1, minute: 0)];
      await load();
      expect(ctl().applyRead({'conversation_id': 'c1'}), isFalse);
    });
  });

  group('API #185: hợp đồng after_seq / around', () {
    test('refresh không kéo lùi trạng thái realtime đã vá', () async {
      api.newest = [_msg('m1', seq: 1, minute: 0, status: 'sent')];
      await load();
      ctl().applyEvent('message.status', {
        'message': _json('m1', seq: 1, minute: 0, status: 'read'),
      });
      await ctl().refresh();
      expect(st().messages.single.status, DeliveryStatus.read);
    });
  });
}

Future<void> _drain() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// 10:mm giờ VN ngày 02/12/2026 (= 03:mm UTC).
DateTime _vn(int hour, int minute) =>
    DateTime.utc(2026, 12, 2, hour - 7, minute);

Map<String, dynamic> _json(
  String id, {
  int? seq,
  int minute = 0,
  String from = 'agent',
  String status = 'sent',
  String? clientId,
  String? agentId,
}) => {
  'id': id,
  'conversation_id': 'c1',
  'from': from,
  'direction': from == 'customer' ? 'in' : 'out',
  'text': 'tin $id',
  'status': status,
  'sent_at': _vn(10, 0).add(Duration(minutes: minute)).toIso8601String(),
  'seq': ?seq,
  'client_message_id': ?clientId,
  'agent_id': ?agentId,
};

Message _msg(
  String id, {
  int? seq,
  int minute = 0,
  String from = 'agent',
  String status = 'sent',
  String? clientId,
  DateTime? readAt,
}) => Message.fromJson({
  ..._json(
    id,
    seq: seq,
    minute: minute,
    from: from,
    status: status,
    clientId: clientId,
  ),
  if (readAt != null) 'read_at': readAt.toIso8601String(),
});

class _Gate {
  final _done = Completer<Message>();

  Future<Message> wait() => _done.future;

  void open(Message m) => _done.complete(m);
}

class _FakeApi extends InboxApi {
  _FakeApi() : super(ApiClient(Dio()));

  List<Message> newest = const [];
  int newestCalls = 0;
  final calls = <String>[];

  Map<int, SeqPage> afterSeqPages = {};
  bool endlessAfterSeq = false;
  AppException? afterSeqError;
  final afterSeqCalls = <int>[];

  AroundPage Function(String id)? around;
  final aroundCalls = <String>[];

  _Gate? sendGate;
  AppException? sendError;
  final sentClientIds = <String?>[];

  @override
  Future<MessagePage> messages(
    String id, {
    String? before,
    int perPage = AppConfig.messagePageSize,
  }) async {
    calls.add('messages');
    newestCalls++;
    // Server trả mới nhất trước.
    return MessagePage(
      messages: newest.reversed.toList(),
      cursor: const CursorPage.empty(),
    );
  }

  @override
  Future<SeqPage> messagesAfterSeq(
    String id,
    int afterSeq, {
    int perPage = AppConfig.messagePageSize,
  }) async {
    calls.add('after_seq');
    afterSeqCalls.add(afterSeq);
    final error = afterSeqError;
    if (error != null) throw error;
    if (endlessAfterSeq) {
      return SeqPage(
        messages: const [],
        hasMore: true,
        nextAfterSeq: afterSeq + 1,
      );
    }
    return afterSeqPages[afterSeq] ??
        const SeqPage(messages: [], hasMore: false);
  }

  @override
  Future<AroundPage> messagesAround(
    String id,
    String messageId, {
    int perPage = AppConfig.messagePageSize,
  }) async {
    calls.add('around');
    aroundCalls.add(messageId);
    return around!(messageId);
  }

  @override
  Future<Message> send(
    String id, {
    String? text,
    List<MessageAttachment> attachments = const [],
    String? replyToMessageId,
    String? clientMessageId,
  }) async {
    calls.add('send');
    sentClientIds.add(clientMessageId);
    final error = sendError;
    if (error != null) throw error;
    final gate = sendGate;
    if (gate != null) return gate.wait();
    return Message.fromJson(
      _json('srv-x', clientId: clientMessageId, minute: 59),
    );
  }
}
