import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/thousands_input_formatter.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../application/board_kpi_actions.dart';
import '../../application/kpi_providers.dart';
import '../../domain/board_kpi.dart';
import '../../domain/kpi_config.dart';
import '../../domain/kpi_format.dart';
import 'kpi_ui.dart';

/// Thanh KPI tháng của một bảng việc + sheet "KPI tháng ↔ Giao KPI" (artifact
/// Nc9dy1vNvmgpSBH4QvL4Gk đã duyệt 15/12/2026; web `kpi/ui/board-kpi.tsx`).
/// Dùng chung cho mọi bảng (Đàn cơ, Đàn điện, mặt hàng khác): bảng truyền mã
/// kế hoạch, tên, các giai đoạn và giai đoạn / đơn vị mặc định — không có tên
/// đàn, đội hay loại hàng nào viết cứng ở đây.

/// Một giai đoạn của bảng (để chọn "Tính khi vào").
typedef BoardKpiStage = ({String id, String name});

String _num(double v) => KpiFormat.number(v);
String _unitText(double v, BoardUnit u) => '${_num(v)} ${u.short}';

/// Thanh KPI tháng (thay ô tìm ở đầu bảng): "34 / 60 điểm", vạch mốc, "+6 →
/// mốc 40". Chạm → [onOpen]. Chưa giao: người giao được thấy nút "Giao KPI",
/// người khác không thấy gì. Công ty tắt KPI / API cũ: không vẽ.
class BoardKpiBar extends ConsumerWidget {
  const BoardKpiBar({
    super.key,
    required this.projectId,
    required this.onOpen,
    this.onCover = false,
  });

  final String projectId;

  /// Mở sheet KPI tháng (`assign` = mở thẳng mặt Giao KPI).
  final void Function({bool assign}) onOpen;

  /// Nằm trên ảnh bìa (chữ trắng, nền trắng mờ).
  final bool onCover;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(boardKpiOnProvider) || projectId.isEmpty) {
      return const SizedBox.shrink();
    }
    final month = ref.watch(kpiThisMonthProvider);
    final q = ref.watch(boardKpiProvider((projectId: projectId, month: month)));
    final scheme = Theme.of(context).colorScheme;
    final ink = onCover ? Colors.white : scheme.onSurface;
    final fill = onCover
        ? Colors.white.withValues(alpha: .12)
        : scheme.surfaceContainerHighest;

    Widget shell({required Widget child, VoidCallback? onTap, String? label}) =>
        Semantics(
          button: onTap != null,
          label: label,
          excludeSemantics: label != null,
          child: Material(
            color: fill,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: const Key('board-kpi-bar'),
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                  child: child,
                ),
              ),
            ),
          ),
        );

    final k = q.valueOrNull;
    if (k == null) {
      if (q.hasError) {
        return shell(
          onTap: () => ref.invalidate(boardKpiProvider),
          label: 'KPI tháng chưa tải được. Thử lại',
          child: Row(
            children: [
              Icon(LucideIcons.refreshCw, size: 16, color: ink),
              const SizedBox(width: 8),
              Text(
                'KPI · thử lại',
                style: OmniType.bodySm.copyWith(color: ink),
              ),
            ],
          ),
        );
      }
      // Đang tải: giữ chỗ đúng cỡ để hàng chip không nhảy.
      return q.isLoading
          ? shell(child: const SizedBox(height: 32))
          : const SizedBox.shrink();
    }
    if (!k.assigned) {
      if (!k.canManage) return const SizedBox.shrink();
      // Hành động → màu nhấn (trên ảnh bìa giữ chữ trắng cho đủ tương phản).
      final action = onCover ? Colors.white : scheme.primary;
      // Gọn: viên theo chữ, không chiếm cả hàng.
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: shell(
          onTap: () => onOpen(assign: true),
          label: 'Giao KPI tháng này',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(LucideIcons.target, size: 18, color: action),
              const SizedBox(width: 8),
              Text(
                'Giao KPI',
                key: const Key('board-kpi-assign'),
                style: OmniType.body.copyWith(
                  color: action,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final next = k.nextTier;
    final nextText = next == null
        ? (k.tiers.isEmpty ? null : 'Đã đạt mốc cuối')
        : 'còn ${_num(next.need)} · mốc ${_num(next.at)}';
    final label =
        'KPI ${KpiFormat.monthLabel(k.period).toLowerCase()}: '
        '${_num(k.achieved)} trên ${_unitText(k.target, k.unit)}'
        '${next == null ? '' : ', còn ${_unitText(next.need, k.unit)} tới mốc ${_num(next.at)}'}'
        '. Mở KPI tháng';
    final tabular = OmniType.tabular;
    return shell(
      onTap: onOpen,
      label: label,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                _num(k.achieved),
                style: OmniType.body.copyWith(
                  color: ink,
                  fontWeight: FontWeight.w700,
                  fontFeatures: tabular,
                ),
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  '/ ${_unitText(k.target, k.unit)}',
                  key: const Key('board-kpi-of'),
                  maxLines: 1,
                  style: OmniType.bodySm.copyWith(
                    color: ink,
                    fontFeatures: tabular,
                  ),
                ),
              ),
              const Spacer(),
              if (nextText != null)
                Text(
                  nextText,
                  key: const Key('board-kpi-next'),
                  maxLines: 1,
                  style: OmniType.caption.copyWith(
                    color: ink,
                    fontWeight: FontWeight.w600,
                    fontFeatures: tabular,
                  ),
                ),
              // Dấu bấm được: mở KPI tháng.
              Icon(LucideIcons.chevronRight, size: 16, color: ink),
            ],
          ),
          const SizedBox(height: 6),
          _Track(kpi: k, onCover: onCover),
        ],
      ),
    );
  }
}

