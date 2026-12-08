import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../application/board_actions.dart';
import '../application/plans_providers.dart';
import '../domain/plan.dart';

/// Một cây đưa vào xưởng: id + tên hiện trên dòng; [busy] = cây đang có việc
/// tân trang chưa xong (server bỏ qua, `meta.skipped`).
typedef WorkshopUnit = ({String id, String label, String? note, bool busy});

/// "Đưa vào xưởng" (artifact viec-dua-xuong; web `send-workshop-dialog.tsx`):
/// chọn kế hoạch rồi nhóm việc (mặc định nhóm đầu), mỗi cây một việc
/// (`POST /tasks/from-units`). Không chọn sẵn kế hoạch: đàn cơ, đàn điện, bảo
/// hành là ba kế hoạch khác nhau. Cây đang ở xưởng mờ đi, server bỏ qua.
/// Trả true khi đã tạo ít nhất một việc.
Future<bool> showSendToWorkshopSheet(
  BuildContext context, {
  required List<WorkshopUnit> units,
}) async =>
    await showOmniSheet<bool>(
      context: context,
      builder: (_) => _SendSheet(units: units),
    ) ??
    false;

class _SendSheet extends ConsumerStatefulWidget {
  const _SendSheet({required this.units});

  final List<WorkshopUnit> units;

  @override
  ConsumerState<_SendSheet> createState() => _SendSheetState();
}

class _SendSheetState extends ConsumerState<_SendSheet> {
  Plan? _plan;
  String? _section;
  bool _saving = false;
  String? _error;

  Future<void> _pickPlan(List<Plan> plans) async {
    final picked = await showOmniSheet<Plan>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Kế hoạch'),
        children: [
          if (plans.isEmpty)
            const OmniGroupSection(
              children: [
                OmniGroupRow(
                  title: 'Chưa có kế hoạch đang chạy nào bạn quản lý được.',
                  chevron: false,
                ),
              ],
            )
          else
            OmniGroupSection(
              dividerIndent: 16,
              children: [
                for (final p in plans)
                  OmniGroupRow(
                    key: ValueKey('workshop-plan-${p.id}'),
                    title: p.name,
                    subtitle: p.teamName,
                    selected: p.id == _plan?.id,
                    onTap: () => Navigator.of(sheet).pop(p),
                  ),
              ],
            ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _plan = picked;
      _section = picked.sections.firstOrNull?.id;
      _error = null;
    });
  }

  Future<void> _pickSection() async {
    final plan = _plan;
    if (plan == null) return;
    final picked = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Nhóm việc'),
        children: [
          OmniGroupSection(
            dividerIndent: 16,
            children: [
              for (final s in plan.sections)
                OmniGroupRow(
                  key: ValueKey('workshop-section-${s.id}'),
                  title: s.name,
                  selected: s.id == _section,
                  onTap: () => Navigator.of(sheet).pop(s.id),
                ),
            ],
          ),
        ],
      ),
    );
    if (picked != null && mounted) setState(() => _section = picked);
  }

  Future<void> _submit() async {
    final plan = _plan;
    if (plan == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final res = await ref
          .read(boardActionsProvider)
          .fromUnits(
            planId: plan.id,
            sectionId: _section,
            unitIds: [for (final u in widget.units) u.id],
          );
      final s = res.skipped.length;
      showOmniToast(
        null,
        res.created == 0
            ? 'Không tạo việc nào: $s ${Vocab.unit} đang có việc ${Vocab.refurb}.'
            : s > 0
            ? 'Đã tạo ${res.created} việc xưởng, bỏ qua $s ${Vocab.unit} đang có việc ${Vocab.refurb}.'
            : 'Đã tạo ${res.created} việc xưởng. Mỗi việc nối với một ${Vocab.unit}.',
        messenger: messenger,
      );
      navigator.pop(res.created > 0);
    } on ValidationException catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error =
              e.errors['section_id']?.firstOrNull ??
              e.errors['project_id']?.firstOrNull ??
              e.errors['unit_ids']?.firstOrNull ??
              e.message;
        });
      }
    } on AppException catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final plans = ref.watch(workshopPlansProvider);
    final plan = _plan;
    final sectionName = plan?.sections
        .where((s) => s.id == _section)
        .firstOrNull
        ?.name;
    final free = widget.units.where((u) => !u.busy).length;

    return OmniSheetBody(
      semanticsLabel: 'Đưa vào xưởng',
      header: OmniSheetHeader(
        title: 'Đưa vào xưởng',
        subtitle:
            '${widget.units.length} ${Vocab.unit} · mỗi ${Vocab.unit} một việc',
      ),
      footer: FilledButton(
        key: const Key('workshop-submit'),
        onPressed: plan == null || free == 0 || _saving ? null : _submit,
        child: Text(free == 0 ? 'Tạo việc' : 'Tạo $free việc'),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 16,
          children: [
            OmniGroupRow(
              key: const Key('workshop-plan'),
              title: 'Kế hoạch',
              subtitle: plan?.name ?? 'Chọn kế hoạch',
              error: plans.hasError
                  ? 'Không tải được danh sách kế hoạch.'
                  : _error,
              chevron: true,
              onTap: plans.valueOrNull == null
                  ? null
                  : () => _pickPlan(plans.valueOrNull!),
            ),
            if (plan != null && plan.sections.isNotEmpty)
              OmniGroupRow(
                key: const Key('workshop-section'),
                title: 'Nhóm việc',
                subtitle: sectionName ?? 'Chọn nhóm việc',
                chevron: true,
                onTap: _pickSection,
              ),
          ],
        ),
        OmniGroupSection(
          dividerIndent: 16,
          children: [
            for (final u in widget.units)
              Opacity(
                opacity: u.busy ? .55 : 1,
                child: OmniGroupRow(
                  key: ValueKey('workshop-unit-${u.id}'),
                  title: u.label,
                  subtitle: u.busy ? 'Đang ở xưởng · bỏ qua' : u.note,
                  chevron: false,
                ),
              ),
          ],
        ),
      ],
    );
  }
}
