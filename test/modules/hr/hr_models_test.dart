import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/app/apps/app_shell_layout.dart';
import 'package:omni_app/modules/hr/domain/hr_permissions.dart';
import 'package:omni_app/modules/hr/hr_module.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';

void main() {
  group('cờ + khả năng + quyền', () {
    Session session({
      Set<String> perms = const {'hr.attendance.self', 'hr.payslips.self'},
      Map<String, bool> features = const {
        'hr_attendance': true,
        'hr_payroll': true,
      },
      Set<String> caps = const {'hr.attendance', 'hr.payroll'},
    }) => Session(
      status: SessionStatus.authenticated,
      policy: AccessPolicy(perms),
      features: features,
      apiCapabilities: caps,
    );

    test('đủ ba điều mới hiện', () {
      final a = HrAccess.of(session());
      expect(a.clock, isTrue);
      expect(a.payslips, isTrue);
      expect(a.workshop, isFalse);
    });

    test('cờ tắt / API cũ / thiếu quyền → ẩn', () {
      expect(
        HrAccess.of(session(features: const {'hr_attendance': false})).clock,
        isFalse,
      );
      expect(HrAccess.of(session(caps: const {})).clock, isFalse);
      expect(HrAccess.of(session(perms: const {})).clock, isFalse);
    });
  });

  group('khung ứng dụng', () {
    test('mọi khoá hr_* trỏ tới route Nhân sự có thật, nhãn tab ≤ 9', () {
      final routes = {for (final r in const HrModule().routes()) r.name};
      const keys = [
        'hr_clock',
        'hr_timesheet',
        'hr_requests',
        'hr_payslip',
        'hr_workshop_today',
        'hr_approvals',
      ];
      for (final k in keys) {
        final spec = appItemSpecs[k];
        expect(spec, isNotNull, reason: k);
        expect(routes, contains(spec!.routeName), reason: k);
        final label = tabLabels[spec.routeName];
        expect(label, isNotNull, reason: k);
        expect(label!.length, lessThanOrEqualTo(maxTabLabelLength), reason: k);
      }
      expect(tabLabels['hr.clock'], 'Chấm công');
      expect(tabLabels['hr.timesheet'], 'Công');
      expect(tabLabels['hr.requests'], 'Đơn từ');
      expect(tabLabels['hr.payslip'], 'Lương');
    });

    test('mục điều hướng mang cờ + khả năng API', () {
      for (final e in const HrModule().navEntries()) {
        expect(e.feature, isNotNull, reason: e.routeName);
        expect(e.capabilities, isNotEmpty, reason: e.routeName);
      }
    });
  });
}
