import '../demo_backend.dart';
import '../demo_seed.dart';
import 'crm_demo.dart';

/// Quyền của vai quản trị (chép danh sách từ `/auth/context` của API).
const _permissions = <String>[
  // Nhập khẩu (NK-2b): lô đọc ở /kho/lots; tiền lô + cược cần kho.cost, Lô
  // mới cần kho.write (NK-A).
  'kho.read',
  'kho.write',
  'kho.cost',
  // Xoá lô (NK-2, `DELETE /kho/lots/{id}`).
  'kho.settings',
  // Chốt giá vốn từ Chi phí nhập hàng (NK-5, `POST /kho/lots/{id}/close`).
  'kho.close',
  // Tồn kho (KHO-1): Sửa nhanh (`PUT /kho/units/{id}`), Thêm vào đơn từ
  // cây (`inventory.reserve` + `orders.write`).
  'kho.adjust',
  // Duyệt phiếu điều chỉnh (KHO-5, `kho.adjust.approve`).
  'kho.adjust.approve',
  'inventory.reserve',
  // Nhắn tin nội bộ (CN-3).
  'chat.use',
  'nk.read',
  'nk.write',
  // Xoá đại lý hải quan (NK-6, `DELETE /nk/forwarders/{id}`).
  'nk.settings',
  'analytics.dashboard.read',
  'analytics.reports.read',
  'analytics.executive.read',
  'analytics.sales_action.read',
  'crm.customers.read',
  'crm.customers.read.own',
  'crm.customers.read.team',
  'crm.customers.read.all',
  'crm.customers.create',
  'crm.customers.update',
  'crm.customers.delete',
  'crm.sales_opportunities.read',
  'crm.sales_opportunities.read.own',
  'crm.sales_opportunities.read.team',
  'crm.sales_opportunities.read.all',
  'crm.sales_opportunities.create',
  'crm.sales_opportunities.update',
  'crm.sales_opportunities.delete',
  'crm.interaction_logs.read',
  'crm.interaction_logs.read.own',
  'crm.interaction_logs.read.team',
  'crm.interaction_logs.read.all',
  'crm.interaction_logs.create',
  'crm.quotes.read',
  'crm.quotes.read.own',
  'crm.quotes.read.team',
  'crm.quotes.read.all',
  'crm.quotes.create',
  'crm.quotes.update',
  'crm.quotes.delete',
  'crm.quotes.approve',
  'crm.sales_overview.read',
  'crm.sales_overview.read.all',
  'crm.reminders.read',
  'crm.reminders.write',
  'orders.read',
  'orders.read.own',
  'orders.read.team',
  'orders.read.all',
  'orders.write',
  'orders.approve',
  'warranty.read',
  'warranty.write',
  'warranty.manage',
  'tasks.read',
  'tasks.write',
  'tasks.projects.manage.all',
  'inbox.read',
  'inbox.read.own',
  'inbox.write',
  'channels.read',
  'channels.read.own',
  'channels.write',
  'drive.read',
  'drive.write',
  'notifications.devices.manage',
  'system_options.read',
  // Góp ý và báo lỗi (08-GOP-Y §2.1): người dùng demo là quản lý.
  'feedback.report',
  'feedback.manage',
  // Kết nối Claude (MCP Đợt 4): dòng trạng thái ở Tài khoản, duyệt đề xuất.
  'mcp.use',
  'mcp.manage',
  'system_options.write',
  'membership.members.read',
  'membership.members.create',
  'membership.members.update',
  'membership.members.deactivate',
  'membership.org_memberships.read',
  'authorization.roles.read',
  'authorization.roles.assign',
  'authorization.roles.revoke',
  'authorization.permissions.read',
  'organization.org_units.read',
  'organization.org_units.create',
  'organization.org_units.update',
  'organization.org_units.delete',
  'finance.expenses',
  // Phiếu dịch vụ + Giao hàng và lắp đặt (VIEC-4).
  'work.services',
  'work.services.manage',
  'work.deliveries',
  'work.deliveries.manage',
  // Mốc thưởng xưởng (`PATCH /tenant/settings` nhánh `workshop`, VIEC-8).
  'tenant.tenants.update',
  // Nhân sự: thợ + quản đốc (bản demo `?vai=tho` bỏ quyền quản đốc).
  ..._hrSelf,
  ..._hrManager,
];

const _hrSelf = <String>[
  'hr.attendance.self',
  'hr.payslips.self',
  'kpi.team.self',
  // KPI dùng chung (omni-flow-docs/api/kpi-chung K6): KPI của tôi.
  'kpi.self',
];

