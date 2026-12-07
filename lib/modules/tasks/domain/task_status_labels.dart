/// Trạng thái công việc mặc định của API (`status`), nhãn như web
/// (`tasks.json` `status.*`). Một nguồn cho mọi màn (bảng kế hoạch dùng lại
/// qua `boardStatusLabels`).
const taskStatusLabels = <String, String>{
  'todo': 'Cần làm',
  'doing': 'Đang làm',
  'waiting': 'Chờ phản hồi',
  'done': 'Hoàn thành',
};

/// Mã gửi khi MỞ LẠI một việc đã xong (bỏ tích Hoàn thành): `todo`, như web
/// (`project-board-page.tsx` `toggleDone`, `my-work-page.tsx` bulk "Mở lại").
/// Kế hoạch có bộ trạng thái riêng không có `todo` thì server tự đưa về trạng
/// thái mở đầu tiên của kế hoạch (`TaskStatusVocabulary::normalize`).
///
/// KHÔNG phải `doing`: `doing` là chỗ server tự mở lại khi bỏ tích một việc
/// con (`UpdateTask`), không phải lựa chọn của người bấm mở lại.
const kReopenStatus = 'todo';
