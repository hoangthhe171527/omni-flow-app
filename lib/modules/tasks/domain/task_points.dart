import 'package:intl/intl.dart';

import 'task.dart';
import 'task_project.dart';

/// Trần điểm một việc (`PUT /tasks/{id}/points` `max:100000`).
const kMaxTaskPoints = 100000;

/// Điểm hiệu lực: điểm riêng ?? điểm mặc định kế hoạch ?? 0 (web
/// `effectiveTaskPoints`).
int effectiveTaskPoints(Task task, TaskProject? project) =>
    task.points ?? project?.defaultPoints ?? 0;

/// Điểm mỗi người khi nhiều người làm (`TaskPoints::share`: chia đều, làm tròn
/// 1 số lẻ).
double sharePoints(int points, int people) =>
    people > 0 ? (points / people * 10).roundToDouble() / 10 : 0;

final _points = NumberFormat('#,##0.#', 'vi_VN');

/// Điểm theo vi-VN, tối đa 1 số lẻ: `12,2`, `5`, `1.200` (web `formatPoints`).
String formatPoints(num n) => _points.format(n);
