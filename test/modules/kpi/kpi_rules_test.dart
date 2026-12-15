import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/kpi/domain/kpi_config.dart';
import 'package:omni_app/modules/kpi/domain/kpi_rules.dart';

/// Luật KPI đội thợ sửa trên app (artifact duyệt 10/12/2026): bộ toán chia
/// khớp API/web bằng vector chung, và mọi lần sửa giữ nguyên khoá chưa biết.
void main() {
  group('chia quỹ: vector chung với API (kpi-team-vectors.json)', () {
    final cases =
        (jsonDecode(
                  File(
                    'test/fixtures/kpi-team-vectors.json',
                  ).readAsStringSync(),
                )
                as Map<String, dynamic>)['cases']
            as List;
    const mode = {
      'pct': 'percent',
      'coef_person': 'coefficient',
      'coef_squad': 'squad',
    };
    for (final c in cases.cast<Map<String, dynamic>>()) {
      test(c['name'] as String, () {
        final split = Map<String, dynamic>.from(
          (c['config'] as Map)['split'] as Map,
        );
        split['mode'] = mode[split['mode']] ?? split['mode'];
        final expect_ = c['expect'] as Map<String, dynamic>;
        final days = ((c['measures'] as Map)['workdays'] as Map? ?? const {})
            .map((k, v) => MapEntry('$k', (v as num).toDouble()));
        final res = kpiSplitPreview(
          KpiSplitCfg.fromJson(split),
          expect_['pool'] as int,
          days,
        );
        expect([for (final r in res.rows) r.amount], expect_['amounts']);
      });
    }
  });

  final config = <String, dynamic>{
    'title': null,
    'goals': [
      {'metric': kpiCountingMetric, 'target': 50, 'weight': 100},
    ],
    'reward': {
      'enabled': true,
      'mode': 'tiers',
      'metric': kpiCountingMetric,
      'tiers': [
        {'at': 30, 'amount': 3500000, 'ramp': true},
      ],
      'cap': null,
    },
    'penalties': {
      'rules': [
        {'kind': 'late', 'amount': 100000},
      ],
      'pct_on': true,
      'pct': [
        {'over': 3, 'cut': 10},
      ],
      'cap_pct': 30,
    },
    'split': {
      'mode': 'coefficient',
      'workday': true,
      'std_days': 26,
      'round': 1000,
      'squads': [
        {'id': 'sq1', 'name': 'Tổ A', 'k': 1.5},
      ],
      'members': [
        {
          'membership_id': 'm1',
          'squad_id': 'sq1',
          'weight': 1.2,
          'override_k': null,
          'note': 'giữ',
        },
        {
          'membership_id': 'm2',
          'squad_id': null,
          'weight': 1,
          'override_k': null,
        },
      ],
    },
    'show': {'mine': true, 'rank_names': false},
    'future_key': {'x': 1},
  };

  test('sửa chỉ tiêu / chia / lỗi giữ nguyên khoá chưa biết', () {
    final r = KpiRules(config, subjectType: 'team')
        .withTarget(60)
        .withSplit(
          KpiSplitCfg.fromJson(
            config['split'] as Map<String, dynamic>,
          ).copyWith(mode: 'percent', round: 1).withWeight('m2', 40),
        )
        .withPenalties(
          KpiPenaltiesCfg.fromJson(config['penalties'] as Map<String, dynamic>)
              .withRules(const [
                KpiPenaltyRuleCfg(kind: 'late', amount: 100000),
                KpiPenaltyRuleCfg(kind: 'customer_defect', amount: 300000),
              ])
              .withCap(20),
        );
    final out = r.config;
    expect(out['future_key'], {'x': 1});
    expect((out['goals'] as List).first['target'], 60);
    final split = out['split'] as Map;
    expect(split['mode'], 'percent');
    expect(split['round'], 1);
    expect(split['squads'], hasLength(1));
    final members = split['members'] as List;
    expect(members.first['note'], 'giữ');
    expect(members.first['weight'], 1.2);
    expect(members.last['weight'], 40);
    final pen = out['penalties'] as Map;
    // Mục mới nối sau mục đang có (danh sách tự đặt); luôn gửi `per`.
    expect(pen['rules'], [
      {'kind': 'late', 'amount': 100000, 'per': 'error'},
      {'kind': 'customer_defect', 'amount': 300000, 'per': 'error'},
    ]);
    expect(pen['pct_on'], isTrue);
    expect(pen['pct'], hasLength(1));
    expect(pen['cap_pct'], 20);
    // Bản gốc không đổi theo.
    expect((config['goals'] as List).first['target'], 50);
  });

  test('chia theo tổ: hệ số tổ, hệ số riêng thay tổ', () {
    final s = KpiSplitCfg.fromJson({
      'mode': 'squad',
      'workday': false,
      'round': 1,
      'squads': [
        {'id': 'a', 'k': 2},
        {'id': 'b', 'k': 1},
      ],
      'members': [
        {'membership_id': 'x', 'squad_id': 'a'},
        {'membership_id': 'y', 'squad_id': 'b', 'override_k': 3},
      ],
    });
    final res = kpiSplitPreview(s, 1000, const {});
    expect([for (final r in res.rows) r.base], [2, 3]);
    expect([for (final r in res.rows) r.amount], [400, 600]);
    expect(s.modes, ['percent', 'coefficient', 'squad']);
    // Nhóm tự đặt (Đợt C): "Theo nhóm" luôn chọn được, thêm nhóm tại chỗ.
    expect(KpiSplitCfg.fromJson(const {'mode': 'percent'}).modes, [
      'percent',
      'coefficient',
      'squad',
    ]);
  });

  group('nhóm chia thưởng tự đặt (API #327)', () {
    test('thêm / đổi tên / xoá giữ mã, toJson đủ id-name-k', () {
      var s = KpiSplitCfg.fromJson(const {
        'mode': 'squad',
        'squads': [
          {'id': 'sq_a', 'name': 'Tổ trưởng', 'k': 1.5},
        ],
        'members': [
          {'membership_id': 'x', 'squad_id': 'sq_a'},
        ],
      });
      s = s.addSquad('Thợ chính', 1.2, random: Random(1));
      final id = s.squads.last.id;
      expect(id, matches(RegExp(r'^sq_[a-z0-9]{8}$')));
      s = s.updateSquad(id, name: 'Thợ chính 2').withMemberSquad('y', id);
      expect(s.squads.last.id, id);
      expect(s.toJson()['squads'], [
        {'id': 'sq_a', 'name': 'Tổ trưởng', 'k': 1.5},
        {'id': id, 'name': 'Thợ chính 2', 'k': 1.2},
      ]);
      expect((s.toJson()['members'] as List).last['squad_id'], id);
      // Xoá nhóm: người trong nhóm về "chưa có nhóm" (API báo sai nếu còn trỏ).
      s = s.removeSquad('sq_a');
      expect((s.toJson()['members'] as List).first['squad_id'], isNull);
      expect(s.problem, isNull);
      expect(s.removeSquad(id).problem, contains('ít nhất một nhóm'));
    });
  });

  group('mục trừ tự đặt (API #327)', () {
    test('mã c_ tự sinh, tên + cách tính đi đủ vào toJson', () {
      var p = const KpiPenaltiesCfg().addCustom(
        'Khách phản hồi không đạt',
        5,
        'pct',
        random: Random(2),
      );
      final kind = p.rules.single.kind;
      expect(kpiIsCustomKind(kind), isTrue);
      expect(p.toJson()['rules'], [
        {
          'kind': kind,
          'amount': 5,
          'name': 'Khách phản hồi không đạt',
          'per': 'pct',
        },
      ]);
      // Đổi tên giữ nguyên mã.
      p = p.update(p.rules.single.copyWith(name: 'Phản hồi kém'));
      expect(p.rules.single.kind, kind);
      // Đọc lại từ JSON: không mất tên / cách tính.
      final back = KpiPenaltiesCfg.fromJson(p.toJson());
      expect(back.rules.single.name, 'Phản hồi kém');
      expect(back.rules.single.per, 'pct');
      expect(p.remove(kind).rules, isEmpty);
    });

    test('lỗi trước khi gửi: thiếu tên, lặp, % > 100', () {
      KpiPenaltiesCfg of(List<Map<String, dynamic>> rules) =>
          KpiPenaltiesCfg.fromJson({'rules': rules});
      expect(
        of([
          {'kind': 'c_abcd1', 'amount': 1},
        ]).problem,
        contains('cần tên'),
      );
      expect(
        of([
          {'kind': 'late', 'amount': 1},
          {'kind': 'late', 'amount': 2},
        ]).problem,
        contains('lặp'),
      );
      expect(
        of([
          {'kind': 'c_abcd1', 'amount': 150, 'name': 'X', 'per': 'pct'},
        ]).problem,
        contains('không quá 100'),
      );
      expect(
        KpiRules({
          'penalties': {
            'rules': [
              {'kind': 'c_abcd1', 'amount': 1},
            ],
          },
        }, subjectType: 'team').problem,
        contains('cần tên'),
      );
    });
  });

  test('bỏ hết loại lỗi', () {
    final p = KpiPenaltiesCfg.fromJson(
      config['penalties'] as Map<String, dynamic>,
    ).withRules(const []);
    expect(p.amounts, isEmpty);
    expect(p.toJson()['rules'], isEmpty);
  });

  group('cột đếm cây', () {
    const project = KpiProject(
      id: 'p1',
      name: 'Xưởng đàn điện',
      sections: [
        (id: 's1', name: 'Chờ làm', approval: false),
        (id: 's4', name: 'Xong', approval: true),
      ],
    );

    test('thêm kế hoạch chọn sẵn giai đoạn duyệt (theo cờ, không theo tên); '
        'bỏ thì bỏ cột của nó', () {
      final on = const KpiCountingCfg().toggleProject(project);
      expect(on.projectIds, ['p1']);
      expect(on.sectionIds, ['s4']);
      expect(on.problem, isNull);
      final off = on.toggleSection('s1').toggleProject(project);
      expect(off.projectIds, isEmpty);
      expect(off.sectionIds, isEmpty);
      expect(off.problem, 'Chọn cả kế hoạch và cột đếm.');
    });

    test('không ai duyệt → báo; cùng cột khác thứ tự → không đếm lại', () {
      final c = const KpiCountingCfg(
        projectIds: ['p1', 'p2'],
        sectionIds: ['s4'],
      ).copyWith(admin: false, qc: false);
      expect(c.problem, 'Chọn ít nhất một người được duyệt.');
      expect(
        KpiCountingCfg.same(
          const KpiCountingCfg(projectIds: ['p1', 'p2'], sectionIds: ['a']),
          const KpiCountingCfg(projectIds: ['p2', 'p1'], sectionIds: ['a']),
        ),
        isTrue,
      );
      expect(KpiCountingCfg.same(null, const KpiCountingCfg()), isFalse);
    });

    test(
      'bộ luật: cột đếm thiếu chặn lưu; chỉ tiêu người không có cột đếm',
      () {
        final team = KpiRules(
          config,
          subjectType: 'team',
        ).withCounting(const KpiCountingCfg());
        expect(team.canCount, isTrue);
        expect(team.problem, 'Chọn cả kế hoạch và cột đếm.');
        expect(team.config['counting'], isA<Map<String, dynamic>>());
        expect(team.withCounting(null).config['counting'], isNull);
        expect(
          KpiRules(config, subjectType: 'person').withCounting(null).canCount,
          isFalse,
        );
      },
    );
  });

  test('mức thưởng: tiền mức sau nhỏ hơn mức trước → báo', () {
    final r = KpiRules(config, subjectType: 'team').withReward(
      const KpiRewardCfg(
        enabled: true,
        metric: kpiCountingMetric,
        tiers: [
          KpiTierCfg(at: 30, amount: 3500000),
          KpiTierCfg(at: 40, amount: 3000000),
        ],
      ),
    );
    expect(r.problem, 'Tiền thưởng mức sau không được nhỏ hơn mức trước.');
  });

  test('chỉ tiêu tháng: ngày công đang dùng lấy từ bảng chia của API', () {
    final p = KpiPlanConfig.fromJson({
      'plan': {
        ...config,
        'id': 'p',
        'version': 3,
        'period': '2026-12',
        'subject': {'type': 'team', 'id': 't1'},
        'subject_name': 'Đội đàn điện',
        'workdays': [
          {'membership_id': 'm1', 'days': 20, 'reason': 'tay'},
        ],
      },
      'closed': null,
      'result': {
        'reward': {'gross': 5900000},
        'deductions': {'deducted': 300000},
        'bonus': 0,
        'pool': 5600000,
        'payouts': [
          {'membership_id': 'm1', 'workdays': 24},
          {'membership_id': 'm2', 'workdays': null},
        ],
      },
      'members': [
        {'membership_id': 'm1', 'name': 'Nam'},
      ],
    });
    expect(p.workdays, {'m1': 24.0});
    expect(p.pool, 5600000);
    expect(p.gross - p.deducted, p.pool);
    expect(p.members.single.name, 'Nam');
    expect(p.config.containsKey('workdays'), isFalse);
    expect(p.config['future_key'], isNull);
  });
}
