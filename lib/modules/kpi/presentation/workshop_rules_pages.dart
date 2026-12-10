import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/kpi_settings.dart';
import '../domain/kpi_config.dart';
import '../domain/kpi_format.dart';
import '../domain/kpi_rules.dart';

/// Màn con của "Sửa KPI đội thợ" (`workshop_plan_page.dart`). Mỗi màn đọc bản
/// nháp qua [ValueListenable] và báo sửa qua `onChanged` — không lưu gì riêng
/// (trừ ngày công: lưu ngay qua `onWorkdays`). Nút Lưu ở màn chính.

/// Hệ số / ngày công tới 2 số lẻ: 1,2 · 25,5 · 1,25.
final _dec = NumberFormat('#,##0.##', 'vi_VN');

String _pct(double v) => '${NumberFormat('#,##0.#', 'vi_VN').format(v)}%';

Future<int?> _keypad(
  BuildContext context,
  String title,
  num? initial, {
  String unit = 'đ',
  int decimals = 0,
  bool requirePositive = false,
}) => showOmniMoneyKeypad(
  context: context,
  title: title,
  unit: unit,
  decimals: decimals,
  requirePositive: requirePositive,
  initial: initial == null ? null : (initial * _pow10(decimals)).round(),
);

int _pow10(int n) => n <= 0 ? 1 : 10 * _pow10(n - 1);

Widget _note(BuildContext context, String text, {Key? key}) => Padding(
  key: key,
  padding: const EdgeInsets.fromLTRB(
    OmniSpacing.xs,
    OmniSpacing.sm,
    OmniSpacing.xs,
    0,
  ),
  child: Text(
    text,
    style: OmniType.caption.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  ),
);

Widget _page({required String title, required List<Widget> children}) =>
    Scaffold(
      appBar: OmniAppBar(title: title),
      body: Builder(
        builder: (context) => ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            4,
            16,
            24 + MediaQuery.paddingOf(context).bottom,
          ),
          children: children,
        ),
      ),
    );

// ── Một mức thưởng ───────────────────────────────────────────────────────────

/// Sửa một mức: đạt, thưởng, tăng đều / nhảy bậc, bỏ mức. Trả `null` khi đóng
/// không đổi; `tier == null` = bỏ mức.
Future<({KpiTierCfg? tier})?> showWorkshopTierSheet({
  required BuildContext context,
  required int index,
  required KpiTierCfg tier,
}) => showOmniSheet<({KpiTierCfg? tier})>(
  context: context,
  builder: (_) => _TierSheet(index: index, tier: tier),
);

class _TierSheet extends StatefulWidget {
  const _TierSheet({required this.index, required this.tier});

  final int index;
  final KpiTierCfg tier;

  @override
  State<_TierSheet> createState() => _TierSheetState();
}

class _TierSheetState extends State<_TierSheet> {
  late var _t = widget.tier;

  @override
  Widget build(BuildContext context) {
    final n = widget.index + 1;
    return OmniSheetBody(
      semanticsLabel: 'Mức thưởng $n',
      header: OmniSheetHeader(
        title: 'Mức $n',
        trailing: OmniSheetTextAction(
          key: const ValueKey('wt-done'),
          label: 'Xong',
          strong: true,
          onPressed: () => Navigator.of(context).pop((tier: _t)),
        ),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupRow(
              key: const ValueKey('wt-at'),
              title: 'Đạt',
              value: KpiFormat.number(_t.at),
              onTap: () async {
                final v = await _keypad(
                  context,
                  'Mức $n: đạt',
                  _t.at,
                  unit: '',
                );
                if (v != null && mounted) {
                  setState(
                    () => _t = KpiTierCfg(
                      at: v.toDouble(),
                      amount: _t.amount,
                      ramp: _t.ramp,
                    ),
                  );
                }
              },
            ),
            OmniGroupRow(
              key: const ValueKey('wt-amount'),
              title: 'Thưởng',
              value: KpiFormat.money(_t.amount),
              onTap: () async {
                final v = await _keypad(context, 'Mức $n: thưởng', _t.amount);
                if (v != null && mounted) {
                  setState(
                    () => _t = KpiTierCfg(at: _t.at, amount: v, ramp: _t.ramp),
                  );
                }
              },
            ),
            OmniGroupRow(
              key: const ValueKey('wt-ramp'),
              title: 'Tăng đều',
              subtitle: _t.ramp
                  ? 'Thưởng tăng theo từng cây từ mức trước'
                  : 'Đủ mức mới được thưởng',
              chevron: false,
              trailing: Switch.adaptive(
                value: _t.ramp,
                onChanged: (v) => setState(
                  () => _t = KpiTierCfg(at: _t.at, amount: _t.amount, ramp: v),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.gap),
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('wt-remove'),
              title: 'Bỏ mức $n',
              destructive: true,
              chevron: false,
              onTap: () => Navigator.of(context).pop((tier: null)),
            ),
          ],
        ),
      ],
    );
  }
}

