import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/opportunities/data/opportunities_api.dart';
import 'package:omni_app/modules/opportunities/domain/opportunity.dart';
import 'package:omni_app/modules/opportunities/domain/pipeline_catalog.dart';
import 'package:omni_app/modules/opportunities/presentation/widgets/stage_picker_sheet.dart';

/// Bản Chính 6A: chọn giai đoạn Thua phải chọn lý do ("Khách không mua"),
/// API 422 `lost_reason` khi thiếu.
void main() {
  final opp = Opportunity.fromJson(const {
    'id': 'o1',
    'title': 'Đàn U3 cho chị Lan',
    'opportunity_stage': 'bao_gia',
    'pipeline': 'ban_le',
  });

  Future<List<Object?>> host(
    WidgetTester t, {
    bool emptyCatalog = false,
  }) async {
    final results = <Object?>[];
    final api = _FakeApi(emptyCatalog: emptyCatalog);
    await t.pumpWidget(
      ProviderScope(
        overrides: [opportunitiesApiProvider.overrideWithValue(api)],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  final pick = await pickOpportunityStage(context, ref, opp);
                  results.add(
                    pick == null ? null : (pick.stage.code, pick.lostReason),
                  );
                },
                child: const Text('Đổi giai đoạn'),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Đổi giai đoạn'));
    await t.pumpAndSettle();
    return results;
  }

  testWidgets('chọn Thất bại → phải chọn lý do rồi mới ghi', (t) async {
    final results = await host(t);
    await t.tap(find.text('Thất bại'));
    await t.pumpAndSettle();

    expect(find.text('Khách không mua'), findsOneWidget);
    final save = find.byKey(const ValueKey('opp-lost-save'));
    expect(t.widget<FilledButton>(save).onPressed, isNull);

    await t.tap(find.text('Mua nơi khác'));
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(save).onPressed, isNotNull);
    await t.tap(save);
    await t.pumpAndSettle();
    expect(results, [('that_bai', 'competitor')]);
  });

  testWidgets('đóng sheet lý do → không chuyển giai đoạn', (t) async {
    final results = await host(t);
    await t.tap(find.text('Thất bại'));
    await t.pumpAndSettle();
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    expect(results, [null]);
  });

  testWidgets('công ty chưa có danh mục → 5 lý do gốc', (t) async {
    await host(t, emptyCatalog: true);
    await t.tap(find.text('Thất bại'));
    await t.pumpAndSettle();
    for (final name in [
      'Giá cao',
      'Mua nơi khác',
      'Chưa có nhu cầu',
      'Không liên lạc được',
      'Khác',
    ]) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
  });

  testWidgets('giai đoạn thường → không hỏi lý do', (t) async {
    final results = await host(t);
    await t.tap(find.text('Đàm phán'));
    await t.pumpAndSettle();
    expect(find.text('Khách không mua'), findsNothing);
    expect(results, [('dam_phan', null)]);
  });
}

class _FakeApi extends OpportunitiesApi {
  _FakeApi({this.emptyCatalog = false}) : super(ApiClient(Dio()));

  final bool emptyCatalog;

  @override
  Future<List<({String code, String name})>> lostReasons() async => emptyCatalog
      ? const []
      : const [
          (code: 'price', name: 'Giá cao'),
          (code: 'competitor', name: 'Mua nơi khác'),
          (code: 'busy', name: 'Khách bận'),
        ];

  @override
  Future<PipelineCatalog> pipelines() async => PipelineCatalog.fromJson({
    'default': 'ban_le',
    'pipelines': [
      {
        'code': 'ban_le',
        'label': 'Bán lẻ',
        'is_default': true,
        'stages': [
          {'code': 'bao_gia', 'label': 'Báo giá', 'sort_order': 1},
          {'code': 'dam_phan', 'label': 'Đàm phán', 'sort_order': 2},
          {
            'code': 'da_mua',
            'label': 'Đã mua',
            'sort_order': 3,
            'outcome': 'won',
          },
          {
            'code': 'that_bai',
            'label': 'Thất bại',
            'sort_order': 4,
            'outcome': 'lost',
          },
        ],
      },
    ],
  });
}
