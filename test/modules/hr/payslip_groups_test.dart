import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/hr/domain/hr_models.dart';
import 'package:omni_app/modules/hr/domain/payslip_groups.dart';

PayLine _l(String code) => PayLine(code: code, name: code, amount: 1);

void main() {
  test('gom theo nguồn, giữ thứ tự nhóm và dòng, bỏ nhóm rỗng', () {
    final out = groupIncome([
      _l('L'),
      _l('E'),
      _l('HH'),
      _l('N'),
      _l('kphone'),
      _l('R'),
    ]);
    expect(out.map((g) => g.$1), [
      PayslipGroup.base,
      PayslipGroup.allowance,
      PayslipGroup.commission,
    ]);
    expect(out[0].$2.map((l) => l.code), ['L', 'N']);
    expect(out[1].$2.map((l) => l.code), ['E', 'kphone', 'R']);
    expect(PayslipGroup.commission.source, 'Bán hàng');
    expect(payslipGroupOf('V'), PayslipGroup.kpi);
  });
}
