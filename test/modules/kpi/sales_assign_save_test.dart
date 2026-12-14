import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/kpi/application/kpi_providers.dart';
import 'package:omni_app/modules/kpi/application/kpi_settings.dart';
import 'package:omni_app/modules/kpi/data/kpi_api.dart';
import 'package:omni_app/modules/kpi/domain/kpi_config.dart';
import 'package:omni_app/modules/kpi/domain/kpi_models.dart';
import 'package:omni_app/modules/kpi/domain/kpi_permissions.dart';
import 'package:omni_app/modules/kpi/domain/sales_kpi_detail.dart';

/// Lượt lưu của trang Giao chỉ tiêu bán hàng (web `assign-drawer.tsx`): công
/// thức ghi vào `commission` + `score_cap`, KHÔNG ghi `reward` (máy chủ cộng
/// thưởng cũ + hoa hồng → một người nhận hai lần).
class _Api extends Fake implements KpiApi {
  final calls = <(String, Map<String, dynamic>)>[];
  String? onExists;

  static const oldReward = {
    'enabled': true,
    'mode': 'tiers',
    'metric': 'sales.profit',
    'tiers': [
      {'at': 1000, 'amount': 30, 'ramp': true},
    ],
    'cap': null,
  };

  @override
  Future<KpiTemplate> createTemplate(Map<String, dynamic> body) async {
    calls.add(('create', body));
    return KpiTemplate.fromJson({...body, 'id': 'tnew', 'version': 1});
  }

  @override
  Future<KpiTemplate> updateTemplate(
    String id,
    Map<String, dynamic> body,
    int version,
  ) async {
    calls.add(('update', body));
    return KpiTemplate.fromJson({...body, 'id': id, 'version': version + 1});
  }

  @override
  Future<KpiApplyResult> applyTemplate(
    String id, {
    required List<({String type, String id})> subjects,
    required List<String> periods,
    String onExists = 'skip',
  }) async {
    this.onExists = onExists;
    return const KpiApplyResult();
  }

  @override
  Future<KpiPlanConfig> planConfig(String id) async => KpiPlanConfig.fromJson({
    'plan': {
      'id': id,
      'version': 4,
      'subject': {'type': 'person', 'id': 'm1'},
      'title': null,
      'goals': [
        {'metric': 'sales.revenue_new', 'target': 90, 'weight': 50},
        {'metric': 'sales.revenue_old', 'target': 60, 'weight': 50},
      ],
      'reward': oldReward,
      'penalties': {'rules': <Object>[]},
      'split': null,
      'show': {'mine': true},
      'commission': null,
      'score_cap': null,
    },
  });

  @override
  Future<void> updatePlan(
    String id,
    Map<String, dynamic> config,
    int version,
  ) async => calls.add(('plan', config));

  @override
  Future<List<CrmTarget>> crmTargets(int year) async => const [];

  @override
  Future<void> upsertCrmTargets(
    String periodMonth,
    List<Map<String, dynamic>> items, {
    required bool withProfit,
  }) async => calls.add(('targets', {'items': items}));
}

final _c = {
  'lines': [
    {
      'metric': 'sales.profit',
      'mode': 'prog',
      'tiers': [
        {'from': 0, 'to': null, 'rate': 3},
      ],
    },
  ],
  'score_bonus': null,
  'target_bonus': [
    {'metric': 'sales.revenue', 'amount': 100},
    {'metric': 'sales.profit', 'amount': 200},
  ],
  'lead_bonus': null,
};

final _tpl = KpiTemplate.fromJson({
  'id': 't1',
  'name': 'Hoa hồng · Sale HN',
  'subject_type': 'person',
  'version': 3,
  'auto_next': true,
  'goals': [
    {'metric': 'sales.revenue', 'target': 150, 'weight': 100},
  ],
  'reward': _Api.oldReward,
});

const _row = KpiOverviewRow(
  planId: 'p1',
  subject: KpiSubject(type: 'person', id: 'm1', name: 'A'),
  score: 0,
  goals: [],
  source: 'crm',
  templateId: 't1',
);

