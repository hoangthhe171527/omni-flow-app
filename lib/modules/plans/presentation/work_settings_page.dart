import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../kpi/kpi.dart';

/// Màn "Cài đặt công việc" (artifact Dt3vr79U9HmHjf2wyY7GZf duyệt 15/12/2026;
/// web `/work/settings` sau #323): chỉ còn "KPI đội thợ". Bỏ nhóm "Bảng"
/// (điểm theo loại nằm trong KPI đội thợ), Nhóm làm việc (sang Nhân sự ›
/// Phòng ban và tổ) và Mốc thưởng (thay bằng KPI đội).
class WorkSettingsPage extends ConsumerWidget {
  const WorkSettingsPage({super.key});

  static const title = 'Cài đặt công việc';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(kpiAccessProvider).read) {
      return const Scaffold(
        appBar: OmniAppBar(title: title),
        body: OmniEmptyState(
          key: ValueKey('ws-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền xem KPI đội thợ',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    final period = ref.watch(kpiThisMonthProvider);

    return Scaffold(
      appBar: const OmniAppBar(title: title),
      body: RefreshIndicator.adaptive(
        onRefresh: () async => ref.invalidate(kpiOverviewProvider(period)),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            OmniSpacing.lg,
            OmniSpacing.md,
            OmniSpacing.lg,
            OmniFabLayer.listBottom(context, hasFab: false),
          ),
          children: [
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
        ),
      ),
    );
  }
}
