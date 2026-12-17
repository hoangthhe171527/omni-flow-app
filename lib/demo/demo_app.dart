import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/network/dio_provider.dart';
import '../core/realtime/realtime_client.dart';
import '../core/storage/storage_keys.dart';
import '../core/storage/token_store.dart';
import '../modules/chat/application/call/call_providers.dart';
import '../modules/chat/domain/call_ports.dart';
import '../modules/hr/data/punch_sensors.dart';
import 'demo_backend.dart';
import 'demo_seed.dart';
import 'modules/auth_demo.dart';
import 'modules/crm_demo.dart';
import 'modules/ep_demo.dart';
import 'modules/feedback_demo.dart';
import 'modules/mcp_demo.dart';
import 'modules/chat_demo.dart';
import 'modules/finance_demo.dart';
import 'modules/hr_demo.dart';
import 'modules/import_demo.dart';
import 'modules/inbox_demo.dart';
import 'modules/kho_demo.dart';
import 'modules/kpi_demo.dart';
import 'modules/work_demo.dart';
import 'modules/work_documents_demo.dart';
import 'modules/work_materials_demo.dart';
import 'modules/order_batches_demo.dart';
import 'modules/order_draft_demo.dart';
import 'modules/order_merge_demo.dart';
import 'modules/pay_items_demo.dart';
import 'modules/quotes_demo.dart';
import 'modules/sales_demo.dart';
import 'modules/warranty_demo.dart';
import 'modules/work_reports_demo.dart';
import 'modules/work_services_demo.dart';

/// Toàn bộ "máy chủ" của bản demo.
DemoRoutes buildDemoRoutes() {
  final routes = DemoRoutes();
  final links = DemoLinks();
  registerAuthDemo(routes);
  registerFinanceDemo(routes);
  registerInboxDemo(routes, links);
  // Nhân sự trước crm (spec nhan-su-kpi/03 §5.3).
  registerHrDemo(routes);
  // Phụ cấp & khoản lương (tách hoa hồng/KPI/phụ cấp 10/12/2026).
  registerPayItemsDemo(routes);
  // KPI dùng chung (`/kpi/my`…) + KPI bảng (`/projects/{id}/kpi`).
  registerKpiDemo(routes);
  registerSalesDemo(routes);
  registerQuotesDemo(routes, links);
  registerOrderDraftDemo(routes, links);
  registerWarrantyDemo(routes);
  registerOrderNotesDemo(routes);
  registerFeedbackDemo(routes);
  registerMcpDemo(routes);
  // Đàn điện (VIEC-3): `/tasks/ep*` trước `/tasks/{id}` của Công việc và
  // thay `from-units` / `reopen` cũ của Kho.
  registerEpDemo(routes);
  // Phiếu dịch vụ + Giao hàng và lắp đặt (VIEC-4): `/kho/services*`,
  // `/kho/deliveries*` trước các đường `/kho/*` khác.
  // Báo cáo + Cài đặt công việc (VIEC-8): `/tasks/points/*` trước
  // `/tasks/{id}`, `/kho/workshop/*` trước các đường `/kho/*` khác.
  registerWorkReportsDemo(routes);
  registerWorkServicesDemo(routes);
  // Vật tư xưởng (VIEC-5): `/kho/materials*` trước các đường `/kho/*` khác.
  registerWorkMaterialsDemo(routes);
  // Tài liệu + Tệp (VIEC-7): `/customers/catalogs` trước `/customers/{id}`
  // của CRM; `/business-documents*`, `/drive/*`.
  registerWorkDocumentsDemo(routes);
  // Đơn chia đợt giao: đường riêng `/orders/so-022*`, trước `/orders/{id}`.
  registerOrderBatchesDemo(routes);
  // Hai đơn cùng khách để thử lịch thu, huỷ, gộp đơn (`so-025`, `so-026`).
  registerOrderMergeDemo(routes);
  // `/orders/money-accounts` phải đứng trước `/orders/{id}` của Nhập khẩu.
  registerKhoOrderDemo(routes);
  // Danh mục hàng (KHO-3): `GET /kho/catalog` sửa được — trước Nhập khẩu.
  registerKhoCatalogDemo(routes);
  registerImportDemo(routes);
  // Báo cáo kho + Danh sách kho (KHO-7): trước `/kho/units/{id}`.
  registerKhoReportsDemo(routes);
  // Tồn kho (KHO-1): `/kho/units*`, `/kho/items`, chuyển kho.
  registerKhoDemo(routes);
  // Nhập hàng (KHO-4): sổ Nhập kho, Mua trong nước, Nhập lẻ, Nhập tồn Excel.
  registerKhoInboundDemo(routes);
  // Chuyển kho · Kiểm kê · Điều chỉnh (KHO-5): sau sổ `/kho/docs` chung.
  registerKhoOpsDemo(routes);
  // Hàng đã giao · Khách trả · Hóa đơn VAT (KHO-6).
  registerKhoOutDemo(routes);
  registerChatDemo(routes);
  registerChatCallDemo(routes);
  // work trước crm: `/system-options/task-labels` (work) phải khớp trước
  // `/system-options/{id}` (crm).
  registerWorkDemo(routes, links);
  registerCrmDemo(routes, links);
  return routes;
}

/// Override cho bản demo: mạng giả, phiên đã đăng nhập sẵn (token chỉ nằm
/// trong RAM), tắt realtime (không có máy chủ socket nào).
Future<List<Override>> demoOverrides(SharedPreferences preferences) async {
  // Phiên khôi phục đọc workspace từ prefs: chọn sẵn workspace mẫu.
  await preferences.setString(StorageKeys.tenantId, demoTenantId);
  await preferences.setString(StorageKeys.tenantName, demoTenantName);

  final HttpClientAdapter adapter = DemoApiAdapter(buildDemoRoutes());
  return [
    httpClientAdapterProvider.overrideWithValue(adapter),
    secureStorageProvider.overrideWithValue(
      _MemorySecureStorage({
        StorageKeys.accessToken: 'demo-access-token',
        StorageKeys.refreshToken: 'demo-refresh-token',
      }),
    ),
    realtimeConfigProvider.overrideWithValue(const RealtimeConfig.disabled()),
    // Web không có WiFi/GPS: demo giả như đang bắt WiFi xưởng.
    punchSensorsProvider.overrideWithValue(const DemoPunchSensors()),
    // Gọi thoại: máy chủ, micro, WebRTC, báo hiệu đều giả (không socket).
    chatCallAudioProvider.overrideWithValue(const DemoCallAudio()),
    chatCallSignalProvider.overrideWithValue(demoCallSignal),
    chatCallRemoteProvider.overrideWith((_) => demoCallEvents.stream),
    chatCallRingerProvider.overrideWithValue(const DemoCallRinger()),
    // Web / demo không có màn gọi hệ thống (CallKit).
    chatSystemCallUiProvider.overrideWithValue(const NoSystemCallUi()),
  ];
}

/// Secure storage trong RAM: bản demo không ghi token nào xuống máy.
class _MemorySecureStorage extends FlutterSecureStorage {
  _MemorySecureStorage(Map<String, String> initial) : _values = {...initial};

  final Map<String, String> _values;

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => _values[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      _values.remove(key);
    } else {
      _values[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => _values.remove(key);
}
