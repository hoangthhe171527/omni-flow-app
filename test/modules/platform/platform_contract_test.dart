import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/network/api_envelope.dart';
import 'package:omni_app/modules/platform/domain/platform_models.dart';

/// Hợp đồng app ↔ API Quản trị tổng: phản hồi THẬT của API local (07/12/2026,
/// công ty thử `w2-live-mumngv1n`, API PR #276) — lỗi client↔server im lặng
/// (trường đổi tên, sai cấp) chỉ bắt được bằng JSON thật, không bằng JSON tự viết.
ApiEnvelope _fixture(String name) => ApiEnvelope(
  jsonDecode(
        File('test/modules/platform/fixtures/$name.json').readAsStringSync(),
      )
      as Map<String, dynamic>,
);

void main() {
  test(
    'GET /platform/tenants: công ty, counts, sao lưu gần nhất, ứng dụng bật',
    () {
      final page = PlatformList.fromEnvelope(
        _fixture('tenants'),
        PlatformTenant.fromJson,
      );
      expect(page.items, isNotEmpty);
      final t = page.items.first;
      expect(t.id, isNotEmpty);
      expect(t.code, 'w2-live-mumngv1n');
      expect(t.status, TenantStatus.trial);
      expect(t.memberCount, greaterThan(0));
      expect(t.apps, contains('Bán hàng'));
      expect(t.lastBackup, isNotNull);
      expect(t.lastBackup!.id, isNotEmpty);
      expect(t.lastBackup!.status, BackupStatus.done);
      expect(t.lastBackup!.sizeBytes, greaterThan(0));
      expect(page.counts['all'], greaterThan(0));
      expect(page.total, page.counts['all']);
    },
  );

  test('GET /platform/users?tenant_id: thành viên, công ty, counts', () {
    final page = PlatformList.fromEnvelope(
      _fixture('users'),
      PlatformUser.fromJson,
    );
    expect(page.items, hasLength(1));
    final u = page.items.single;
    expect(u.email, endsWith('@example.com'));
    expect(u.status, UserStatus.active);
    expect(u.companies.single.name, 'W2 Live mumngv1n');
    expect(page.counts['active'], 1);
  });

  test('GET /platform/backups: bản sao lưu, người bấm, tóm tắt + nơi lưu', () {
    final page = PlatformList.fromEnvelope(
      _fixture('backups'),
      PlatformBackup.fromJson,
    );
    expect(page.items, isNotEmpty);
    expect(page.items.every((b) => b.tenantName.isNotEmpty), isTrue);
    expect(page.items.any((b) => b.kind == BackupKind.beforeDelete), isTrue);
    expect(page.items.first.requestedByName, isNotEmpty);
    expect(page.items.first.createdAt, isNotNull);
    final s = page.summary!;
    expect(s.keepPerTenant, 14);
    expect(s.beforeDeleteDays, 90);
    expect(s.storageLabel, isNotNull);
  });
}
