import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/customers/application/customers_providers.dart';
import 'package:omni_app/modules/customers/domain/customer.dart';
import 'package:omni_app/modules/customers/domain/customer_field.dart';
import 'package:omni_app/modules/customers/domain/customer_summary.dart';
import 'package:omni_app/modules/orders/domain/order_merge.dart';
import 'package:omni_app/modules/orders/domain/order_units.dart';
import 'package:omni_app/modules/sales/domain/sales_summary.dart';
import 'package:omni_app/modules/sales/domain/sales_today.dart';
import 'package:omni_app/security/session/sales_policy.dart';

void main() {
  group('SalesPolicy Wave 1–3 governance fields', () {
    test('defaults remain backward-compatible when omitted', () {
      final p = SalesPolicy.fromJson(const {});
      expect(p.dormantDays, 90);
      expect(p.approvalMode, 'all');
      expect(p.belowFloorAction, 'approve');
      expect(p.belowCostAction, 'approve');
      expect(p.minDepositPct, 0);
      expect(p.minDepositVnd, 0);
      expect(p.blockDuplicatePhone, isFalse);
      expect(p.vatRates, const [0, 5, 8, 10]);
      expect(p.defaultVat, 8);
      expect(p.defaultMoneyAccountId, isNull);
      expect(p.blocksBelowFloor, isFalse);
      expect(p.blocksBelowCost, isFalse);
      expect(p.conditionalApproval, isFalse);
    });

    test('parses all 10 governance fields cleanly', () {
      final p = SalesPolicy.fromJson({
        'dormant_days': 60,
        'approval_mode': 'cond',
        'below_floor_action': 'block',
        'below_cost_action': 'block',
        'min_deposit_pct': 20,
        'min_deposit_vnd': 5000000,
        'block_duplicate_phone': true,
        'vat_rates': [0, 8, 10, 12],
        'default_vat': 10,
        'default_money_account_id': 'acc-1',
      });
      expect(p.dormantDays, 60);
      expect(p.approvalMode, 'cond');
      expect(p.blocksBelowFloor, isTrue);
      expect(p.blocksBelowCost, isTrue);
      expect(p.conditionalApproval, isTrue);
      expect(p.minDepositPct, 20);
      expect(p.minDepositVnd, 5000000);
      expect(p.blockDuplicatePhone, isTrue);
      expect(p.vatRates, const [0, 8, 10, 12]);
      expect(p.defaultVat, 10);
      expect(p.defaultMoneyAccountId, 'acc-1');
    });
  });

  group('MergeVat dynamic policy rates', () {
    test('forRates builds pills from tenant policy + always includes none', () {
      final list = MergeVat.forRates(const [0, 8, 10]);
      expect(list, const [
        MergeVat.zero,
        MergeVat.eight,
        MergeVat.ten,
        MergeVat.none,
      ]);
      expect(MergeVat.parse(10), MergeVat.ten);
      expect(MergeVat.parse('8'), MergeVat.eight);
      expect(MergeVat.parse('none'), MergeVat.none);
      expect(MergeVat.parse('unknown'), isNull);
    });
  });

  group('Customer B2B, custom fields, summary & filters', () {
    test('Customer parses B2B & metadata.extra and diffs cleanly on PUT', () {
      final loaded = Customer.fromJson({
        'id': 'c-1',
        'display_name': 'Công ty A',
        'invoice_name': 'CÔNG TY TNHH A',
        'payment_terms': 'Công nợ 30 ngày',
        'referrer_name': 'Anh Hùng',
        'metadata': {
          'extra': {'khu_vuc': 'Miền Bắc'},
        },
      });
      expect(loaded.invoiceName, 'CÔNG TY TNHH A');
      expect(loaded.paymentTerms, 'Công nợ 30 ngày');
      expect(loaded.referrerName, 'Anh Hùng');
      expect(loaded.extra, {'khu_vuc': 'Miền Bắc'});
      // No diff → empty payload
      expect(loaded.toPayload(), isEmpty);

      final edited = loaded.copyWith(paymentTerms: 'Trả ngay');
      expect(edited.toPayload(), {'payment_terms': 'Trả ngay'});

      // Blank POST does not emit empty B2B keys
      final blankPayload = Customer.blank().toPayload();
      expect(blankPayload.containsKey('invoice_name'), isFalse);
      expect(blankPayload.containsKey('payment_terms'), isFalse);
      expect(blankPayload.containsKey('referrer_name'), isFalse);
    });

    test('CustomerSummary parses revenue_ytd and avg_order_interval_days', () {
      final s = CustomerSummary.fromJson({
        'debt': 10000000,
        'revenue_12m': 250000000,
        'revenue_ytd': 180000000,
        'avg_order_interval_days': 45,
      });
      expect(s.revenueYtd, 180000000);
      expect(s.avgOrderIntervalDays, 45);
    });

    test('CustomerFilter supports missingInfo, 7 sorts & extraFilters', () {
      expect(CustomerSort.values.length, 7);
      const base = CustomerFilter();
      expect(base.menuCount, 0);
      const withTierOwner = CustomerFilter(
        tier: 'gold',
        owner: (id: 'u-1', name: 'An'),
      );
      expect(withTierOwner.menuCount, 2);
      final extended = withTierOwner.copyWith(
        missingInfo: true,
        sort: () => CustomerSort.debtDesc,
        extraFilters: const {'khu_vuc': 'Miền Nam'},
      );
      expect(extended.menuCount, 5);
    });

    test('CustomerCustomFieldDef parses select config list', () {
      final defs = CustomerCustomFieldDef.listOf([
        {
          'key': 'khu_vuc',
          'label': 'Khu vực',
          'type': 'select',
          'options': ['Miền Bắc', 'Miền Nam'],
          'filterable': true,
          'show_in_table': true,
        },
      ]);
      expect(defs.single.key, 'khu_vuc');
      expect(defs.single.filterable, isTrue);
      expect(defs.single.options, ['Miền Bắc', 'Miền Nam']);
    });
  });

  group('OrderUnits VAT & ship_to', () {
    test('OrderShipTo parses & formats summary cleanly', () {
      final s = OrderShipTo.parse({
        'name': 'Chị Hoa',
        'phone': '0909123456',
        'address': '123 Lê Lợi',
      });
      expect(s, isNotNull);
      expect(s!.summary, 'Chị Hoa · 0909123456 · 123 Lê Lợi');
      expect(OrderShipTo.parse({'name': '  ', 'phone': ''}), isNull);
    });

    test('OrderUnits.vatLabel handles none, dynamic %, incl, custom', () {
      const base = OrderUnits(code: 'DH-1', customerName: 'Khách', units: []);
      expect(base.vatLabel, 'Không xuất');
      expect(
        const OrderUnits(
          code: 'DH-1',
          customerName: 'Khách',
          units: [],
          vatMode: '10',
        ).vatLabel,
        'VAT 10%',
      );
      expect(
        const OrderUnits(
          code: 'DH-1',
          customerName: 'Khách',
          units: [],
          vatMode: 'incl',
          vatRate: 8,
        ).vatLabel,
        'Đã gồm VAT 8%',
      );
      expect(
        const OrderUnits(
          code: 'DH-1',
          customerName: 'Khách',
          units: [],
          vatMode: 'custom',
        ).vatLabel,
        'Tự nhập',
      );
    });
  });

  group('SalesToday & SalesSummary Wave 1–3 fields', () {
    test('SalesToday parses unread_inbox_count', () {
      final t = SalesToday.fromJson({
        'today': {'unread_inbox_count': 7, 'orders_waiting': 2},
      });
      expect(t.unreadInboxCount, 7);
    });

    test(
      'SalesSummary parses pending_delivery_revenue & cost_provisional',
      () {
        final s = SalesSummary.fromJson({
          'basis': 'delivered',
          'team': {
            'revenue': 100000000,
            'profit': 20000000,
            'pending_delivery_revenue': 35000000,
            'pending_delivery_profit': 7000000,
          },
          'people': [
            {
              'user_id': 'u-1',
              'name': 'Minh',
              'revenue': 100000000,
              'profit': 20000000,
              'pending_delivery_revenue': 35000000,
              'pending_delivery_profit': 7000000,
            },
          ],
          'recent_orders': [
            {
              'id': 'o-1',
              'code': 'DH-101',
              'customer_name': 'Khách A',
              'value': 50000000,
              'cost_provisional': true,
            },
          ],
        });
        expect(s.team.pendingDeliveryRevenue, 35000000);
        expect(s.team.pendingDeliveryProfit, 7000000);
        expect(s.people.single.pendingDeliveryRevenue, 35000000);
        expect(s.recentOrders.single.costProvisional, isTrue);
      },
    );
  });
}
