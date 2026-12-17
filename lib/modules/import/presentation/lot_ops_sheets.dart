import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../inventory/inventory.dart';
import '../../orders/routes.dart';
import '../application/nk_actions.dart';
import '../application/nk_providers.dart';
import '../domain/nk_format.dart';
import '../domain/nk_lot_ops.dart';
import '../domain/nk_models.dart' show NkStage;
import 'widgets/nk_fields.dart';
import 'widgets/nk_lot_code_sheet.dart';

part 'lot_close_sheet.dart';
part 'lot_presale_sheets.dart';

/// Khay thao tác trên lô của app Nhập khẩu (NK-3, artifact nk-rcvdate ·
/// nk-reopen · nk-close · nk-close-override · nk-presale · nk-pre-edit ·
/// nk-lot-undo, duyệt 07/12/2026). Mỗi khay tự ghi qua [NkActions] (khoá
/// `Idempotency-Key`), nút khoá khi đang gửi, 422 hiện dưới đúng ô; xong trả
/// `true` (màn tải lại vì [nkRevisionProvider] đổi).

/// Lỗi có ô trên khay → dưới ô; lỗi khác → băng đầu khay.
(Map<String, String>, String?) _split(Object e, Set<String> shown) {
  final errs = nkFieldErrors(e);
  if (errs.isEmpty) return (const {}, nkErrorText(e));
  final other = errs.entries.where((x) => !shown.contains(x.key));
  return (errs, other.isEmpty ? null : other.first.value);
}

/// Đóng khay rồi báo một câu (toast ở màn bên dưới).
void _doneWith(BuildContext context, String message, {bool result = true}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  Navigator.of(context).pop(result);
  showOmniToast(null, message, messenger: messenger);
}

Widget? _errorBanner(String? e) => e == null
    ? null
    : Padding(
        padding: const EdgeInsets.only(bottom: OmniSpacing.md),
        child: OmniBanner(
          key: const ValueKey('nk-op-error'),
          tone: OmniBannerTone.danger,
          message: e,
        ),
      );

Widget _hint(BuildContext context, String text) => Padding(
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

/// Ô chữ nhiều dòng trong nhóm (lý do mở chốt, lý do ghi đè).
Widget _area({
  required Key key,
  required String label,
  required TextEditingController controller,
  required int maxLength,
  String? hint,
  String? error,
  bool required = false,
  bool enabled = true,
  ValueChanged<String>? onChanged,
}) => OmniGroupField(
  label: label,
  required: required,
  error: error,
  child: TextField(
    key: key,
    controller: controller,
    enabled: enabled,
    maxLength: maxLength,
    minLines: 2,
    maxLines: 4,
    onChanged: onChanged,
    decoration: omniBareDecoration(
      InputDecoration(counterText: '', hintText: hint),
    ),
  ),
);

// ===================================================================== ngày nhận

/// Sửa ngày nhận hàng (web `ReceivedAtDialog`, `PUT …/received-at`): không sau
/// hôm nay; ngày cũ hoặc ngày mới trong tháng đã khoá sổ → khoá nút, nêu câu
/// của API.
Future<bool?> showNkReceivedAtSheet(
  BuildContext context, {
  required KhoLot lot,
}) => showOmniSheet<bool>(
  context: context,
  builder: (_) => _ReceivedAtSheet(lot: lot),
);

class _ReceivedAtSheet extends ConsumerStatefulWidget {
  const _ReceivedAtSheet({required this.lot});
  final KhoLot lot;

  @override
  ConsumerState<_ReceivedAtSheet> createState() => _ReceivedAtSheetState();
}

class _ReceivedAtSheetState extends ConsumerState<_ReceivedAtSheet> {
  late final String _old = (widget.lot.receivedAt ?? '').length >= 10
      ? widget.lot.receivedAt!.substring(0, 10)
      : '';
  late String _date = _old.isEmpty ? ref.read(nkTodayProvider) : _old;
  bool _busy = false;
  String? _error;
  String? _banner;

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
      _banner = null;
    });
    try {
      await ref.read(nkActionsProvider).setReceivedAt(widget.lot.id, _date);
      if (mounted) _doneWith(context, 'Đã lưu ngày nhận hàng.');
    } on Object catch (e) {
      if (!mounted) return;
      final (errs, banner) = _split(e, const {'date'});
      setState(() {
        _busy = false;
        _error = errs['date'];
        _banner = banner;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.lot;
    final today = ref.watch(nkTodayProvider);
    final locked = ref.watch(nkLockedThroughProvider);
    final lockedNow =
        locked != null &&
        (nkInLockedMonth(_old, locked) || nkInLockedMonth(_date, locked));
    final future = _date.compareTo(today) > 0;
    final error =
        _error ??
        (future
            ? 'Ngày nhận hàng không được sau hôm nay.'
            : lockedNow
            ? nkLockedText(locked)
            : null);
    final ok = !_busy && !future && !lockedNow && _date != _old;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Sửa ngày nhận hàng',
        subtitle: [
          l.code,
          '${NkFormat.number(l.totals.units)} ${Vocab.unit}',
          if (_old.isNotEmpty) 'về ${NkFormat.dayMonth(_old)}',
        ].join(' · '),
      ),
      footer: FilledButton(
        key: const ValueKey('nk-rcvdate-save'),
        onPressed: ok ? _save : null,
        child: Text(_busy ? 'Đang lưu…' : 'Lưu ngày nhận'),
      ),
      children: [
        ?_errorBanner(_banner),
        OmniGroupSection(
          children: [
            NkDateRow(
              keyName: 'nk-rcvdate-date',
              title: 'Ngày nhận hàng',
              value: _date,
              today: today,
              notAfterToday: true,
              error: error,
              enabled:
                  !_busy && !(locked != null && nkInLockedMonth(_old, locked)),
              onPicked: (v) => setState(() {
                _date = v;
                _error = null;
              }),
            ),
          ],
        ),
        _hint(
          context,
          'Không sửa được khi tháng cũ hoặc tháng mới đã khoá sổ.',
        ),
      ],
    );
  }
}