/// Rãnh mảnh + phần đã đạt + vạch mốc. Thang = mục tiêu (hoặc mốc cuối nếu
/// mốc vượt mục tiêu).
class _Track extends StatelessWidget {
  const _Track({required this.kpi, required this.onCover});

  final BoardKpi kpi;
  final bool onCover;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tops = [kpi.target, for (final t in kpi.tiers) t.at];
    final scale = tops.fold<double>(0, (a, b) => b > a ? b : a);
    double at(double v) => scale <= 0 ? 0 : (v / scale).clamp(0.0, 1.0);
    return ExcludeSemantics(
      child: SizedBox(
        height: 8,
        child: CustomPaint(
          painter: _TrackPainter(
            fill: at(kpi.achieved),
            ticks: [
              for (final t in kpi.tiers)
                if (at(t.at) < 1) at(t.at),
            ],
            track: onCover
                ? Colors.white.withValues(alpha: .25)
                : OmniColors.trackOf(context),
            ink: onCover ? Colors.white : scheme.onSurface,
            tick: onCover
                ? Colors.black.withValues(alpha: .35)
                : scheme.surface,
          ),
        ),
      ),
    );
  }
}

class _TrackPainter extends CustomPainter {
  _TrackPainter({
    required this.fill,
    required this.ticks,
    required this.track,
    required this.ink,
    required this.tick,
  });

  final double fill;
  final List<double> ticks;
  final Color track;
  final Color ink;
  final Color tick;

  @override
  void paint(Canvas canvas, Size size) {
    const h = 6.0;
    final top = (size.height - h) / 2;
    const r = Radius.circular(h / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(0, top, size.width, h), r),
      Paint()..color = track,
    );
    if (fill > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(0, top, size.width * fill, h), r),
        Paint()..color = ink,
      );
    }
    final p = Paint()
      ..color = tick
      ..strokeWidth = 2;
    for (final t in ticks) {
      final x = size.width * t;
      canvas.drawLine(Offset(x, top), Offset(x, top + h), p);
    }
  }

  @override
  bool shouldRepaint(_TrackPainter old) =>
      old.fill != fill ||
      old.ink != ink ||
      old.track != track ||
      old.tick != tick ||
      old.ticks.length != ticks.length;
}

/// Mở sheet KPI tháng của bảng [projectId]. [assign] = mở thẳng mặt Giao KPI
/// (bảng chưa giao, người giao được bấm "Giao KPI" trên thanh).
Future<void> showBoardKpiSheet(
  BuildContext context, {
  required String projectId,
  required String boardName,
  required List<BoardKpiStage> stages,
  required String defaultStageId,
  BoardUnit defaultUnit = BoardUnit.trees,
  bool assign = false,
}) => showOmniSheet<void>(
  context: context,
  expand: true,
  builder: (_) => BoardKpiSheet(
    projectId: projectId,
    boardName: boardName,
    stages: stages,
    defaultStageId: defaultStageId,
    defaultUnit: defaultUnit,
    assign: assign,
  ),
);

