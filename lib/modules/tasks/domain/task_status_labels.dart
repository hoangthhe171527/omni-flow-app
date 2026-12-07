/// Trạng thái công việc mặc định của API (`status`), nhãn như web
/// (`tasks.json` `status.*`). Một nguồn cho mọi màn (bảng kế hoạch dùng lại
/// qua `boardStatusLabels`).
const taskStatusLabels = <String, String>{
  'todo': 'Cần làm',
  'doing': 'Đang làm',
  'waiting': 'Chờ phản hồi',
  'done': 'Hoàn thành',
};
