import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../core/domain/industry_vocabulary.dart';
import '../../../../../core/error/app_exception.dart';
import '../../../../../design/components/components.dart';
import '../../../../../design/tokens/tokens.dart';
import '../../../application/tasks_providers.dart';
import '../../../domain/task.dart';
import '../../../domain/task_unit_option.dart';

/// Gắn ([unitId]) hoặc gỡ (null) cây; ném [AppException] thì sheet ở lại và
/// báo lỗi dưới ô tìm.
typedef UnitLinkSave = Future<void> Function(String? unitId);

/// Sheet "Cây trong Kho" (artifact viec-gan-cay; web `unit-section.tsx`):
/// cây đang gắn + "Gỡ cây"; tìm ≥ 2 ký tự hoặc quét serial; cây đang ở xưởng
/// mờ đi (trừ việc lẻ — [allowBusy]); "Mở cây trong Tồn kho". Ghi →
/// `PUT /tasks/{id}/subject`; 422 (`errors.unit_id`: cây đang có việc tân
/// trang, cây không còn) hiện dưới ô tìm.
///
/// [canLink] = quản lý việc + đọc được Kho; không có thì chỉ xem và mở cây.
/// [onOpenUnit] null = không mở được cây (thiếu `kho.read` / không có router).
Future<void> showUnitLinkSheet(
  BuildContext context, {
  required TaskUnit? unit,
  required bool linked,
  required bool canLink,
  required bool allowBusy,
  required UnitLinkSave onSave,
  VoidCallback? onOpenUnit,
}) => showOmniSheet<void>(
  context: context,
  builder: (_) => _UnitLinkSheet(
    unit: unit,
    linked: linked,
    canLink: canLink,
    allowBusy: allowBusy,
    onSave: onSave,
    onOpenUnit: onOpenUnit,
  ),
);

class _UnitLinkSheet extends ConsumerStatefulWidget {
  const _UnitLinkSheet({
    required this.unit,
    required this.linked,
    required this.canLink,
    required this.allowBusy,
    required this.onSave,
    required this.onOpenUnit,
  });

  final TaskUnit? unit;
  final bool linked;
  final bool canLink;
  final bool allowBusy;
  final UnitLinkSave onSave;
  final VoidCallback? onOpenUnit;

  @override
  ConsumerState<_UnitLinkSheet> createState() => _UnitLinkSheetState();
}

class _UnitLinkSheetState extends ConsumerState<_UnitLinkSheet> {
  String _q = '';

  /// Tăng mỗi lần quét: ô tìm dựng lại với mã vừa quét.
  int _scanSeq = 0;
  bool _busy = false;
  String? _error;

  Future<void> _write(String? unitId) async {
    if (_busy) return;
    final navigator = Navigator.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSave(unitId);
      navigator.pop();
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.firstFor('unit_id') ?? e.message;
      });
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  Future<void> _scan() async {
    final code = await showOmniBarcodeScanner(
      context,
      title: 'Quét serial',
      manualTitle: 'Nhập serial',
    );
    if (code == null || code.trim().isEmpty || !mounted) return;
    setState(() {
      _q = code.trim();
      _scanSeq++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurfaceVariant;
    final unit = widget.unit;
    final ready = _q.length >= 2;

    return OmniSheetBody(
      semanticsLabel: '${Vocab.unitCap} trong Kho',
      header: OmniSheetHeader(title: '${Vocab.unitCap} trong Kho'),
      children: [
        if (widget.linked)
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const Key('unit-link-current'),
                icon: LucideIcons.piano,
                title: unit == null
                    ? '${Vocab.unitCap} này không còn trong Kho.'
                    : [unit.name, ?unit.serial].join(' · '),
                subtitle: unit == null
                    ? null
                    : [
                        if (unit.lotCode case final l?) 'Lô $l',
                        if (unit.isDelivered)
                          'Đã giao'
                        else if (unit.isSold)
                          'Đã bán',
                        ?unit.customerName,
                      ].join(' · '),
                chevron: false,
                trailing: widget.canLink
                    ? TextButton(
                        key: const Key('unit-link-remove'),
                        onPressed: _busy ? null : () => _write(null),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(44, 44),
                          foregroundColor: scheme.error,
                        ),
                        child: Text('Gỡ ${Vocab.unit}'),
                      )
                    : null,
              ),
            ],
          ),
        if (widget.canLink) ...[
          OmniSearchField(
            key: ValueKey('unit-link-search-$_scanSeq'),
            fieldKey: const Key('unit-link-q'),
            hint: 'Gõ serial hoặc model',
            initialValue: _q,
            autofocus: !widget.linked,
            onChanged: (v) => setState(() => _q = v.trim()),
            trailing: IconButton(
              key: const Key('unit-link-scan'),
              tooltip: 'Quét serial',
              onPressed: _busy ? null : _scan,
              style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
              icon: Icon(LucideIcons.scanLine, size: OmniIconSize.md),
            ),
          ),
          if (_error case final e?)
            Text(
              e,
              key: const Key('unit-link-error'),
              style: OmniType.bodySm.copyWith(color: scheme.error),
            ),
          if (!ready)
            Text(
              'Gõ ít nhất 2 ký tự để tìm ${Vocab.unit} đang trong kho.',
              style: OmniType.bodySm.copyWith(color: muted),
            )
          else
            ref
                .watch(taskUnitSearchProvider(_q))
                .when(
                  loading: () => const OmniSkeletonList(
                    count: 3,
                    height: 56,
                    inline: true,
                  ),
                  error: (e, _) => OmniErrorView(
                    error: e,
                    onRetry: () => ref.invalidate(taskUnitSearchProvider(_q)),
                  ),
                  data: (rows) => rows.isEmpty
                      ? OmniEmptyState(
                          compact: true,
                          icon: LucideIcons.searchX,
                          title: 'Không có ${Vocab.unit} khớp trong kho.',
                        )
                      : OmniGroupSection(
                          dividerIndent: 16,
                          children: [for (final u in rows) _row(u, muted)],
                        ),
                ),
        ],
        if (widget.linked && unit != null && widget.onOpenUnit != null)
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const Key('unit-link-open'),
                icon: LucideIcons.packageSearch,
                title: 'Mở ${Vocab.unit} trong Tồn kho',
                onTap: () {
                  Navigator.of(context).pop();
                  widget.onOpenUnit!();
                },
              ),
            ],
          ),
      ],
    );
  }

  Widget _row(TaskUnitOption u, Color muted) {
    final locked = u.busy && !widget.allowBusy;
    final row = OmniGroupRow(
      key: ValueKey('unit-link-${u.id}'),
      title: u.label,
      subtitle: u.busy ? 'Đang ở xưởng' : u.lotCode,
      chevron: false,
      onTap: locked || _busy ? null : () => _write(u.id),
    );
    // Cây đang ở xưởng mờ đi (web `disabled:opacity-60`).
    return locked ? Opacity(opacity: .6, child: row) : row;
  }
}