/// Một sheet, hai mặt (đẩy trong cùng sheet, có ‹ quay lại): KPI tháng (mọi
/// người xem) và Giao KPI (người có `kpi.manage`).
class BoardKpiSheet extends ConsumerStatefulWidget {
  const BoardKpiSheet({
    super.key,
    required this.projectId,
    required this.boardName,
    required this.stages,
    required this.defaultStageId,
    this.defaultUnit = BoardUnit.trees,
    this.assign = false,
  });

  final String projectId;
  final String boardName;
  final List<BoardKpiStage> stages;
  final String defaultStageId;
  final BoardUnit defaultUnit;
  final bool assign;

  @override
  ConsumerState<BoardKpiSheet> createState() => _BoardKpiSheetState();
}

class _BoardKpiSheetState extends ConsumerState<BoardKpiSheet> {
  late String _month = ref.read(kpiThisMonthProvider);
  late bool _assign = widget.assign;

  @override
  Widget build(BuildContext context) {
    final key = (projectId: widget.projectId, month: _month);
    final q = ref.watch(boardKpiProvider(key));
    final k = q.valueOrNull;
    if (_assign && k != null) {
      return _AssignFace(
        key: ValueKey('assign-$_month-${k.planId}'),
        kpi: k,
        month: _month,
        projectId: widget.projectId,
        boardName: widget.boardName,
        stages: widget.stages,
        defaultStageId: widget.defaultStageId,
        defaultUnit: widget.defaultUnit,
        onBack: () => setState(() => _assign = false),
        onSaved: () {
          ref.invalidate(boardKpiProvider);
          setState(() => _assign = false);
        },
      );
    }
    final thisMonth = ref.watch(kpiThisMonthProvider);
    final maxMonth = KpiFormat.shift(thisMonth, 1);
    final canManage = k?.canManage ?? false;
    return OmniSheetBody(
      fill: true,
      header: OmniSheetHeader(title: widget.boardName, closeLabel: 'Đóng'),
      footer: canManage
          ? FilledButton(
              key: const Key('board-kpi-open-assign'),
              onPressed: () => setState(() => _assign = true),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
              child: const Text('Giao KPI'),
            )
          : null,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: OmniPeriodBar(
            label: 'KPI · ${KpiFormat.monthShort(_month)}',
            badge: k != null && k.closed ? kpiPeriodBadge(closed: true) : null,
            prevTooltip: 'Tháng trước',
            nextTooltip: 'Tháng sau',
            prevKey: const ValueKey('board-kpi-prev'),
            nextKey: const ValueKey('board-kpi-next-month'),
            onPrev: () => setState(() => _month = KpiFormat.shift(_month, -1)),
            onNext: _month.compareTo(maxMonth) >= 0
                ? null
                : () => setState(() => _month = KpiFormat.shift(_month, 1)),
          ),
        ),
        if (k != null)
          _MonthFace(kpi: k)
        else if (q.hasError)
          Padding(
            padding: const EdgeInsets.all(OmniSpacing.lg),
            child: OmniErrorView(
              error: q.error!,
              onRetry: () => ref.invalidate(boardKpiProvider(key)),
            ),
          )
        else
          const Padding(
            padding: EdgeInsets.all(OmniSpacing.lg),
            child: OmniSkeletonList(inline: true, count: 4, height: 52),
          ),
      ],
    );
  }
}

/// Mặt KPI tháng: số đạt, mốc, thưởng đội, phần tạm của mình.
class _MonthFace extends StatelessWidget {
  const _MonthFace({required this.kpi});

