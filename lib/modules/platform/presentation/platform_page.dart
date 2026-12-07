import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../application/platform_providers.dart';
import '../domain/platform_models.dart';
import '../platform_module.dart';
import 'platform_sheets.dart';

/// Ba phần của Quản trị tổng, chọn bằng thanh phân đoạn (không thêm tab).
enum PlatformTab { companies, accounts, backups }

/// Quản trị tổng (artifact app đã duyệt 07/12/2026): vào từ Tài khoản (chỉ quản
/// trị tổng thấy dòng này). Công ty · Tài khoản · Sao lưu; nhóm "Cần xem" đứng
/// đầu; trạng thái bằng chữ trong viên, không tô màu dòng.
class PlatformPage extends ConsumerStatefulWidget {
  const PlatformPage({
    super.key,
    this.initialTab = PlatformTab.companies,
    this.tenantId,
    this.tenantName,
  });

  final PlatformTab initialTab;

  /// "Xem thành viên" từ chi tiết công ty: Tài khoản lọc theo công ty.
  final String? tenantId;
  final String? tenantName;

  @override
  ConsumerState<PlatformPage> createState() => _PlatformPageState();
}

class _PlatformPageState extends ConsumerState<PlatformPage> {
  late PlatformTab _tab = widget.initialTab;
  late String? _tenantId = widget.tenantId;

  @override
  Widget build(BuildContext context) {
    final allowed = ref.watch(sessionProvider.select((s) => s.isPlatformAdmin));
    final tenants = ref.watch(platformTenantsProvider).valueOrNull;
    final users = ref.watch(platformUsersProvider(null)).valueOrNull;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: OmniAppBar(
        title: 'Quản trị tổng',
        showAccount: false,
        fallbackBack: () => context.go('/settings/account'),
      ),
      body: !allowed
          ? const OmniEmptyState(
              icon: LucideIcons.lock,
              tone: OmniEmptyTone.neutral,
              title: 'Chỉ quản trị tổng vào được',
              message:
                  'Tài khoản của bạn không có quyền quản trị toàn hệ thống.',
            )
          // Thanh phân đoạn + ô tìm ghim trên; danh sách cuộn bên dưới.
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    OmniSpacing.lg,
                    4,
                    OmniSpacing.lg,
                    0,
                  ),
                  child: OmniSegmented(
                    key: const ValueKey('platform-seg'),
                    labels: const ['Công ty', 'Tài khoản', 'Sao lưu'],
                    counts: [tenants?.total, users?.total, null],
                    index: _tab.index,
                    onChanged: (i) =>
                        setState(() => _tab = PlatformTab.values[i]),
                  ),
                ),
                const SizedBox(height: OmniGroupSection.gap),
                Expanded(
                  child: switch (_tab) {
                    PlatformTab.companies => const _CompaniesTab(),
                    PlatformTab.accounts => _AccountsTab(
                      tenantId: _tenantId,
                      tenantName: widget.tenantName,
                      onClearTenant: () => setState(() => _tenantId = null),
                    ),
                    PlatformTab.backups => const _BackupsTab(),
                  },
                ),
              ],
            ),
    );
  }
}

/// Số ở đầu nhóm ("Cần xem  2").
Widget _count(BuildContext context, int n) => Text(
  PlatformFormat.number(n),
  style: OmniType.caption.copyWith(
    color: Theme.of(context).colorScheme.onSurfaceVariant,
    fontFeatures: OmniType.tabular,
  ),
);

EdgeInsets _listPadding(BuildContext context, {bool dock = false}) =>
    EdgeInsets.fromLTRB(
      OmniSpacing.lg,
      4,
      OmniSpacing.lg,
      dock ? OmniDockLayer.listBottom(context) : OmniSpacing.bottomSafe,
    );

// ─── Công ty ────────────────────────────────────────────────────────────────

