import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/module/workshop_points.dart';
import '../domain/ap_refurb.dart';
import 'ap_refurb_providers.dart';

/// Bản cắm [WorkshopPointsPort] của bảng Đàn cơ: đọc `ap.points` của dòng
/// trên bảng (artifact Dt3vr79U9HmHjf2wyY7GZf duyệt 15/12/2026).
class ApWorkshopPoints implements WorkshopPointsPort {
  const ApWorkshopPoints();

  @override
  WorkshopPoints? watch(WidgetRef ref, String taskId) {
    final board = ref.watch(apBoardProvider).valueOrNull;
    final points = board?.rowOf(taskId)?.ap.points;
    if (board == null || points == null) return null;
    return pointsOf(points, canEdit: board.canEditPoints);
  }

  @override
  void refresh(WidgetRef ref) => ref.invalidate(apBoardProvider);

  static WorkshopPoints pointsOf(ApPoints p, {required bool canEdit}) {
    final kind = p.kind;
    final preset = p.source == ApPointsSource.own ? p.kindPoints : p.value;
    return WorkshopPoints(
      value: p.value,
      own: p.source == ApPointsSource.own,
      preset: preset,
      presetLabel: kind == null ? 'Mặc định của bảng' : 'Theo loại $kind',
      note: switch (p.source) {
        ApPointsSource.own => 'điểm riêng',
        ApPointsSource.kind => 'theo loại $kind',
        ApPointsSource.byDefault => 'mặc định của bảng',
        ApPointsSource.none => null,
      },
      canEdit: canEdit,
    );
  }
}
