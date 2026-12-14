import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/app/omni_app.dart';
import 'package:omni_app/modules/kpi/routes.dart';
import 'package:omni_app/modules/notifications/application/push_notifications.dart';

/// Thông báo thưởng / phạt KPI (`KPI_ADJUSTMENT`, API #161): push
/// `data = {type: kpi_plan, plan_id, period, adjustment_id, kind}` và dòng
/// chuông `metadata` cùng khoá → mở "KPI của tôi" đúng kỳ. Thiếu ở đây thì
/// thông báo vẫn hiện, chạm vào không đi đâu (lỗi đã gặp với task_progress).
void main() {
  const data = {
    'type': 'kpi_plan',
    'plan_id': 'plan-1',
    'period': '2026-11',
    'adjustment_id': 'adj-1',
    'kind': 'penalty',
  };

  test('push kpi_plan → KPI của tôi, đúng kỳ', () {
    final intent = PushIntent.fromData(data)!;
    expect(intent.target, PushTarget.kpiPlan);
    expect(intent.id, '2026-11');
    // Đi kênh "Công việc", không bắt buộc id như Nhân sự.
    expect(intent.target.isHr, isTrue);

    final (name, query) = hrIntentRoute(intent, approver: false);
    expect(name, KpiRoutes.my);
    expect(query, {'period': '2026-11'});
  });

  test('push thiếu / sai kỳ → vẫn mở KPI của tôi (tháng này)', () {
    for (final period in [null, '', '2026-13', '11/2026', 'x']) {
      final intent = PushIntent.fromData({...data, 'period': period});
      expect(intent?.target, PushTarget.kpiPlan, reason: '$period');
      expect(intent?.id, '', reason: '$period');
      final (name, query) = hrIntentRoute(intent!, approver: true);
      expect(name, KpiRoutes.my);
      expect(query, isEmpty);
    }
  });

  test('dòng chuông KPI_ADJUSTMENT → KPI của tôi, kỳ từ metadata', () {
    final intent = PushIntent.hrFromInApp(
      wireType: 'KPI_ADJUSTMENT',
      entityId: 'plan-1',
      metadata: data,
    )!;
    expect(intent.target, PushTarget.kpiPlan);
    expect(intent.id, '2026-11');
    expect(hrIntentRoute(intent, approver: false).$2, {'period': '2026-11'});

    final bare = PushIntent.hrFromInApp(wireType: 'KPI_ADJUSTMENT');
    expect(bare?.target, PushTarget.kpiPlan);
    expect(bare?.id, '');
  });

  test('loại Nhân sự cũ không đổi đích', () {
    final payslip = PushIntent.fromData({
      'type': 'hr_payslip',
      'period': '2026-11',
    })!;
    expect(hrIntentRoute(payslip, approver: false).$2, {'period': '2026-11'});
    final closed = PushIntent.hrFromInApp(wireType: 'KPI_CLOSED')!;
    expect(closed.target, PushTarget.hrKpi);
    // Màn "Thưởng đội" đã gỡ (15/12/2026): tin chốt kỳ mở KPI của tôi.
    expect(hrIntentRoute(closed, approver: false).$1, KpiRoutes.my);
  });
}