  final BoardKpi kpi;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final k = kpi;
    if (!k.assigned) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
        child: Text(
          'Chưa giao KPI tháng này cho bảng.',
          key: const Key('board-kpi-none'),
          textAlign: TextAlign.center,
          style: OmniType.body.copyWith(color: scheme.onSurfaceVariant),
        ),
      );
    }
    final reached = k.tier?.at ?? -1;
    final money = <(String, String, Key)>[
      if (k.gross != null)
        ('Thưởng đội', KpiFormat.money(k.gross!), const Key('board-kpi-gross')),
      if (k.deducted != null && k.deducted! > 0)
        (
          'Trừ chất lượng',
          '−${KpiFormat.money(k.deducted!)}',
          const Key('board-kpi-deducted'),
        ),
      if (k.mine != null)
        ('Phần của tôi', KpiFormat.money(k.mine!), const Key('board-kpi-mine')),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: _num(k.achieved),
                  style: OmniType.largeTitle.copyWith(
                    color: scheme.onSurface,
                    fontFeatures: OmniType.tabular,
                  ),
                ),
                TextSpan(
                  text: ' / ${_unitText(k.target, k.unit)}',
                  style: OmniType.body.copyWith(fontFeatures: OmniType.tabular),
                ),
                if (k.teamName != null)
                  TextSpan(
                    text: ' · ${k.teamName}',
                    style: OmniType.body.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
            key: const Key('board-kpi-hero'),
          ),
        ),
        if (k.tiers.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
            child: KpiTierBar(
              value: k.achieved,
              tiers: [for (final t in k.tiers) t.at],
            ),
          ),
        if (k.tiers.isNotEmpty) ...[
          const OmniFilterGroupLabel(
            title: 'Mốc thưởng',
            padding: EdgeInsets.fromLTRB(18, 16, 18, 8),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: OmniGroupSection(
              children: [
                for (final t in k.tiers)
                  OmniGroupRow(
                    key: Key('board-kpi-tier-${_num(t.at)}'),
                    leading: _TierMark(done: t.at <= reached),
                    title: 'Đạt ${_unitText(t.at, k.unit)}',
                    subtitle: k.nextTier != null && k.nextTier!.at == t.at
                        ? 'còn ${_unitText(k.nextTier!.need, k.unit)}'
                        : null,
                    value: KpiFormat.money(t.amount),
                    chevron: false,
                  ),
              ],
            ),
          ),
        ],
        if (money.isNotEmpty) ...[
          const OmniFilterGroupLabel(
            title: 'Tháng này · tạm tính',
            padding: EdgeInsets.fromLTRB(18, 20, 18, 8),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: OmniGroupSection(
              children: [
                for (final (label, value, key) in money)
                  OmniGroupRow(
                    key: key,
                    title: label,
                    value: value,
                    chevron: false,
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

/// Ô đầu dòng của mốc: ✓ khi đã đạt, vòng rỗng khi chưa.
class _TierMark extends StatelessWidget {
  const _TierMark({required this.done});

  final bool done;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: done ? scheme.onSurface : null,
        border: done ? null : Border.all(color: scheme.outline, width: 1.5),
      ),
      child: done
          ? Icon(LucideIcons.check, size: 14, color: scheme.surface)
          : null,
    );
  }
}

const _splitModes = {
  'percent': '% từng người',
  'coefficient': 'Hệ số từng người',
  'squad': 'Hệ số theo tổ',
};

/// Mặt Giao KPI: cách đếm, mục tiêu, mốc, chia, trừ lỗi — lưu một lượt.
class _AssignFace extends ConsumerStatefulWidget {
  const _AssignFace({
    super.key,
    required this.kpi,
    required this.month,
    required this.projectId,
    required this.boardName,
    required this.stages,
    required this.defaultStageId,
    required this.defaultUnit,
    required this.onBack,
    required this.onSaved,
  });

  final BoardKpi kpi;
  final String month;
  final String projectId;
  final String boardName;
  final List<BoardKpiStage> stages;
  final String defaultStageId;
  final BoardUnit defaultUnit;
  final VoidCallback onBack;
  final VoidCallback onSaved;

  @override
  ConsumerState<_AssignFace> createState() => _AssignFaceState();
}

class _AssignFaceState extends ConsumerState<_AssignFace> {
  late BoardDraft _draft = BoardDraft(
    stageId: widget.defaultStageId,
    unit: widget.defaultUnit,
  );
  KpiPlanConfig? _base;
  bool _loading = false;
  bool _saving = false;
  bool _showErrors = false;
  String? _error;

  /// Đổi khi nạp nháp mới (chép tháng trước) để các ô nhập dựng lại.
  int _gen = 0;

  List<String> get _stageIds => [for (final s in widget.stages) s.id];

  @override
  void initState() {
    super.initState();
    final id = widget.kpi.planId;
    if (id != null) _load(id);
  }

  Future<void> _load(String id) async {
    setState(() => _loading = true);
    try {
      final p = await ref.read(boardKpiActionsProvider).plan(id);
      if (!mounted) return;
      setState(() {
        _base = p;
        _draft = BoardDraft.of(
          p.config,
          teamId: p.subject?.id,
          boardStageIds: _stageIds,
          fallbackStage: widget.defaultStageId,
        );
        _gen++;
        _loading = false;
      });
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = _messageOf(e);
        });
      }
    }
  }

  String _messageOf(Object e) =>
      e is AppException && e.message.trim().isNotEmpty
      ? e.message
      : 'Chưa lưu được. Thử lại sau.';

  /// Sửa nháp trên bản HIỆN TẠI (không trên bản mà callback giữ từ lượt dựng
  /// trước — hai lượt sửa liền nhau không ghi đè nhau).
  void _up(BoardDraft Function(BoardDraft d) f) =>
      setState(() => _draft = f(_draft));

  Future<void> _copyPrev() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final copied = await ref
          .read(boardKpiActionsProvider)
          .previous(
            projectId: widget.projectId,
            month: widget.month,
            boardStageIds: _stageIds,
            fallbackStage: widget.defaultStageId,
          );
      if (copied == null) {
        showOmniToast(
          null,
          'Tháng trước chưa giao KPI cho bảng này.',
          messenger: messenger,
        );
        return;
      }
      if (!mounted) return;
      setState(() {
        // Đội của chỉ tiêu đang có giữ nguyên (không đổi được đối tượng).
        _draft = _base != null
            ? copied.copyWith(teamId: _draft.teamId)
            : copied;
        _gen++;
      });
    } on Object catch (e) {
      showOmniToast(null, _messageOf(e), messenger: messenger);
    }
  }

  Future<void> _save() async {
    if (_draft.problems(_base?.config).isNotEmpty) {
      setState(() => _showErrors = true);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final (outcome, target) = await ref
          .read(boardKpiActionsProvider)
          .save(
            _draft,
            base: _base,
            projectId: widget.projectId,
            month: widget.month,
            boardStageIds: _stageIds,
          );
      if (outcome == BoardSaveOutcome.otherGoals) {
        if (mounted) {
          setState(() {
            _base = target;
            _showErrors = true;
            _saving = false;
          });
        }
        return;
      }
      showOmniToast(null, 'Đã lưu KPI tháng', messenger: messenger);
      widget.onSaved();
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = _messageOf(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final header = OmniSheetHeader(
      title: 'Giao KPI',
      closeButton: OmniSheetTextAction(
        key: const Key('board-kpi-back'),
        label: '‹ KPI',
        onPressed: widget.onBack,
      ),
      trailing: OmniSheetTextAction(
        key: const Key('board-kpi-save'),
        label: 'Lưu',
        strong: true,
        onPressed: _saving || _loading ? null : _save,
      ),
    );
    if (_loading) {
      return OmniSheetBody(
        fill: true,
        header: header,
        children: const [
          Padding(
            padding: EdgeInsets.all(OmniSpacing.lg),
            child: OmniSkeletonList(inline: true, count: 5, height: 52),
          ),
        ],
      );
    }

    final scheme = Theme.of(context).colorScheme;
    final d = _draft;
    final problems = _showErrors ? d.problems(_base?.config) : const [];
    final teams = ref.watch(boardTeamsProvider).valueOrNull ?? const [];
    final teamName =
        teams.where((t) => t.id == d.teamId).firstOrNull?.name ??
        (d.teamId.isNotEmpty && d.teamId == widget.kpi.teamId
            ? widget.kpi.teamName
            : null);
    final stageName = widget.stages
        .where((s) => s.id == d.stageId)
        .firstOrNull
        ?.name;
    final unit = d.unit.short;
    final prevMonth = KpiFormat.monthShort(KpiFormat.shift(widget.month, -1));

    Widget label(String t, {double top = 20}) => OmniFilterGroupLabel(
      title: t,
      padding: EdgeInsets.fromLTRB(18, top, 18, 8),
    );
    Widget group(List<Widget> rows) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: OmniGroupSection(dividerIndent: 14, children: rows),
    );
    Widget err(BoardDraftProblem p) => problems.contains(p)
        ? Padding(
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 0),
            child: Text(
              p.text,
              style: OmniType.caption.copyWith(color: scheme.error),
            ),
          )
        : const SizedBox.shrink();

    Widget picker<T>({
      required Key key,
      required String title,
      required String? value,
      required List<(T, String)> options,
      required ValueChanged<T> onPick,
      bool enabled = true,
    }) => PopupMenuButton<T>(
      key: key,
      enabled: enabled,
      tooltip: title,
      onSelected: onPick,
      itemBuilder: (_) => [
        for (final (v, l) in options)
          PopupMenuItem<T>(value: v, child: Text(l)),
      ],
      child: OmniGroupRow(
        title: title,
        value: value ?? 'Chọn…',
        chevron: enabled,
      ),
    );

    return OmniSheetBody(
      fill: true,
      header: header,
      children: [
        if (problems.contains(BoardDraftProblem.otherGoals))
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: OmniBanner(
              tone: OmniBannerTone.danger,
              message: BoardDraftProblem.otherGoals.text,
            ),
          ),
        label('Cách tính', top: 8),
        group([
          picker<String>(
            key: const Key('board-kpi-team'),
            title: 'Đội nhận',
            value: teamName,
            // Đối tượng của chỉ tiêu đã giao không đổi được.
            enabled: _base == null,
            options: [for (final t in teams) (t.id, t.name)],
            onPick: (v) => _up((d) => d.copyWith(teamId: v)),
          ),
          picker<String>(
            key: const Key('board-kpi-stage'),
            title: 'Tính khi vào',
            value: stageName,
            options: [for (final s in widget.stages) (s.id, s.name)],
            onPick: (v) => _up((d) => d.copyWith(stageId: v)),
          ),
        ]),
        err(BoardDraftProblem.team),
        err(BoardDraftProblem.stage),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: OmniSegmented(
            key: const Key('board-kpi-unit'),
            labels: [for (final u in BoardUnit.values) u.label],
            index: d.unit.index,
            onChanged: (i) => _up((d) => d.copyWith(unit: BoardUnit.values[i])),
          ),
        ),
        if (d.unit == BoardUnit.points) ...[
          label('Điểm mỗi cây theo loại hàng'),
          group([
            for (var i = 0; i < d.kinds.length; i++)
              _KindRow(
                key: ValueKey('kind-$_gen-$i-${d.kinds.length}'),
                index: i,
                kind: d.kinds[i],
                onChanged: (k) =>
                    _up((d) => d.copyWith(kinds: [...d.kinds]..[i] = k)),
                onRemove: () =>
                    _up((d) => d.copyWith(kinds: [...d.kinds]..removeAt(i))),
              ),
            _FieldRow(
              key: ValueKey('kind-other-$_gen'),
              title: 'Loại khác',
              fieldKey: const Key('board-kpi-default-points'),
              initial: d.defaultPoints,
              allowEmpty: true,
              suffix: 'điểm',
              onChanged: (v) => _up(
                (d) => v == null
                    ? d.copyWith(clearDefaultPoints: true)
                    : d.copyWith(defaultPoints: v),
              ),
            ),
            OmniGroupRow.add(
              key: const Key('board-kpi-add-kind'),
              title: 'Thêm loại hàng',
              onTap: () => _up(
                (d) => d.copyWith(kinds: [...d.kinds, (name: '', points: 0)]),
              ),
            ),
          ]),
          err(BoardDraftProblem.kinds),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 20, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  KpiFormat.monthLabel(widget.month),
                  style: OmniType.body.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              TextButton(
                key: const Key('board-kpi-copy'),
                onPressed: _copyPrev,
                child: Text('Chép tháng $prevMonth'),
              ),
            ],
          ),
        ),
        group([
          _FieldRow(
            key: ValueKey('target-$_gen'),
            title: 'Mục tiêu',
            fieldKey: const Key('board-kpi-target'),
            initial: d.target == 0 ? null : d.target,
            allowEmpty: true,
            suffix: unit,
            onChanged: (v) => _up((d) => d.copyWith(target: v ?? 0)),
          ),
        ]),
        err(BoardDraftProblem.target),
        label('Mốc thưởng'),
        group([
          for (var i = 0; i < d.tiers.length; i++)
            _TierRow(
              key: ValueKey('tier-$_gen-$i-${d.tiers.length}'),
              index: i,
              tier: d.tiers[i],
              unit: unit,
              onChanged: (t) =>
                  _up((d) => d.copyWith(tiers: [...d.tiers]..[i] = t)),
              onRemove: () =>
                  _up((d) => d.copyWith(tiers: [...d.tiers]..removeAt(i))),
            ),
          OmniGroupRow.add(
            key: const Key('board-kpi-add-tier'),
            title: 'Thêm mốc',
            onTap: () => _up(
              (d) => d.copyWith(
                tiers: [
                  ...d.tiers,
                  (
                    at: d.tiers.isEmpty ? d.target : d.tiers.last.at + 1,
                    amount: d.tiers.isEmpty ? 0 : d.tiers.last.amount,
                    ramp: false,
                  ),
                ],
              ),
            ),
          ),
        ]),
        err(BoardDraftProblem.tiers),
        label('Chia thưởng'),
        group([
          picker<String>(
            key: const Key('board-kpi-split'),
            title: 'Chia theo',
            value: _splitModes[d.splitMode],
            options: [for (final e in _splitModes.entries) (e.key, e.value)],
            onPick: (v) => _up((d) => d.copyWith(splitMode: v)),
          ),
          OmniGroupRow(
            title: 'Nhân ngày công',
            chevron: false,
            trailing: Switch.adaptive(
              key: const Key('board-kpi-workday'),
              value: d.workday,
              onChanged: (v) => _up((d) => d.copyWith(workday: v)),
            ),
          ),
        ]),
        label('Trừ chất lượng'),
        group([
          _FieldRow(
            key: ValueKey('qc-$_gen'),
            title: 'Lỗi QC',
            fieldKey: const Key('board-kpi-qc'),
            initial: d.qc == 0 ? null : d.qc.toDouble(),
            allowEmpty: true,
            money: true,
            suffix: 'đ / lỗi',
            onChanged: (v) => _up((d) => d.copyWith(qc: (v ?? 0).round())),
          ),
          _FieldRow(
            key: ValueKey('defect-$_gen'),
            title: 'Khách báo lỗi',
            fieldKey: const Key('board-kpi-defect'),
            initial: d.defect == 0 ? null : d.defect.toDouble(),
            allowEmpty: true,
            money: true,
            suffix: 'đ / cây',
            onChanged: (v) => _up((d) => d.copyWith(defect: (v ?? 0).round())),
          ),
          _FieldRow(
            key: ValueKey('cap-$_gen'),
            title: 'Trừ tối đa',
            fieldKey: const Key('board-kpi-cap'),
            initial: d.capPct,
            suffix: '% thưởng',
            onChanged: (v) => _up((d) => d.copyWith(capPct: v ?? 0)),
          ),
        ]),
        if (_error case final e?)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
            child: Text(
              e,
              key: const Key('board-kpi-error'),
              style: OmniType.bodySm.copyWith(color: scheme.error),
            ),
          ),
        const SizedBox(height: 32),
      ],
    );
  }
}

