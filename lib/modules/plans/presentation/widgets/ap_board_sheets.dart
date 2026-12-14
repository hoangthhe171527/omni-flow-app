import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../core/utils/client_id.dart';
import '../../../../core/utils/text_search.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../application/board_actions.dart';
import '../../data/plans_api.dart';
import '../../domain/ap_refurb.dart';
import '../../domain/plan.dart';
import '../../domain/progress_board.dart';
import 'cover_picker.dart';
import 'project_cover.dart';

/// Sheet Lọc của Đàn cơ (artifact PGyjCfWxvS2uweCee55odf, duyệt 14/12/2026;
/// thêm Huỷ 15/12): khách (ô tìm khách, "Chưa có khách" cuối), chỉ cây trễ
/// hạn, sắp xếp. Áp cho cả bảng; nút đáy "Xem N cây" đếm sống. Trả bộ lọc
/// mới, `null` = huỷ.
Future<ApFilter?> showApFilterSheet(
  BuildContext context, {
  required ApFilter filter,
  required List<ApRow> rows,
  required DateTime today,
}) => showOmniSheet<ApFilter>(
  context: context,
  radius: OmniFilterHeader.sheetRadius,
  showDragHandle: true,
  maxHeight: MediaQuery.sizeOf(context).height * .86,
  builder: (_) => _ApFilterSheet(filter: filter, rows: rows, today: today),
);

class _ApFilterSheet extends StatefulWidget {
  const _ApFilterSheet({
    required this.filter,
    required this.rows,
    required this.today,
  });

  final ApFilter filter;
  final List<ApRow> rows;
  final DateTime today;

  @override
  State<_ApFilterSheet> createState() => _ApFilterSheetState();
}

class _ApFilterSheetState extends State<_ApFilterSheet> {
  late ApFilter _f = widget.filter;
  String _find = '';

  /// Tên khách trên bảng, xếp theo ABC tiếng Việt.
  late final List<String> _customers = () {
    final names = {for (final r in widget.rows) ?r.ap.customer}.toList()
      ..sort((a, b) => foldDiacritics(a).compareTo(foldDiacritics(b)));
    return names;
  }();

  int _count(ApFilter f) =>
      widget.rows.where((r) => f.accepts(r, widget.today)).length;

