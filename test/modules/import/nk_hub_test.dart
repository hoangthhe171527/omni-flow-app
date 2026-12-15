import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/import/application/nk_providers.dart';
import 'package:omni_app/modules/import/domain/nk_reports.dart';

import 'nk_fakes.dart';

// Menu Nhập khẩu theo Bản Chính (14/12/2026): Lô hàng (Danh sách · Theo
// chặng) và Chi phí lô (Khoản chi · Cược đang giữ), đoạn đang mở ở `?seg=`.
void main() {
  group('Lô hàng', () {
    testWidgets('Danh sách: thẻ còn phải trả NCC + mọi lô, chạm lô mở chi tiết '
        'dưới nhánh', (t) async {
      await pumpNk(t, initialLocation: '/hub-lots');
      expect(find.byKey(const ValueKey('nk-hub-seg')), findsOneWidget);
      expect(find.byKey(const ValueKey('nk-lots-total')), findsOneWidget);
      expect(find.text('Còn phải trả nhà cung cấp'), findsOneWidget);
      // EP 64 còn trả 1.250.000 ¥.
      expect(find.byKey(const ValueKey('nk-lot-due-l64')), findsOneWidget);
      expect(find.text('1.250.000 ¥'), findsWidgets);
      // Lô đã về kho đứng cuối.
      final codes = [
        for (final e in find.byType(Text).evaluate())
          if ((e.widget as Text).data case final d?
              when d.startsWith('EP ') && d.contains(' · '))
            d.split(' · ').first,
      ];
      expect(codes.indexOf('EP 64'), lessThan(codes.indexOf('EP 63')));
      await t.tap(find.textContaining('EP 64 ·'));
      await t.pumpAndSettle();
      expect(lastRouter.state.matchedLocation, '/hub-lots/l64');
    });

    testWidgets('đổi đoạn Theo chặng: ghi ?seg=stage, nhóm theo chặng', (
      t,
    ) async {
      await pumpNk(t, initialLocation: '/hub-lots');
      await t.tap(find.text('Theo chặng'));
      await t.pumpAndSettle();
      expect(lastRouter.state.uri.toString(), '/hub-lots?seg=stage');
      expect(find.byKey(const ValueKey('nk-stage-on_board')), findsOneWidget);
      expect(find.byKey(const ValueKey('nk-stage-received')), findsOneWidget);
      expect(find.byKey(const ValueKey('nk-lots-total')), findsNothing);
      // Về đoạn đầu: bỏ ?seg.
      await t.tap(find.text('Danh sách'));
      await t.pumpAndSettle();
      expect(lastRouter.state.uri.toString(), '/hub-lots');
    });

    testWidgets('tìm theo mã lô lọc danh sách', (t) async {
      await pumpNk(t, initialLocation: '/hub-lots');
      await t.enterText(find.byType(TextField).first, 'EP 66');
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(find.textContaining('EP 66 ·'), findsOneWidget);
      expect(find.textContaining('EP 64 ·'), findsNothing);
    });

    testWidgets('thiếu kho.cost: không có số tiền, thẻ ghi Đang về', (t) async {
      await pumpNk(
        t,
        initialLocation: '/hub-lots',
        perms: const NkPerms(read: true, write: true, lotsRead: true),
      );
      expect(find.text('Còn phải trả nhà cung cấp'), findsNothing);
      expect(find.text('Đang về'), findsOneWidget);
      expect(find.byKey(const ValueKey('nk-lot-due-l64')), findsNothing);
    });
  });

  group('Chi phí lô · Cược đang giữ', () {
    const page = NkDepositsPage(
      rows: [
        NkDepositRow(
          id: 'd1',
          lotId: 'l64',
          lotCode: 'EP 64',
          amount: 5000000,
          date: '2026-09-20',
          held: true,
          holder: 'SCSC',
          days: 71,
          long: true,
        ),
        NkDepositRow(
          id: 'd2',
          lotId: 'l63',
          lotCode: 'EP 63',
          amount: 5000000,
          date: '2026-10-01',
          held: false,
          holder: 'SCSC',
          returned: 4500000,
          returnedAt: '2026-11-06',
          cut: 500000,
        ),
      ],
      heldCount: 1,
      heldAmount: 5000000,
      longCount: 1,
      returnedCount: 1,
      cutAmount: 500000,
      total: 2,
    );

    testWidgets('số đếm trên đoạn; tổng, Chờ hoàn / Đã hoàn; chạm mở lô', (
      t,
    ) async {
      await pumpNk(
        t,
        initialLocation: '/hub-costs?seg=deposits',
        setup: (api) => api.depositsPage = page,
      );
      expect(find.byKey(const ValueKey('nk-dep-total')), findsOneWidget);
      expect(find.text('5.000.000đ'), findsWidgets);
      expect(find.text('Quá 60 ngày'), findsOneWidget);
      expect(find.byKey(const ValueKey('nk-dep-held')), findsOneWidget);
      expect(find.byKey(const ValueKey('nk-dep-returned')), findsOneWidget);
      expect(find.textContaining('bị trừ 500.000đ'), findsOneWidget);
      expect(find.byKey(const ValueKey('nk-dep-add')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('nk-dep-d1')));
      await t.pumpAndSettle();
      expect(lastRouter.state.matchedLocation, '/hub-costs/l64');
    });

    testWidgets('chưa có cược: màn trống có lời dẫn', (t) async {
      await pumpNk(t, initialLocation: '/hub-costs?seg=deposits');
      expect(find.text('Chưa có tiền cược nào'), findsOneWidget);
    });

    testWidgets('không có quyền ghi cược: không có nút +', (t) async {
      await pumpNk(
        t,
        initialLocation: '/hub-costs?seg=deposits',
        perms: const NkPerms(
          read: true,
          write: false,
          cost: true,
          lotsRead: true,
        ),
        setup: (api) => api.depositsPage = page,
      );
      expect(find.byKey(const ValueKey('nk-dep-total')), findsOneWidget);
      expect(find.byKey(const ValueKey('nk-dep-add')), findsNothing);
    });

    testWidgets('thiếu kho.cost: chỉ Khoản chi, không gọi /nk/deposits', (
      t,
    ) async {
      final api = await pumpNk(
        t,
        initialLocation: '/hub-costs?seg=deposits',
        perms: const NkPerms(read: true, write: true, lotsRead: true),
      );
      expect(find.byKey(const ValueKey('nk-hub-seg')), findsNothing);
      expect(api.depositsCalls, 0);
    });
  });

  test('NkDepositsPage.fromRaw: hàng, tổng, tổng số dòng', () {
    final p = NkDepositsPage.fromRaw({
      'data': [
        {
          'id': 'd1',
          'lot_id': 'l1',
          'lot_code': 'Ep 63',
          'forwarder': 'SCSC',
          'amount': 5000000,
          'date': '2026-10-12',
          'status': 'held',
          'days': 63,
          'long': true,
          'returned': 0,
          'cut': 0,
        },
      ],
      'summary': {
        'held_count': 1,
        'held_amount': 5000000,
        'long_count': 1,
        'returned_count': 0,
        'cut_amount': 0,
      },
      'meta': {'total': 7},
    });
    expect(p.rows.single.holder, 'SCSC');
    expect(p.rows.single.held, isTrue);
    expect(p.rows.single.long, isTrue);
    expect(p.heldAmount, 5000000);
    expect(p.total, 7);
  });
}