/// Ô số ở cuối dòng (canh phải, số đều). [money] = nhóm nghìn khi gõ.
class _NumInput extends StatefulWidget {
  const _NumInput({
    super.key,
    required this.semanticsLabel,
    required this.initial,
    required this.onChanged,
    this.money = false,
    this.allowEmpty = false,
    this.width = 96,
  });

  final String semanticsLabel;
  final double? initial;
  final ValueChanged<double?> onChanged;
  final bool money;
  final bool allowEmpty;
  final double width;

  @override
  State<_NumInput> createState() => _NumInputState();
}

class _NumInputState extends State<_NumInput> {
  late final _c = TextEditingController(
    text: widget.initial == null
        ? ''
        : widget.money
        ? Formatters.number(widget.initial!.round())
        : _num(widget.initial!),
  );

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  double? _parse(String s) {
    final t = widget.money
        ? s.replaceAll(RegExp(r'[^0-9]'), '')
        : s.replaceAll('.', '').replaceAll(',', '.').trim();
    if (t.isEmpty) return widget.allowEmpty ? null : 0;
    return double.tryParse(t);
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: widget.width,
    child: TextField(
      controller: _c,
      keyboardType: TextInputType.numberWithOptions(decimal: !widget.money),
      inputFormatters: widget.money
          ? const [ThousandsInputFormatter()]
          : [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
      textAlign: TextAlign.right,
      style: OmniType.body.copyWith(fontFeatures: OmniType.tabular),
      decoration: InputDecoration(isDense: true, hintText: '0'),
      onChanged: (s) => widget.onChanged(_parse(s)),
    ),
  );
}

/// Dòng: nhãn trái · ô số + đơn vị phải.
class _FieldRow extends StatelessWidget {
  const _FieldRow({
    super.key,
    required this.title,
    required this.fieldKey,
    required this.initial,
    required this.onChanged,
    this.suffix,
    this.money = false,
    this.allowEmpty = false,
  });

