import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Điểm KPI một cây của bảng xưởng, đúng như KPI đội tháng này tính
/// (`GET /tasks/ap` → `ap.points`, API #329).
class WorkshopPoints {
  const WorkshopPoints({
    required this.value,
    required this.own,
    required this.preset,
    required this.presetLabel,
    required this.canEdit,
    this.note,
  });

  /// Điểm hiệu lực.
  final int value;

  /// Cây có điểm riêng (khác điểm theo loại / mặc định).
  final bool own;

  /// Điểm khi bỏ điểm riêng (theo loại, hoặc mặc định của bảng).
  final int preset;

  /// Tên mốc [preset]: "Theo loại Upright", "Mặc định của bảng".
  final String presetLabel;

  /// Câu nguồn cạnh số ("theo loại Upright"); null = chưa có điểm.
  final String? note;

  /// Người quản lý KPI (`meta.can_edit_points`).
  final bool canEdit;
}

/// Đọc điểm cây cho màn chi tiết việc: `tasks` không được import `plans`
/// (`plans` đã import `tasks`), nên tầng app cắm bản của `plans` vào đây.
abstract interface class WorkshopPointsPort {
  /// Điểm cây [taskId]; null khi chưa tải xong hoặc đội chưa tính theo điểm.
  WorkshopPoints? watch(WidgetRef ref, String taskId);

  /// Tải lại sau khi sửa điểm.
  void refresh(WidgetRef ref);
}

/// null = module không có bảng xưởng (màn chi tiết dùng điểm của việc).
final workshopPointsProvider = Provider<WorkshopPointsPort?>((ref) => null);
