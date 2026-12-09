import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/domain/industry_vocabulary.dart';
import '../../../../core/search/omni_fold.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../tasks/tasks.dart';

/// Một lựa chọn trong [showWorkPicker].
class WorkOption<T> {
  const WorkOption(this.value, this.label, {this.subtitle});

  final T value;
  final String label;
  final String? subtitle;
}

/// Kết quả của [showWorkPicker]: [value] null = chọn dòng "không" ([noneLabel]).
/// Đóng sheet không chọn → cả kết quả null.
class WorkPick<T> {
  const WorkPick(this.value);

  final T? value;
}

/// Sheet chọn một trong danh sách (người làm, ưu tiên, tài khoản…): dòng đang
/// chọn có dấu ✓; [noneLabel] thêm dòng "— Chưa giao" đầu danh sách;
/// [searchable] thêm ô tìm (bỏ dấu, không phân biệt hoa thường).
Future<WorkPick<T>?> showWorkPicker<T>(
  BuildContext context, {
  required String title,
  required List<WorkOption<T>> options,
  T? selected,
  String? noneLabel,
  bool searchable = false,
  String? subtitle,
}) => showOmniSheet<WorkPick<T>>(
  context: context,
  builder: (_) => _PickerSheet<T>(
    title: title,
    subtitle: subtitle,
    options: options,
    selected: selected,
    noneLabel: noneLabel,
    searchable: searchable,
  ),
);

class _PickerSheet<T> extends StatefulWidget {
  const _PickerSheet({
    required this.title,
    required this.options,
    required this.selected,
    required this.noneLabel,
    required this.searchable,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final List<WorkOption<T>> options;
  final T? selected;
  final String? noneLabel;
  final bool searchable;

  @override
  State<_PickerSheet<T>> createState() => _PickerSheetState<T>();
}

class _PickerSheetState<T> extends State<_PickerSheet<T>> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final needle = omniFold(_q.trim());
    final shown = needle.isEmpty
        ? widget.options
        : widget.options
              .where((o) => omniFold(o.label).contains(needle))
              .toList();
    return OmniSheetBody(
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OmniSheetHeader(title: widget.title, subtitle: widget.subtitle),
          if (widget.searchable)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OmniSpacing.md,
                0,
                OmniSpacing.md,
                OmniSpacing.md,
              ),
              child: OmniSearchField(
                fieldKey: const ValueKey('work-picker-search'),
                hint: 'Tìm',
                debounce: Duration.zero,
                onChanged: (v) => setState(() => _q = v),
              ),
            ),
        ],
      ),
      children: [
        OmniGroupSection(
          children: [
            if (widget.noneLabel != null && needle.isEmpty)
              OmniGroupRow(
                key: const ValueKey('work-picker-none'),
                title: widget.noneLabel!,
                selected: widget.selected == null,
                onTap: () => Navigator.of(context).pop(WorkPick<T>(null)),
              ),
            for (final o in shown)
              OmniGroupRow(
                key: ValueKey('work-picker-${o.value}'),
                title: o.label,
                subtitle: o.subtitle,
                selected: o.value == widget.selected,
                onTap: () => Navigator.of(context).pop(WorkPick<T>(o.value)),
              ),
          ],
        ),
        if (shown.isEmpty && needle.isNotEmpty)
          const OmniEmptyState(
            compact: true,
            icon: LucideIcons.searchX,
            title: 'Không có kết quả',
          ),
      ],
    );
  }
}

/// Kết quả của [showWorkUnitPicker]: [unit] null = gỡ cây.
class WorkUnitPick {
  const WorkUnitPick(this.unit);

  final TaskUnitOption? unit;
}

/// Sheet chọn cây đàn cho Việc lẻ (artifact viec-gan-cay; web `UnitPicker`
/// `allowBusy`): tìm ≥ 2 ký tự hoặc quét serial (`GET /kho/units?tab=all`);
/// cây đang ở xưởng vẫn chọn được (việc lẻ). Đang gắn cây → dòng "Gỡ cây".
Future<WorkUnitPick?> showWorkUnitPicker(
  BuildContext context, {
  required bool linked,
}) => showOmniSheet<WorkUnitPick>(
  context: context,
  builder: (_) => _UnitPickerSheet(linked: linked),
);

class _UnitPickerSheet extends ConsumerStatefulWidget {
  const _UnitPickerSheet({required this.linked});

  final bool linked;

  @override
  ConsumerState<_UnitPickerSheet> createState() => _UnitPickerSheetState();
}

class _UnitPickerSheetState extends ConsumerState<_UnitPickerSheet> {
  String _q = '';
  int _scanSeq = 0;

