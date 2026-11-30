import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/demo/demo_backend.dart';
import 'package:omni_app/demo/modules/kpi_demo.dart';

import 'kpi_harness.dart';

/// Dữ liệu demo KPI không bao giờ ra ngày tương lai (K6: ngày 01/12 hiện
/// dòng sổ "28/12").
void main() {
  // 01/12/2026 08:00 giờ VN.
  final now = DateTime.utc(2026, 12, 1, 1);

  test('ngày 01 của tháng đang chạy: mọi mốc ≤ bây giờ, giữ thứ tự', () {
    final days = [28, 26, 24, 21, 18, 9, 1];
    final at = [
      for (final d in days)
        DateTime.parse(kpiDemoAt('2026-12', d, '14:20', now)),
    ];
    for (final a in at) {
      expect(a.isAfter(now), isFalse, reason: '$a');
    }
    for (var i = 1; i < at.length; i++) {
      expect(at[i].isAfter(at[i - 1]), isFalse, reason: '${days[i]}');
    }
  });

  test('giữa tháng: ngày co theo hôm nay, không quá hôm nay', () {
    final mid = DateTime.utc(2026, 12, 15, 10); // 15/12 17:00 VN
    final a = DateTime.parse(kpiDemoAt('2026-12', 28, '09:00', mid));
    expect(a.isAfter(mid), isFalse);
    expect(a.add(const Duration(hours: 7)).day, lessThanOrEqualTo(15));
    // Ngày sớm vẫn là ngày sớm.
    final early = DateTime.parse(kpiDemoAt('2026-12', 2, '09:00', mid));
    expect(early.add(const Duration(hours: 7)).day, 1);
  });

  test('tháng đã qua giữ nguyên ngày', () {
    expect(
      kpiDemoAt('2026-11', 28, '14:20', now),
      DateTime.utc(2026, 11, 28, 7, 20).toIso8601String(),
    );
  });

  test('máy chủ demo: dòng sổ + lúc chốt không ở tương lai', () async {
    final r = DemoRoutes();
    registerKpiDemo(r);
    final dio = Dio(BaseOptions(baseUrl: 'http://demo.local'))
      ..httpClientAdapter = DemoApiAdapter(r, latency: Duration.zero);
    final cap = DateTime.now().toUtc().add(const Duration(seconds: 1));

    for (final id in ['kpi-me-$thisMonth', 'kpi-dan-dien-$thisMonth']) {
      final res = await dio.get<Map<String, dynamic>>('/kpi/plans/$id/entries');
      final items = (res.data!['data'] as Map)['items'] as List;
      expect(items, isNotEmpty);
      for (final i in items.cast<Map>()) {
        final at = DateTime.parse(i['occurred_at'] as String);
        expect(at.isAfter(cap), isFalse, reason: '$id ${i['label']} $at');
      }
    }

    final my = await dio.get<Map<String, dynamic>>(
      '/kpi/my',
      queryParameters: {'period': prevMonth},
    );
    for (final i in ((my.data!['data'] as Map)['items'] as List).cast<Map>()) {
      final at = DateTime.parse(i['closed_at'] as String);
      expect(at.isAfter(cap), isFalse);
    }
  });
}
