import '../../../core/utils/json.dart';

/// Một cây trong Kho, đủ cho tấm "Thêm việc · Chọn đàn" trên bảng kế hoạch
/// (TNP_DON_HANG_THEO_CAY §6). Value type riêng của plans: module Kho đã phụ
/// thuộc plans, nên plans không import ngược kiểu cây của Kho.
class BoardUnit {
  const BoardUnit({
    required this.id,
    this.maker = '',
    this.model = '',
    this.serial,
    this.lotCode,
    this.customerName,
    this.busySection,
    this.busy = false,
  });

  /// Một dòng `GET /kho/units` (Kho mới). `work` = việc tân trang mới nhất
  /// của cây (`{task_id, title, state, …}`); `busy` = việc đó chưa xong
  /// (server sẽ bỏ qua cây này). Kho mới không trả tên nhóm việc nên
  /// `busySection` để trống ("Đang ở xưởng").
  factory BoardUnit.fromJson(Map<String, dynamic> j) {
    final work = j['work'];
    final busy = work is Map && work['state'] != 'done';
    final serial = j.str('serial');
    return BoardUnit(
      id: j.strOr('id', ''),
      maker: j.strOr('brand', ''),
      model: j.strOr('model', ''),
      serial: serial == null || serial.isEmpty ? null : serial,
      lotCode: j.str('lot_text'),
      customerName: j.str('customer_name'),
      busy: busy,
    );
  }

  final String id;
  final String maker;
  final String model;
  final String? serial;
  final String? lotCode;
  final String? customerName;
  final String? busySection;
  final bool busy;

  String get label => '$maker $model'.trim();
}

/// Kết quả `POST /tasks/from-units`: số việc đã tạo, id cây bị bỏ qua.
typedef UnitTasksResult = ({int created, List<String> skipped});
