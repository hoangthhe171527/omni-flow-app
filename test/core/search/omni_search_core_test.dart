import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/search/search.dart';
import 'package:omni_app/core/storage/preferences_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Thanh tìm chung (01/12/2026): gấp không dấu, tô phần khớp, Tìm gần đây.
void main() {
  group('omniFold', () {
    test('bỏ dấu, đ → d, chữ thường', () {
      expect(omniFold('Đức Hà'), 'duc ha');
      expect(omniFold('NGUYỄN Thị Ánh'), 'nguyen thi anh');
      expect(omniFold('Phạm Quỳnh Ưng'), 'pham quynh ung');
      expect(omniFold('ĐÀN PIANO 0909'), 'dan piano 0909');
    });

    test('dấu rời (gõ tổ hợp) cũng bị bỏ', () {
      expect(omniFold('Hà'), 'ha');
    });

    test('giữ độ dài một-một với chữ dựng sẵn', () {
      const s = 'Trần Hưng Đạo';
      expect(omniFold(s).length, s.length);
    });

    test('câu tìm gọn khoảng trắng', () {
      expect(omniFoldQuery('  Thu   HÀ '), 'thu ha');
    });
  });

  group('omniMatches', () {
    test('không dấu, không hoa thường', () {
      expect(omniMatches('Thu Hà', 'ha'), isTrue);
      expect(omniMatches('Đức', 'duc'), isTrue);
      expect(omniMatches('Đức', 'ĐỨC'), isTrue);
      expect(omniMatches('Lan', 'hà'), isFalse);
    });

    test('đầu từ: "ha" khớp Hà / Thu Hà, không khớp Thanh', () {
      expect(omniMatches('Hà', 'ha', wordStart: true), isTrue);
      expect(omniMatches('Thu Hà', 'ha', wordStart: true), isTrue);
      expect(omniMatches('Thanh', 'ha', wordStart: true), isFalse);
      expect(omniMatches('Thanh Hải', 'ha', wordStart: true), isTrue);
    });

    test('câu rỗng khớp mọi thứ; chữ null không khớp câu có chữ', () {
      expect(omniMatches(null, ''), isTrue);
      expect(omniMatches(null, 'a'), isFalse);
      expect(omniMatchesAny(['DH-0012', null, 'Yamaha'], 'yama'), isTrue);
    });

    test('khoảng khớp trỏ đúng ký tự gốc', () {
      expect(omniMatchRange('Thu Hà', 'ha'), (start: 4, end: 6));
      expect(omniMatchRange('Thanh Hà', 'ha', wordStart: true), (
        start: 6,
        end: 8,
      ));
      expect(omniMatchRange('Hà Nội', 'ha'), (start: 0, end: 3));
      expect(omniMatchRange('Lan', 'ha'), isNull);
    });
  });

  group('OmniHighlight', () {
    testWidgets('phần khớp in đậm 700', (t) async {
      await t.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: OmniHighlight('Thu Hà', query: 'ha', wordStart: true),
        ),
      );
      final rich = t.widget<RichText>(find.byType(RichText));
      final bold = <String>[];
      rich.text.visitChildren((span) {
        if (span is TextSpan &&
            span.text != null &&
            span.style?.fontWeight == FontWeight.w700) {
          bold.add(span.text!);
        }
        return true;
      });
      expect(bold, ['Hà']);
      expect(rich.text.toPlainText(), 'Thu Hà');
    });

    testWidgets('không khớp: chữ thường, không đoạn đậm', (t) async {
      await t.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: OmniHighlight('Lan', query: 'ha'),
        ),
      );
      final rich = t.widget<RichText>(find.byType(RichText));
      var bold = 0;
      rich.text.visitChildren((span) {
        if (span.style?.fontWeight == FontWeight.w700) bold++;
        return true;
      });
      expect(bold, 0);
      expect(rich.text.toPlainText(), 'Lan');
    });
  });

  group('RecentSearchStore', () {
    RecentSearchEntry e(String id) => RecentSearchEntry(id: id, title: 'T$id');

    test('mới nhất trước, trùng id thì dời lên, tối đa 8', () async {
      final store = RecentSearchStore.memory();
      for (var i = 0; i < 10; i++) {
        await store.add('chat', e('$i'));
      }
      expect(store.list('chat'), hasLength(8));
      expect(store.list('chat').first.id, '9');
      await store.add('chat', e('5'));
      expect(store.list('chat').map((x) => x.id).take(2), ['5', '9']);
      expect(store.list('chat'), hasLength(8));
    });

    test('mỗi màn một danh sách; xoá một / xoá hết', () async {
      final store = RecentSearchStore.memory();
      await store.add('chat', e('a'));
      await store.add('chat', e('b'));
      await store.add('orders', e('x'));
      await store.remove('chat', 'a');
      expect(store.list('chat').map((x) => x.id), ['b']);
      await store.clear('chat');
      expect(store.list('chat'), isEmpty);
      expect(store.list('orders').map((x) => x.id), ['x']);
    });

    test(
      'lưu theo máy với khoá công ty.người.màn; người khác không thấy',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = PreferencesStore(await SharedPreferences.getInstance());
        final mine = RecentSearchStore(prefs: prefs, scope: 't1.u1');
        await mine.add('chat', e('a'));
        expect(prefs.getString('search.recent.t1.u1.chat'), contains('"a"'));

        expect(
          RecentSearchStore(prefs: prefs, scope: 't1.u1').list('chat').single,
          e('a'),
        );
        expect(
          RecentSearchStore(prefs: prefs, scope: 't1.u2').list('chat'),
          isEmpty,
        );

        // Đăng xuất gỡ theo tiền tố `search.recent.`.
        await prefs.removeByPrefixes(const ['search.recent.']);
        expect(
          RecentSearchStore(prefs: prefs, scope: 't1.u1').list('chat'),
          isEmpty,
        );
      },
    );
  });
}