  @override
  Widget build(BuildContext context) {
    final n = _count(_f);
    final find = foldDiacritics(_find.trim());
    final options = <(String?, String)>[
      (null, 'Tất cả khách'),
      for (final c in _customers)
        if (find.isEmpty || foldDiacritics(c).contains(find)) (c, c),
      if (find.isEmpty || foldDiacritics('chưa có khách').contains(find))
        (ApFilter.noCustomer, 'Chưa có khách'),
    ];
    final lateCount = _count(_f.copyWith(lateOnly: true));

    return OmniSheetBody(
      // Huỷ trái (đóng, giữ lọc cũ) · Lọc giữa · Đặt lại phải (D18).
      header: OmniSheetHeader(
        title: 'Lọc',
        closeLabel: 'Huỷ',
        trailing: OmniSheetTextAction(
          key: const Key('ap-filter-reset'),
          label: 'Đặt lại',
          onPressed: _f.sheetCount > 0 || _f.sort != ApSort.late
              ? () => setState(() => _f = const ApFilter())
              : null,
        ),
      ),
      footer: FilledButton(
        key: const Key('ap-filter-apply'),
        onPressed: () => Navigator.of(context).pop(_f),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        child: Text(n == 0 ? 'Không có cây' : 'Xem $n cây'),
      ),
      children: [
        const OmniFilterGroupLabel(
          title: 'Khách',
          padding: EdgeInsets.fromLTRB(18, 12, 18, 6),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: OmniSearchField(
            fieldKey: const Key('ap-filter-customer-find'),
            hint: 'Tìm khách',
            debounce: Duration.zero,
            onChanged: (v) => setState(() => _find = v),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: OmniGroupSection(
            dividerIndent: 14,
            children: [
              for (final (value, label) in options)
                OmniGroupRow(
                  key: Key('ap-cust-${value ?? 'all'}'),
                  title: label,
                  // Số theo đúng lọc đang có (tìm, trễ hạn) nếu chọn khách
                  // này — cùng cách đếm với nút "Xem N cây".
                  subtitle:
                      '${_count(value == null ? _f.copyWith(clearCustomer: true) : _f.copyWith(customer: value))} cây',
                  // Dòng chọn (không mở màn): ✓ ở dòng đang chọn, không ›.
                  selected: _f.customer == value,
                  chevron: false,
                  onTap: () => setState(
                    () => _f = value == null
                        ? _f.copyWith(clearCustomer: true)
                        : _f.copyWith(customer: value),
                  ),
                ),
            ],
          ),
        ),
        const OmniFilterGroupLabel(
          title: 'Tình trạng',
          padding: EdgeInsets.fromLTRB(18, 18, 18, 6),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: OmniGroupSection(
            dividerIndent: 14,
            children: [
              OmniGroupRow(
                title: 'Chỉ cây trễ hạn',
                subtitle: '$lateCount cây',
                trailing: Switch.adaptive(
                  key: const Key('ap-filter-late'),
                  value: _f.lateOnly,
                  onChanged: (v) =>
                      setState(() => _f = _f.copyWith(lateOnly: v)),
                ),
                onTap: () =>
                    setState(() => _f = _f.copyWith(lateOnly: !_f.lateOnly)),
              ),
            ],
          ),
        ),
        const OmniFilterGroupLabel(
          title: 'Sắp xếp',
          padding: EdgeInsets.fromLTRB(18, 18, 18, 6),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: OmniSegmented(
            labels: [for (final s in ApSort.values) s.label],
            index: _f.sort.index,
            onChanged: (i) =>
                setState(() => _f = _f.copyWith(sort: ApSort.values[i])),
          ),
        ),
      ],
    );
  }
}

// ── Cài đặt bảng ─────────────────────────────────────────────────────────────

/// Màu ô vuông của giai đoạn trong danh sách + dải xem trước (theo thứ tự).
const _stageHues = [
  Color(0xFF636366),
  Color(0xFFC2410C),
  Color(0xFF1E4FA8),
  Color(0xFF15803D),
  Color(0xFF7C3AED),
  Color(0xFF0E7490),
];

Color stageHue(int i) => _stageHues[i % _stageHues.length];

/// Cài đặt bảng Đàn cơ (artifact app duyệt 14/12/2026): nền, kiểu bảng, các
/// giai đoạn (chạm một dòng → mặt sửa đẩy trong cùng sheet, 15/12), dải "Cây 10 việc con · xong bao
/// nhiêu vào đâu". Lưu = một lượt `PUT` (API dời việc ngay). Trả true khi lưu.
Future<bool> showApBoardSettings(
  BuildContext context, {
  required Plan plan,
  required Map<String, int> stageCounts,
  ProjectCoverImagePicker pickImage = pickProjectCoverImage,
}) async =>
    await showOmniSheet<bool>(
      context: context,
      expand: true,
      builder: (_) => ApBoardSettingsSheet(
        plan: plan,
        stageCounts: stageCounts,
        pickImage: pickImage,
      ),
    ) ??
    false;

class ApBoardSettingsSheet extends ConsumerStatefulWidget {
  const ApBoardSettingsSheet({
    super.key,
    required this.plan,
    required this.stageCounts,
    this.pickImage = pickProjectCoverImage,
  });

  final Plan plan;
  final Map<String, int> stageCounts;
  final ProjectCoverImagePicker pickImage;

  @override
  ConsumerState<ApBoardSettingsSheet> createState() =>
      _ApBoardSettingsSheetState();
}

class _ApBoardSettingsSheetState extends ConsumerState<ApBoardSettingsSheet> {
  late List<PlanSection> _draft = [...widget.plan.sections];
  late BoardMode _mode = widget.plan.boardMode ?? BoardMode.free;

