import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/apps/screen_menu_source.dart';
import 'app/omni_app.dart';
import 'core/module/customer_opportunities_section.dart';
import 'core/module/customer_picker.dart';
import 'core/module/customer_units_section.dart';
import 'core/module/extra_segment.dart';
import 'core/module/module_registry.dart';
import 'core/module/omni_module.dart';
import 'core/module/workshop_points.dart';
import 'core/nav/screen_menu.dart';
import 'core/storage/preferences_store.dart';
import 'demo/demo_app.dart';
import 'demo/demo_mode.dart';
import 'modules/auth/auth_module.dart';
import 'modules/auth/application/google_identity_gateway.dart';
import 'modules/auth/data/auth_api.dart';
import 'modules/auth/data/google_identity_service.dart';
import 'modules/channels/channels_module.dart';
import 'modules/chat/chat_module.dart';
import 'modules/claude/claude_module.dart';
import 'modules/customers/customers.dart' show pickCustomer;
import 'modules/customers/customers_module.dart';
import 'modules/dashboard/dashboard_module.dart';
import 'modules/finance/finance_module.dart';
import 'modules/feedback/feedback_module.dart';
import 'modules/import/import_module.dart';
import 'modules/hr/hr_module.dart';
import 'modules/inbox/inbox_module.dart';
import 'modules/inventory/inventory_module.dart';
import 'modules/kpi/kpi_module.dart';
import 'modules/orders/orders_module.dart';
import 'modules/notifications/notifications_module.dart';
import 'modules/opportunities/opportunities.dart'
    show opportunitiesCustomerSection, opportunitiesKhachSegment;
import 'modules/opportunities/opportunities_module.dart';
import 'modules/plans/plans.dart' show ApWorkshopPoints;
import 'modules/plans/plans_module.dart';
import 'modules/platform/platform_module.dart';
import 'modules/quotes/quotes_module.dart';
import 'modules/warranty/warranty.dart' show warrantyCustomerUnits;
import 'modules/warranty/warranty_module.dart';
import 'modules/sales/sales_module.dart';
import 'modules/settings/settings_module.dart';
import 'modules/tasks/tasks_module.dart';
import 'modules/team/team_module.dart';
import 'security/session/auth_gateway.dart';

/// Every module in the app, in navigation order.
///
/// This list is the *only* place features are wired together. Adding one is a
/// single line here plus its own folder — no shell edit, no router edit, no
/// central permission map, and nothing to remember in a second file.
const List<OmniModule> appModules = [
  AuthModule(),
  DashboardModule(),
  InboxModule(),
  ChatModule(),
  TasksModule(),
  PlansModule(),
  CustomersModule(),
  OpportunitiesModule(),
  FinanceModule(),
  InventoryModule(),
  OrdersModule(),
  QuotesModule(),
  WarrantyModule(),
  SalesModule(),
  HrModule(),
  KpiModule(),
  ImportModule(),
  TeamModule(),
  ChannelsModule(),
  NotificationsModule(),
  FeedbackModule(),
  ClaudeModule(),
  SettingsModule(),
  PlatformModule(),
];

Future<Widget> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Mặc định của Flutter là 1000 ảnh / 100 MB — quá rộng cho máy Android RAM
  // thấp. Ảnh đã giải mã nằm cả trong bộ nhớ lẫn heap GPU; hạ trần để hệ điều
  // hành đỡ phải giết app nền (và `didHaveMemoryPressure` xả sạch, xem OmniApp).
  PaintingBinding.instance.imageCache
    ..maximumSizeBytes = 60 << 20
    ..maximumSize = 300;

  try {
    await dotenv.load(fileName: '.env');
  } catch (_) {
    // `.env` is optional — `--dart-define` covers CI and release builds.
  }

  // Vietnamese date formatting is used on every list row.
  await initializeDateFormatting('vi_VN');

  // OFL đòi giấy phép đi kèm font khi phân phối. Font nằm trong gói app, nên
  // giấy phép cũng phải đọc được từ trong app — trang "Giấy phép" của Flutter.
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'Be Vietnam Pro',
    ], await rootBundle.loadString('assets/fonts/BeVietnamPro-OFL.txt'));
  });

  final preferences = await SharedPreferences.getInstance();

  return ProviderScope(
    overrides: [
      // Bản kiểm thử khép kín (`--dart-define=DEMO_MODE=true`): không đăng
      // nhập, dữ liệu mẫu trong RAM, không gọi API thật. Điều kiện phải là
      // hằng số ngay tại đây: bản phát hành mới bỏ được toàn bộ `lib/demo/`.
      if (kDemoMode) ...await demoOverrides(preferences),
      ...appOverrides(preferences),
    ],
    child: const OmniApp(),
  );
}

/// Mọi override của app. Tách khỏi [bootstrap] để bài kiểm bản demo dựng đúng
/// cây provider của app thật.
List<Override> appOverrides(SharedPreferences preferences) => [
  sharedPreferencesProvider.overrideWithValue(preferences),
  modulesProvider.overrideWithValue(appModules),
  // Đoạn Cơ hội của tab Khách: customers không import opportunities (sẽ
  // đóng vòng), nên đoạn được cắm vào đây.
  khachExtraSegmentProvider.overrideWithValue(opportunitiesKhachSegment),
  customerOpportunitiesSectionProvider.overrideWithValue(
    opportunitiesCustomerSection,
  ),
  // Đàn đã mua của hồ sơ khách: bảo hành đã import khách hàng.
  customerUnitsSectionProvider.overrideWithValue(warrantyCustomerUnits),
  // Ô chọn khách của Việc: tasks không import customers (customers → tasks).
  customerPickerProvider.overrideWithValue(pickCustomer),
  // Điểm cây Đàn cơ ở chi tiết việc: tasks không import plans.
  workshopPointsProvider.overrideWithValue(const ApWorkshopPoints()),
  // Cây màn của Góp ý: tầng app dựng từ khung ứng dụng, module chỉ đọc.
  screenMenuProvider.overrideWith((ref) => ref.watch(appScreenMenuProvider)),
  // Dependency inversion: `security` declares the gateway, `modules/auth`
  // implements it, and they meet here.
  authGatewayProvider.overrideWith((ref) => ref.watch(authApiProvider)),
  googleIdentityGatewayProvider.overrideWith(
    (ref) => ref.watch(googleIdentityServiceProvider),
  ),
];
