import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../team/team.dart';
import '../application/kpi_providers.dart';
import '../application/kpi_settings.dart';
import '../domain/kpi_config.dart';
import '../domain/kpi_format.dart';

/// Giao KPI đội thợ trong tháng (web `/kpi/assign`): chọn một mẫu rồi chọn
/// nhóm thợ (mẫu theo đội) hoặc người (mẫu theo người). Ai đã có chỉ tiêu
/// trong tháng thì giữ nguyên (API bỏ qua). Mẫu hoa hồng bán hàng không hiện.
class WorkshopAssignPage extends ConsumerStatefulWidget {
  const WorkshopAssignPage({super.key, required this.period});

  final String period;

  @override
  ConsumerState<WorkshopAssignPage> createState() => _WorkshopAssignPageState();
}

class _WorkshopAssignPageState extends ConsumerState<WorkshopAssignPage> {
  KpiTemplate? _tpl;
  Set<String> _picked = const {};
  bool _busy = false;
  String? _error;

  Future<void> _pickTemplate(List<KpiTemplate> list) async {
    final id = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Mẫu KPI'),
        children: [
          OmniGroupSection(
            children: [
              for (final t in list)
                OmniGroupRow(
                  key: ValueKey('wa-tpl-${t.id}'),
                  title: t.name,
                  subtitle: t.subjectType == 'team'
                      ? 'Theo nhóm'
                      : 'Theo người',
                  selected: t.id == _tpl?.id,
                  chevron: false,
                  onTap: () => Navigator.of(sheet).pop(t.id),
                ),
            ],
          ),
        ],
      ),
    );
    if (id == null || !mounted) return;
    setState(() {
      final next = list.firstWhere((t) => t.id == id);
      if (next.subjectType != _tpl?.subjectType) _picked = const {};
      _tpl = next;
      _error = null;
    });
  }

  Future<void> _save() async {
    final tpl = _tpl;
    if (tpl == null || _picked.isEmpty) {
      setState(() => _error = 'Chọn mẫu và ít nhất một nhóm hoặc người.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final skipped = await ref
          .read(kpiSettingsActionsProvider)
          .applyWorkshop(
            tpl.id,
            subjects: [
              for (final id in _picked) (type: tpl.subjectType, id: id),
            ],
            period: widget.period,
          );
      if (!mounted) return;
      final made = _picked.length - skipped;
      showOmniToast(
        context,
        skipped > 0
            ? 'Đã giao $made · $skipped đã có KPI tháng này, giữ nguyên'
            : 'Đã giao KPI cho $made ${tpl.subjectType == 'team' ? 'nhóm' : 'người'}',
      );
      Navigator.of(context).pop();
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = 'Giao KPI · ${KpiFormat.monthLabel(widget.period)}';
    if (!ref.watch(kpiAccessProvider).manage) {
      return Scaffold(
        appBar: OmniAppBar(title: title),
        body: const OmniEmptyState(
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền giao KPI',
          message: 'Cần quyền quản lý KPI.',
        ),
      );
    }
    final templates = ref.watch(kpiTemplatesProvider);
    final tpl = _tpl;
    final team = tpl?.subjectType == 'team';
    final units = ref.watch(kpiUnitsProvider).valueOrNull ?? const [];
    final people = ref.watch(teamMembersProvider).valueOrNull ?? const [];
    final options = tpl == null
        ? const <String, String>{}
        : team
        ? {for (final u in units) u.id: u.name}
        : {for (final p in people) p.membershipId: p.name};
    return Scaffold(
      appBar: OmniAppBar(title: title),
      body: OmniDockLayer(
        dock: OmniBottomDock(
          action: FilledButton(
            key: const ValueKey('wa-save'),
            onPressed: _busy ? null : _save,
            child: Text(
              _busy
                  ? 'Đang giao…'
                  : _picked.isEmpty
                  ? 'Giao KPI'
                  : 'Giao cho ${_picked.length} ${team ? 'nhóm' : 'người'}',
              maxLines: 1,
            ),
          ),
        ),
        body: OmniAsyncView<List<KpiTemplate>>(
          value: templates,
          loading: const OmniSkeletonList(count: 6, height: 56),
          onRetry: () async => ref.invalidate(kpiTemplatesProvider),
          isEmpty: (l) => l.where((t) => !isCommissionTemplate(t)).isEmpty,
          empty: const OmniEmptyState(
            key: ValueKey('wa-empty'),
            icon: LucideIcons.fileQuestion,
            tone: OmniEmptyTone.neutral,
            title: 'Chưa có mẫu KPI',
            message: 'Tạo mẫu ở trang KPI trên web.',
          ),
          data: (all) {
            final list = all.where((t) => !isCommissionTemplate(t)).toList();
            return ListView(
              padding: EdgeInsets.fromLTRB(
                16,
                4,
                16,
                OmniDockLayer.listBottom(context),
              ),
              children: [
                if (_error case final e?) ...[
                  OmniBanner(
                    key: const ValueKey('wa-error'),
                    tone: OmniBannerTone.danger,
                    title: 'Chưa giao được',
                    message: e,
                  ),
                  const SizedBox(height: OmniSpacing.md),
                ],
                OmniGroupSection(
                  key: const ValueKey('wa-tpl'),
                  dividerIndent: 14,
                  children: [
                    OmniGroupRow(
                      key: const ValueKey('wa-tpl-row'),
                      title: 'Mẫu',
                      value: tpl?.name ?? 'Chọn mẫu',
                      onTap: _busy ? null : () => _pickTemplate(list),
                    ),
                  ],
                ),
                if (tpl != null) ...[
                  const SizedBox(height: OmniGroupSection.gap),
                  OmniGroupSection(
                    key: const ValueKey('wa-subjects'),
                    title: team ? 'Nhóm thợ' : 'Người',
                    dividerIndent: 14,
                    children: [
                      for (final o in options.entries)
                        OmniGroupRow(
                          key: ValueKey('wa-sub-${o.key}'),
                          title: o.value,
                          selected: _picked.contains(o.key),
                          chevron: false,
                          onTap: _busy
                              ? null
                              : () => setState(() {
                                  _error = null;
                                  _picked = _picked.contains(o.key)
                                      ? ({..._picked}..remove(o.key))
                                      : {..._picked, o.key};
                                }),
                        ),
                    ],
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
