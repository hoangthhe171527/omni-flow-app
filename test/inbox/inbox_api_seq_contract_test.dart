import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/inbox/data/inbox_api.dart';

import '../support/fake_http_adapter.dart';

/// Hợp đồng `GET /inbox/conversations/{id}/messages` chế độ `after_seq` và
/// `around` (omni-flow-api #185). Mỗi khoá một khẳng định — kiểu lỗi
/// client↔server im lặng của dự án.
void main() {
  (InboxApi, FakeAdapter) api(String body, {int status = 200}) {
    final adapter = FakeAdapter(status, body);
    return (InboxApi(ApiClient(Dio()..httpClientAdapter = adapter)), adapter);
  }

  Map<String, dynamic> msg(String id, int seq) => {
    'id': id,
    'conversation_id': 'c1',
    'from': 'customer',
    'text': id,
    'seq': seq,
    'read_at': null,
    'agent_id': null,
    'client_message_id': null,
    'sent_at': '2026-12-02T03:0$seq:00Z',
  };

  test(
    'after_seq: gửi đúng một chế độ, đọc has_more + next_after_seq',
    () async {
      final (inbox, adapter) = api(
        jsonEncode({
          'success': true,
          'data': [msg('m6', 6), msg('m8', 8)],
          'pagination': {'per_page': 30, 'has_more': true, 'next_after_seq': 8},
        }),
      );
      final page = await inbox.messagesAfterSeq('c1', 5);
      final q = adapter.requests.single.queryParameters;
      expect(q['after_seq'], 5);
      expect(q.containsKey('before'), isFalse);
      expect(q.containsKey('around'), isFalse);
      expect(page.messages.map((m) => m.seq), [
        6,
        8,
      ], reason: 'tăng dần, hở số');
      expect(page.hasMore, isTrue);
      expect(page.nextAfterSeq, 8);
    },
  );

  test('around: trang quanh tin, mới nhất trước + con trỏ hai phía', () async {
    final (inbox, adapter) = api(
      jsonEncode({
        'success': true,
        'data': [msg('m3', 3), msg('m2', 2), msg('m1', 1)],
        'pagination': {
          'per_page': 30,
          'anchor_id': 'm2',
          'has_more': true,
          'next_before': 'cur-1',
          'has_newer': true,
          'next_after_seq': 3,
        },
      }),
    );
    final page = await inbox.messagesAround('c1', 'm2');
    final q = adapter.requests.single.queryParameters;
    expect(q['around'], 'm2');
    expect(q.containsKey('after_seq'), isFalse);
    expect(page.anchorId, 'm2');
    expect(page.messages.first.id, 'm3');
    expect(page.hasMore, isTrue);
    expect(page.nextBefore, 'cur-1');
    expect(page.hasNewer, isTrue);
    expect(page.nextAfterSeq, 3);
  });

  test('around 404 (tin không thuộc hội thoại) → NotFoundException', () async {
    final (inbox, _) = api(
      jsonEncode({'success': false, 'message': 'Message not found.'}),
      status: 404,
    );
    await expectLater(
      inbox.messagesAround('c1', 'khac'),
      throwsA(isA<NotFoundException>()),
    );
  });
}
