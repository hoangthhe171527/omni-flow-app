import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/plans/data/plans_api.dart';
import 'package:omni_app/modules/plans/domain/plan.dart';
import 'package:omni_app/modules/tasks/domain/custom_field.dart';

/// Hợp đồng sửa kế hoạch (ba bảng hệ thống — mục Dự án đã bỏ 15/12/2026).
///
/// Đối chiếu `omni-flow-api` origin/main: `UpdateProjectRequest` — status
/// in:active,done,archived, default_points; `UpdateProjectDTO::$provided`:
/// khoá gửi kèm null là XOÁ trường đó, nên PlanPatch không bao giờ gửi khoá
/// chưa đặt.
void main() {
  late _Recorder rec;
  late PlansApi api;

  setUp(() {
    rec = _Recorder();
    api = PlansApi(ApiClient(Dio()..httpClientAdapter = rec));
  });

  Map<String, dynamic> bodyOf(RequestOptions o) =>
      (o.data is String ? jsonDecode(o.data as String) : o.data)
          as Map<String, dynamic>;

  group('PUT /projects/{id}', () {
    test(
      'updatePlan(PlanPatch(defaultPoints)) gửi ĐÚNG {default_points}',
      () async {
        await api.updatePlan('p1', PlanPatch(defaultPoints: 3));
        expect(rec.single.method, 'PUT');
        expect(rec.single.uri.path, '/api/v1/projects/p1');
        expect(bodyOf(rec.single), {'default_points': 3});
      },
    );

    test('PlanPatch(status: done) gửi {status: "done"}', () async {
      await api.updatePlan('p1', PlanPatch(status: PlanStatus.done));
      expect(bodyOf(rec.single), {'status': 'done'});
    });

    test('PlanPatch rỗng không có khoá nào', () {
      expect(PlanPatch().toJson(), isEmpty);
      expect(PlanPatch().isEmpty, isTrue);
    });

    test('đọc kế hoạch server trả về', () async {
      rec.body = jsonEncode({
        'success': true,
        'data': {
          'id': 'p1',
          'name': 'X',
          'stats': {'total': 4},
        },
      });
      final plan = await api.updatePlan(
        'p1',
        PlanPatch(status: PlanStatus.active),
      );
      expect(plan.name, 'X');
      expect(plan.taskCount, 4);
    });
  });

  group('Plan', () {
    final json = <String, dynamic>{
      'id': 'p1',
      'name': 'Đàn cơ',
      'description': 'Mô tả',
      'cover': 'plum-1',
      'status': 'done',
      'owner_id': 'u1',
      'member_ids': ['u2'],
      'member_roles': {'u2': 'manager'},
      'custom_fields': [
        {
          'id': 'f1',
          'name': 'Màu',
          'type': 'select',
          'options': ['Đen'],
        },
      ],
      'sections': [
        {'id': 's1', 'name': 'Nhập xưởng', 'order': 0},
      ],
      'stats': {'total': 9, 'done': 2, 'overdue': 1},
    };

    test('fromJson đọc custom_fields', () {
      final plan = Plan.fromJson(json);
      expect(plan.customFields.single.id, 'f1');
      expect(plan.customFields.single.type, CustomFieldType.select);
      expect(plan.planStatus, PlanStatus.done);
    });

    test('thiếu custom_fields → rỗng', () {
      expect(Plan.fromJson(const {'id': 'p1'}).customFields, isEmpty);
    });

    test('copyWith giữ mọi trường', () {
      final plan = Plan.fromJson(json);
      final copy = plan.copyWith();
      expect(copy.id, plan.id);
      expect(copy.name, plan.name);
      expect(copy.description, plan.description);
      expect(copy.color, plan.color);
      expect(copy.cover, plan.cover);
      expect(copy.status, plan.status);
      expect(copy.teamId, plan.teamId);
      expect(copy.teamName, plan.teamName);
      expect(copy.ownerId, plan.ownerId);
      expect(copy.sections.length, plan.sections.length);
      expect(copy.memberIds, plan.memberIds);
      expect(copy.memberRoles, plan.memberRoles);
      expect(copy.customFields.length, 1);
      expect(copy.startDate, plan.startDate);
      expect(copy.endDate, plan.endDate);
      expect(copy.taskCount, 9);
      expect(copy.doneCount, 2);
      expect(copy.overdueCount, 1);
    });

    test('copyWith đổi tên, mô tả, nền, trạng thái', () {
      final copy = Plan.fromJson(json).copyWith(
        name: 'Mới',
        description: 'D',
        cover: 'teal-2',
        status: 'active',
      );
      expect(copy.name, 'Mới');
      expect(copy.description, 'D');
      expect(copy.cover, 'teal-2');
      expect(copy.status, 'active');
      expect(copy.customFields.length, 1);
    });
  });
}

class _Recorder implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  String body = '{"success":true,"data":{"id":"p1","name":"x"}}';

  RequestOptions get single {
    expect(requests, hasLength(1));
    return requests.single;
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
