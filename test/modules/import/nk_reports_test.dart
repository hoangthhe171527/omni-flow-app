import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/files/file_io.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/modules/import/application/nk_providers.dart';
import 'package:omni_app/modules/import/domain/nk_reports.dart';
import 'package:omni_app/modules/import/routes.dart';

import 'nk_fakes.dart';

/// NK-9 — báo cáo Nhập khẩu (artifact nk-shipping · nk-ship-lots · nk-fx ·
/// nk-fx-pays · nk-supplier-report).

/// Đủ quyền + API có `nk.dot4` (từng lần trả).
const _fxPerms = NkPerms(
  read: true,
  write: true,
  cost: true,
  lotsRead: true,
  fx: true,
  payGrid: true,
);

/// Đủ quyền nhưng API cũ (không `nk.dot4`).
const _oldApiPerms = NkPerms(
  read: true,
  write: true,
  cost: true,
  lotsRead: true,
);

/// Đọc Nhập khẩu nhưng không có `kho.cost`.
const _noCostPerms = NkPerms(read: true, write: true, lotsRead: true);

void main() {
  group('phép tính / định dạng như web', () {
    test('chênh tháng, tháng, tỉ giá', () {
      expect(nkFxPct(0.8), '+0,8%');
      expect(nkFxPct(-0.4), '-0,4%');
      expect(nkFxPct(0), '0%');
      expect(nkFxPct(1.25), '+1,3%');
      expect(nkMonthLabel('2026-11'), '11/2026');
      expect(nkRatePerYen(167.4), '167,40 đ/¥');
      expect(nkPayDay('2026-11-26', '2026-11-30'), '26/11');
      expect(nkPayDay('2025-10-30', '2026-11-30'), '30/10/2025');
      expect(nkSupplierYears('2026-11-30'), [2026, 2025, 2024]);
    });

    test('NCC: cây lỗi đỏ khi ≥ 10%, thiếu, model, hàng mới', () {
      final a = fakeSupplierStats[0];
      final b = fakeSupplierStats[1];
      expect(nkSupBad(a), '12 (4%)');
      expect(a.badAlert, isFalse);
      expect(nkSupBad(b), '13 (12%)');
      expect(b.badAlert, isTrue);
      expect(nkSupMissing(a), '3 · 1%');
      expect(nkSupMissing(b), '0');
      expect(nkTopModelLine(a.topModels.single), 'Yamaha U1H ×84 · 126.000 ¥');
      expect(nkSupNews(a), '46 · 207.000 ¥');
      expect(nkSupNews(b), '—');
      expect(nkSupPct(9.96), '10%');
    });

    test('đọc JSON của API', () {
      final ship = NkShipping.fromJson({
        'forwarders': [
          {
            'forwarder_id': null,
            'forwarder': null,
            'lots': 1,
            'units': 0,
            'by_cat': {'sea': 100},
            'total': 100,
            'per_lot': 100,
            'per_unit': null,
          },
        ],
        'lots': [
          {
            'lot_id': 'x',
            'code': 'NK1',
            'by_cat': {'service': -5, 'port': 10},
            'total': 5,
            'per_unit': null,
          },
        ],
      });
      expect(ship.forwarders.single.label, nkNoForwarder);
      expect(ship.forwarders.single.perUnit, isNull);
      expect(ship.forwarders.single.byCat['sea'], 100);
      expect(ship.forwarders.single.byCat['truck'], 0);
      expect(ship.lots.single.byCat['service'], -5);
      expect(ship.lots.single.forwarderLabel, 'Chưa ghi');

      final none = NkFxPayments.fromJson({
        'summary': {'count': 0, 'jpy': 0, 'vnd': 0, 'average': null},
        'payments': <Object>[],
      });
      expect(none.last, isNull);
      expect(none.average, isNull);

      final old = NkSupplierStat.fromJson({
        'supplier_id': 's',
        'supplier': 'A',
        'avg_yen': null,
        'top_model': {'model': 'U1H', 'count': 3},
      });
      expect(old.avgYen, isNull);
      expect(old.topModels.single.model, 'U1H');
      expect(nkTopModelLine(old.topModels.single), 'U1H ×3');
    });

    test('Xuất Excel: đúng cột web, số đủ', () {
      final rows = nkShippingExportRows(fakeShipping.lots);
      expect(rows.first.keys, [
        'Lô',
        'Công ty',
        'ETA',
        'Số món',
        'Cước biển',
        'Vận chuyển nội địa',
        'Phí cảng, lưu kho bãi',
        'Phí hải quan',
        'Phí dịch vụ, khai báo',
        'Tổng (₫)',
        'TB một món (₫)',
      ]);
      expect(rows.first['ETA'], '20/11/2026');
      expect(rows.first['Tổng (₫)'], 26400000);
      expect(rows.last['Công ty'], 'Chưa ghi');
      expect(rows.last['TB một món (₫)'], '');
      expect(nkShippingExportFile, 'van-chuyen-nhap-khau.xlsx');
    });
  });

  group('Vận chuyển (nk-shipping · nk-ship-lots)', () {
    testWidgets('công ty: tổng, TB một lô, TB một món; Chưa ghi', (t) async {
      await pumpNk(t, perms: _fxPerms, initialLocation: '/import/shipping');
      expect(find.text('Vận chuyển'), findsWidgets);
      expect(find.text('Sao Mai Logistics'), findsOneWidget);
      expect(find.text('253.350.000đ'), findsOneWidget);
      expect(
        find.textContaining('9 lô · 312 món · TB một lô 28.150.000đ'),
        findsOneWidget,
      );
      expect(find.textContaining('TB một món 812.019đ'), findsOneWidget);
      expect(find.text('Chưa ghi'), findsOneWidget);
      expect(find.textContaining('TB một món —'), findsOneWidget);
    });

    testWidgets('từng lô: chạm lô mở 5 nhóm phí, Chi tiết lô giữ nhánh', (
      t,
    ) async {
      await pumpNk(t, perms: _fxPerms, initialLocation: '/import/shipping');
      await tapSegment(t, 'nk-ship-seg', 'Từng lô');
      expect(find.text('NK43795 · Sao Mai'), findsOneWidget);
      expect(find.text('NK43760 · Chưa ghi'), findsOneWidget);
      // Tổng 0 → "—" như web `money()`.
      expect(find.text('—'), findsWidgets);
      await tapKey(t, 'nk-ship-lot-l64');
      expect(find.byKey(const ValueKey('nk-ship-lot-sheet')), findsOneWidget);
      expect(find.text('NK43795 · theo nhóm phí'), findsOneWidget);
      expect(find.text('10.200.000đ'), findsOneWidget);
      expect(find.text('Phí dịch vụ, khai báo'), findsOneWidget);
      expect(find.text('9.200.000đ'), findsOneWidget);
      expect(find.text('26.400.000đ'), findsWidgets);
      await tapKey(t, 'nk-ship-open-lot');
      expect(lastRouter.state.matchedLocation, '/import/shipping/l64');
    });

    testWidgets('Xuất Excel lưu van-chuyen-nhap-khau.xlsx', (t) async {
      final saved = <String>[];
      await pumpNk(
        t,
        perms: _fxPerms,
        initialLocation: '/import/shipping',
        overrides: [
          bytesFileSaverProvider.overrideWithValue(({
            required String fileName,
            required Uint8List bytes,
          }) async {
            saved.add(fileName);
            expect(bytes, isNotEmpty);
            return true;
          }),
        ],
      );
      await tapKey(t, 'nk-ship-export');
      expect(saved, ['van-chuyen-nhap-khau.xlsx']);
      expect(find.textContaining('Đã lưu van-chuyen-nhap-khau.xlsx'), findsOne);
    });

    testWidgets('lỗi + Thử lại rồi trống: không nút Xuất Excel', (t) async {
      final api = await pumpNk(
        t,
        perms: _fxPerms,
        initialLocation: '/import/shipping',
        setup: (a) => a
          ..shippingData = const NkShipping()
          ..reportError = Exception('mạng'),
      );
      expect(find.text('Thử lại'), findsOneWidget);
      await t.tap(find.text('Thử lại'));
      await t.pumpAndSettle();
      expect(find.text('Chưa có chi phí vận chuyển'), findsOneWidget);
      expect(find.byKey(const ValueKey('nk-ship-export')), findsNothing);
      expect(api.reportError, isNull);
    });

    testWidgets('thiếu kho.cost: khoá, không gọi API', (t) async {
      await pumpNk(t, perms: _noCostPerms, initialLocation: '/import/shipping');
      expect(find.byKey(const ValueKey('nk-ship-no-cost')), findsOneWidget);
      expect(find.text('Cần quyền xem giá vốn để xem số tiền.'), findsOne);
    });
  });

  group('Tỉ giá yên (nk-fx · nk-fx-pays)', () {
    testWidgets('bình quân là số chính; lần gần nhất; chênh tháng', (t) async {
      await pumpNk(t, perms: _fxPerms, initialLocation: '/import/fx');
      expect(find.text('Bình quân mọi lần trả'), findsOneWidget);
      expect(find.text('167,42 đ/¥'), findsOneWidget);
      expect(find.text('38 lần trả'), findsOneWidget);
      expect(find.text('168,10 đ/¥'), findsOneWidget);
      expect(
        find.text('Lần trả gần nhất · 26/11 · lô NK43827'),
        findsOneWidget,
      );
      expect(find.text('+0,8%'), findsWidgets);
      expect(find.text('11/2026 so với 10/2026'), findsOneWidget);
      // Theo tháng.
      expect(find.text('Tháng 11/2026'), findsOneWidget);
      expect(find.text('168,05'), findsOneWidget);
      expect(find.text('5 lần · 9.120.000 ¥ · 1.532.616.000đ'), findsOneWidget);
      expect(find.text('-0,4%'), findsOneWidget);
    });

    testWidgets('từng lần trả: ¥, ₫, nguồn tiền; chạm mở lô dưới Tỉ giá', (
      t,
    ) async {
      await pumpNk(t, perms: _fxPerms, initialLocation: '/import/fx');
      await tapSegment(t, 'nk-fx-seg', 'Từng lần trả');
      expect(find.text('26/11 · NK43827'), findsOneWidget);
      expect(
        find.text('2.110.000 ¥ · 354.691.000đ · Vietcombank'),
        findsOneWidget,
      );
      expect(find.text('30/10/2025 · NK43811'), findsOneWidget);
      expect(find.text('Hiện tối đa 200 lần trả gần nhất'), findsOneWidget);
      await tapKey(t, 'nk-fx-pay-0');
      expect(lastRouter.state.matchedLocation, '/import/fx/l64');
    });

    testWidgets('API cũ (không nk.dot4): tháng gần nhất, không gọi từng lần', (
      t,
    ) async {
      final api = await pumpNk(
        t,
        perms: _oldApiPerms,
        initialLocation: '/import/fx',
      );
      expect(find.text('Tỉ giá tháng gần nhất'), findsOneWidget);
      expect(find.text('168,05 đ/¥'), findsOneWidget);
      expect(find.text('Tháng trước · 10/2026'), findsOneWidget);
      expect(find.byKey(const ValueKey('nk-fx-seg')), findsNothing);
      expect(api.fxPaymentReads, 0);
    });

    testWidgets('chưa trả yên lần nào: trạng thái trống', (t) async {
      await pumpNk(
        t,
        perms: _fxPerms,
        initialLocation: '/import/fx',
        setup: (a) => a
          ..fxMonthsData = const []
          ..fxPaymentsData = const NkFxPayments(),
      );
      expect(find.text('Chưa có lần trả tiền yên nào'), findsOneWidget);
    });

    testWidgets('403 từ API: báo không có quyền', (t) async {
      await pumpNk(
        t,
        perms: _fxPerms,
        initialLocation: '/import/fx',
        setup: (a) =>
            a.reportError = const ForbiddenException('Bạn không có quyền.'),
      );
      expect(find.text('Không có quyền'), findsOneWidget);
    });
  });

  group('Phân tích nhà cung cấp (nk-supplier-report)', () {
    testWidgets('giá nhập TB, lỗi ≥ 10% đỏ, thiếu, model; lọc năm', (t) async {
      final api = await pumpNk(
        t,
        perms: _fxPerms,
        initialLocation: ImportRoutes.supplierReportPath,
      );
      expect(find.text('Phân tích nhà cung cấp'), findsWidgets);
      expect(find.text('Tanaka Gakki'), findsOneWidget);
      expect(find.text('142.000 ¥'), findsOneWidget);
      expect(find.textContaining('12 lô · 296 cây · giao 31 ngày'), findsOne);
      expect(find.textContaining('Giá vốn về kho TB 29.820.000đ'), findsOne);
      expect(
        find.textContaining('Cây lỗi 12 (4%) · Cây thiếu 3 · 1%'),
        findsOneWidget,
      );
      expect(find.textContaining('Hàng mới 46 · 207.000 ¥'), findsOneWidget);
      expect(
        find.textContaining('Model nhập nhiều: Yamaha U1H ×84 · 126.000 ¥'),
        findsOneWidget,
      );
      expect(find.text('Lỗi 4%'), findsOneWidget);
      expect(find.text('Lỗi 12%'), findsOneWidget);
      expect(find.textContaining('Giá vốn về kho TB —'), findsOneWidget);
      expect(api.supplierYears, [null]);

      await tapSegment(t, 'nk-sup-year', '2025');
      expect(api.supplierYears, [null, 2025]);
      expect(find.text('Chưa có lô nào trong năm'), findsOneWidget);
      await tapSegment(t, 'nk-sup-year', '2026');
      expect(find.text('Tanaka Gakki'), findsOneWidget);
    });

    testWidgets('chạm NCC mở hồ sơ NCC ngay dưới màn', (t) async {
      await pumpNk(
        t,
        perms: _fxPerms,
        initialLocation: ImportRoutes.supplierReportPath,
      );
      await tapKey(t, 'nk-sup-s1');
      expect(lastRouter.state.matchedLocation, '/import/supplier-report/s1');
    });

    testWidgets('lỗi + Thử lại', (t) async {
      await pumpNk(
        t,
        perms: _fxPerms,
        initialLocation: ImportRoutes.supplierReportPath,
        setup: (a) => a.reportError = Exception('mạng'),
      );
      expect(find.text('Thử lại'), findsOneWidget);
      await t.tap(find.text('Thử lại'));
      await t.pumpAndSettle();
      expect(find.text('Tanaka Gakki'), findsOneWidget);
    });

    testWidgets('thiếu kho.cost: khoá', (t) async {
      await pumpNk(
        t,
        perms: _noCostPerms,
        initialLocation: ImportRoutes.supplierReportPath,
      );
      expect(find.byKey(const ValueKey('nk-sup-no-cost')), findsOneWidget);
    });
  });
}
