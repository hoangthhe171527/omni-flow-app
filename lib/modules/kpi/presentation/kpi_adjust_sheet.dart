import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../inventory/inventory.dart' show showMoneyKeypad;
import '../application/kpi_actions.dart';
import '../application/kpi_providers.dart';
import '../domain/kpi_format.dart';
import '../domain/kpi_models.dart';

/// Sheet **Ghi thưởng / phạt** (artifact K0 màn 4) của trưởng đội: Thưởng |
/// Phạt, lý do (chip), số tiền đủ số (theo danh mục, chạm để sửa), áp cho,
/// tháng, ghi chú; MỘT nút chính ghi rõ hậu quả ("Ghi phạt · −300.000đ").
///
/// Ghi là có hiệu lực ngay (quyết định K0 §8) — không hỏi lại; màn gọi hiện
/// toast "Hoàn tác". Trả kết quả ghi, null khi đóng không ghi.
Future<KpiAdjustResult?> showKpiAdjustSheet({
  required BuildContext context,
  required KpiPlanDetail plan,
}) => showOmniSheet<KpiAdjustResult>(
  context: context,
  builder: (_) => KpiAdjustSheet(plan: plan),
);

class KpiAdjustSheet extends ConsumerStatefulWidget {
  const KpiAdjustSheet({super.key, required this.plan});

  final KpiPlanDetail plan;

  @override
  ConsumerState<KpiAdjustSheet> createState() => _KpiAdjustSheetState();
}

class _KpiAdjustSheetState extends ConsumerState<KpiAdjustSheet> {
  final _note = TextEditingController();
  bool _bonus = false;
  String _kind = KpiFormat.penaltyKinds.first;

  /// Số người dùng tự nhập; null = theo danh mục (phạt) / chưa nhập (thưởng).
  int? _custom;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  int get _rule => _bonus ? 0 : widget.plan.ruleAmount(_kind);
  bool get _fromRule => _custom == null && _rule > 0;
  int get _amount => _custom ?? _rule;

  Future<void> _editAmount() async {
    final v = await showMoneyKeypad(
      context: context,
      title: _bonus ? 'Tiền thưởng' : 'Tiền phạt',
      initial: _amount,
    );
    if (v == null || !mounted) return;
    setState(() {
      _custom = v;
      _error = null;
    });
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final note = _note.text.trim();
    try {
      final r = await ref
          .read(kpiActionsProvider)
          .addAdjustment(
            widget.plan.id,
            kind: _bonus ? 'bonus' : _kind,
            amount: _fromRule ? null : _amount,
            note: note.isEmpty ? null : note,
          );
      HapticFeedback.mediumImpact();
      if (mounted) Navigator.of(context).pop(r);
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
    final scheme = Theme.of(context).colorScheme;
    final plan = widget.plan;
    final amount = _amount;
    final signed = _bonus ? amount : -amount;
    final money = amount == 0
        ? KpiFormat.money(0)
        : KpiFormat.signedMoney(signed);
    final month = ref.watch(kpiThisMonthProvider);
    final hint = _fromRule
        ? 'Theo danh mục · chạm để sửa'
        : amount == 0
        ? 'Chạm để nhập số tiền'
        : 'Chạm để sửa';
    final label = _bonus ? 'Ghi thưởng' : 'Ghi phạt';

    return OmniSheetBody(
      semanticsLabel: 'Ghi thưởng hoặc phạt',
      header: const OmniSheetHeader(title: 'Ghi thưởng / phạt'),
      footer: FilledButton(
        key: const ValueKey('kpi-adjust-submit'),
        onPressed: amount <= 0 || _busy ? null : _submit,
        child: Text(amount <= 0 ? label : '$label · $money'),
      ),
      children: [
        OmniSegmented(
          labels: const ['Thưởng', 'Phạt'],
          index: _bonus ? 0 : 1,
          onChanged: (i) => setState(() {
            _bonus = i == 0;
            _custom = null;
            _error = null;
          }),
        ),
        if (!_bonus)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  OmniSpacing.xs,
                  OmniSpacing.xs,
                  OmniSpacing.xs,
                  OmniSpacing.sm,
                ),
                child: Text(
                  'LÝ DO',
                  style: OmniType.caption.copyWith(
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              Wrap(
                spacing: OmniSpacing.sm,
                runSpacing: OmniSpacing.sm,
                children: [
                  // Mục trừ tự đặt của tổ (API #327) đứng sau các loại có sẵn.
                  for (final k in [
                    ...KpiFormat.penaltyKinds,
                    for (final r in plan.customRules) r.kind,
                  ])
                    OmniChoicePill(
                      key: ValueKey('kpi-kind-$k'),
                      label: plan.ruleName(k) ?? KpiFormat.reasonChip(k),
                      selected: _kind == k,
                      onTap: () => setState(() {
                        _kind = k;
                        _custom = null;
                        _error = null;
                      }),
                    ),
                ],
              ),
            ],
          ),
        Semantics(
          button: true,
          label:
              '${_bonus ? 'Số tiền thưởng' : 'Số tiền phạt'} '
              '${KpiFormat.money(amount)}. $hint',
          excludeSemantics: true,
          child: InkWell(
            key: const ValueKey('kpi-adjust-amount'),
            borderRadius: OmniRadius.xlAll,
            onTap: _busy ? null : _editAmount,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: OmniSpacing.md),
              child: Column(
                children: [
                  omniMoneyText(
                    money,
                    unitColor: _bonus
                        ? scheme.onSurfaceVariant
                        : OmniColors.dangerTextOf(context),
                    style: OmniType.moneySheet.copyWith(
                      height: 1.2,
                      color: _bonus || amount == 0
                          ? scheme.onSurface
                          : OmniColors.dangerTextOf(context),
                    ),
                  ),
                  Text(
                    hint,
                    style: OmniType.caption.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        OmniGroupSection(
          dividerIndent: OmniSpacing.lg,
          children: [
            OmniGroupRow(
              title: 'Áp cho',
              value: plan.subject.isTeam
                  ? 'Cả đội'
                  : (plan.subject.name.isEmpty ? '—' : plan.subject.name),
            ),
            OmniGroupRow(title: 'Tháng', value: KpiFormat.monthShort(month)),
          ],
        ),
        OmniGroupSection(
          dividerIndent: OmniSpacing.lg,
          children: [
            OmniGroupField(
              label: 'Ghi chú',
              error: _error,
              child: TextField(
                key: const ValueKey('kpi-adjust-note'),
                controller: _note,
                enabled: !_busy,
                minLines: 1,
                maxLines: 3,
                maxLength: 500,
                textCapitalization: TextCapitalization.sentences,
                style: OmniType.input.copyWith(color: scheme.onSurface),
                decoration: omniBareDecoration(
                  const InputDecoration(
                    hintText: 'Vd: Khách báo phím La4 kêu',
                    counterText: '',
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
