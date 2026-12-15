import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../kpi/kpi.dart';
import '../../team/team.dart';
import '../application/ap_refurb_providers.dart';
import '../application/plans_providers.dart';
import '../application/work_reports_providers.dart';
import '../domain/ap_refurb.dart';
import '../domain/org_unit.dart';
import '../domain/work_reports.dart';
import '../routes.dart';
import 'widgets/ap_board_sheets.dart';
import 'widgets/create_team_sheet.dart';
import 'widgets/ep_sheets.dart' show epPushSub;

/// Màn "Cài đặt công việc" — Đợt C (15/12/2026): nhóm "Bảng" (Cài đặt bảng
/// Đàn cơ) và "KPI đội thợ · tháng M" đứng đầu. Bản cũ (artifact viec-cai-dat, duyệt 07/12/2026; web
/// `/work/settings`): Nhóm làm việc (trưởng nhóm, số người, dùng Hộp thư /
/// Kinh doanh) + Mốc thưởng (ẩn khi công ty bật KPI đội, như web
/// `settings-page.tsx`). "Thêm" mở sheet Tạo nhóm làm việc dùng chung với
/// Cơ cấu tổ chức (viec-team-tao, gộp viec-nhom-lv-tao — kiem-dinh B7).
class WorkSettingsPage extends ConsumerWidget {
  const WorkSettingsPage({super.key});

  static const title = 'Cài đặt công việc';

  Future<void> _create(BuildContext context, List<OrgUnit> units) async {
    final created = await showCreateTeamSheet(
      context,
      departments: [
        for (final u in units)
          if (u.isDepartment) u,
      ],
    );
    if (created != null && context.mounted) {
      await epPushSub(
        context,
        PlanRoutes.workTeamPath,
        query: {'id': created.id},
      );
    }
  }