  final String title;
  final Key fieldKey;
  final double? initial;
  final ValueChanged<double?> onChanged;
  final String? suffix;
  final bool money;
  final bool allowEmpty;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            Expanded(child: Text(title, style: OmniType.body)),
            Semantics(
              label: title,
              textField: true,
              child: _NumInput(
                key: fieldKey,
                semanticsLabel: title,
                initial: initial,
                money: money,
                allowEmpty: allowEmpty,
                width: money ? 120 : 80,
                onChanged: onChanged,
              ),
            ),
            if (suffix case final s?) ...[
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 40),
                child: Text(
                  s,
                  style: OmniType.bodySm.copyWith(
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

/// Một loại hàng: tên · điểm · bỏ.
class _KindRow extends StatefulWidget {
  const _KindRow({
    super.key,
    required this.index,
    required this.kind,
    required this.onChanged,
    required this.onRemove,
  });

  final int index;
  final BoardKind kind;
  final ValueChanged<BoardKind> onChanged;
  final VoidCallback onRemove;

  @override
  State<_KindRow> createState() => _KindRowState();
}

class _KindRowState extends State<_KindRow> {
  late final _name = TextEditingController(text: widget.kind.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.kind.name.trim().isEmpty
        ? 'loại ${widget.index + 1}'
        : widget.kind.name;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: Key('board-kpi-kind-name-${widget.index}'),
              controller: _name,
              textCapitalization: TextCapitalization.sentences,
              style: OmniType.body,
              decoration: const InputDecoration(
                isDense: true,
                hintText: 'Loại hàng',
              ),
              onChanged: (v) =>
                  widget.onChanged((name: v, points: widget.kind.points)),
            ),
          ),
          const SizedBox(width: 8),
          Semantics(
            label: 'Điểm của $name',
            textField: true,
            child: _NumInput(
              key: Key('board-kpi-kind-points-${widget.index}'),
              semanticsLabel: 'Điểm của $name',
              initial: widget.kind.points,
              width: 64,
              onChanged: (v) =>
                  widget.onChanged((name: widget.kind.name, points: v ?? 0)),
            ),
          ),
          IconButton(
            tooltip: 'Bỏ $name',
            onPressed: widget.onRemove,
            icon: const Icon(LucideIcons.x, size: 18),
          ),
        ],
      ),
    );
  }
}