const _hrManager = <String>[
  'hr.attendance.read',
  'hr.requests.approve',
  'hr.settings.manage',
  // KPI dùng chung: trưởng đội xem đội + ghi thưởng / phạt.
  'kpi.read',
  'kpi.manage',
  // Phân bổ chi phí tân trang: xem kỳ lương + chốt / mở chốt (VIEC-8).
  'hr.payroll.lock',
];

/// Web demo: `?vai=tho` trên đường dẫn = xem như thợ (không quyền quản đốc),
/// để chụp được cả hai thẻ Tổng quan từ cùng một bản dựng.
bool get _demoWorker => Uri.base.queryParameters['vai'] == 'tho';

/// Web demo: `?shell=1&doi=dien|co|hai|chua` = thợ của đội đó (menu gọn duyệt
/// 23/12/2026); quyền chép vai `worker` của API. Khác `?vai=tho`: vai đó giữ
/// đủ quyền bán hàng, kho.
String? get _demoTeam => Uri.base.queryParameters['doi'];

/// Mục `hidden_items` theo đội, như API: bảng đội khác, Việc lẻ của thợ.
Set<String> get demoHiddenItems => switch (_demoTeam) {
  'dien' => const {'ap_refurb', 'loose_tasks'},
  'co' => const {'ep_refurb', 'loose_tasks'},
  'hai' => const {'loose_tasks'},
  'chua' => const {'ap_refurb', 'ep_refurb', 'loose_tasks'},
  _ => const {},
};

const _workerPermissions = <String>[
  'hr.payslips.self',
  'hr.attendance.self',
  'kpi.self',
  'tasks.read',
  'tasks.write',
  'chat.use',
  'notifications.devices.manage',
];

List<String> get _demoPermissions => _demoTeam != null
    ? _workerPermissions
    : _demoWorker
    ? [
        for (final p in _permissions)
          if (!_hrManager.contains(p)) p,
      ]
    : _permissions;

bool get _demoShell => Uri.base.queryParameters['shell'] == '1';

/// Giữ hàng đơn chưa cọc (08-GOP-Y §1.2) theo `?giu=`: `khong` = Không giới
/// hạn, số = chặn N ngày, thiếu = công ty chưa đặt (7 ngày, không chặn).
Map<String, Object?> get _demoSalesPolicy => {
  ..._demoHoldPolicy,
  'customer_tiers': demoCustomerTiers,
};

Map<String, Object?> get _demoHoldPolicy {
  final v = Uri.base.queryParameters['giu'];
  if (v == 'khong') {
    return {'unpaid_hold_days': null, 'unpaid_hold_capped': false};
  }
  final n = int.tryParse(v ?? '');
  return n != null && n > 0
      ? {'unpaid_hold_days': n, 'unpaid_hold_capped': true}
      : {'unpaid_hold_days': 7, 'unpaid_hold_capped': false};
}

const _capabilities = <String>[
  'tasks.pin',
  'tasks.lock',
  'tasks.follow',
  'tasks.assigned_by',
  'tasks.completed_at',
  'projects.favorite',
  'projects.transfer_owner',
  'system_options.task_labels',
  'tasks.copy',
  'tasks.reminders',
  'tasks.checklist_move',
  'tasks.subtask_fields',
  'tasks.comment_attachments',
  'inbox.block',
  'inbox.mute',
  'inbox.outbound_capabilities',
  'inbox.message_search',
  'projects.member_names',
  'tasks.copy_options',
  'tasks.points',
  'sales.unpaid_hold_policy',
  'feedback.core',
  'kpi.team',
  'kpi.core',
  // Thanh KPI + Giao KPI theo bảng (Đàn cơ, Đàn điện).
  'kpi.board',
  // Lợi nhuận trong chỉ tiêu bán hàng (Bảng KPI chi tiết, % lợi nhuận).
  'crm.kpi_profit',
  'hr.attendance',
  'hr.payroll',
  'nhap_khau',
  // Nhập khẩu Đợt 4: ô "Giá trên invoice (¥)" của form lô (NK-2).
  'nk.dot4',
  'chat',
];

Map<String, dynamic> get _tokens => {
  'access_token': 'demo-access-token',
  'refresh_token': 'demo-refresh-token',
  'token_type': 'Bearer',
  'expires_in': 3600 * 24,
};