// ── Chia trong nhóm ──────────────────────────────────────────────────────────

/// Kiểu chia, nhân ngày công, công chuẩn, làm tròn; với chỉ tiêu tháng: quỹ
/// đội và phần từng người (tạm tính theo bản đang sửa).
class WorkshopSplitPage extends StatelessWidget {
  const WorkshopSplitPage({
    super.key,
    required this.rules,
    required this.ctx,
    required this.onChanged,
    this.onWorkdays,
    this.readOnly = false,
  });

  final ValueListenable<KpiRules> rules;

  /// Chỉ tiêu tháng (người, ngày công, quỹ); `null` = mẫu.
  final ValueListenable<KpiPlanConfig?> ctx;
  final ValueChanged<KpiRules> onChanged;

  /// Lưu ngày công một người (cần lý do); `null` = không sửa được.
  final Future<void> Function(String membershipId, double days, String reason)?
  onWorkdays;
  final bool readOnly;

  void _set(KpiSplitCfg s) => onChanged(rules.value.withSplit(s));

  Future<void> _pickRound(BuildContext context, KpiSplitCfg s) async {
    final v = await showOmniSheet<int>(
      context: context,
      builder: (context) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Làm tròn'),
        children: [
          OmniGroupSection(
            dividerIndent: 14,
            children: [
              for (final r in kpiRounds)
                OmniGroupRow(
                  key: ValueKey('ws-round-$r'),
                  title: KpiFormat.money(r),
                  selected: r == s.round,
                  chevron: false,
                  onTap: () => Navigator.of(context).pop(r),
                ),
            ],
          ),
        ],
      ),
    );
    if (v != null) _set(rules.value.split!.copyWith(round: v));
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder2(
    rules,
    ctx,
    builder: (context, r, plan) {
      final s = r.split ?? const KpiSplitCfg();
      final modes = s.modes;
      final names = {for (final m in plan?.members ?? const []) m.id: m.name};
      final preview = plan == null
          ? null
          : kpiSplitPreview(s, plan.pool, plan.workdays);
      final ro = readOnly;
      return _page(
        title: 'Chia trong nhóm',
        children: [
          OmniSegmented(
            key: const ValueKey('wp-split'),
            labels: [for (final m in modes) splitModeShort[m] ?? m],
            index: modes.indexOf(s.mode).clamp(0, modes.length - 1),
            onChanged: (i) {
              if (!ro) _set(s.copyWith(mode: modes[i]));
            },
          ),
          const SizedBox(height: OmniSpacing.md),
          OmniGroupSection(
            dividerIndent: 14,
            children: [
              OmniGroupRow(
                key: const ValueKey('ws-workday'),
                title: 'Nhân ngày công',
                chevron: false,
                trailing: Switch.adaptive(
                  value: s.workday,
                  onChanged: ro ? null : (v) => _set(s.copyWith(workday: v)),
                ),
              ),
              OmniGroupRow(
                key: const ValueKey('ws-std'),
                title: 'Công chuẩn',
                value: '${_dec.format(s.stdDays)} ngày',
                onTap: ro
                    ? null
                    : () async {
                        final v = await _keypad(
                          context,
                          'Công chuẩn (ngày)',
                          s.stdDays,
                          unit: 'ngày',
                          requirePositive: true,
                        );
                        if (v == null) return;
                        if (v > 31) {
                          if (context.mounted) {
                            showOmniToast(
                              context,
                              'Công chuẩn từ 1 đến 31 ngày.',
                            );
                          }
                          return;
                        }
                        _set(
                          rules.value.split!.copyWith(stdDays: v.toDouble()),
                        );
                      },
              ),
              OmniGroupRow(
                key: const ValueKey('ws-round'),
                title: 'Làm tròn',
                value: KpiFormat.money(s.round),
                onTap: ro ? null : () => _pickRound(context, s),
              ),
            ],
          ),
          if (s.mode == 'percent' && (s.percentSum - 100).abs() > 0.01) ...[
            const SizedBox(height: OmniSpacing.md),
            OmniBanner(
              key: const ValueKey('ws-pct'),
              tone: OmniBannerTone.warning,
              title: 'Tổng tỉ lệ đang là ${_pct(s.percentSum)}',
              message: 'Cần đúng 100% mới chốt được tháng.',
            ),
          ],
          const SizedBox(height: OmniGroupSection.gap),
          if (plan == null || preview == null)
            _note(
              context,
              'Mẫu đội: khi áp, người đang ở đội được chia đều; sửa cách chia '
              'ở chỉ tiêu từng tháng.',
              key: const ValueKey('ws-template'),
            )
          else ...[
            OmniGroupSection(
              key: const ValueKey('ws-pool'),
              title:
                  'Quỹ đội ${KpiFormat.monthLabel(plan.period).toLowerCase()}',
              children: [
                OmniGroupRow(
                  title: 'Quỹ đội',
                  subtitle: [
                    'Theo mốc ${KpiFormat.money(plan.gross)}',
                    '− phạt ${KpiFormat.money(plan.deducted)}',
                    if (plan.bonus > 0)
                      '+ thưởng ${KpiFormat.money(plan.bonus)}',
                  ].join(' '),
                  value: KpiFormat.money(plan.pool),
                  chevron: false,
                ),
              ],
            ),
            const SizedBox(height: OmniGroupSection.gap),
            if (preview.rows.isNotEmpty)
              OmniGroupSection(
                key: const ValueKey('ws-people'),
                title: 'Từng người',
                dividerIndent: 14,
                children: [
                  for (final row in preview.rows)
                    OmniGroupRow(
                      key: ValueKey('ws-p-${row.membershipId}'),
                      title: names[row.membershipId] ?? 'Thành viên',
                      subtitle: _personLine(s, row),
                      value: KpiFormat.money(row.amount),
                      onTap: () => showOmniSheet<void>(
                        context: context,
                        builder: (_) => _PersonSheet(
                          membershipId: row.membershipId,
                          name: names[row.membershipId] ?? 'Thành viên',
                          rules: rules,
                          ctx: ctx,
                          onChanged: onChanged,
                          onWorkdays: onWorkdays,
                          readOnly: readOnly,
                        ),
                      ),
                    ),
                  OmniGroupRow(
                    key: const ValueKey('ws-total'),
                    title: 'Tổng',
                    value: KpiFormat.money(
                      preview.rows.fold<int>(0, (a, x) => a + x.amount),
                    ),
                    chevron: false,
                  ),
                ],
              ),
            _note(
              context,
              preview.rows.isEmpty
                  ? 'Chưa có người trong danh sách chia.'
                  : 'Tạm tính theo cách chia đang sửa',
            ),
          ],
        ],
      );
    },
  );
}