class _CompaniesTab extends ConsumerWidget {
  const _CompaniesTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(platformTenantsProvider);
    final q = ref.watch(platformTenantSearchProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: OmniSpacing.lg),
          child: OmniSearchField(
            key: const ValueKey('platform-companies-search'),
            hint: 'Tìm tên, mã công ty',
            initialValue: q,
            flat: true,
            onChanged: (v) =>
                ref.read(platformTenantSearchProvider.notifier).state = v
                    .trim(),
          ),
        ),
        const SizedBox(height: OmniGroupSection.gap),
        Expanded(
          child: OmniAsyncView<PlatformList<PlatformTenant>>(
            value: page,
            onRetry: () => ref.invalidate(platformTenantsProvider),
            loading: const OmniSkeletonList(count: 6, height: 64),
            data: (p) => RefreshIndicator(
              onRefresh: () => ref.refresh(platformTenantsProvider.future),
              child: ListView(
                key: const ValueKey('platform-companies'),
                physics: const AlwaysScrollableScrollPhysics(),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: _listPadding(context),
                children: [_groups(context, p, q)],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _groups(
    BuildContext context,
    PlatformList<PlatformTenant> p,
    String q,
  ) {
    if (p.items.isEmpty) {
      return q.isEmpty
          ? const OmniEmptyState(
              compact: true,
              icon: LucideIcons.building2,
              title: 'Chưa có công ty nào',
            )
          : OmniEmptyState.filtered(title: 'Không có công ty khớp "$q"');
    }
    final attention = p.items.where((t) => t.needsAttention).toList();
    final rest = p.items.where((t) => !t.needsAttention);
    final groups = <(String, List<PlatformTenant>)>[
      ('Cần xem', attention),
      (
        'Đang dùng',
        rest.where((t) => t.status == TenantStatus.active).toList(),
      ),
      ('Dùng thử', rest.where((t) => t.status == TenantStatus.trial).toList()),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (title, rows) in groups)
          if (rows.isNotEmpty) ...[
            OmniGroupSection(
              key: ValueKey('platform-group-$title'),
              title: title,
              trailingTitle: _count(context, rows.length),
              dividerIndent: 16,
              children: [
                for (final t in rows)
                  OmniGroupRow(
                    key: ValueKey('platform-tenant-${t.id}'),
                    title: t.name,
                    subtitle: [
                      t.code,
                      '${PlatformFormat.number(t.memberCount)} thành viên',
                      if (t.lastActivityAt != null)
                        PlatformFormat.ago(t.lastActivityAt),
                    ].join(' · '),
                    trailing: _tenantPill(t),
                    onTap: () => context.pushNamed(
                      PlatformModule.company,
                      pathParameters: {'id': t.id},
                    ),
                  ),
              ],
            ),
            const SizedBox(height: OmniGroupSection.gap),
          ],
      ],
    );
  }

  static Widget? _tenantPill(PlatformTenant t) {
    if (t.backupFailed) {
      return const OmniStatusLabel(label: 'Lỗi sao lưu', tone: OmniTone.danger);
    }
    return switch (t.status) {
      TenantStatus.active => null,
      TenantStatus.trial => OmniStatusLabel(
        label: t.status.label,
        tone: OmniTone.info,
      ),
      _ => OmniStatusLabel(label: t.status.label),
    };
  }
}

// ─── Tài khoản ──────────────────────────────────────────────────────────────

class _AccountsTab extends ConsumerWidget {
  const _AccountsTab({
    required this.tenantId,
    required this.tenantName,
    required this.onClearTenant,
  });

  final String? tenantId;
  final String? tenantName;
  final VoidCallback onClearTenant;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(platformUsersProvider(tenantId));
    final q = ref.watch(platformUserSearchProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: OmniSpacing.lg),
          child: OmniSearchField(
            key: const ValueKey('platform-accounts-search'),
            hint: 'Tìm tên, email',
            initialValue: q,
            flat: true,
            onChanged: (v) =>
                ref.read(platformUserSearchProvider.notifier).state = v.trim(),
          ),
        ),
        if (tenantId != null) ...[
          const SizedBox(height: OmniSpacing.sm),
          // Viên mực có ✕ (chạm để gỡ lọc công ty).
          OmniActiveFilterRow(
            filters: [
              (
                label: 'Thành viên của ${tenantName ?? 'công ty'}',
                onRemove: onClearTenant,
                key: const ValueKey('platform-accounts-tenant'),
              ),
            ],
          ),
        ],
        const SizedBox(height: OmniGroupSection.gap),
        Expanded(
          child: OmniAsyncView<PlatformList<PlatformUser>>(
            value: page,
            onRetry: () => ref.invalidate(platformUsersProvider(tenantId)),
            loading: const OmniSkeletonList(count: 6, height: 64),
            data: (p) => RefreshIndicator(
              onRefresh: () =>
                  ref.refresh(platformUsersProvider(tenantId).future),
              child: ListView(
                key: const ValueKey('platform-accounts'),
                physics: const AlwaysScrollableScrollPhysics(),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: _listPadding(context),
                children: [_groups(context, ref, p, q)],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _groups(
    BuildContext context,
    WidgetRef ref,
    PlatformList<PlatformUser> p,
    String q,
  ) {
    if (p.items.isEmpty) {
      return q.isEmpty
          ? const OmniEmptyState(
              compact: true,
              icon: LucideIcons.users,
              title: 'Không có tài khoản nào',
            )
          : OmniEmptyState.filtered(title: 'Không có tài khoản khớp "$q"');
    }
    // Đã khoá đứng đầu (cần xem); số đầu nhóm lấy từ `counts` của máy chủ.
    const order = [
      UserStatus.suspended,
      UserStatus.active,
      UserStatus.pendingVerification,
      UserStatus.inactive,
    ];
    final me = ref.watch(sessionProvider.select((s) => s.user?.id));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final status in order)
          if (p.items.where((u) => u.status == status).toList() case final rows
              when rows.isNotEmpty) ...[
            OmniGroupSection(
              key: ValueKey('platform-users-${status.api}'),
              title: status.label,
              trailingTitle: _count(
                context,
                q.isEmpty ? (p.counts[status.api] ?? rows.length) : rows.length,
              ),
              dividerIndent: 16,
              children: [
                for (final u in rows)
                  OmniGroupRow(
                    key: ValueKey('platform-user-${u.id}'),
                    title: u.fullName,
                    subtitle: u.listLine,
                    trailing: u.status == UserStatus.suspended
                        ? const OmniStatusLabel(
                            label: 'Đã khoá',
                            tone: OmniTone.danger,
                          )
                        : u.isPlatformAdmin
                        ? OmniStatusLabel(
                            label: u.id == me ? 'Bạn' : 'Quản trị tổng',
                          )
                        : null,
                    onTap: () => context.pushNamed(
                      PlatformModule.account,
                      pathParameters: {'id': u.id},
                    ),
                  ),
              ],
            ),
            const SizedBox(height: OmniGroupSection.gap),
          ],
      ],
    );
  }
}

// ─── Sao lưu ────────────────────────────────────────────────────────────────

class _BackupsTab extends ConsumerWidget {
  const _BackupsTab();

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final tenant = await showPickTenantSheet(context);
    if (tenant == null || !context.mounted) return;
    await _queue(context, ref, tenant.id, tenant.name);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(platformBackupsProvider);
    return OmniDockLayer(
      dock: OmniBottomDock(
        action: FilledButton(
          key: const ValueKey('platform-backup-create'),
          onPressed: () => _create(context, ref),
          child: const Text('Tạo sao lưu'),
        ),
      ),
      body: OmniAsyncView<PlatformList<PlatformBackup>>(
        value: page,
        onRetry: () => ref.invalidate(platformBackupsProvider),
        loading: const OmniSkeletonList(count: 6, height: 64),
        data: (p) => RefreshIndicator(
          onRefresh: () => ref.refresh(platformBackupsProvider.future),
          child: ListView(
            key: const ValueKey('platform-backups'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: _listPadding(context, dock: true),
            children: [_body(context, ref, p)],
          ),
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    WidgetRef ref,
    PlatformList<PlatformBackup> p,
  ) {
    final s = p.summary;
    final failed = p.items.where((b) => b.status == BackupStatus.failed);
    final recent = p.items.where((b) => b.status != BackupStatus.failed);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (s != null) _SummaryCard(summary: s),
        const SizedBox(height: OmniGroupSection.gap),
        if (p.items.isEmpty)
          const OmniEmptyState(
            compact: true,
            icon: LucideIcons.download,
            title: 'Chưa có bản sao lưu',
            message: 'Bản tự động đầu tiên chạy lúc 02:00 đêm nay.',
          ),
        if (failed.isNotEmpty) ...[
          OmniGroupSection(
            key: const ValueKey('platform-backups-failed'),
            title: 'Cần xem',
            trailingTitle: _count(context, failed.length),
            dividerIndent: 16,
            children: [
              for (final b in failed)
                OmniGroupRow(
                  key: ValueKey('platform-backup-${b.id}'),
                  title: b.tenantName,
                  subtitle: [
                    PlatformFormat.stamp(b.createdAt),
                    if (b.error != null) b.error!,
                    if (b.canRetry) 'chạm để chạy lại',
                  ].join(' · '),
                  trailing: const OmniStatusLabel(
                    label: 'Lỗi',
                    tone: OmniTone.danger,
                  ),
                  chevron: false,
                  onTap: b.canRetry ? () => _retry(context, ref, b) : null,
                ),
            ],
          ),
          const SizedBox(height: OmniGroupSection.gap),
        ],
        if (recent.isNotEmpty)
          OmniGroupSection(
            key: const ValueKey('platform-backups-recent'),
            title: 'Gần đây',
            dividerIndent: 16,
            children: [
              for (final b in recent)
                OmniGroupRow(
                  key: ValueKey('platform-backup-${b.id}'),
                  title: b.tenantName,
                  subtitle: [
                    PlatformFormat.stamp(b.createdAt),
                    b.kind.label,
                    if (b.requestedByName != null && b.kind != BackupKind.auto)
                      b.requestedByName!,
                    if (b.dataDeletedAt != null) 'đã xoá công ty',
                  ].join(' · '),
                  value: b.status == BackupStatus.done
                      ? PlatformFormat.mb(b.sizeBytes)
                      : null,
                  trailing: b.status == BackupStatus.done
                      ? null
                      : OmniStatusLabel(
                          label: b.status.label,
                          tone: OmniTone.info,
                        ),
                  chevron: false,
                ),
            ],
          ),
      ],
    );
  }

  Future<void> _retry(
    BuildContext context,
    WidgetRef ref,
    PlatformBackup b,
  ) async {
    final ok = await showOmniConfirm(
      context: context,
      title: 'Chạy lại sao lưu?',
      message: '${b.tenantName}: tạo một bản sao lưu mới, chạy trong ít phút.',
      confirmLabel: 'Chạy lại',
    );
    if (ok && context.mounted) {
      await _queue(context, ref, b.tenantId, b.tenantName);
    }
  }
}

Future<void> _queue(
  BuildContext context,
  WidgetRef ref,
  String tenantId,
  String name,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await ref.read(platformActionsProvider).createBackup(tenantId);
    showOmniToast(null, 'Đã xếp sao lưu $name', messenger: messenger);
  } on AppException catch (e) {
    showOmniToast(null, e.message, messenger: messenger, persist: true);
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.summary});

  final BackupSummary summary;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final scheme = Theme.of(context).colorScheme;
    final none = s.autoLast24h == 0;
    final title = none
        ? 'Chưa có lượt tự động nào trong 24 giờ qua'
        : '24 giờ qua: ${s.autoDoneLast24h}/${s.autoLast24h} công ty xong';
    return OmniCard(
      key: const ValueKey('platform-backups-summary'),
      flat: true,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: OmniType.body.copyWith(
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                    fontFeatures: OmniType.tabular,
                  ),
                ),
              ),
              if (none)
                const OmniStatusLabel(
                  label: 'Kiểm lịch',
                  tone: OmniTone.warning,
                )
              else if (s.autoFailedLast24h > 0)
                OmniStatusLabel(
                  label: '${s.autoFailedLast24h} lỗi',
                  tone: OmniTone.danger,
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            [
              'Tự động 02:00 mỗi đêm',
              'giữ ${s.keepPerTenant} bản',
              ?s.storageLabel,
            ].join(' · '),
            style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