  /// Nền đang chọn: tên nền, null = nền mặc định, [_image] = ảnh.
  late String? _cover = OmniCovers.isLegacyName(widget.plan.cover)
      ? widget.plan.cover
      : isProjectCoverImage(widget.plan.cover)
      ? _image
      : null;
  String? _filePath;
  bool _saving = false;
  String? _error;

  static const _image = '__image';

  List<StageIssue> get _issues => stageIssues(_draft, _mode);
  bool get _blocked => _issues.any((i) => i.blocking);

  Future<void> _pickImage() async {
    try {
      final path = await widget.pickImage();
      if (path != null && mounted) {
        setState(() {
          _filePath = path;
          _cover = _image;
        });
      }
    } on Object {
      if (mounted) setState(() => _error = 'Chưa mở được thư viện ảnh.');
    }
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    try {
      final before = widget.plan.cover;
      final BoardCover? cover = _cover == _image
          ? null
          : _cover == null
          ? (before == null ? null : BoardCover.clear)
          : (_cover == before ? null : BoardCover.named(_cover!));
      await ref
          .read(boardActionsProvider)
          .saveApBoard(
            widget.plan.id,
            boardMode: _mode,
            sections: _draft,
            cover: cover,
            imagePath: _filePath,
          );
      if (mounted) navigator.pop(true);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e is ValidationException
              ? e.message
              : 'Chưa lưu được. Thử lại sau.';
        });
      }
    }
  }

  /// Giai đoạn đang sửa trong cùng sheet: null = danh sách, -1 = thêm mới.
  int? _editing;

  void _edit(int i) => setState(() => _editing = i);

  void _apply(int i, _StageEdit result) {
    setState(() {
      _editing = null;
      switch (result) {
        case _StageSaved(:final section) when i < 0:
          _draft = [..._draft, section];
        case _StageSaved(:final section):
          _draft = [..._draft]..[i] = section;
        case _StageMoved(:final by):
          final list = [..._draft];
          list.insert(i + by, list.removeAt(i));
          _draft = list;
        case _StageDeleted():
          _draft = [..._draft]..removeAt(i);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final issues = _issues;
    final progress = _mode == BoardMode.progress;

    // Sửa một giai đoạn: mặt đẩy trong CÙNG sheet (một sheet mỗi lúc), ‹ về
    // danh sách. Nháp chỉ ghi khi bấm Lưu của Cài đặt bảng.
    if (_editing case final i?) {
      final s = i < 0 ? null : _draft[i];
      return _StageEditSheet(
        key: ValueKey('stage-edit-$i'),
        section: s,
        count: s == null ? 0 : widget.stageCounts[s.id] ?? 0,
        canDelete: _draft.length > 2,
        canUp: i > 0,
        canDown: i >= 0 && i < _draft.length - 1,
        onBack: () => setState(() => _editing = null),
        onDone: (r) => _apply(i, r),
      );
    }

    return OmniSheetBody(
      fill: true,
      header: OmniSheetHeader(
        title: 'Cài đặt bảng',
        closeLabel: 'Huỷ',
        trailing: OmniSheetTextAction(
          key: const Key('ap-settings-save'),
          label: 'Lưu',
          strong: true,
          onPressed: _blocked || _saving ? null : _save,
        ),
      ),
      children: [
        const OmniFilterGroupLabel(
          title: 'Nền',
          padding: EdgeInsets.fromLTRB(18, 12, 18, 8),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _Swatch(
                key: const Key('ap-cover-default'),
                label: 'Nền mặc định',
                selected: _cover == null,
                onTap: () => setState(() => _cover = null),
                child: ProjectCoverSurface(
                  cover: null,
                  color: widget.plan.color,
                  child: const SizedBox.expand(),
                ),
              ),
              for (final name in OmniCovers.names)
                _Swatch(
                  key: Key('ap-cover-$name'),
                  label: 'Nền $name',
                  selected: _cover == name,
                  onTap: () => setState(() => _cover = name),
                  child: ProjectCoverSurface(
                    cover: name,
                    child: const SizedBox.expand(),
                  ),
                ),
              _Swatch(
                key: const Key('ap-cover-image'),
                label: 'Tải ảnh nền',
                selected: _cover == _image,
                onTap: _pickImage,
                child: ColoredBox(
                  color: scheme.surfaceContainerHighest,
                  child: Icon(
                    LucideIcons.imagePlus,
                    size: 20,
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
        ),
        const OmniFilterGroupLabel(
          title: 'Kiểu bảng',
          padding: EdgeInsets.fromLTRB(18, 20, 18, 8),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: OmniSegmented(
            key: const Key('ap-mode'),
            labels: const ['Theo tiến độ', 'Tự do'],
            index: progress ? 0 : 1,
            onChanged: (i) => setState(
              () => _mode = i == 0 ? BoardMode.progress : BoardMode.free,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
          child: Text(
            progress
                ? 'Việc tự sang giai đoạn khớp số việc con đã xong.'
                : 'Việc chỉ đổi giai đoạn khi chuyển tay.',
            style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
        const OmniFilterGroupLabel(
          title: 'Giai đoạn',
          padding: EdgeInsets.fromLTRB(18, 20, 18, 8),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: OmniGroupSection(
            children: [
              for (var i = 0; i < _draft.length; i++)
                OmniGroupRow(
                  key: Key('ap-stage-${_draft[i].id}'),
                  title: _draft[i].name.trim().isEmpty
                      ? 'Chưa đặt tên'
                      : _draft[i].name,
                  subtitle: stageRuleLine(_draft[i], _mode),
                  leading: _HueSquare(
                    color: autoRuleOf(_draft[i]) != null && progress
                        ? stageHue(i)
                        : null,
                  ),
                  onTap: () => _edit(i),
                ),
              OmniGroupRow.add(
                key: const Key('ap-stage-add'),
                title: 'Thêm giai đoạn',
                onTap: () => _edit(-1),
              ),
            ],
          ),
        ),
        if (progress) ...[
          const OmniFilterGroupLabel(
            title: 'Cây 10 việc con · xong bao nhiêu vào đâu',
            padding: EdgeInsets.fromLTRB(18, 20, 18, 8),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _PreviewStrip(sections: _draft),
          ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (issues.isEmpty && progress)
                _IssueLine(
                  ok: true,
                  text:
                      'Xong 0–$previewTotal việc đều có đúng một giai đoạn nhận.',
                ),
              for (final i in issues) _IssueLine(ok: false, text: i.text),
              if (_error case final e?) _IssueLine(ok: false, text: e),
            ],
          ),
        ),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.child,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(OmniRadius.md),
        child: Container(
          width: 48,
          height: 48,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(OmniRadius.md),
            border: Border.all(
              color: selected ? scheme.onSurface : Colors.transparent,
              width: 2,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(OmniRadius.sm),
            child: Stack(
              fit: StackFit.expand,
              children: [
                child,
                if (selected)
                  const Center(
                    child: Icon(
                      LucideIcons.check,
                      size: 18,
                      color: Colors.white,
                      shadows: [Shadow(blurRadius: 4)],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Ô vuông màu giai đoạn; null = giai đoạn không tự nhận (xám).
class _HueSquare extends StatelessWidget {
  const _HueSquare({this.color});

  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Giai đoạn duyệt / chuyển tay: ô đặc màu chữ phụ (≥ 3:1) có ✓ nhỏ, không
    // giống ô tick trống.
    return Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(
        color: color ?? scheme.onSurfaceVariant,
        borderRadius: BorderRadius.circular(3),
      ),
      child: color == null
          ? Icon(LucideIcons.check, size: 10, color: scheme.surface)
          : null,
    );
  }
}

/// Dải 0 → 10 việc xong: mỗi ô tô màu giai đoạn nhận; ô không ai nhận để
/// trống viền đỏ (khoảng hở).
class _PreviewStrip extends StatelessWidget {
  const _PreviewStrip({required this.sections});

  final List<PlanSection> sections;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final danger = OmniColors.dangerTextOf(context);
    return Semantics(
      label: 'Xem trước: số việc xong vào giai đoạn',
      child: Row(
        key: const Key('ap-preview'),
        children: [
          for (var d = 0; d <= previewTotal; d++)
            Expanded(
              child: Builder(
                builder: (context) {
                  final at = stageIndexFor(sections, d, previewTotal);
                  return Container(
                    height: 32,
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: at < 0 ? scheme.surface : stageHue(at),
                      borderRadius: BorderRadius.circular(4),
                      border: at < 0 ? Border.all(color: danger) : null,
                    ),
                    child: Text(
                      '$d',
                      style: OmniType.caption.copyWith(
                        fontWeight: FontWeight.w700,
                        fontFeatures: OmniType.tabular,
                        color: at < 0 ? danger : Colors.white,
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _IssueLine extends StatelessWidget {
  const _IssueLine({required this.ok, required this.text});

  final bool ok;
  final String text;

  @override
  Widget build(BuildContext context) {
    final color = ok
        ? OmniColors.successTextOf(context)
        : OmniColors.dangerTextOf(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              ok ? LucideIcons.check : LucideIcons.triangleAlert,
              size: 16,
              color: color,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(text, style: OmniType.caption.copyWith(color: color)),
          ),
        ],
      ),
    );
  }
}

// ── Sửa một giai đoạn ────────────────────────────────────────────────────────

sealed class _StageEdit {
  const _StageEdit();
}

class _StageSaved extends _StageEdit {
  const _StageSaved(this.section);
  final PlanSection section;
}

class _StageMoved extends _StageEdit {
  const _StageMoved(this.by);
  final int by;
}

class _StageDeleted extends _StageEdit {
  const _StageDeleted();
}

class _StageEditSheet extends StatefulWidget {
  const _StageEditSheet({
    super.key,
    required this.section,
    required this.count,
    required this.canDelete,
    required this.canUp,
    required this.canDown,
    required this.onBack,
    required this.onDone,
  });

  /// ‹ về danh sách giai đoạn, bỏ thay đổi của mặt này.
  final VoidCallback onBack;
  final ValueChanged<_StageEdit> onDone;

  /// null = thêm giai đoạn mới.
  final PlanSection? section;

  /// Số cây đang ở giai đoạn này (xoá thì hỏi lại).
  final int count;
  final bool canDelete;
  final bool canUp;
  final bool canDown;

  @override
  State<_StageEditSheet> createState() => _StageEditSheetState();
}

class _StageEditSheetState extends State<_StageEditSheet> {
  late PlanSection _s =
      widget.section ??
      withStageRule(
        PlanSection(id: 's-${newClientId()}', name: ''),
        StageRule.count,
      );
  late final _name = TextEditingController(text: _s.name);
  late final _min = TextEditingController(text: '${_s.progressMin ?? 0}');
  late final _max = TextEditingController(text: '${_s.progressMax ?? 0}');
  late final _days = TextEditingController(text: '${_s.visibleDays ?? 30}');

  @override
  void dispose() {
    _name.dispose();
    _min.dispose();
    _max.dispose();
    _days.dispose();
    super.dispose();
  }

  int _num(TextEditingController c) =>
      (int.tryParse(c.text.trim()) ?? 0).clamp(0, 9999);

  PlanSection get _result {
    final rule = stageRuleOf(_s);
    final named = _s.copyWith(name: _name.text.trim());
    return switch (rule) {
      StageRule.count ||
      StageRule.percent => withRange(named, min: _num(_min), max: _num(_max)),
      StageRule.approval => withRange(named, days: _num(_days)),
      _ => named,
    };
  }

  void _setRule(StageRule rule) {
    setState(() {
      _s = withStageRule(_result, rule);
      _min.text = '${_s.progressMin ?? 0}';
      _max.text = '${_s.progressMax ?? 0}';
      _days.text = '${_s.visibleDays ?? 30}';
    });
  }

  Future<void> _delete() async {
    if (widget.count > 0) {
      final ok = await showOmniConfirm(
        context: context,
        title: 'Xoá giai đoạn ${_s.name}?',
        message:
            '${widget.count} cây đang ở đây sẽ sang giai đoạn khớp khi lưu.',
        confirmLabel: 'Xoá giai đoạn',
        destructive: true,
      );
      if (!ok) return;
    }
    widget.onDone(const _StageDeleted());
  }

  @override
  Widget build(BuildContext context) {
    final rule = stageRuleOf(_s);
    final ranged = rule == StageRule.count || rule == StageRule.percent;
    final unit = rule == StageRule.count ? 'việc' : '%';

    // Ô số cùng kiểu ô "Tên" (nhãn trên ô), co theo bề ngang để chữ 1.3×
    // không tràn; đơn vị ở đuôi ô.
    Widget numField(
      TextEditingController c,
      String label,
      String suffix,
      Key key,
    ) => Expanded(
      child: OmniField(
        label: label,
        child: TextField(
          key: key,
          controller: c,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.right,
          style: OmniType.body.copyWith(fontFeatures: OmniType.tabular),
          decoration: InputDecoration(suffixText: suffix),
          onChanged: (_) => setState(() {}),
        ),
      ),
    );

    return OmniSheetBody(
      fill: true,
      header: OmniSheetHeader(
        title: widget.section == null ? 'Giai đoạn mới' : 'Giai đoạn',
        closeButton: OmniSheetTextAction(
          key: const Key('ap-stage-back'),
          label: '‹ Cài đặt',
          onPressed: widget.onBack,
        ),
        trailing: OmniSheetTextAction(
          key: const Key('ap-stage-done'),
          label: 'Xong',
          strong: true,
          onPressed: _name.text.trim().isEmpty
              ? null
              : () => widget.onDone(_StageSaved(_result)),
        ),
      ),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: OmniField(
            label: 'Tên',
            child: TextField(
              key: const Key('ap-stage-name'),
              controller: _name,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
            ),
          ),
        ),
        const OmniFilterGroupLabel(
          title: 'Việc vào khi',
          padding: EdgeInsets.fromLTRB(18, 16, 18, 6),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: OmniGroupSection(
            dividerIndent: 14,
            children: [
              for (final r in StageRule.values)
                OmniGroupRow(
                  key: Key('ap-rule-${r.name}'),
                  title: r.label,
                  selected: rule == r,
                  chevron: false,
                  onTap: () => _setRule(r),
                ),
            ],
          ),
        ),
        if (ranged || rule == StageRule.approval)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: ranged
                  ? [
                      numField(_min, 'Từ', unit, const Key('ap-stage-min')),
                      const SizedBox(width: 12),
                      numField(_max, 'Đến', unit, const Key('ap-stage-max')),
                    ]
                  : [
                      numField(
                        _days,
                        'Hiện cây đã duyệt trong',
                        'ngày gần nhất',
                        const Key('ap-stage-days'),
                      ),
                    ],
            ),
          ),
        if (widget.section != null && (widget.canUp || widget.canDown)) ...[
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: OmniGroupSection(
              dividerIndent: 14,
              children: [
                if (widget.canUp)
                  OmniGroupRow(
                    title: 'Đưa lên',
                    icon: LucideIcons.arrowUp,
                    chevron: false,
                    onTap: () => widget.onDone(const _StageMoved(-1)),
                  ),
                if (widget.canDown)
                  OmniGroupRow(
                    title: 'Đưa xuống',
                    icon: LucideIcons.arrowDown,
                    chevron: false,
                    onTap: () => widget.onDone(const _StageMoved(1)),
                  ),
              ],
            ),
          ),
        ],
        // Xoá đứng nhóm riêng ở cuối, cách việc thường (không bấm nhầm).
        if (widget.section != null && widget.canDelete) ...[
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: OmniGroupSection(
              children: [
                OmniGroupRow(
                  key: const Key('ap-stage-delete'),
                  title: 'Xoá giai đoạn',
                  destructive: true,
                  onTap: _delete,
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 24),
      ],
    );
  }
}
