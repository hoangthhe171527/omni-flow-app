import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/network/api_client.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../../kpi/kpi.dart';

/// Màn "Cài đặt xưởng" (artifact Dt3vr79U9HmHjf2wyY7GZf duyệt 15/12/2026 +
/// quy tắc linh hoạt bắt buộc ảnh việc con duyệt 21/12/2026):
/// - KPI đội thợ + Chốt thưởng tháng
/// - Quy tắc xưởng (chỉ hiện với người có quyền `tenant.tenants.update`)
class WorkSettingsPage extends ConsumerWidget {
  const WorkSettingsPage({super.key});

  static const title = 'Cài đặt xưởng';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canSeeKpi = ref.watch(kpiAccessProvider).read;
    final canManageTenant = ref.watch(
      sessionProvider.select((s) => s.policy.can('tenant.tenants.update')),
    );
    if (!canSeeKpi && !canManageTenant) {
      return const Scaffold(
        appBar: OmniAppBar(title: title),
        body: OmniEmptyState(
          key: ValueKey('ws-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền xem cài đặt xưởng',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    final period = ref.watch(kpiThisMonthProvider);

    return Scaffold(
      appBar: const OmniAppBar(title: title),
      body: RefreshIndicator.adaptive(
        onRefresh: () async {
          if (canSeeKpi) ref.invalidate(kpiOverviewProvider(period));
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            OmniSpacing.lg,
            OmniSpacing.md,
            OmniSpacing.lg,
            OmniFabLayer.listBottom(context, hasFab: false),
          ),
          children: [
            if (canManageTenant) ...[
              const _WorkshopPhotoRuleSection(),
              const SizedBox(height: OmniSpacing.lg),
            ],
            if (canSeeKpi) ...[
              const WorkshopKpiSection(),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  OmniSpacing.lg,
                  OmniSpacing.sm,
                  OmniSpacing.lg,
                  0,
                ),
                child: Text(
                  'Phân người vào tổ ở Nhân sự › Cài đặt nhân sự › Phòng ban '
                  'và tổ (web).',
                  key: const ValueKey('ws-teams-note'),
                  style: OmniType.caption.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _WorkshopPhotoRuleSection extends ConsumerStatefulWidget {
  const _WorkshopPhotoRuleSection();

  @override
  ConsumerState<_WorkshopPhotoRuleSection> createState() =>
      _WorkshopPhotoRuleSectionState();
}

class _WorkshopPhotoRuleSectionState
    extends ConsumerState<_WorkshopPhotoRuleSection> {
  bool _loading = true;
  bool _saving = false;
  bool _required = false;
  String _scope = 'workshop_boards';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await ref.read(apiClientProvider).get('/tenant/settings');
      final settings = res.object['settings'];
      final workshop = settings is Map ? settings['workshop'] : null;
      if (mounted) {
        setState(() {
          _required = workshop is Map &&
              workshop['require_subtask_photo'] == true;
          _scope = workshop is Map &&
                  workshop['subtask_photo_scope'] == 'all_tasks'
              ? 'all_tasks'
              : 'workshop_boards';
          _loading = false;
        });
      }
    } on AppException {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save({bool? required, String? scope}) async {
    final nextReq = required ?? _required;
    final nextScope = scope ?? _scope;
    setState(() {
      _required = nextReq;
      _scope = nextScope;
      _saving = true;
    });
    try {
      await ref.read(apiClientProvider).put(
        '/tenant/settings',
        body: {
          'settings': {
            'workshop': {
              'require_subtask_photo': nextReq,
              'subtask_photo_scope': nextScope,
            },
          },
        },
      );
      if (mounted) showOmniToast(context, 'Đã lưu quy tắc ảnh việc con.');
    } on AppException catch (e) {
      if (mounted) showOmniToast(context, e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const OmniGroupHeader(title: 'Quy tắc xưởng'),
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupRow(
              key: const ValueKey('ws-photo-rule-toggle'),
              title: 'Bắt buộc ảnh mỗi việc con',
              subtitle: _required
                  ? 'Phải đính ≥ 1 ảnh trước khi tích hoàn thành'
                  : 'Tắt — nhân viên tích tự do',
              chevron: false,
              trailing: _loading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                    )
                  : Switch.adaptive(
                      value: _required,
                      onChanged: _saving ? null : (v) => _save(required: v),
                    ),
            ),
            if (_required) ...[
              OmniGroupRow(
                title: 'Chỉ bảng Xưởng',
                subtitle: 'Tân trang đàn cơ / Tân trang đàn điện',
                selected: _scope == 'workshop_boards',
                chevron: false,
                onTap: _saving ? null : () => _save(scope: 'workshop_boards'),
              ),
              OmniGroupRow(
                title: 'Tất cả công việc có việc con',
                selected: _scope == 'all_tasks',
                chevron: false,
                onTap: _saving ? null : () => _save(scope: 'all_tasks'),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