// ===================================================================== mở chốt

/// Mở chốt giá vốn (`POST …/reopen`): lô về "cần chốt lại giá vốn".
/// [reason] / [note] chọn sẵn (Tờ khai hải quan: `cost` + "Sửa tờ khai hải
/// quan" như web).
Future<bool?> showNkReopenSheet(
  BuildContext context, {
  required KhoLot lot,
  String? note,
  String? reason,
}) => showOmniSheet<bool>(
  context: context,
  guardInput: true,
  builder: (_) => _ReopenSheet(lot: lot, note: note, reason: reason),
);

/// Mở chốt giá vốn (Bản Chính đợt 5, artifact A5-3 `a5-mo-chot`; web
/// `ReopenDialog`): chọn một lý do (bắt buộc); "Lý do khác" phải ghi rõ.
class _ReopenSheet extends ConsumerStatefulWidget {
  const _ReopenSheet({required this.lot, this.note, this.reason});
  final KhoLot lot;
  final String? note;
  final String? reason;

  @override
  ConsumerState<_ReopenSheet> createState() => _ReopenSheetState();
}

class _ReopenSheetState extends ConsumerState<_ReopenSheet> {
  late final _note = TextEditingController(text: widget.note ?? '');
  late String? _reason = widget.reason;
  bool _busy = false;
  String? _error;
  String? _banner;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
      _banner = null;
    });
    try {
      final t = _note.text.trim();
      await ref
          .read(nkActionsProvider)
          .reopen(widget.lot.id, _reason!, t.isEmpty ? null : t);
      if (mounted) {
        _doneWith(context, 'Đã mở chốt ${widget.lot.code}, chờ chốt lại.');
      }
    } on Object catch (e) {
      if (!mounted) return;
      final (errs, banner) = _split(e, const {'note', 'reason'});
      setState(() {
        _busy = false;
        _error = errs['note'] ?? errs['reason'];
        _banner = banner;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.lot;
    final manual = _reason == 'manual';
    final ready =
        !_busy && _reason != null && (!manual || _note.text.trim().isNotEmpty);
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Mở chốt giá vốn',
        subtitle: [
          l.code,
          if (l.closedRate case final r?)
            'đang chốt ${NkFormat.rate(r)} ${NkFormat.perFx(l.fxCurrency)}',
        ].join(' · '),
      ),
      footer: FilledButton(
        key: const ValueKey('nk-reopen-save'),
        onPressed: ready ? _save : null,
        child: Text(_busy ? 'Đang mở chốt…' : 'Mở chốt ${l.code}'),
      ),
      children: [
        ?_errorBanner(_banner),
        OmniGroupSection(
          key: const ValueKey('nk-reopen-reasons'),
          title: 'Lý do',
          children: [
            for (final e in nkReopenReasons.entries)
              OmniGroupRow(
                key: ValueKey('nk-reopen-${e.key}'),
                leading: OmniCheckMark(checked: _reason == e.key),
                title: e.value,
                chevron: false,
                selected: _reason == e.key,
                onTap: _busy ? null : () => setState(() => _reason = e.key),
              ),
          ],
        ),
        if (manual) ...[
          const SizedBox(height: OmniGroupSection.sheetGap),
          OmniGroupSection(
            children: [
              _area(
                key: const ValueKey('nk-reopen-note'),
                label: 'Ghi rõ lý do',
                controller: _note,
                maxLength: 300,
                required: true,
                error: _error,
                enabled: !_busy,
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
        ] else if (_error case final e?)
          _hint(context, e),
      ],
    );
  }
}

extension on String {
  String? get ifEmpty => isEmpty ? null : this;
}
