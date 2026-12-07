import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/platform_providers.dart';
import '../domain/platform_models.dart';
import '../platform_module.dart';
import 'platform_sheets.dart';

/// Chi tiết công ty (artifact app 07/12/2026): hành động là dòng chữ xanh như
/// Cài đặt iOS; việc phá huỷ chữ đỏ, tách nhóm cuối; mỗi việc nặng nói hệ quả
/// ngay dưới. Không có nút chính — màn để xem + làm việc thỉnh thoảng.
class CompanyDetailPage extends ConsumerWidget {
  const CompanyDetailPage({super.key, required this.tenantId});

  final String tenantId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(platformTenantProvider(tenantId));
    final t = value.valueOrNull;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: OmniAppBar(
        title: t?.name ?? 'Công ty',
        subtitle: t?.code,
        showAccount: false,
        fallbackBack: () => context.goNamed(PlatformModule.home),
      ),
      body: OmniAsyncView<PlatformTenant>(
        value: value,
        onRetry: () => ref.invalidate(platformTenantProvider(tenantId)),
        loading: const OmniSkeletonList(count: 6, height: 52),
        data: (t) => _Body(tenant: t),
      ),
    );
  }
}

class _Body extends ConsumerStatefulWidget {
  const _Body({required this.tenant});

  final PlatformTenant tenant;

  @override
  ConsumerState<_Body> createState() => _BodyState();
}

class _BodyState extends ConsumerState<_Body> {
  bool _busy = false;

  Future<void> _run(
    Future<void> Function(PlatformActions api) action,
    String done,
  ) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _busy = true);
    try {
      await action(ref.read(platformActionsProvider));
      showOmniToast(null, done, messenger: messenger);
    } on AppException catch (e) {
      showOmniToast(null, e.message, messenger: messenger, persist: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _suspend() async {
    final t = widget.tenant;
    final ok = await showOmniConfirm(
      context: context,
      title: 'Tạm ngưng ${t.name}?',
      message:
          '${PlatformFormat.number(t.memberCount)} thành viên bị chặn khỏi công '
          'ty ngay, không vào lại được tới khi kích hoạt lại. Dữ liệu giữ '
          'nguyên, sao lưu vẫn chạy.',
      confirmLabel: 'Tạm ngưng',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _run((api) => api.suspendTenant(t.id), 'Đã tạm ngưng ${t.name}');
  }

  Future<void> _delete() async {
    final t = widget.tenant;
    final router = GoRouter.maybeOf(context);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final done = await showDeleteTenantSheet(context, tenant: t);
    if (done != true || !mounted) return;
    showOmniToast(
      null,
      'Đang sao lưu rồi xoá ${t.name} — theo dõi ở Sao lưu',
      messenger: messenger,
    );
    // Công ty đã ngưng, chờ xoá: về danh sách.
    if (router != null) {
      router.goNamed(PlatformModule.home);
    } else {
      navigator.maybePop();
    }
  }

  Future<void> _apps() => showOmniSheet<void>(
    context: context,
    builder: (_) => OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Ứng dụng bật',
        subtitle: widget.tenant.name,
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            for (final a in widget.tenant.apps)
              OmniGroupRow(title: a, chevron: false),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final t = widget.tenant;
    final last = t.lastBackup;
    final members = PlatformFormat.number(t.memberCount);
    final backupValue = switch (last?.status) {
      null => 'Chưa có',
      BackupStatus.done =>
        '${PlatformFormat.stamp(last!.finishedAt ?? last.createdAt)} · '
            '${PlatformFormat.mb(last.sizeBytes)}',
      BackupStatus.failed => 'Lỗi · ${PlatformFormat.stamp(last!.createdAt)}',
      final s => s.label,
    };

    return ListView(
      key: const ValueKey('platform-company-detail'),
      padding: const EdgeInsets.fromLTRB(
        OmniSpacing.lg,
        OmniSpacing.sm,
        OmniSpacing.lg,
        OmniSpacing.bottomSafe,
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 16,
          children: [
            OmniGroupRow(
              title: 'Trạng thái',
              value: t.status.label,
              chevron: false,
            ),
            OmniGroupRow(
              title: 'Thành viên',
              value: '$members hoạt động',
              chevron: false,
            ),
            OmniGroupRow(
              key: const ValueKey('platform-company-apps'),
              title: 'Ứng dụng bật',
              value: PlatformFormat.number(t.apps.length),
              onTap: t.apps.isEmpty ? null : _apps,
              chevron: t.apps.isNotEmpty,
            ),
            OmniGroupRow(
              title: 'Hoạt động cuối',
              value: PlatformFormat.ago(t.lastActivityAt),
              chevron: false,
            ),
            OmniGroupRow(
              title: 'Tạo lúc',
              value: Formatters.date(t.createdAt),
              chevron: false,
            ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.gap),
        OmniGroupSection(
          title: 'Sao lưu',
          dividerIndent: 16,
          children: [
            OmniGroupRow(
              key: const ValueKey('platform-company-last-backup'),
              title: 'Gần nhất',
              value: backupValue,
              chevron: false,
            ),
            OmniGroupRow(
              key: const ValueKey('platform-company-backup'),
              icon: LucideIcons.download,
              title: 'Tạo sao lưu ngay',
              accent: true,
              chevron: false,
              onTap: _busy
                  ? null
                  : () => _run(
                      (api) => api.createBackup(t.id),
                      'Đã xếp sao lưu ${t.name}',
                    ),
            ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.gap),
        OmniGroupSection(
          title: 'Quản lý',
          dividerIndent: 16,
          footer: t.stopped
              ? 'Kích hoạt lại: thành viên vào lại được ngay.'
              : 'Tạm ngưng: $members người bị chặn khỏi công ty ngay, dữ '
                    'liệu giữ nguyên.',
          children: [
            OmniGroupRow(
              key: const ValueKey('platform-company-members'),
              icon: LucideIcons.users,
              title: 'Xem $members thành viên',
              accent: true,
              chevron: false,
              onTap: () => context.pushNamed(
                PlatformModule.home,
                queryParameters: {
                  'tab': 'accounts',
                  'tenant': t.id,
                  'tenant_name': t.name,
                },
              ),
            ),
            if (t.stopped)
              OmniGroupRow(
                key: const ValueKey('platform-company-activate'),
                icon: LucideIcons.circlePlay,
                title: 'Kích hoạt lại',
                accent: true,
                chevron: false,
                onTap: _busy
                    ? null
                    : () => _run(
                        (api) => api.activateTenant(t.id),
                        'Đã kích hoạt lại ${t.name}',
                      ),
              )
            else
              OmniGroupRow(
                key: const ValueKey('platform-company-suspend'),
                icon: LucideIcons.ban,
                title: 'Tạm ngưng công ty',
                destructive: true,
                chevron: false,
                onTap: _busy ? null : _suspend,
              ),
          ],
        ),
        const SizedBox(height: 18),
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('platform-company-delete'),
              icon: LucideIcons.trash2,
              title: 'Xoá công ty…',
              destructive: true,
              chevron: false,
              onTap: _busy ? null : _delete,
            ),
          ],
        ),
      ],
    );
  }
}
