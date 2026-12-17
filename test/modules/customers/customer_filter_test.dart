import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/customers/application/customers_providers.dart';

/// Viên lọc và menu lọc khách gửi đúng tham số `GET /customers/accounts` hiểu.
void main() {
  Map<String, dynamic> of(CustomerQuickFilter q) =>
      CustomerFilter(quick: q).toQuery();

  test('mỗi viên lọc một tab và thứ tự của nó', () {
    expect(of(CustomerQuickFilter.all), {'sort': 'sales_12m'});
    expect(of(CustomerQuickFilter.dealer), {
      'tab': 'dealer',
      'sort': 'sales_12m',
    });
    // Máy chủ tự xếp nợ giảm dần.
    expect(of(CustomerQuickFilter.debt), {'tab': 'debt'});
    expect(of(CustomerQuickFilter.overLimit), {
      'tab': 'over_limit',
      'sort': 'debt',
    });
    expect(of(CustomerQuickFilter.fresh), {
      'tab': 'new_month',
      'sort': 'created',
      'sort_dir': 'desc',
    });
  });

  test('hạng, người phụ trách, chữ tìm đi cùng cả danh sách lẫn số đếm', () {
    const f = CustomerFilter(
      quick: CustomerQuickFilter.debt,
      tier: 'vang',
      owner: (id: 'u1', name: 'Minh'),
      search: 'lan',
    );
    expect(f.scopeQuery, {'search': 'lan', 'tier': 'vang', 'sale': 'u1'});
    expect(f.toQuery(), {...f.scopeQuery, 'tab': 'debt'});
    // Viên lọc không tính vào số trên nút lọc.
    expect(f.menuCount, 2);
    expect(const CustomerFilter().isFiltered, isFalse);
  });
}