  Future<void> _scan() async {
    final code = await showOmniBarcodeScanner(context);
    if (code == null || code.trim().isEmpty || !mounted) return;
    setState(() {
      _q = code.trim();
      _scanSeq++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final results = ref.watch(taskUnitSearchProvider(_q));
    return OmniSheetBody(
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OmniSheetHeader(title: Vocab.unitNounCap),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              OmniSpacing.md,
              0,
              OmniSpacing.md,
              OmniSpacing.md,
            ),
            child: OmniSearchField(
              key: ValueKey('work-unit-search-$_scanSeq'),
              fieldKey: const ValueKey('work-unit-search'),
              hint: 'Tìm hãng, model, serial',
              initialValue: _q,
              debounce: const Duration(milliseconds: 250),
              onChanged: (v) => setState(() => _q = v),
              trailing: IconButton(
                key: const ValueKey('work-unit-scan'),
                tooltip: 'Quét serial',
                onPressed: _scan,
                icon: const Icon(LucideIcons.scanLine),
              ),
            ),
          ),
        ],
      ),
      children: [
        if (widget.linked)
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('work-unit-unlink'),
                icon: LucideIcons.unlink,
                title: 'Gỡ ${Vocab.unit}',
                destructive: true,
                onTap: () =>
                    Navigator.of(context).pop(const WorkUnitPick(null)),
              ),
            ],
          ),
        if (widget.linked) const SizedBox(height: OmniSpacing.md),
        if (_q.trim().length < 2)
          const OmniEmptyState(
            compact: true,
            icon: LucideIcons.search,
            title: 'Gõ ít nhất 2 ký tự hoặc quét serial',
          )
        else
          ...switch (results) {
            AsyncError(:final error) => [
              OmniErrorView(
                error: error,
                onRetry: () => ref.invalidate(taskUnitSearchProvider(_q)),
              ),
            ],
            AsyncData(:final value) when value.isEmpty => [
              OmniEmptyState(
                compact: true,
                icon: LucideIcons.searchX,
                title: 'Không có ${Vocab.unit} nào khớp',
              ),
            ],
            AsyncData(:final value) => [
              OmniGroupSection(
                dividerIndent: 50,
                children: [
                  for (final u in value)
                    OmniGroupRow(
                      key: ValueKey('work-unit-${u.id}'),
                      icon: LucideIcons.piano,
                      title: u.label,
                      subtitle: [
                        ?u.lotCode,
                        if (u.busy) 'Đang ở xưởng',
                      ].join(' · '),
                      chevron: false,
                      onTap: () => Navigator.of(context).pop(WorkUnitPick(u)),
                    ),
                ],
              ),
            ],
            _ => [const OmniSkeletonList(inline: true, count: 3, height: 52)],
          },
      ],
    );
  }
}

/// Dòng ghi chú nhỏ có icon (artifact `.lockline`): "Thu tiền ở phiếu sau khi
/// Xong", "Thu xong thì không đổi tình trạng, số tiền"…
class WorkNoteLine extends StatelessWidget {
  const WorkNoteLine({
    super.key,
    required this.text,
    this.icon = LucideIcons.info,
  });

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: OmniSpacing.xs,
        vertical: OmniSpacing.md,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: OmniSpacing.xxs),
            child: Icon(icon, size: OmniIconSize.sm, color: muted),
          ),
          const SizedBox(width: OmniSpacing.sm),
          Expanded(
            child: Text(text, style: OmniType.caption.copyWith(color: muted)),
          ),
        ],
      ),
    );
  }
}

/// Dòng lỗi chung của form (409, lỗi không theo ô) — chữ đỏ, đọc ngay.
class WorkErrorLine extends StatelessWidget {
  const WorkErrorLine({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: OmniSpacing.xs,
        vertical: OmniSpacing.sm,
      ),
      child: Text(
        text,
        key: const ValueKey('work-error-line'),
        style: OmniType.bodySm.copyWith(
          color: OmniColors.dangerTextOf(context),
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}

/// Đầu màn chi tiết (artifact `.big`): tên to + dòng phụ.
class WorkBigHeader extends StatelessWidget {
  const WorkBigHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.more,
  });

  final String title;
  final String? subtitle;

  /// Nút ⋮ của đối tượng ở cuối hàng tiêu đề (Header sạch, duyệt
  /// 09/12/2026: thao tác của đối tượng nằm ở thẻ đầu, không trên thanh trên).
  final Widget? more;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OmniSpacing.xs,
        OmniSpacing.xs,
        OmniSpacing.xs,
        OmniSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (more case final m?)
            OmniRowActions.trail(Text(title, style: OmniType.title), [m])
          else
            Text(title, style: OmniType.title),
          if (subtitle != null && subtitle!.isNotEmpty) ...[
            const SizedBox(height: OmniSpacing.xxs),
            Text(
              subtitle!,
              style: OmniType.bodySm.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

/// Đầu nhóm có khoảng trên (artifact `.hdr2`).
class WorkHeader extends StatelessWidget {
  const WorkHeader(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: OmniSpacing.lg),
    child: OmniGroupHeader(title: title, trailing: trailing),
  );
}
