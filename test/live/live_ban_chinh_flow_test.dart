import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/customers/data/customers_api.dart';
import 'package:omni_app/modules/customers/domain/customer.dart';
import 'package:omni_app/modules/finance/data/finance_api.dart';
import 'package:omni_app/modules/import/data/nk_api.dart';
import 'package:omni_app/modules/inventory/data/kho_api.dart';
import 'package:omni_app/modules/inventory/domain/kho_stock.dart';
import 'package:omni_app/modules/opportunities/data/opportunities_api.dart';
import 'package:omni_app/modules/opportunities/domain/opportunity.dart';
import 'package:omni_app/modules/orders/data/orders_api.dart';
import 'package:omni_app/modules/sales/data/sales_api.dart';
import 'package:omni_app/security/session/sales_policy.dart';

/// Kiểm thử luồng thật toàn bộ 4 phân hệ (Kho · Nhập khẩu · Bán hàng/Khách hàng ·
/// Tài chính) gọi trực tiếp các lớp API thật của app tới máy chủ Laravel cục bộ.
///
/// CHẠY:
/// ```
/// flutter test test/live/live_ban_chinh_flow_test.dart \
///   --dart-define=OMNI_LIVE_API=http://localhost:8000 \
///   --dart-define=OMNI_LIVE_TOKEN=<token> \
///   --dart-define=OMNI_LIVE_TENANT=<tenantId>
/// ```
const _base = String.fromEnvironment('OMNI_LIVE_API');
const _token = String.fromEnvironment('OMNI_LIVE_TOKEN');
const _tenant = String.fromEnvironment('OMNI_LIVE_TENANT');

