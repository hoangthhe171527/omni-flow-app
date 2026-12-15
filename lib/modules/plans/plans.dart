/// Mặt tiền công khai của module plans (Công việc).
///
/// Kho (Tồn kho › Thao tác) và Đơn hàng (cây chưa vào xưởng) mở "Đưa vào
/// xưởng" qua đây — không với vào `presentation/` của plans.
library;

export 'presentation/send_workshop_sheet.dart'
    show showSendToWorkshopSheet, WorkshopUnit;
export 'routes.dart';
export 'application/ap_workshop_points.dart' show ApWorkshopPoints;
