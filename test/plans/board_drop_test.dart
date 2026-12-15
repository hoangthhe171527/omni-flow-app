import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/plans/domain/board_drop.dart';
import 'package:omni_app/modules/plans/domain/plan.dart';
import 'package:omni_app/modules/tasks/domain/task.dart';

Task t(String id, double order, {bool pinned = false, String? section}) =>
    Task.fromJson({
      'id': id,
      'order': order,
      'pinned': pinned,
      'section_id': ?section,
    });

void main() {
  group('boardDropOrder', () {
    test('giữa hai hàng xóm → trung bình', () {
      expect(boardDropOrder([t('a', 1), t('b', 3)], t('m', 9), 1), 2);
    });

    test('đầu cột → sau − 1; cuối cột → trước + 1', () {
      final column = [t('a', 1), t('b', 3)];
      expect(boardDropOrder(column, t('m', 9), 0), 0);
      expect(boardDropOrder(column, t('m', 9), 2), 4);
    });

    test('cột rỗng → null (chỉ gửi section_id)', () {
      expect(boardDropOrder(const [], t('m', 9), 0), isNull);
    });

    test('thẻ thường thả ngay dưới khối ghim → bỏ hàng xóm ghim, dùng thẻ '
        'thường đầu − 1', () {
      expect(
        boardDropOrder([t('p', 0, pinned: true), t('a', 5)], t('m', 9), 1),
        4,
      );
    });

    test('hàng xóm chưa có order trên server (việc tạo từ app) → null', () {
      // Mongo xếp việc thiếu khoá `order` TRƯỚC mọi số; coi nó là 0 rồi gửi
      // 0 / −1 là thẻ nhảy chỗ sau khi tải lại.
      final bare = Task.fromJson(const {'id': 'x'});
      expect(boardDropOrder([t('a', 1), bare], t('m', 9), 1), isNull);
      expect(boardDropOrder([bare, t('a', 1)], t('m', 9), 1), isNull);
      expect(boardDropOrder([bare], t('m', 9), 0), isNull);
      expect(boardDropOrder([bare], t('m', 9), 1), isNull);
      // Hàng xóm có order vẫn tính như cũ.
      expect(boardDropOrder([t('a', 1), bare], t('m', 9), 0), 0);
    });

    test('chỉ có hàng xóm khác nhóm ghim → null', () {
      expect(boardDropOrder([t('p', 0, pinned: true)], t('m', 9), 1), isNull);
      expect(boardDropOrder([t('a', 5)], t('m', 9, pinned: true), 0), isNull);
    });
  });

  test('clampToPinZone: thẻ ghim không xuống dưới khối ghim, thẻ thường '
      'không lên trên nó', () {
    final column = [
      t('p1', 1, pinned: true),
      t('p2', 2, pinned: true),
      t('a', 3),
      t('b', 4),
    ];
    expect(clampToPinZone(column, true, 4), 2);
    expect(clampToPinZone(column, true, 1), 1);
    expect(clampToPinZone(column, false, 0), 2);
    expect(clampToPinZone(column, false, 3), 3);
    // Sau khi kẹp, luôn có hàng xóm cùng vùng → có order.
    expect(
      boardDropOrder(
        column,
        t('p0', 0, pinned: true),
        clampToPinZone(column, true, 4),
      ),
      3,
    );
  });

  group('Plan.isTaskViewer', () {
    final plan = Plan.fromJson(const {
      'id': 'p',
      'name': 'P',
      'owner_id': 'u-owner',
      'member_ids': ['u-member', 'u-view'],
      'member_roles': {'u-view': 'viewer', 'u-member': 'member'},
    });

    test('chỉ vai viewer ghi rõ', () {
      expect(plan.isTaskViewer('u-view'), isTrue);
      expect(plan.isTaskViewer('u-member'), isFalse);
    });

    test('người ngoài danh sách → false; chủ → false; null → false', () {
      expect(plan.isTaskViewer('u-stranger'), isFalse);
      expect(plan.isTaskViewer('u-owner'), isFalse);
      expect(plan.isTaskViewer(null), isFalse);
    });
  });
}