/// Đăng nhập / phiên / workspace. Mọi đăng nhập đều được nhận: bản demo không
/// có tài khoản thật nào để kiểm.
void registerAuthDemo(DemoRoutes r) {
  r.post('/auth/login', (_) => ok(_tokens));
  r.post('/auth/sso/google', (_) => ok(_tokens));
  r.post('/auth/refresh', (_) => ok(_tokens));
  r.post('/auth/switch-tenant', (_) => ok(_tokens));
  r.post('/auth/logout', (_) => noContent);
  r.post('/auth/register', (_) => ok(_tokens));
  r.post('/auth/forgot-password', (_) => noContent);

  r.get(
    '/auth/tenants',
    (_) => ok([
      {
        'tenant': {
          'id': demoTenantId,
          'name': demoTenantName,
          'code': 'cua-hang-mau',
          'settings': {'plan_label': 'Dùng thử'},
        },
        'membership': {
          'id': demoMembershipId,
          'status': 'active',
          'member_count': demoPeople.length,
        },
      },
    ]),
  );

  r.get(
    '/auth/me',
    (_) => ok({
      'actor_type': 'user',
      'token_type': 'access',
      'user': demoMe.toUserJson(),
      'has_password': true,
      'is_delegated': false,
      'is_platform_admin': false,
    }),
  );

  r.get(
    '/auth/context',
    (_) => ok({
      'actor': {'id': demoMeId, 'type': 'user'},
      'tenant': {
        'id': demoTenantId,
        'name': demoTenantName,
        'code': 'cua-hang-mau',
        'settings': <String, dynamic>{},
      },
      'membership': {
        'id': demoMembershipId,
        'member_type': 'employee',
        'status': 'active',
      },
      'roles': [
        {'id': 'role-admin', 'slug': 'admin', 'name': 'Quản trị'},
      ],
      'permissions': _demoPermissions,
      'sales_policy': _demoSalesPolicy,
      'features': {
        'dashboard': true,
        'inbox': true,
        'customers': true,
        'leads': true,
        'opportunities': true,
        'quotes': true,
        'crm_overview': true,
        'crm_sales_action': true,
        'crm_activity_log': true,
        'crm_reminders': true,
        'crm_documents': true,
        'orders': true,
        'tasks': true,
        'reports': true,
        'channels': true,
        'settings': true,
        'finance': true,
        // `?kpi=tat` = KPI dùng chung tắt.
        'kpi': Uri.base.queryParameters['kpi'] != 'tat',
        'hr_attendance': true,
        'hr_payroll': true,
        'kho_moi': true,
        'nhap_khau': true,
        // `?chat=tat` trên đường dẫn = cờ tắt (chụp màn "Nhắn tin chưa bật").
        'chat': Uri.base.queryParameters['chat'] != 'tat',
        // Gọi thoại 1-1 (`?goi=tat` = cờ tắt, không có nút gọi).
        'chat_call': Uri.base.queryParameters['goi'] != 'tat',
        // `?shell=1` = bật khung ứng dụng (Bàn làm việc + màn Ứng dụng) để
        // chụp lối vào Nhắn tin; mặc định demo vẫn là khung cũ.
        'app_shell': _demoShell,
        'app_feedback': true,
      },
      'api_capabilities': [
        ..._capabilities,
        if (_demoShell) ...[
          'apps.manifest',
          'kho',
          'kho.dot3a',
          // Ngày phiếu, người mua, tệp của phiếu điều chỉnh (KHO-5).
          'kho.dot4',
          // Nhập tồn từ Excel (KHO-4).
          'kho.nhap-ton',
          // Xuất hóa đơn VAT (KHO-6).
          'kho.invoices',
          // Phiếu dịch vụ, Giao hàng và lắp đặt (VIEC-4).
          'kho.services',
          'kho.deliveries',
          // Vật tư xưởng (VIEC-5).
          'kho.materials',
          // Năng suất xưởng, Phân bổ chi phí tân trang (VIEC-8).
          'kho.productivity',
          'kho.allocation',
        ],
      ],
    }),
  );

  // Bản khai báo ứng dụng (chỉ dùng khi `?shell=1`): chép
  // `omni-flow-api/modules/FeatureFlag/config/apps.php` (bỏ nhóm cài đặt —
  // app không dùng) để chụp ngăn menu đủ nhóm như web.
  r.get(
    '/apps',
    (_) => ok({
      'shell': true,
      'hidden_items': demoHiddenItems.toList(),
      'home': [
        'dashboard',
        'sales_actions',
        'reminders',
        'notifications',
        'chat',
      ],
      'apps': [
        {
          'key': 'sales',
          'name': 'Bán hàng',
          'order': 0,
          'enabled': true,
          'items': [
            {'key': 'inbox'},
            {'key': 'customers'},
            {'key': 'leads'},
            {'key': 'opportunities'},
            {'key': 'quotes'},
            {'key': 'orders'},
            {'key': 'sales_preorders'},
            {'key': 'sales_warranty'},
            {'key': 'sales_stock'},
            {'key': 'sales_process'},
            {'key': 'sales_overview', 'group': 'reports'},
            {'key': 'reports', 'group': 'reports'},
            {'key': 'activity_log', 'group': 'reports'},
            {'key': 'sales_settings', 'group': 'settings'},
          ],
        },
        {
          'key': 'stock',
          'name': 'Kho',
          'order': 1,
          'enabled': true,
          'items': [
            {'key': 'inventory_lots'},
            {'key': 'inventory_stock'},
            {'key': 'inventory_reservations'},
            {'key': 'inventory_delivered'},
            {'key': 'kho_stock'},
            {'key': 'kho_new_goods'},
            {'key': 'kho_catalog'},
            {'key': 'kho_in'},
            {'key': 'kho_purchases'},
            {'key': 'kho_lots'},
            {'key': 'kho_suppliers'},
            {'key': 'kho_costs'},
            {'key': 'kho_moves'},
            {'key': 'kho_counts'},
            {'key': 'kho_adjust'},
            {'key': 'kho_out'},
            {'key': 'kho_returns'},
            {'key': 'kho_vat'},
            {'key': 'kho_nxt', 'group': 'reports'},
            {'key': 'kho_card', 'group': 'reports'},
            {'key': 'kho_aged', 'group': 'reports'},
            {'key': 'kho_flow', 'group': 'reports'},
            // API để Danh sách kho ở `group: settings`; app vẽ trong nhóm
            // Danh mục như web (KHO-7).
            {'key': 'kho_warehouses', 'group': 'settings'},
          ],
        },
        {
          'key': 'work',
          'name': 'Xưởng',
          'order': 2,
          'enabled': true,
          'items': [
            // Chép `apps.php` (VIEC-1): mục chưa có màn app tự ẩn.
            {'key': 'ap_refurb'},
            {'key': 'ep_refurb'},
            {'key': 'loose_tasks'},
            {'key': 'work_services'},
            {'key': 'work_deliveries'},
            {'key': 'work_materials'},
            {'key': 'archived_tasks'},
            {'key': 'documents'},
            {'key': 'drive'},
            {'key': 'work_reports', 'group': 'reports'},
            {'key': 'work_productivity', 'group': 'reports'},
            {'key': 'work_settings', 'group': 'settings'},
          ],
        },
        {
          'key': 'import',
          'name': 'Nhập khẩu',
          'order': 3,
          'enabled': true,
          'items': [
            {'key': 'nk_track'},
            {'key': 'nk_process'},
            {'key': 'nk_lots'},
            {'key': 'nk_suppliers'},
            {'key': 'nk_costs'},
            {'key': 'nk_forwarders'},
            {'key': 'nk_customs'},
            {'key': 'nk_shipping'},
            {'key': 'nk_fx', 'group': 'reports'},
            {'key': 'nk_supplier_report', 'group': 'reports'},
          ],
        },
        {
          'key': 'finance',
          'name': 'Tài chính',
          'order': 4,
          'enabled': true,
          'items': [
            {'key': 'finance_cash'},
            {'key': 'finance_expenses'},
            {'key': 'finance_summary'},
            {'key': 'finance_lots'},
            {'key': 'finance_report', 'group': 'reports'},
          ],
        },
        {
          'key': 'hr',
          'name': 'Nhân sự',
          'order': 5,
          'enabled': true,
          'items': [
            {'key': 'hr_timesheet'},
            {'key': 'hr_requests'},
            {'key': 'kpi'},
            {'key': 'hr_payroll'},
            {'key': 'hr_staff'},
            {'key': 'hr_clock'},
            {'key': 'hr_workshop_today'},
            {'key': 'hr_approvals'},
            {'key': 'hr_payslip'},
            {'key': 'hr_settings', 'group': 'settings'},
          ],
        },
        {
          'key': 'system',
          'name': 'Hệ thống',
          'order': 6,
          'enabled': true,
          'items': [
            {'key': 'settings'},
            {'key': 'audit_log'},
            {'key': 'staff'},
            {'key': 'feedback'},
          ],
        },
      ],
    }),
  );

  // Tự phục vụ ở màn Cài đặt: nhận rồi trả lại người dùng hiện tại.
  for (final path in const [
    '/auth/locale',
    '/auth/notification-prefs',
    '/auth/appearance',
  ]) {
    r.put(path, (_) => ok(demoMe.toUserJson()));
  }
  r.post('/auth/avatar', (_) => ok(demoMe.toUserJson()));
  r.delete('/auth/avatar', (_) => ok(demoMe.toUserJson()));
  r.delete(
    '/auth/account',
    (_) => unprocessable('Bản demo không xoá được tài khoản.'),
  );

  // Đăng ký nhận thông báo đẩy: không gửi gì ở bản demo.
  r.post('/devices/push-tokens', (_) => ok(<String, dynamic>{}));
  r.delete('/devices/push-tokens', (_) => noContent);
}
