import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/json.dart';

/// Tên route chi tiết cây của Kho (`InventoryRoutes.khoUnit`). Chép chuỗi vì
/// tasks không import inventory (Kho đã phụ thuộc tasks qua plans —
/// `module_cycle_test`); test `viec2_task_card_test` ghim hai chuỗi bằng nhau.
const kTaskKhoUnitRoute = 'kho.unit';

/// Một cây tìm được để GẮN vào việc (`GET /kho/units?tab=all&q=`), như web
/// `tasksApi.searchUnits`. Cây có việc tân trang còn mở thì [busy]: API từ
/// chối gắn (trừ việc lẻ — vai `loose`).
class TaskUnitOption {
  const TaskUnitOption({
    required this.id,
    this.maker = '',
    this.model = '',
    this.serial,
    this.lotCode,
    this.busy = false,
  });

  factory TaskUnitOption.fromJson(Map<String, dynamic> j) {
    final work = j['work'];
    final serial = j.str('serial');
    return TaskUnitOption(
      id: j.strOr('id', ''),
      maker: j.strOr('brand', ''),
      model: j.strOr('model', ''),
      serial: serial == null || serial.isEmpty ? null : serial,
      lotCode: j.str('lot_text'),
      busy: work is Map && work['state'] != 'done',
    );
  }

  final String id;
  final String maker;
  final String model;
  final String? serial;
  final String? lotCode;
  final bool busy;

  /// "YAMAHA U1H · 3301174" (không serial: "chưa có serial", như web).
  String get label {
    final name = '$maker $model'.trim();
    return '${name.isEmpty ? Vocab.unitCap : name} · ${serial ?? 'chưa có serial'}';
  }
}