  /// Dòng "Bảng": Đàn cơ (người quản lý kế hoạch) mở Cài đặt bảng — trước ở
  /// nút bánh răng trên bảng. Bảng khác chưa có cài đặt trên app.
  List<Widget> _boardRows(BuildContext context, WidgetRef ref) {
    if (!Vocab.catalogs.hasFlow(IndustryFlow.board)) return const [];
    final id = ref.watch(acousticPlanIdProvider).valueOrNull;
    if (id == null || id.isEmpty) return const [];
    final plan = ref.watch(planProvider(id)).valueOrNull;
    if (plan == null || !ref.watch(planPermissionsProvider).canManage(plan)) {
      return const [];
    }
    return [
      OmniGroupRow(
        key: const ValueKey('ws-board-acoustic'),
        icon: LucideIcons.columns3,
        title: Vocab.boardName,
        subtitle: [
          '${plan.sections.length} giai đoạn',
          if (plan.defaultPoints > 0) 'tính theo điểm',
        ].join(' · '),
        onTap: () async {
          final board = ref.read(apBoardProvider).valueOrNull;
          final columns = apColumns(
            plan.sections,
            plan.boardMode,
            board?.rows ?? const [],
            VnTime.today(),
          ).columns;
          final saved = await showApBoardSettings(
            context,
            plan: plan,
            stageCounts: {for (final c in columns) c.section.id: c.rows.length},
          );
          if (saved && context.mounted) {
            showOmniToast(context, 'Đã lưu cài đặt bảng');
          }
        },
      ),
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(workReportPermsProvider);
    final showBonus = perms.settingsRead && !perms.teamKpi;
    final kpiRead = ref.watch(kpiAccessProvider).read;
    final boards = _boardRows(context, ref);
    if (!perms.orgRead && !showBonus && !kpiRead && boards.isEmpty) {
      return const Scaffold(
        appBar: OmniAppBar(title: title),
        body: OmniEmptyState(
          key: ValueKey('ws-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền xem cài đặt công việc',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    final units = ref.watch(orgUnitsProvider);
    final settings = ref.watch(tenantSettingsProvider);
    final names = ref.watch(teamMemberByIdProvider);

    Widget header(
      String title, {
      String? action,
      VoidCallback? onTap,
      Key? key,
    }) => OmniGroupHeader(
      title: title,
      trailing: action == null
          ? null
          : TextButton(key: key, onPressed: onTap, child: Text(action)),
    );

    String teamDetail(OrgUnit t) => [
      t.leaderUserId == null
          ? 'Chưa chọn trưởng nhóm'
          : 'Trưởng: ${names[t.leaderUserId]?.name ?? 'Không rõ tên'}',
      '${t.memberIds.length} người',
      if (t.useSales) 'Kinh doanh',
      if (t.useInbox) 'dùng Hộp thư',
    ].join(' · ');

    final children = <Widget>[
      // Đợt C (artifact 15/12/2026, mục 5): cài đặt từng bảng + KPI đội thợ
      // gom về đây — bảng chỉ để làm việc.
      if (boards.isNotEmpty) ...[
        const OmniGroupHeader(title: 'Bảng'),
        OmniGroupSection(
          key: const ValueKey('ws-boards'),
          dividerIndent: 14,
          children: boards,
        ),
        const SizedBox(height: OmniGroupSection.gap),
      ],
      const WorkshopKpiSection(),
      if (kpiRead) const SizedBox(height: OmniGroupSection.gap),
      if (perms.orgRead) ...[
        header(
          'Nhóm làm việc',
          action: perms.orgCreate ? 'Thêm' : null,
          key: const ValueKey('ws-team-add'),
          onTap: () => _create(context, units.valueOrNull ?? const []),
        ),
        OmniAsyncView<List<OrgUnit>>(
          value: units,
          loading: const OmniSkeletonBox(height: 160),
          onRetry: () => ref.invalidate(orgUnitsProvider),
          isEmpty: (rows) => !rows.any((u) => u.isTeam),
          empty: OmniEmptyState(
            key: const ValueKey('ws-team-empty'),
            icon: LucideIcons.usersRound,
            tone: OmniEmptyTone.neutral,
            compact: true,
            title: perms.orgCreate
                ? 'Chưa có nhóm nào. Tạo nhóm đầu tiên để dùng cho Dự án, '
                      'Kinh doanh, Inbox.'
                : 'Chưa có nhóm nào.',
          ),
          data: (rows) => OmniGroupSection(
            dividerIndent: 62,
            children: [
              for (final t in rows)
                if (t.isTeam)
                  OmniGroupRow(
                    key: ValueKey('ws-team-${t.id}'),
                    leading: const OmniIconTile(LucideIcons.usersRound),
                    title: t.name,
                    subtitle: teamDetail(t),
                    onTap: () => epPushSub(
                      context,
                      PlanRoutes.workTeamPath,
                      query: {'id': t.id},
                    ),
                  ),
            ],
          ),
        ),
        const SizedBox(height: OmniGroupSection.gap),
      ],
      if (showBonus) ...[
        header(
          'Mốc thưởng',
          action: perms.bonusWrite ? 'Sửa' : null,
          key: const ValueKey('ws-bonus-edit'),
          onTap: () => epPushSub(context, PlanRoutes.bonusTiersPath),
        ),
        OmniAsyncView<Map<String, dynamic>>(
          value: settings,
          loading: const OmniSkeletonBox(height: 120),
          onRetry: () => ref.invalidate(tenantSettingsProvider),
          isEmpty: (s) => bonusTiersFromSettings(s).isEmpty,
          empty: const OmniEmptyState(
            key: ValueKey('ws-bonus-empty'),
            icon: LucideIcons.trophy,
            tone: OmniEmptyTone.neutral,
            compact: true,
            title: 'Chưa có mốc nào.',
          ),
          data: (s) => OmniGroupSection(
            dividerIndent: 16,
            children: [
              for (final t in bonusTiersFromSettings(s))
                OmniGroupRow(
                  key: ValueKey('ws-bonus-${t.count}'),
                  title: '${t.count} việc xong',
                  value: Formatters.vnd(t.bonus ?? 0),
                  chevron: false,
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            OmniSpacing.lg,
            OmniSpacing.sm,
            OmniSpacing.lg,
            0,
          ),
          child: Text(
            'Chỉ đếm việc vào nhóm “Tính KPI”.',
            style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    ];

    return Scaffold(
      appBar: const OmniAppBar(title: title),
      body: RefreshIndicator.adaptive(
        onRefresh: () async {
          ref
            ..invalidate(orgUnitsProvider)
            ..invalidate(tenantSettingsProvider);
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            OmniSpacing.lg,
            OmniSpacing.md,
            OmniSpacing.lg,
            OmniFabLayer.listBottom(context, hasFab: false),
          ),
          children: children,
        ),
      ),
    );
  }
}