String _weightLine(KpiSplitCfg s, double base) => switch (s.mode) {
  'percent' => 'Tỉ lệ ${_pct(base)}',
  'squad' => 'Hệ số tổ ${_dec.format(base)}',
  _ => 'Hệ số ${_dec.format(base)}',
};

String _personLine(KpiSplitCfg s, KpiShareRow r) => [
  _weightLine(s, r.base),
  if (s.workday) '${_dec.format(r.workdays)}/${_dec.format(s.stdDays)} công',
  _pct(r.share),
].join(' · ');

/// Sửa một người: hệ số / tỉ lệ (vào bản nháp) và ngày công (lưu ngay).
class _PersonSheet extends StatefulWidget {
  const _PersonSheet({
    required this.membershipId,
    required this.name,
    required this.rules,
    required this.ctx,
    required this.onChanged,
    required this.onWorkdays,
    required this.readOnly,
  });

  final String membershipId;
  final String name;
  final ValueListenable<KpiRules> rules;
  final ValueListenable<KpiPlanConfig?> ctx;
  final ValueChanged<KpiRules> onChanged;
  final Future<void> Function(String membershipId, double days, String reason)?
  onWorkdays;
  final bool readOnly;

  @override
  State<_PersonSheet> createState() => _PersonSheetState();
}

