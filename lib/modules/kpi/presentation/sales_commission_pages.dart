import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/utils/formatters.dart';
import '../../../core/utils/thousands_input_formatter.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../domain/kpi_format.dart';
import '../domain/sales_commission.dart';
import '../domain/sales_kpi_detail.dart';

/// Các màn con của trang Giao chỉ tiêu bán hàng (artifact "Công thức hoa hồng
/// + Bảng KPI chi tiết" R93Szw9xfya6zGvMaMwnY8, duyệt 13/12/2026): mỗi phần
/// hoa hồng một màn (% Lợi nhuận, % Doanh thu, Thưởng, Tính thử) và Bảng KPI
/// chi tiết. Màn con sửa thẳng bản nháp của trang Giao; Lưu ở trang Giao.

String _pct(double v) => '${KpiFormat.number(v)}%';

String _money(double v) => KpiFormat.money(v.round());

Widget _switch(bool value, ValueChanged<bool> onChanged, {Key? key}) =>
    Switch.adaptive(key: key, value: value, onChanged: onChanged);

/// Bảng KPI chi tiết đang sửa + người nghe (trang Giao đánh dấu "đã sửa").
class DetailEditor extends ChangeNotifier {
  DetailEditor(this.draft);

  final DetailDraft draft;

  void edit(VoidCallback f) {
    f();
    notifyListeners();
  }
}

/// Bộ số tự nhập của "Tính thử".
class CommissionTry extends ChangeNotifier {
  double revenue = 200000000;
  double profit = 60000000;
  double score = 100;

  void edit(VoidCallback f) {
    f();
    notifyListeners();
  }
}

Future<String?> _pick(
  BuildContext context,
  String title,
  Map<String, String> options, {
  String? current,
  Map<String, String> subtitles = const {},
}) => showOmniSheet<String>(
  context: context,
  builder: (sheet) => OmniSheetBody(
    header: OmniSheetHeader(title: title),
    children: [
      OmniGroupSection(
        children: [
          for (final e in options.entries)
            OmniGroupRow(
              key: ValueKey('pick-${e.key}'),
              title: e.value,
              subtitle: subtitles[e.key],
              selected: e.key == current,
              chevron: false,
              onTap: () => Navigator.of(sheet).pop(e.key),
            ),
        ],
      ),
    ],
  ),
);

// ── Sheet sửa số ─────────────────────────────────────────────────────────────

/// Một ô số của sheet: tiền (`money`, có dấu chấm nghìn) hoặc số thập phân.
class SheetField {
  const SheetField({
    required this.label,
    this.money = false,
    this.unit,
    this.initial,
    this.hint,
  });

  final String label;
  final bool money;

  /// Chữ đơn vị sau ô (đ, %, khách…).
  final String? unit;
  final double? initial;

  /// Chữ mờ khi ô trống (vd "Trở lên").
  final String? hint;
}

typedef SheetResult = ({List<double?> values, bool on, bool remove});

/// Sheet nhiều ô số (Từ / Đến / Tỉ lệ; Mốc; Dùng / Mục tiêu / Trọng số). Một
/// sheet mỗi lúc: ô gõ thẳng, không mở thêm bàn phím số chồng lên.
Future<SheetResult?> showNumberSheet(
  BuildContext context, {
  required String title,
  String? subtitle,
  required List<SheetField> fields,
  String? switchLabel,
  bool switchValue = true,
  List<(String, String)> info = const [],
  String? note,
  String? removeLabel,
  bool canRemove = true,
}) => showOmniSheet<SheetResult>(
  context: context,
  builder: (_) => _NumberSheet(
    title: title,
    subtitle: subtitle,
    fields: fields,
    switchLabel: switchLabel,
    switchValue: switchValue,
    info: info,
    note: note,
    removeLabel: removeLabel,
    canRemove: canRemove,
  ),
);

class _NumberSheet extends StatefulWidget {
  const _NumberSheet({
    required this.title,
    required this.subtitle,
    required this.fields,
    required this.switchLabel,
    required this.switchValue,
    required this.info,
    required this.note,
    required this.removeLabel,
    required this.canRemove,
  });

  final String title;
  final String? subtitle;
  final List<SheetField> fields;
  final String? switchLabel;
  final bool switchValue;
  final List<(String, String)> info;
  final String? note;
  final String? removeLabel;
  final bool canRemove;