/// Một mốc: Đạt [số] · bỏ; dòng dưới: tổng thưởng đội [đ] · Đều.
class _TierRow extends StatelessWidget {
  const _TierRow({
    super.key,
    required this.index,
    required this.tier,
    required this.unit,
    required this.onChanged,
    required this.onRemove,
  });

  final int index;
  final BoardTierDraft tier;
  final String unit;
  final ValueChanged<BoardTierDraft> onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final n = index + 1;
    final small = OmniType.caption.copyWith(color: scheme.onSurfaceVariant);
    final amount = Semantics(
      label: 'Tổng thưởng mốc $n',
      textField: true,
      child: _NumInput(
        key: Key('board-kpi-tier-amount-$index'),
        semanticsLabel: 'Tổng thưởng mốc $n',
        initial: tier.amount.toDouble(),
        money: true,
        width: double.infinity,
        onChanged: (v) =>
            onChanged((at: tier.at, amount: (v ?? 0).round(), ramp: tier.ramp)),
      ),
    );
    // Hai dòng: khổ 390 không đủ chỗ cho mức + tiền đủ số + "Đều" + ✕ trên
    // một dòng (số tiền bị cắt).
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 4, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('Đạt', style: small),
              const SizedBox(width: 8),
              Semantics(
                label: 'Mức đạt mốc $n',
                textField: true,
                child: _NumInput(
                  key: Key('board-kpi-tier-at-$index'),
                  semanticsLabel: 'Mức đạt mốc $n',
                  initial: tier.at,
                  width: 80,
                  onChanged: (v) => onChanged((
                    at: v ?? 0,
                    amount: tier.amount,
                    ramp: tier.ramp,
                  )),
                ),
              ),
              const SizedBox(width: 8),
              Text(unit, style: small),
              const Spacer(),
              IconButton(
                tooltip: 'Bỏ mốc $n',
                onPressed: onRemove,
                icon: const Icon(LucideIcons.x, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Row(
              children: [
                Expanded(child: amount),
                const SizedBox(width: 6),
                Text('đ', style: small),
                if (index > 0) ...[
                  const SizedBox(width: 4),
                  Tooltip(
                    message: 'Mốc $n tăng đều từ mốc trước',
                    child: Checkbox.adaptive(
                      key: Key('board-kpi-tier-ramp-$index'),
                      value: tier.ramp,
                      onChanged: (v) => onChanged((
                        at: tier.at,
                        amount: tier.amount,
                        ramp: v ?? false,
                      )),
                    ),
                  ),
                  Text('Tăng đều', style: small),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