class _PersonSheetState extends State<_PersonSheet> {
  bool _busy = false;

  Future<void> _editWeight(KpiSplitCfg s, double base) async {
    final percent = s.mode == 'percent';
    final v = await _keypad(
      context,
      percent ? 'Tỉ lệ của ${widget.name}' : 'Hệ số của ${widget.name}',
      base,
      unit: percent ? '%' : '',
      decimals: percent ? 1 : 2,
    );
    if (v == null) return;
    final w = v / (percent ? 10 : 100);
    final split = widget.rules.value.split!;
    widget.onChanged(
      widget.rules.value.withSplit(split.withWeight(widget.membershipId, w)),
    );
  }

  Future<void> _editDays(double current) async {
    final save = widget.onWorkdays!;
    final v = await _keypad(
      context,
      'Ngày công của ${widget.name}',
      current,
      unit: 'ngày',
      decimals: 1,
    );
    if (v == null || !mounted) return;
    final days = v / 10;
    if (days > 31) {
      showOmniToast(context, 'Ngày công từ 0 đến 31.');
      return;
    }
    final reason = await showOmniPrompt(
      context: context,
      title: 'Lý do sửa ngày công',
      message: '${widget.name}: ${_dec.format(days)} ngày',
      hintText: 'Vd: nghỉ phép 2 ngày',
      confirmLabel: 'Lưu',
      maxLength: 500,
      fieldKey: const ValueKey('ws-days-reason'),
    );
    if (reason == null || reason.isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      await save(widget.membershipId, days, reason);
    } on AppException catch (e) {
      if (mounted) showOmniToast(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder2(
    widget.rules,
    widget.ctx,
    builder: (context, r, plan) {
      final s = r.split ?? const KpiSplitCfg();
      final preview = kpiSplitPreview(
        s,
        plan?.pool ?? 0,
        plan?.workdays ?? const {},
      );
      final row = preview.rows
          .where((x) => x.membershipId == widget.membershipId)
          .firstOrNull;
      if (row == null) return const SizedBox.shrink();
      final ro = widget.readOnly || _busy;
      final percent = s.mode == 'percent';
      return OmniSheetBody(
        semanticsLabel: 'Chia thưởng của ${widget.name}',
        // Sửa vào bản nháp ngay khi đổi: một nút "Xong", không ✕ (cùng việc).
        header: OmniSheetHeader(
          title: widget.name,
          close: false,
          trailing: OmniSheetTextAction(
            label: 'Xong',
            strong: true,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
        children: [
          OmniGroupSection(
            dividerIndent: 14,
            children: [
              OmniGroupRow(
                key: const ValueKey('ws-weight'),
                title: percent ? 'Tỉ lệ' : 'Hệ số',
                subtitle: s.mode == 'squad' ? 'Theo hệ số tổ' : null,
                value: percent ? _pct(row.base) : _dec.format(row.base),
                chevron: s.mode != 'squad' && !ro,
                onTap: s.mode == 'squad' || ro
                    ? null
                    : () => _editWeight(s, row.base),
              ),
              if (s.workday)
                OmniGroupRow(
                  key: const ValueKey('ws-days'),
                  title: 'Ngày công',
                  subtitle: widget.onWorkdays == null
                      ? null
                      : 'Sửa cần lý do · lưu ngay',
                  value: _busy ? 'Đang lưu…' : _dec.format(row.workdays),
                  chevron: widget.onWorkdays != null && !ro,
                  onTap: widget.onWorkdays == null || ro
                      ? null
                      : () => _editDays(row.workdays),
                ),
            ],
          ),
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('ws-share'),
                title: 'Phần được chia',
                subtitle: [
                  if (s.workday)
                    '${percent ? _pct(row.base) : _dec.format(row.base)} × '
                        '${_dec.format(row.workdays)} công'
                  else
                    percent ? _pct(row.base) : 'Hệ số ${_dec.format(row.base)}',
                  '= ${_pct(row.share)} quỹ đội',
                ].join(' '),
                value: KpiFormat.money(row.amount),
                chevron: false,
              ),
            ],
          ),
        ],
      );
    },
  );
}

/// Nghe hai nguồn cùng lúc.
class ValueListenableBuilder2<A, B> extends StatelessWidget {
  const ValueListenableBuilder2(
    this.a,
    this.b, {
    super.key,
    required this.builder,
  });

  final ValueListenable<A> a;
  final ValueListenable<B> b;
  final Widget Function(BuildContext context, A a, B b) builder;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<A>(
    valueListenable: a,
    builder: (context, va, _) => ValueListenableBuilder<B>(
      valueListenable: b,
      builder: (context, vb, _) => builder(context, va, vb),
    ),
  );
}

// ── Lỗi trừ thưởng ───────────────────────────────────────────────────────────

/// Trần trừ (% thưởng) + tiền mỗi lần cho từng loại lỗi (bật / tắt).
class WorkshopPenaltyPage extends StatelessWidget {
  const WorkshopPenaltyPage({
    super.key,
    required this.rules,
    required this.onChanged,
    this.readOnly = false,
  });

  final ValueListenable<KpiRules> rules;
  final ValueChanged<KpiRules> onChanged;
  final bool readOnly;

  void _set(KpiPenaltiesCfg p) => onChanged(rules.value.withPenalties(p));

  Future<void> _amount(BuildContext context, String kind, int? current) async {
    final v = await _keypad(
      context,
      KpiFormat.kindLabel(kind),
      current,
      requirePositive: true,
    );
    if (v != null) _set(rules.value.penalties.withRule(kind, v));
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<KpiRules>(
    valueListenable: rules,
    builder: (context, r, _) {
      final p = r.penalties;
      final ro = readOnly;
      return _page(
        title: 'Lỗi trừ thưởng',
        children: [
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('wl-cap'),
                title: 'Trừ tối đa',
                value: '${KpiFormat.number(p.capPct)}% thưởng',
                onTap: ro
                    ? null
                    : () async {
                        final v = await _keypad(
                          context,
                          'Trừ tối đa (% thưởng)',
                          p.capPct,
                          unit: '%',
                        );
                        if (v == null) return;
                        _set(
                          rules.value.penalties.withCap(
                            v.clamp(0, 100).toDouble(),
                          ),
                        );
                      },
              ),
            ],
          ),
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupSection(
            key: const ValueKey('wl-kinds'),
            title: 'Loại lỗi',
            dividerIndent: 14,
            children: [
              for (final k in kpiPenaltyKinds)
                OmniGroupRow(
                  key: ValueKey('wl-$k'),
                  title: KpiFormat.kindLabel(k),
                  subtitle: p.amounts[k] == null
                      ? 'Không trừ'
                      : '${KpiFormat.money(p.amounts[k]!)} mỗi lần ghi',
                  chevron: false,
                  onTap: ro || p.amounts[k] == null
                      ? null
                      : () => _amount(context, k, p.amounts[k]),
                  trailing: Switch.adaptive(
                    value: p.amounts[k] != null,
                    onChanged: ro
                        ? null
                        : (on) => on
                              ? _amount(context, k, null)
                              : _set(p.withRule(k, null)),
                  ),
                ),
            ],
          ),
        ],
      );
    },
  );
}