  @override
  State<_NumberSheet> createState() => _NumberSheetState();
}

class _NumberSheetState extends State<_NumberSheet> {
  late final List<TextEditingController> _ctrl;
  late bool _on = widget.switchValue;

  static String _text(SheetField f) {
    final v = f.initial;
    if (v == null) return '';
    if (f.money) return Formatters.number(v.round());
    return v == v.roundToDouble() ? '${v.round()}' : '$v'.replaceAll('.', ',');
  }

  static double? _parse(SheetField f, String s) {
    final t = s.trim();
    if (t.isEmpty) return null;
    if (f.money) return double.tryParse(t.replaceAll(RegExp(r'[^0-9]'), ''));
    return double.tryParse(t.replaceAll(',', '.'));
  }

  @override
  void initState() {
    super.initState();
    _ctrl = [
      for (final f in widget.fields) TextEditingController(text: _text(f)),
    ];
  }

  @override
  void dispose() {
    for (final c in _ctrl) {
      c.dispose();
    }
    super.dispose();
  }

  void _done() => Navigator.of(context).pop<SheetResult>((
    values: [
      for (var i = 0; i < widget.fields.length; i++)
        _parse(widget.fields[i], _ctrl[i].text),
    ],
    on: _on,
    remove: false,
  ));

  @override
  Widget build(BuildContext context) {
    final showFields = widget.switchLabel == null || _on;
    return OmniSheetBody(
      header: OmniSheetHeader(title: widget.title, subtitle: widget.subtitle),
      footer: FilledButton(
        key: const ValueKey('ns-done'),
        onPressed: _done,
        child: const Text('Xong', maxLines: 1),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          footer: widget.note,
          children: [
            if (widget.switchLabel case final label?)
              OmniGroupRow(
                key: const ValueKey('ns-on'),
                title: label,
                chevron: false,
                onTap: () => setState(() => _on = !_on),
                trailing: _switch(
                  _on,
                  (v) => setState(() => _on = v),
                  key: const ValueKey('ns-on-switch'),
                ),
              ),
            if (showFields) ...[
              for (final (label, value) in widget.info)
                OmniGroupRow(title: label, value: value, chevron: false),
              for (var i = 0; i < widget.fields.length; i++)
                OmniGroupField(
                  label: widget.fields[i].label,
                  child: TextField(
                    key: ValueKey('ns-field-$i'),
                    controller: _ctrl[i],
                    autofocus: i == 0 && widget.switchLabel == null,
                    textInputAction: i == widget.fields.length - 1
                        ? TextInputAction.done
                        : TextInputAction.next,
                    onSubmitted: i == widget.fields.length - 1
                        ? (_) => _done()
                        : null,
                    keyboardType: widget.fields[i].money
                        ? TextInputType.number
                        : const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: widget.fields[i].money
                        ? const [ThousandsInputFormatter()]
                        : [
                            FilteringTextInputFormatter.allow(
                              RegExp(r'[0-9,.]'),
                            ),
                          ],
                    style: OmniType.input.copyWith(
                      fontFeatures: OmniType.tabular,
                    ),
                    decoration: omniBareDecoration(
                      InputDecoration(
                        hintText: widget.fields[i].hint,
                        suffixText: widget.fields[i].unit,
                      ),
                    ),
                  ),
                ),
            ],
          ],
        ),
        if (widget.removeLabel case final label?) ...[
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('ns-remove'),
                title: label,
                destructive: true,
                onTap: widget.canRemove
                    ? () => Navigator.of(
                        context,
                      ).pop<SheetResult>((values: [], on: _on, remove: true))
                    : null,
              ),
            ],
          ),
        ],
      ],
    );
  }
}

// ── % Lợi nhuận / % Doanh thu ────────────────────────────────────────────────

/// Một dòng % (artifact màn `bac`): công tắc, cách tính, các mức, ví dụ.
class SalesLinePage extends StatefulWidget {
  const SalesLinePage({super.key, required this.draft, required this.metric});

  final CommissionDraft draft;
  final String metric;

  @override
  State<SalesLinePage> createState() => _SalesLinePageState();
}

class _SalesLinePageState extends State<SalesLinePage> {
  double? _base;

  LineDraft get _line => widget.draft.lines[widget.metric]!;

  /// Số ví dụ mặc định: trong mức cuối (từ của mức cuối × 1,2).
  double _defaultBase() {
    final from = _line.tiers.isEmpty ? 0.0 : _line.tiers.last.from ?? 0;
    return from > 0 ? (from * 1.2 / 1000000).roundToDouble() * 1000000 : 1e8;
  }

