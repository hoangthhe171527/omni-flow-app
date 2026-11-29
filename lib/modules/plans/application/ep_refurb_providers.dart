import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/ep_refurb_api.dart';
import '../domain/ep_refurb.dart';
import 'plans_providers.dart';

/// Bảng tân trang đàn điện. `done=false` → việc đang mở (theo thứ tự ưu tiên);
/// `done=true` → việc duyệt trong tháng. Tự làm mới theo realtime của việc.
final epListProvider = FutureProvider.autoDispose.family<EpList, bool>((
  ref,
  done,
) {
  ref.watch(planRealtimeSignalProvider);
  return ref.watch(epRefurbApiProvider).list(done: done);
});

/// Dải KPI đội đàn điện; lỗi mạng thì màn giữ số đã duyệt của danh sách.
final epKpiProvider = FutureProvider.autoDispose<EpKpi>((ref) {
  ref.watch(planRealtimeSignalProvider);
  return ref.watch(epRefurbApiProvider).kpi();
});