void main() {
  if (_base.isEmpty || _token.isEmpty || _tenant.isEmpty) {
    test(
      'chưa khai OMNI_LIVE_API / OMNI_LIVE_TOKEN / OMNI_LIVE_TENANT — bỏ qua',
      () {},
      skip: 'Đặt --dart-define=OMNI_LIVE_API/TOKEN/TENANT để chạy luồng thật.',
    );
    return;
  }

  late ApiClient client;
  late KhoApi kho;
  late NkApi nk;
  late FinanceApi finance;
  late CustomersApi customers;
  late OpportunitiesApi opportunities;
  late OrdersApi orders;
  late SalesApi sales;

  setUpAll(() {
    client = ApiClient(
      Dio(
        BaseOptions(
          baseUrl: _base,
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer $_token',
            'X-Tenant-Id': _tenant,
          },
        ),
      ),
    );
    kho = KhoApi(client);
    nk = NkApi(client);
    finance = FinanceApi(client);
    customers = CustomersApi(client);
    opportunities = OpportunitiesApi(client);
    orders = OrdersApi(client);
    sales = SalesApi(client);
  });

  group('Luồng thật Kho (KhoApi)', () {
    test(
      'tải loại hàng, tổng hợp tồn, gom theo mã server & hàng cần gấp',
      () async {
        final kinds = await kho.kinds();
        expect(kinds, isNotEmpty);

        final summary = await kho.stockSummary(const KhoStockQuery());
        expect(summary.available + summary.reserved, greaterThanOrEqualTo(0));

        final page = await kho.stockUnits(const KhoStockQuery(), perPage: 10);
        expect(page.items, isNotEmpty);

        final grouped = await kho.stockUnitsGrouped(
          const KhoStockQuery(),
          perPage: 10,
        );
        expect(
          grouped,
          isNotNull,
          reason: 'GET /kho/units/grouped phải đọc được',
        );
        expect(grouped!.items, isNotEmpty);
        expect(grouped.total, greaterThan(0));
        expect(
          grouped.items.first.units,
          greaterThan(0),
          reason: 'Phải đọc trường total của server (không về 0)',
        );

        final urgent = await kho.urgentUnits();
        expect(
          urgent,
          isNotEmpty,
          reason: 'GET /kho/units/urgent phải đọc data.due_soon_unready',
        );
        expect(urgent.first.id, isNotEmpty);

        final detail = await kho.unit(page.items.first.id);
        expect(detail.unit.id, page.items.first.id);
      },
    );
  });

  group('Luồng thật Nhập khẩu & Tài chính (NkApi · FinanceApi)', () {
    test(
      'phân trang lô, chi tiết lô, báo cáo vận tải & lô chưa chốt giá vốn',
      () async {
        final lotsPage = await nk.listLotsPage(page: 1, perPage: 10);
        expect(lotsPage.lots, isNotEmpty);
        expect(lotsPage.total, greaterThanOrEqualTo(lotsPage.lots.length));

        final lot = await nk.lot(lotsPage.lots.first.id);
        expect(lot.id, lotsPage.lots.first.id);

        final ship = await nk.shipping();
        expect(ship.forwarders.length + ship.lots.length, greaterThan(0));

        final periods = await finance.fetchPeriods();
        expect(periods.unclosedLots, isNotEmpty);
        expect(periods.unclosedLots.first.code, isNotEmpty);
      },
    );
  });

  group('Luồng thật Bán hàng, Khách hàng, Cơ hội & Đơn hàng', () {
    test('đọc SalesPolicy từ /apps, SalesToday và SalesSummary thật', () async {
      final appsRes = await client.get('/apps');
      final rawPolicy = appsRes.object['sales_policy'];
      final policy = SalesPolicy.fromJson(rawPolicy);
      expect(policy.vatRates, isNotEmpty);

      final today = await sales.today();
      expect(today.unreadInboxCount, greaterThanOrEqualTo(0));

      final now = DateTime.now();
      final month = '${now.year}-${now.month.toString().padLeft(2, '0')}';
      final summary = await sales.summary(month);
      expect(summary.team.revenue, greaterThanOrEqualTo(0));
      expect(summary.team.pendingDeliveryRevenue, greaterThanOrEqualTo(0));
    });

    test(
      'Khách hàng B2B + custom fields + Cơ hội to-draft → dọn sạch',
      () async {
        final fields = await customers.customFields();
        expect(fields, isA<List>());

        final accounts = await customers.accounts(
          query: {'missing_info': '1', 'sort': 'revenue_12m_desc'},
          perPage: 10,
        );
        expect(accounts.items, isA<List<Customer>>());

        final stamp = DateTime.now().millisecondsSinceEpoch;
        final created = await customers.create(
          Customer(
            id: '',
            name: 'Khach Live E2E $stamp',
            phone: '09${(stamp % 100000000).toString().padLeft(8, '0')}',
            invoiceName: 'Cong ty TNHH Live $stamp',
            paymentTerms: 'Thanh toan 15 ngay',
            referrerName: 'Nguoi gioi thieu E2E',
            extra: const {'live_e2e': 'ok'},
          ),
        );
        expect(created.id, isNotEmpty);

        String? oppId;
        try {
          final reread = await customers.get(created.id);
          expect(reread.invoiceName, 'Cong ty TNHH Live $stamp');
          expect(reread.paymentTerms, 'Thanh toan 15 ngay');
          expect(reread.referrerName, 'Nguoi gioi thieu E2E');

          final sum = await customers.summary(created.id);
          expect(sum.revenueYtd, greaterThanOrEqualTo(0));

          final pipes = await opportunities.pipelines();
          if (pipes.pipelines.isNotEmpty &&
              pipes.pipelines.first.stages.isNotEmpty) {
            final stageCode = pipes.pipelines.first.stages.first.code;
            final opp = await opportunities.create(
              Opportunity(
                id: '',
                title: 'Co hoi Live E2E $stamp',
                stageCode: stageCode,
                customerId: created.id,
                value: 15000000,
              ),
            );
            oppId = opp.id;
            expect(opp.id, isNotEmpty);

            await opportunities.toOrderDraft(opp.id, replace: true);
          }
        } finally {
          if (oppId != null) {
            try {
              await opportunities.delete(oppId);
            } on Object {
              // Bỏ qua nếu đã xoá.
            }
          }
          try {
            await customers.delete(created.id);
          } on Object {
            // Bỏ qua nếu không xoá được.
          }
        }
      },
    );

    test('đọc danh sách đơn hàng và chi tiết OrderUnits thật', () async {
      final list = await orders.listOrders(perPage: 5);
      expect(list.items, isNotEmpty);
      final detail = await orders.orderUnits(list.items.first.id);
      expect(detail.code, isNotEmpty);
    });
  });
}
