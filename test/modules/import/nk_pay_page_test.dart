import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/modules/import/application/nk_providers.dart';
import 'package:omni_app/modules/import/domain/nk_history.dart';

import 'nk_fakes.dart';

/// NK-1: Thanh toán lô (nk-pay · nk-pay-add · nk-pay-states), Sửa khoản
/// (nk-pay-line · nk-money-del), Lịch sử lô (nk-history).
void main() {
  Future<FakeNkApi> openPay(
    WidgetTester t, {
    NkPerms perms = fullNkPerms,
    String? lockedThrough = '2026-10',
  }) async {
    final api = await pumpNk(
      t,
      perms: perms,
      lockedThrough: lockedThrough,
      initialLocation: '/t/l64/pay',
    );
    expect(find.byKey(const ValueKey('nk-pay-hero')), findsOneWidget);
    return api;
  }

  group('Thanh toán lô', () {
    testWidgets('số chính, dòng mẫu + dòng FOB, nhãn Dự kiến, tổng chân', (
      t,
    ) async {
      await openPay(t);
      expect(find.text('Cần thanh toán'), findsOneWidget);
      expect(find.text('Khoản thanh toán'), findsOneWidget);
      // Bản Chính: còn nợ NCC → băng nói rõ tỉ lệ giá vốn chưa đúng.
      expect(
        find.text(
          'Còn 1.250.000 ¥ tiền hàng chưa trả, nên tỉ lệ giá vốn chưa đúng.',
        ),
        findsOneWidget,
      );
      expect(find.text('1.250.000 ¥'), findsWidgets);
      expect(find.text('Lần 2 · hạn 08/12'), findsOneWidget);
      expect(find.text('2.690.000 ¥'), findsOneWidget, reason: 'tổng ¥');
      expect(find.text('5.850.000đ'), findsOneWidget, reason: 'tổng ₫');
      expect(
        find.text('Trả 30/10 · 233.856.000đ · đã khoá sổ'),
        findsOneWidget,
      );
      // D4: ước ₫ theo tỉ giá lần trả gần nhất (233.856.000 / 1.440.000).
      expect(
        find.text(
          'Hạn 08/12 · ≈ 203.000.000đ theo tỉ giá lần trả gần nhất 162,40',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Trả 28/11 · Theo bảng kê phí của đại lý'),
        findsOneWidget,
      );
      expect(find.text('Dự kiến'), findsOneWidget);
      expect(find.text('Chưa trả'), findsNothing);
      // Bản Chính: Tổng chi phí lên số phụ đầu màn, chân không lặp.
      expect(find.text('Tổng chi phí'), findsOneWidget);
      expect(find.text('239.706.000đ'), findsOneWidget);
      expect(find.text('Đã trả 239.706.000đ · dự kiến 0đ'), findsOneWidget);
      expect(find.text('Hiện thêm 5'), findsNothing);
      // 8 dòng mẫu chưa nhập nằm trong nhóm của nó, nhãn "Chưa có".
      Finder inGroup(String g, Finder f) =>
          find.descendant(of: find.byKey(ValueKey(g)), matching: f);
      expect(
        inGroup('nk-pay-goods', find.text('Tiền hàng theo invoice')),
        findsOneWidget,
      );
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('nk-pay-total')),
        300,
      );
      expect(
        inGroup('nk-pay-fees', find.textContaining('Từ tờ khai')),
        findsNWidgets(2),
      );
      expect(find.text('Chưa có'), findsNWidgets(8));
      expect(find.textContaining('Thêm vì lô mua theo FOB'), findsNWidgets(2));
    });

    testWidgets('tháng đã khoá sổ: băng + hộp "Đã hiểu", không mở sửa', (
      t,
    ) async {
      final api = await openPay(t);
      expect(find.byKey(const ValueKey('nk-pay-locked')), findsOneWidget);
      await tapKey(t, 'nk-cost-k1');
      expect(find.text('Tháng 10/2026 đã khoá sổ.'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('nk-notice-ok')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('nk-cost-save')), findsNothing);
      expect(api.costEdits, isEmpty);
    });

    testWidgets('khoản bảng kê: không mở sửa, báo nơi sửa', (t) async {
      await openPay(t);
      await tapKey(t, 'nk-cost-k3');
      expect(find.byKey(const ValueKey('nk-cost-save')), findsNothing);
      expect(
        find.text(
          'Theo bảng kê phí của đại lý. Sửa, ghi trả hoặc xoá ở hồ sơ đại lý.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('Giá trên invoice (¥): PUT lưới giữ nguyên khoản', (t) async {
      final api = await openPay(t);
      await tapKey(t, 'nk-pay-invoice');
      await typeMoney(t, '3360000');
      final g = api.grids.single;
      expect(g.$1, 'l64');
      expect(g.$2, ['k1', 'k2', 'k3', 'k4']);
      expect(g.$3, isNull, reason: 'không đổi thứ tự dòng');
      expect((g.$4, g.$5), (true, 3360000));
      expect(find.text('3.360.000 ¥'), findsOneWidget);
    });

    testWidgets('Thêm › Thanh toán ngoài · lần 3 → màn Sửa khoản → POST', (
      t,
    ) async {
      final api = await openPay(t);
      await tapKey(t, 'nk-pay-add');
      expect(
        find.text('Tiền hàng thanh toán ngoài · lần 3 · ¥'),
        findsOneWidget,
      );
      expect(find.text('NCC giảm giá (¥) hoặc hoàn tiền (₫)'), findsOneWidget);
      await tapKey(t, 'nk-pay-add-out');
      expect(find.text('Thêm khoản'), findsOneWidget);
      expect(filled(t, 'nk-cost-save').onPressed, isNull);
      await tapKey(t, 'nk-cost-amount');
      await typeMoney(t, '500000');
      expect(find.text('Thêm khoản · 500.000 ¥'), findsOneWidget);
      await tapKey(t, 'nk-cost-save');
      expect(api.costAdds.single.$2, {
        'name': 'Tiền hàng thanh toán ngoài · lần 3',
        // Đa ngành Đợt 4: chỉ khoá chung.
        'fx': 500000,
        'vnd': 0,
        'status': 'planned',
        'cat': 'goods',
      });
      expect(find.byKey(const ValueKey('nk-pay-hero')), findsOneWidget);
    });

    testWidgets('chạm dòng mẫu chưa nhập → khoản mới điền sẵn tên', (t) async {
      await openPay(t);
      await tapKey(t, 'nk-blank-Tiền hàng theo invoice');
      expect(find.text('Thêm khoản'), findsOneWidget);
      expect(find.text('Tiền hàng theo invoice'), findsOneWidget);
      expect(find.text('Số tiền (¥) · chạm để sửa'), findsOneWidget);
    });

    testWidgets('thiếu quyền sửa khoản: không +, không mở; mở thẳng → báo', (
      t,
    ) async {
      const perms = NkPerms(read: true, write: true, money: true, cost: true);
      await openPay(t, perms: perms);
      expect(find.byKey(const ValueKey('nk-pay-add')), findsNothing);
      await t.tap(
        find.byKey(const ValueKey('nk-cost-k2')),
        warnIfMissed: false,
      );
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('nk-cost-save')), findsNothing);
    });

    testWidgets('mở thẳng Sửa khoản khi thiếu quyền: báo + nút về lô', (
      t,
    ) async {
      await pumpNk(
        t,
        perms: const NkPerms(read: true, write: true, cost: true),
        initialLocation: '/t/l64/pay/cost/k2',
      );
      expect(
        find.text('Bạn chưa có quyền sửa khoản chi của lô'),
        findsOneWidget,
      );
      expect(find.text('Về lô EP 64'), findsOneWidget);
    });
  });

  group('Sửa khoản', () {
    testWidgets('Dự kiến → Đã trả: chỉ gửi trường đổi; nút nêu số tiền', (
      t,
    ) async {
      final api = await openPay(t);
      await tapKey(t, 'nk-cost-k2');
      expect(find.text('Sửa khoản thanh toán'), findsOneWidget);
      expect(
        find.textContaining('≈ 203.000.000đ theo tỉ giá lần trả gần nhất'),
        findsOneWidget,
      );
      expect(filled(t, 'nk-cost-save').onPressed, isNull, reason: 'chưa đổi');
      await tapSegment(t, 'nk-cost-status', 'Đã trả');
      expect(find.text('Hôm nay, 30/11'), findsOneWidget);
      await tapKey(t, 'nk-cost-vnd');
      await typeMoney(t, '210125000');
      await tapKey(t, 'nk-cost-account');
      await t.tap(find.byKey(const ValueKey('nk-cost-account-a1')));
      await t.pumpAndSettle();
      expect(find.text('Ghi đã trả · 1.250.000 ¥'), findsOneWidget);
      await tapKey(t, 'nk-cost-save');
      expect(api.costEdits.single.$2, 'k2');
      expect(api.costEdits.single.$3, {
        'vnd': 210125000,
        'status': 'paid',
        'date': '2026-11-30',
        'account_id': 'a1',
      });
      expect(find.byKey(const ValueKey('nk-pay-hero')), findsOneWidget);
    });

    testWidgets('422 → lỗi dưới đúng ô, ở lại màn', (t) async {
      final api = await openPay(t);
      api.failNext = const ValidationException(
        'Dữ liệu không hợp lệ.',
        errors: {
          'vnd': ['Khoản tiền Yên đã trả cần ghi số tiền đồng.'],
        },
      );
      await tapKey(t, 'nk-cost-k2');
      await tapSegment(t, 'nk-cost-status', 'Đã trả');
      await tapKey(t, 'nk-cost-save');
      expect(
        find.text('Khoản tiền Yên đã trả cần ghi số tiền đồng.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('nk-cost-save')), findsOneWidget);
      expect(api.costEdits, isEmpty);
    });

    testWidgets('Vị trí trong lô ↑: lưu thứ tự (pay_rows), không sửa khoản', (
      t,
    ) async {
      final api = await openPay(t);
      await tapKey(t, 'nk-cost-k2');
      expect(find.text('2/4'), findsOneWidget);
      await tapKey(t, 'nk-cost-up');
      expect(find.text('1/4'), findsOneWidget);
      await tapKey(t, 'nk-cost-save');
      expect(api.costEdits, isEmpty);
      final g = api.grids.single;
      expect(g.$2, ['k2', 'k1', 'k4', 'k3']);
      expect(g.$3!.take(3), [
        'Tiền hàng theo invoice',
        'Tiền hàng thanh toán ngoài · lần 2',
        'Tiền hàng thanh toán ngoài · lần 1',
      ]);
    });

    testWidgets('xoá khoản đã trả: hỏi lại nêu số tiền + Sổ quỹ', (t) async {
      final api = await openPay(t);
      await tapKey(t, 'nk-cost-k4');
      await tapKey(t, 'nk-cost-delete');
      expect(
        find.text('Xoá khoản đã trả “Phí thanh toán tiền hàng theo invoice”?'),
        findsOneWidget,
      );
      expect(
        find.text('850.000đ · khoản này và dòng chi ở Sổ quỹ sẽ mất.'),
        findsOneWidget,
      );
      await t.tap(find.text('Xoá').last);
      await t.pumpAndSettle();
      expect(api.costDeletes, ['k4']);
      expect(find.byKey(const ValueKey('nk-cost-k4')), findsNothing);
    });

    testWidgets('khoản ₫: đủ ô Nhóm, VAT đầu vào, Hạn · nhắc, Cách chia', (
      t,
    ) async {
      await openPay(t, lockedThrough: null);
      await tapKey(t, 'nk-cost-k4');
      expect(find.byKey(const ValueKey('nk-cost-cat')), findsOneWidget);
      expect(find.text('Tiền hàng'), findsOneWidget);
      expect(find.byKey(const ValueKey('nk-cost-vi')), findsOneWidget);
      expect(find.byKey(const ValueKey('nk-cost-alloc')), findsOneWidget);
      // Đã trả: không còn ô hạn trả.
      expect(find.byKey(const ValueKey('nk-cost-due')), findsNothing);
      await tapSegment(t, 'nk-cost-status', 'Dự kiến');
      expect(find.byKey(const ValueKey('nk-cost-due')), findsOneWidget);
    });
  });

  group('Lịch sử lô', () {
    testWidgets('không quyền nhật ký: mốc suy từ ngày của lô', (t) async {
      await pumpNk(t, initialLocation: '/t/l64/history');
      expect(find.text('Lô EP 64 · 3 thao tác gần nhất'), findsOneWidget);
      expect(find.text('Chuyển chặng: Đang trên tàu'), findsOneWidget);
      expect(find.text('Chuyển chặng: Đã xuất cảng Nhật'), findsOneWidget);
      expect(find.text('Đặt hàng'), findsOneWidget);
      final yShip = t.getTopLeft(find.text('Chuyển chặng: Đang trên tàu')).dy;
      final yOrder = t.getTopLeft(find.text('Đặt hàng')).dy;
      expect(yShip < yOrder, isTrue, reason: 'mới nhất trước');
    });

    testWidgets('có quyền nhật ký: thêm tạo / sửa lô, giờ VN', (t) async {
      await pumpNk(
        t,
        perms: const NkPerms(read: true, write: true, audit: true),
        initialLocation: '/t/l64/history',
        setup: (api) => api.audit = const [
          NkAuditEntry(id: 'a1', action: 'created', at: '2026-10-20T01:28:00Z'),
          NkAuditEntry(
            id: 'a2',
            action: 'updated',
            at: '2026-12-01T02:05:00Z',
            fields: ['container', 'seal'],
          ),
        ],
      );
      expect(find.text('Sửa lô EP 64: số container, số seal'), findsOneWidget);
      expect(find.text('01/12 09:05'), findsOneWidget);
      expect(find.text('Tạo lô EP 64'), findsOneWidget);
      expect(find.text('20/10 08:28'), findsOneWidget);
    });

    testWidgets('mở từ Chi tiết lô', (t) async {
      await pumpNk(t);
      await t.tap(find.text('EP 64'));
      await t.pumpAndSettle();
      await tapKey(t, 'nk-lot-history');
      expect(find.text('Lịch sử'), findsOneWidget);
    });
  });
}