SalesAssignInput _input({
  SalesAssignTarget target = const SalesAssignNew(),
  bool group = true,
  DetailDraft? detail,
  DetailDraft? initial,
  TargetPair revenue = (n: null, o: null),
  TargetPair profit = (n: null, o: null),
}) => SalesAssignInput(
  period: '2026-12',
  target: target,
  group: group,
  name: 'Sale HN',
  subjects: const ['m1'],
  userOf: const {'m1': 'u1'},
  split: false,
  revenue: revenue,
  profit: profit,
  autoNext: true,
  withProfit: true,
  commission: _c,
  scoreCap: 150,
  detail: detail ?? DetailDraft(),
  initialDetail: initial ?? DetailDraft(),
);

void main() {
  late _Api api;
  late ProviderContainer c;

  setUp(() {
    api = _Api();
    c = ProviderContainer(
      overrides: [
        kpiApiProvider.overrideWithValue(api),
        // Làm mới sau lưu không chạm phiên đăng nhập thật.
        kpiAccessProvider.overrideWithValue(const KpiAccess()),
      ],
    );
  });
  tearDown(() => c.dispose());

  Future<void> save(SalesAssignInput i) =>
      c.read(kpiSettingsActionsProvider).saveSalesAssign(i);

  test('sửa nhóm, không đụng bảng: giữ reward, ghi commission, on_exists '
      'reward', () async {
    final group = SalesGroup(_tpl, const SalesFormula(null, null), const [
      SalesMember(_row, SalesFormula(null, null), own: false),
    ]);
    await save(_input(target: SalesAssignGroup(group)));
    final (kind, body) = api.calls.single;
    expect(kind, 'update');
    expect(body['reward'], _Api.oldReward);
    expect(body['goals'], _tpl.goals);
    expect(body['score_cap'], 150);
    // Thưởng đạt chỉ tiêu lợi nhuận bị bỏ: mẫu không có mục tiêu lợi nhuận.
    expect(body['commission']['target_bonus'], [
      {'metric': 'sales.revenue', 'amount': 100},
    ]);
    expect(api.onExists, 'reward');
  });

  test(
    'nhóm mới: reward mặc định TẮT, bảng KPI bật → on_exists goals',
    () async {
      await save(
        _input(
          detail: suggestedDetail(withProfit: true),
          revenue: (n: 150000000, o: null),
          profit: (n: 35000000, o: null),
        ),
      );
      final create = api.calls.firstWhere((x) => x.$1 == 'create').$2;
      expect(create['reward']['enabled'], isFalse);
      expect(create['name'], 'Hoa hồng · Sale HN');
      expect((create['goals'] as List), hasLength(10));
      expect((create['goals'] as List).first, {
        'metric': 'sales.revenue',
        'target': 150000000,
        'weight': 35,
      });
      expect(create['commission']['target_bonus'], hasLength(2));
      expect(api.onExists, 'goals');
    },
  );

  test('một người: giữ reward của chỉ tiêu, gộp ô mới/cũ theo bảng', () async {
    final d = DetailDraft(
      on: true,
      rows: {
        'sales.revenue': DetailRow(weight: 40),
        'sales.orders': DetailRow(target: 10, weight: 60),
      },
    );
    await save(
      _input(
        target: SalesAssignPerson(
          SalesPerson(_row, const SalesFormula(null, null)),
        ),
        group: false,
        detail: d,
      ),
    );
    final (kind, body) = api.calls.single;
    expect(kind, 'plan');
    expect(body['reward'], _Api.oldReward);
    expect(body['score_cap'], 150);
    expect(body['goals'], [
      {'metric': 'sales.revenue_new', 'target': 90, 'weight': 20},
      {'metric': 'sales.revenue_old', 'target': 60, 'weight': 20},
      {'metric': 'sales.orders', 'target': 10, 'weight': 60},
    ]);
  });

  test('bảng sai → KpiInputError, chưa ghi gì', () async {
    final d = suggestedDetail(withProfit: true);
    d.rows['sales.orders'] = DetailRow(target: 5, weight: 10);
    final group = SalesGroup(_tpl, const SalesFormula(null, null), const []);
    await expectLater(
      save(_input(target: SalesAssignGroup(group), detail: d)),
      throwsA(isA<KpiInputError>()),
    );
    expect(api.calls, isEmpty);
  });
}