  String _range(TierDraft t) => t.to == null
      ? 'Từ ${_money(t.from ?? 0)} trở lên'
      : 'Từ ${_money(t.from ?? 0)} đến ${_money(t.to!)}';

  Future<void> _editTier(int i) async {
    final t = _line.tiers[i];
    final r = await showNumberSheet(
      context,
      title: 'Mức ${i + 1}',
      subtitle: commissionLineLabel(widget.metric),
      fields: [
        SheetField(label: 'Từ', money: true, unit: 'đ', initial: t.from),
        SheetField(
          label: 'Đến',
          money: true,
          unit: 'đ',
          initial: t.to,
          hint: 'Trở lên',
        ),
        SheetField(label: 'Tỉ lệ', unit: '%', initial: t.rate),
      ],
      note: 'Để trống “Đến” ở mức cuối để tính cho mọi phần vượt.',
      removeLabel: 'Bỏ mức này',
      canRemove: _line.tiers.length > 1,
    );
    if (r == null || !mounted) return;
    widget.draft.edit(() {
      if (r.remove) {
        _line.tiers.removeAt(i);
      } else {
        t
          ..from = r.values[0]
          ..to = r.values[1]
          ..rate = r.values[2];
      }
    });
  }

  void _addTier() {
    final tiers = _line.tiers;
    final last = tiers.isEmpty ? null : tiers.last;
    widget.draft.edit(() {
      if (last != null && last.to == null) {
        final from = last.from ?? 0;
        last.to = from > 0 ? from * 2 : 50000000;
      }
      tiers.add(TierDraft(from: last?.to ?? 0, rate: last?.rate));
    });
    _editTier(tiers.length - 1);
  }

  Future<void> _editBase(double base) async {
    final v = await showOmniMoneyKeypad(
      context: context,
      title: commissionMetricLabel(widget.metric),
      initial: base,
    );
    if (v != null && mounted) setState(() => _base = v.toDouble());
  }

  @override
  Widget build(BuildContext context) {
    final title = commissionLineLabel(widget.metric);
    return Scaffold(
      appBar: OmniAppBar(title: title),
      body: ListenableBuilder(
        listenable: widget.draft,
        builder: (context, _) {
          final l = _line;
          final tiers = validTiers(l);
          final base = _base ?? _defaultBase();
          final example = tiers == null
              ? null
              : tierCommission(l.mode, tiers, base);
          final above = tiers == null ? null : uncoveredAbove(l);
          return ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              OmniFabLayer.listBottom(context, hasFab: false),
            ),
            children: [
              OmniGroupSection(
                children: [
                  OmniGroupRow(
                    key: const ValueKey('cl-on'),
                    title: 'Đang dùng',
                    chevron: false,
                    trailing: _switch(
                      l.on,
                      (v) => widget.draft.edit(() => l.on = v),
                    ),
                  ),
                ],
              ),
              if (l.on) ...[
                const SizedBox(height: OmniGroupSection.gap),
                OmniGroupSection(
                  children: [
                    OmniGroupRow(
                      key: const ValueKey('cl-mode'),
                      title: 'Cách tính',
                      value: l.mode == 'flat'
                          ? 'Một tỉ lệ theo mức đạt'
                          : 'Lũy tiến từng phần',
                      onTap: () async {
                        final v = await _pick(
                          context,
                          'Cách tính',
                          commissionModeLabels,
                          current: l.mode,
                        );
                        if (v != null) widget.draft.edit(() => l.mode = v);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: OmniGroupSection.gap),
                if (tiers == null) ...[
                  OmniBanner(
                    key: const ValueKey('cl-bad'),
                    tone: OmniBannerTone.danger,
                    title: 'Các mức chưa hợp lệ',
                    message: badTiersText(widget.metric),
                  ),
                  const SizedBox(height: OmniSpacing.md),
                ] else if (above != null) ...[
                  OmniBanner(
                    key: const ValueKey('cl-uncovered'),
                    tone: OmniBannerTone.warning,
                    title: 'Phần vượt chưa có mức',
                    message:
                        'Chưa có mức cho phần '
                        '${commissionMetricLabel(widget.metric).toLowerCase()}'
                        ' vượt ${_money(above)}, nên phần vượt không được '
                        'tính hoa hồng. Thêm một mức và để trống ô “Đến” để '
                        'tính cho mọi phần vượt.',
                  ),
                  const SizedBox(height: OmniSpacing.md),
                ],
                OmniGroupSection(
                  title: 'Các mức',
                  dividerIndent: 14,
                  children: [
                    for (var i = 0; i < l.tiers.length; i++)
                      OmniGroupRow(
                        key: ValueKey('cl-tier-$i'),
                        title: 'Mức ${i + 1}',
                        subtitle: _range(l.tiers[i]),
                        value: _pct(l.tiers[i].rate ?? 0),
                        onTap: () => _editTier(i),
                      ),
                    OmniGroupRow.add(
                      key: const ValueKey('cl-tier-add'),
                      title: 'Thêm mức',
                      onTap: _addTier,
                    ),
                  ],
                ),
                if (example != null) ...[
                  const SizedBox(height: OmniGroupSection.gap),
                  OmniGroupSection(
                    title: 'Ví dụ',
                    children: [
                      OmniGroupRow(
                        key: const ValueKey('cl-example'),
                        title:
                            '${commissionMetricLabel(widget.metric)} '
                            '${_money(base)}',
                        subtitle: example.steps.length > 1
                            ? example.steps
                                  .map((s) => KpiFormat.money(s.amount))
                                  .join(' + ')
                            : null,
                        value: KpiFormat.money(example.amount),
                        onTap: () => _editBase(base),
                      ),
                    ],
                  ),
                ],
              ],
            ],
          );
        },
      ),
    );
  }
}

// ── Thưởng ───────────────────────────────────────────────────────────────────

/// Thưởng đạt KPI, đạt chỉ tiêu, dẫn đầu (artifact màn `thuong`).
class SalesBonusPage extends StatelessWidget {
  const SalesBonusPage({
    super.key,
    required this.draft,
    required this.withProfit,
  });

