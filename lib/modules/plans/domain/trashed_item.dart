import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';

/// Một dòng Thùng rác (artifact viec-thung-rac): việc (`GET /tasks/trashed`)
/// hoặc dự án (`GET /projects/trashed`). Chỉ những gì dòng cần — tên, nơi
/// thuộc về, lúc xoá, người xoá.
class TrashedItem {
  const TrashedItem({
    required this.id,
    required this.title,
    this.place,
    this.deletedAt,
    this.deletedByName,
  });

  /// Dòng của `GET /tasks/trashed` (`TaskPresenter::listRow` + `deleted_at`).
  factory TrashedItem.task(Map<String, dynamic> json) {
    final unit = json['unit'];
    final u = unit is Map ? unit.cast<String, dynamic>() : null;
    final name = u == null
        ? null
        : '${u.strOr('maker', '')} ${u.strOr('model', '')}'.trim();
    final serial = u?.str('serial');
    return TrashedItem(
      id: json.strOr('id', ''),
      // Việc gắn cây: tên cây · serial như thẻ trên bảng.
      title: name == null || name.isEmpty
          ? json.strOr('title', 'Việc chưa đặt tên')
          : [name, ?serial].join(' · '),
      place: json.str('project_name'),
      deletedAt: DateUtilsX.parse(json['deleted_at']),
      deletedByName: json.str('deleted_by_name'),
    );
  }

  /// Dòng của `GET /projects/trashed` (có `team_name`).
  factory TrashedItem.plan(Map<String, dynamic> json) => TrashedItem(
    id: json.strOr('id', ''),
    title: json.strOr('name', 'Kế hoạch chưa đặt tên'),
    place: json.str('team_name'),
    deletedAt: DateUtilsX.parse(json['deleted_at']),
    deletedByName: json.str('deleted_by_name'),
  );

  final String id;
  final String title;

  /// Kế hoạch (của việc) hoặc team (của dự án).
  final String? place;
  final DateTime? deletedAt;
  final String? deletedByName;

  /// "Đàn cơ · xoá 05/12 bởi Hằng Ni".
  String get subtitle => [
    ?place,
    if (deletedAt case final at?)
      [
        'xoá ${Formatters.dayMonth(at)}',
        if (deletedByName case final by? when by.isNotEmpty) 'bởi $by',
      ].join(' '),
  ].join(' · ');
}
