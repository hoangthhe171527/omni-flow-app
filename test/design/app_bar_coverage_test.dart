import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Các màn GỐC dùng `OmniAppBar`; màn con thì không.
///
/// Bài này đọc MÃ NGUỒN thay vì dựng widget: câu hỏi là "có màn gốc nào bị bỏ
/// quên không", và không dựng được cả các màn trong một bài kiểm. Cùng loại câu
/// hỏi đã để lọt lỗi realtime ở "Dòng việc sống" — bốn provider khai là có
/// realtime, không provider nào mở kênh, và không bài kiểm nào hỏi "còn chỗ
/// nào chưa nối không".
///
/// Vì sao không phải cả 31 tệp có `AppBar`: một nút tài khoản ở góc màn "Team
/// mới", "Chi tiết công việc" hay "Sửa nhóm việc" là rác — những màn đó có nút
/// Back và một tiêu đề nói rõ đang làm gì, và một nút tài khoản ở đó chỉ mời
/// người ta đi lạc giữa chừng một việc đang làm dở.
void main() {
  /// Các màn có `ModuleNavEntry` + màn "Thêm".
  const rootScreens = [
    'lib/modules/plans/presentation/loose_tasks_page.dart',
    'lib/modules/plans/presentation/archived_tasks_page.dart',
    'lib/modules/tasks/presentation/my_tasks_page.dart',
    'lib/modules/inbox/presentation/inbox_page.dart',
    'lib/modules/chat/presentation/chat_list_page.dart',
    'lib/modules/import/presentation/track_page.dart',
    'lib/modules/notifications/presentation/notifications_page.dart',
    'lib/modules/customers/presentation/customers_page.dart',
    'lib/modules/opportunities/presentation/pipeline_page.dart',
    'lib/modules/finance/presentation/expenses_page.dart',
    'lib/modules/finance/presentation/expense_summary_page.dart',
    'lib/modules/finance/presentation/finance_catalog_page.dart',
    'lib/modules/inventory/presentation/kho_stock_page.dart',
    'lib/modules/inventory/presentation/kho_lots_page.dart',
    'lib/modules/inventory/presentation/kho_adjust_page.dart',
    'lib/modules/orders/presentation/orders_page.dart',
    'lib/modules/quotes/presentation/quotes_page.dart',
    'lib/modules/warranty/presentation/warranty_page.dart',
    'lib/modules/hr/presentation/workshop_today_page.dart',
    'lib/modules/hr/presentation/approvals_page.dart',
    'lib/modules/hr/presentation/clock_page.dart',
    'lib/modules/hr/presentation/timesheet_page.dart',
    'lib/modules/hr/presentation/requests_page.dart',
    'lib/modules/hr/presentation/payslip_page.dart',
    'lib/modules/kpi/presentation/kpi_my_page.dart',
    'lib/modules/channels/presentation/channels_page.dart',
    'lib/modules/team/presentation/team_page.dart',
    'lib/modules/settings/presentation/my_permissions_page.dart',
    'lib/modules/settings/presentation/notification_settings_page.dart',
    'lib/modules/settings/presentation/background_page.dart',
    'lib/modules/dashboard/presentation/dashboard_page.dart',
    'lib/app/shell/directory_page.dart',
  ];

  for (final path in rootScreens) {
    test('$path dùng OmniAppBar', () {
      final file = File(path);

      expect(
        file.existsSync(),
        isTrue,
        reason: 'Màn gốc đã đổi tên hay đổi chỗ? Cập nhật danh sách ở bài này.',
      );

      expect(
        (() {
          final src = file.readAsStringSync();
          return src.contains('OmniAppBar') || src.contains('OmniTopBar');
        })(),
        isTrue,
        reason:
            '$path là màn gốc của một tab — thiếu OmniAppBar thì góc trên bên '
            'phải của nó không có nút tài khoản, và KHÔNG có gì báo lỗi.',
      );
    });
  }

  test('danh sách này khớp số màn có ModuleNavEntry', () {
    // N nav entry + 1 màn "Thêm". Thêm một nav entry mới mà quên màn của nó ở
    // trên thì con số lệch, và bài này nói ra thay vì để nó trôi.
    final entries = Directory('lib/modules')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('_module.dart'))
        .fold<int>(
          0,
          (sum, f) =>
              sum + 'ModuleNavEntry('.allMatches(f.readAsStringSync()).length,
        );

    expect(
      rootScreens.length,
      entries + 1,
      reason:
          'Có $entries nav entry, nên danh sách phải có ${entries + 1} màn '
          '(cộng màn "Thêm"). Lệch nghĩa là vừa thêm một tab mà quên nút tài '
          'khoản cho nó.',
    );
  });
}