  final CommissionDraft draft;
  final bool withProfit;

  Future<void> _editMark(BuildContext context, int i) async {
    final m = draft.marks[i];
    final r = await showNumberSheet(
      context,
      title: 'Mốc ${i + 1}',
      subtitle: 'Thưởng đạt KPI',
      fields: [
        SheetField(label: 'Điểm KPI từ', unit: 'điểm', initial: m.at),
        SheetField(
          label: 'Thưởng',
          money: true,
          unit: 'đ',
          initial: m.amount?.toDouble(),
        ),
      ],
      removeLabel: 'Bỏ mốc này',
      canRemove: draft.marks.length > 1,
    );
    if (r == null) return;
    draft.edit(() {
      if (r.remove) {
        draft.marks.removeAt(i);
      } else {
        m
          ..at = r.values[0]
          ..amount = r.values[1]?.round();
      }
    });
  }

  Future<void> _money(
    BuildContext context,
    String title,
    int? initial,
    void Function(int) set,
  ) async {
    final v = await showOmniMoneyKeypad(
      context: context,
      title: title,
      initial: initial,
    );
    if (v != null) draft.edit(() => set(v));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const OmniAppBar(title: 'Thưởng'),
      body: ListenableBuilder(
        listenable: draft,
        builder: (context, _) {
          final d = draft;
          final marksOk = !d.scoreOn || _marksOk(d.marks);
          return ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              OmniFabLayer.listBottom(context, hasFab: false),
            ),
            children: [
              if (!marksOk) ...[
                const OmniBanner(
                  key: ValueKey('cb-bad'),
                  tone: OmniBannerTone.danger,
                  title: 'Các mốc chưa hợp lệ',
                  message: 'Mốc điểm KPI phải tăng dần, không trùng.',
                ),
                const SizedBox(height: OmniSpacing.md),
              ],
              OmniGroupSection(
                key: const ValueKey('cb-score'),
                dividerIndent: 14,
                children: [
                  OmniGroupRow(
                    key: const ValueKey('cb-score-on'),
                    title: 'Thưởng đạt KPI',
                    chevron: false,
                    trailing: _switch(
                      d.scoreOn,
                      (v) => d.edit(() => d.scoreOn = v),
                    ),
                  ),
                  if (d.scoreOn) ...[
                    OmniGroupRow(
                      key: const ValueKey('cb-score-mode'),
                      title: 'Cách hưởng',
                      value: d.scoreMode == 'sum'
                          ? 'Cộng các mốc'
                          : 'Mốc cao nhất',
                      onTap: () async {
                        final v = await _pick(
                          context,
                          'Cách hưởng',
                          scoreModeLabels,
                          current: d.scoreMode,
                        );
                        if (v != null) d.edit(() => d.scoreMode = v);
                      },
                    ),
                    for (var i = 0; i < d.marks.length; i++)
                      OmniGroupRow(
                        key: ValueKey('cb-mark-$i'),
                        title:
                            'Từ ${KpiFormat.number(d.marks[i].at ?? 0)} điểm',
                        value: d.marks[i].amount == null
                            ? 'Nhập số tiền'
                            : KpiFormat.money(d.marks[i].amount!),
                        onTap: () => _editMark(context, i),
                      ),
                    OmniGroupRow.add(
                      key: const ValueKey('cb-mark-add'),
                      title: 'Thêm mốc',
                      onTap: () {
                        final last = d.marks.isEmpty ? null : d.marks.last;
                        d.edit(
                          () =>
                              d.marks.add(MarkDraft(at: (last?.at ?? 90) + 10)),
                        );
                        _editMark(context, d.marks.length - 1);
                      },
                    ),
                  ],
                ],
              ),
              const SizedBox(height: OmniGroupSection.gap),
              OmniGroupSection(
                key: const ValueKey('cb-target'),
                dividerIndent: 14,
                children: [
                  OmniGroupRow(
                    key: const ValueKey('cb-target-on'),
                    title: 'Thưởng đạt chỉ tiêu',
                    chevron: false,
                    trailing: _switch(
                      d.targetOn,
                      (v) => d.edit(() => d.targetOn = v),
                    ),
                  ),
                  if (d.targetOn)
                    for (final m in commissionMetrics)
                      if (withProfit || m != 'sales.profit')
                        OmniGroupRow(
                          key: ValueKey('cb-target-$m'),
                          title:
                              'Đạt chỉ tiêu '
                              '${commissionMetricLabel(m).toLowerCase()}',
                          value: KpiFormat.money(d.targetAmount[m] ?? 0),
                          onTap: () => _money(
                            context,
                            'Đạt chỉ tiêu '
                            '${commissionMetricLabel(m).toLowerCase()}',
                            d.targetAmount[m],
                            (v) => d.targetAmount[m] = v,
                          ),
                        ),
                ],
              ),
              const SizedBox(height: OmniGroupSection.gap),
              OmniGroupSection(
                key: const ValueKey('cb-lead'),
                dividerIndent: 14,
                children: [
                  OmniGroupRow(
                    key: const ValueKey('cb-lead-on'),
                    title: 'Thưởng dẫn đầu thi đua tháng',
                    chevron: false,
                    trailing: _switch(
                      d.leadOn,
                      (v) => d.edit(() => d.leadOn = v),
                    ),
                  ),
                  if (d.leadOn) ...[
                    OmniGroupRow(
                      key: const ValueKey('cb-lead-by'),
                      title: 'Xếp hạng theo',
                      value: commissionMetricLabel(d.leadBy),
                      onTap: withProfit
                          ? () async {
                              final v = await _pick(context, 'Xếp hạng theo', {
                                for (final m in commissionMetrics)
                                  m: commissionMetricLabel(m),
                              }, current: d.leadBy);
                              if (v != null) d.edit(() => d.leadBy = v);
                            }
                          : null,
                      chevron: withProfit,
                    ),
                    OmniGroupRow(
                      key: const ValueKey('cb-lead-amount'),
                      title: 'Thưởng người dẫn đầu',
                      value: KpiFormat.money(d.leadAmount ?? 0),
                      onTap: () => _money(
                        context,
                        'Thưởng người dẫn đầu',
                        d.leadAmount,
                        (v) => d.leadAmount = v,
                      ),
                    ),
                    OmniGroupRow(
                      key: const ValueKey('cb-lead-need'),
                      title: 'Phải đạt chỉ tiêu mới được thưởng',
                      chevron: false,
                      trailing: _switch(
                        d.leadNeedTarget,
                        (v) => d.edit(() => d.leadNeedTarget = v),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

bool _marksOk(List<MarkDraft> marks) {
  for (var i = 0; i < marks.length; i++) {
    final at = marks[i].at ?? 0;
    if (at <= (i == 0 ? 0 : marks[i - 1].at ?? 0)) return false;
  }
  return true;
}

// ── Tính thử ─────────────────────────────────────────────────────────────────

/// "Tính thử" (artifact màn `thu`): tự nhập doanh thu, lợi nhuận, điểm KPI.
class SalesTryPage extends StatelessWidget {
  const SalesTryPage({
    super.key,
    required this.draft,
    required this.inputs,
    required this.withProfit,
    this.targets = const {},
  });

  final CommissionDraft draft;
  final CommissionTry inputs;
  final bool withProfit;

  /// Chỉ tiêu Doanh thu / Lợi nhuận (cho thưởng đạt chỉ tiêu).
  final Map<String, double> targets;

  Future<void> _edit(
    BuildContext context,
    String title,
    double initial,
    void Function(double) set, {
    String unit = 'đ',
  }) async {
    final v = await showOmniMoneyKeypad(
      context: context,
      title: title,
      initial: initial,
      unit: unit,
    );
    if (v != null) inputs.edit(() => set(v.toDouble()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const OmniAppBar(title: 'Tính thử'),
      body: ListenableBuilder(
        listenable: Listenable.merge([draft, inputs]),
        builder: (context, _) {
          final r = draft.result();
          final p = r.problem == null
              ? previewCommission(
                  r.commission,
                  values: {
                    'sales.revenue': inputs.revenue,
                    if (withProfit) 'sales.profit': inputs.profit,
                  },
                  score: inputs.score,
                  targets: targets,
                )
              : null;
          return ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              OmniFabLayer.listBottom(context, hasFab: false),
            ),
            children: [
              if (r.problem case final problem?)
                OmniBanner(
                  key: const ValueKey('ct-bad'),
                  tone: OmniBannerTone.danger,
                  title: 'Công thức chưa hợp lệ',
                  message: problem,
                )
              else
                OmniTotalCard(
                  key: const ValueKey('ct-total'),
                  label: 'Hoa hồng tạm tính',
                  amount: KpiFormat.money(p!.total),
                  child: draft.leadOn
                      ? Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            'Chưa gồm thưởng dẫn đầu',
                            style: OmniType.caption.copyWith(
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        )
                      : null,
                ),
              const SizedBox(height: OmniGroupSection.gap),
              OmniGroupSection(
                title: 'Nếu tháng này đạt',
                children: [
                  OmniGroupRow(
                    key: const ValueKey('ct-revenue'),
                    title: 'Doanh thu',
                    value: _money(inputs.revenue),
                    onTap: () => _edit(
                      context,
                      'Doanh thu',
                      inputs.revenue,
                      (v) => inputs.revenue = v,
                    ),
                  ),
                  if (withProfit)
                    OmniGroupRow(
                      key: const ValueKey('ct-profit'),
                      title: 'Lợi nhuận',
                      value: _money(inputs.profit),
                      onTap: () => _edit(
                        context,
                        'Lợi nhuận',
                        inputs.profit,
                        (v) => inputs.profit = v,
                      ),
                    ),
                  OmniGroupRow(
                    key: const ValueKey('ct-score'),
                    title: 'Điểm KPI',
                    value: '${KpiFormat.number(inputs.score)} điểm',
                    onTap: () => _edit(
                      context,
                      'Điểm KPI',
                      inputs.score,
                      (v) => inputs.score = v,
                      unit: 'điểm',
                    ),
                  ),
                ],
              ),
              if (p != null && p.parts.isNotEmpty) ...[
                const SizedBox(height: OmniGroupSection.gap),
                OmniGroupSection(
                  title: 'Gồm',
                  children: [
                    for (final (i, part) in p.parts.indexed)
                      OmniGroupRow(
                        key: ValueKey('ct-part-$i'),
                        title: part.title,
                        subtitle: part.detail.isEmpty ? null : part.detail,
                        value: KpiFormat.money(part.amount),
                        chevron: false,
                      ),
                  ],
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

// ── Bảng KPI chi tiết ────────────────────────────────────────────────────────

/// Bảng KPI chi tiết (artifact màn `kpi`, `kpisua`): công tắc dùng bảng, tổng
/// trọng số, mẫu đề xuất, mỗi nhóm chỉ tiêu một khối; chạm dòng mở sheet.
class SalesKpiDetailPage extends StatelessWidget {
  const SalesKpiDetailPage({
    super.key,
    required this.editor,
    required this.withProfit,
  });

  final DetailEditor editor;
  final bool withProfit;

  static String targetText(String m, double? target) {
    if (target == null) return 'Chưa nhập mục tiêu';
    final v = switch (detailUnit(m)) {
      'money' => _money(target),
      'percent' => _pct(target),
      _ => '${KpiFormat.number(target)} ${detailCountUnit(m)}',
    };
    return detailDown.contains(m) ? 'Tối đa $v' : 'Mục tiêu $v';
  }

  Future<void> _editRow(BuildContext context, String m) async {
    final d = editor.draft;
    final row = d.rows[m];
    final fromAbove = targetFromAbove.contains(m);
    final unit = switch (detailUnit(m)) {
      'money' => 'đ',
      'percent' => '%',
      _ => detailCountUnit(m),
    };
    final r = await showNumberSheet(
      context,
      title: detailLabels[m] ?? m,
      switchLabel: 'Dùng',
      switchValue: row?.on ?? false,
      info: fromAbove ? const [('Mục tiêu tháng', 'Theo Chỉ tiêu tháng')] : [],
      fields: [
        if (!fromAbove)
          SheetField(
            label: 'Mục tiêu tháng',
            money: detailUnit(m) == 'money',
            unit: unit,
            initial: row?.target,
          ),
        SheetField(label: 'Trọng số', unit: '%', initial: row?.weight),
      ],
      note: detailHints[m],
    );
    if (r == null) return;
    editor.edit(() {
      final next = d.rows[m] ?? DetailRow(on: false);
      next.on = r.on;
      if (r.on) {
        if (!fromAbove) next.target = r.values[0];
        next.weight = r.values.last;
      }
      d.rows[m] = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const OmniAppBar(title: 'Bảng KPI chi tiết'),
      body: ListenableBuilder(
        listenable: editor,
        builder: (context, _) {
          final d = editor.draft;
          final sum = weightSum(d);
          final sumOk = d.count <= 1 || (sum - 100).abs() <= 0.01;
          return ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              OmniFabLayer.listBottom(context, hasFab: false),
            ),
            children: [
              OmniGroupSection(
                dividerIndent: 14,
                footer: d.on
                    ? null
                    : 'Đang tắt: điểm KPI tính theo doanh thu và lợi nhuận.',
                children: [
                  OmniGroupRow(
                    key: const ValueKey('kd-on'),
                    title: 'Dùng bảng này để tính điểm KPI',
                    chevron: false,
                    trailing: _switch(d.on, (v) => editor.edit(() => d.on = v)),
                  ),
                  if (d.on) ...[
                    OmniGroupRow(
                      key: const ValueKey('kd-sum'),
                      title: 'Tổng trọng số',
                      value: _pct(sum),
                      error: sumOk ? null : 'Tổng trọng số phải bằng 100%.',
                      chevron: false,
                    ),
                    OmniGroupRow.add(
                      key: const ValueKey('kd-suggest'),
                      icon: LucideIcons.sparkles,
                      title: 'Dùng mẫu đề xuất',
                      onTap: () {
                        final s = suggestedDetail(withProfit: withProfit);
                        editor.edit(() {
                          d.on = true;
                          d.rows
                            ..clear()
                            ..addAll(s.rows);
                        });
                        showOmniToast(
                          context,
                          'Đã điền mẫu đề xuất. Sửa mục tiêu cho phù hợp rồi '
                          'bấm Lưu.',
                        );
                      },
                    ),
                  ],
                ],
              ),
              if (d.on)
                for (final g in detailGroups) ...[
                  const SizedBox(height: OmniGroupSection.gap),
                  OmniGroupSection(
                    key: ValueKey('kd-group-${g.key}'),
                    title: g.label,
                    dividerIndent: 14,
                    children: [
                      for (final m in g.metrics)
                        if (withProfit || !needsProfit.contains(m))
                          () {
                            final row = d.rows[m];
                            final on = row?.on ?? false;
                            return OmniGroupRow(
                              key: ValueKey('kd-row-$m'),
                              title: detailLabels[m] ?? m,
                              subtitle: !on
                                  ? null
                                  : targetFromAbove.contains(m)
                                  ? detailHints[m]
                                  : targetText(m, row?.target),
                              value: on ? _pct(row?.weight ?? 0) : 'Không dùng',
                              onTap: () => _editRow(context, m),
                            );
                          }(),
                    ],
                  ),
                ],
            ],
          );
        },
      ),
    );
  }
}