// ── Cây được tính ────────────────────────────────────────────────────────────

/// Kế hoạch + cột "Đã duyệt" + ai duyệt thì tính (web `CountingCard`). Tắt =
/// theo KPI đội cũ (`counting: null`).
class WorkshopCountingPage extends ConsumerWidget {
  const WorkshopCountingPage({
    super.key,
    required this.rules,
    required this.onChanged,
    this.teamId,
    this.recount = true,
    this.readOnly = false,
  });

  final ValueListenable<KpiRules> rules;
  final ValueChanged<KpiRules> onChanged;

  /// Đội của chỉ tiêu: kế hoạch của đội lên đầu khi thêm.
  final String? teamId;

  /// Chỉ tiêu tháng: lưu cột mới thì cả tháng đếm lại.
  final bool recount;
  final bool readOnly;

  void _set(KpiCountingCfg? c) => onChanged(rules.value.withCounting(c));

  Future<void> _addProject(
    BuildContext context,
    KpiCountingCfg c,
    List<KpiProject> all,
  ) async {
    final others =
        [
          for (final p in all)
            if (!p.archived && !c.projectIds.contains(p.id)) p,
        ]..sort((a, b) {
          final ta = a.teamId != null && a.teamId == teamId ? 0 : 1;
          final tb = b.teamId != null && b.teamId == teamId ? 0 : 1;
          return ta != tb ? ta - tb : a.name.compareTo(b.name);
        });
    final picked = await showOmniSheet<KpiProject>(
      context: context,
      builder: (context) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Thêm kế hoạch'),
        children: [
          if (others.isEmpty)
            _note(context, 'Không còn kế hoạch nào để thêm.')
          else
            OmniGroupSection(
              dividerIndent: 14,
              children: [
                for (final p in others)
                  OmniGroupRow(
                    key: ValueKey('wc-pick-${p.id}'),
                    title: p.name,
                    subtitle: p.teamId != null && p.teamId == teamId
                        ? 'Kế hoạch của đội'
                        : null,
                    chevron: false,
                    onTap: () => Navigator.of(context).pop(p),
                  ),
              ],
            ),
        ],
      ),
    );
    if (picked != null) {
      _set((rules.value.counting ?? c).toggleProject(picked));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ValueListenableBuilder<KpiRules>(
        valueListenable: rules,
        builder: (context, r, _) {
          final c = r.counting;
          final ro = readOnly;
          final projects = c == null
              ? const AsyncValue<List<KpiProject>>.data([])
              : ref.watch(kpiProjectsProvider);
          final all = projects.valueOrNull ?? const <KpiProject>[];
          final byId = {for (final p in all) p.id: p};
          final chosen = [
            for (final id in c?.projectIds ?? const <String>[])
              byId[id] ?? KpiProject(id: id, name: 'Kế hoạch không còn'),
          ];
          final multi = chosen.length > 1;
          final sections = [
            for (final p in chosen)
              for (final s in p.sections)
                (id: s.id, label: multi ? '${p.name} · ${s.name}' : s.name),
          ];
          return _page(
            title: 'Cây được tính',
            children: [
              OmniGroupSection(
                children: [
                  OmniGroupRow(
                    key: const ValueKey('wc-own'),
                    title: 'Tự cài cột đếm',
                    chevron: false,
                    trailing: Switch.adaptive(
                      value: c != null,
                      onChanged: ro
                          ? null
                          : (on) => _set(on ? const KpiCountingCfg() : null),
                    ),
                  ),
                ],
              ),
              if (c == null)
                _note(
                  context,
                  'Đang đếm theo cấu hình KPI đội cũ.',
                  key: const ValueKey('wc-legacy'),
                )
              else ...[
                if (c.problem case final p?) ...[
                  const SizedBox(height: OmniSpacing.md),
                  OmniBanner(
                    key: const ValueKey('wc-problem'),
                    tone: OmniBannerTone.warning,
                    message: p,
                  ),
                ],
                const SizedBox(height: OmniGroupSection.gap),
                OmniGroupSection(
                  key: const ValueKey('wc-projects'),
                  title: 'Kế hoạch',
                  dividerIndent: 14,
                  children: [
                    for (final p in chosen)
                      OmniGroupRow(
                        key: ValueKey('wc-project-${p.id}'),
                        title: p.name,
                        chevron: false,
                        trailing: ro
                            ? null
                            : IconButton(
                                tooltip: 'Bỏ ${p.name}',
                                icon: const Icon(LucideIcons.x, size: 18),
                                onPressed: () => _set(c.toggleProject(p)),
                              ),
                      ),
                    if (projects.hasError)
                      OmniGroupRow(
                        key: const ValueKey('wc-projects-error'),
                        title: 'Không tải được kế hoạch',
                        value: 'Thử lại',
                        chevron: false,
                        onTap: () => ref.invalidate(kpiProjectsProvider),
                      )
                    else if (!ro)
                      OmniGroupRow.add(
                        key: const ValueKey('wc-add'),
                        title: projects.isLoading
                            ? 'Đang tải kế hoạch…'
                            : 'Thêm kế hoạch',
                        onTap: projects.hasValue
                            ? () => _addProject(context, c, all)
                            : null,
                      ),
                  ],
                ),
                const SizedBox(height: OmniGroupSection.gap),
                if (sections.isEmpty) ...[
                  const OmniGroupHeader(title: 'Cột “Đã duyệt”'),
                  _note(
                    context,
                    'Chọn kế hoạch trước',
                    key: const ValueKey('wc-sections-empty'),
                  ),
                ] else
                  OmniGroupSection(
                    key: const ValueKey('wc-sections'),
                    title: 'Cột “Đã duyệt”',
                    dividerIndent: 14,
                    children: [
                      for (final s in sections)
                        OmniGroupRow(
                          key: ValueKey('wc-section-${s.id}'),
                          title: s.label,
                          selected: c.sectionIds.contains(s.id),
                          chevron: false,
                          onTap: ro ? null : () => _set(c.toggleSection(s.id)),
                        ),
                    ],
                  ),
                const SizedBox(height: OmniGroupSection.gap),
                OmniGroupSection(
                  key: const ValueKey('wc-confirmers'),
                  title: 'Ai duyệt thì tính',
                  dividerIndent: 14,
                  children: [
                    for (final (key, label, on) in [
                      ('qc', 'Quản lý / trưởng đội', c.qc),
                      ('admin', 'Quản trị', c.admin),
                      ('worker', 'Thợ', c.worker),
                    ])
                      OmniGroupRow(
                        key: ValueKey('wc-by-$key'),
                        title: label,
                        selected: on,
                        chevron: false,
                        onTap: ro
                            ? null
                            : () => _set(
                                c.copyWith(
                                  qc: key == 'qc' ? !on : null,
                                  admin: key == 'admin' ? !on : null,
                                  worker: key == 'worker' ? !on : null,
                                ),
                              ),
                      ),
                  ],
                ),
                if (recount)
                  _note(
                    context,
                    'Lưu cột mới thì cả tháng được đếm lại từ lịch sử duyệt.',
                  ),
              ],
            ],
          );
        },
      );
}
