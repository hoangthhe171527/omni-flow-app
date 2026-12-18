import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/components/components.dart';
import '../../application/kho_providers.dart';
import '../../domain/kho_void.dart';
import 'inventory_ui.dart';
import 'kho_note_sheet.dart';

/// Sheet lý do huỷ / xin huỷ một phiếu kho ([close]: có `kho.close`, huỷ
/// ngay). Lỗi của máy chủ hiện dưới ô, sheet ở lại. Trả câu toast khi đã ghi,
/// null khi đóng.
Future<String?> showKhoVoidSheet(
  BuildContext context, {
  required KhoVoidActions actions,
  required bool close,
  required String id,
  required String code,
  String? message,
}) async {
  var requested = false;
  final ok = await showKhoNoteSheet(
    context,
    title: close ? 'Huỷ phiếu $code?' : 'Xin huỷ $code',
    message: message,
    hint: 'Lý do, ít nhất 3 ký tự',
    confirmLabel: close ? 'Huỷ phiếu' : 'Gửi yêu cầu huỷ',
    required: true,
    minLength: 3,
    destructive: true,
    fieldKey: const ValueKey('kho-void-reason'),
    confirmKey: const ValueKey('kho-void-save'),
    onSubmit: (r) async => requested = await actions.voidDoc(id, r),
  );
  if (ok != true) return null;
  return requested ? 'Đã gửi yêu cầu huỷ $code.' : 'Đã huỷ $code.';
}

/// Khối Huỷ phiếu chung (Bản Chính 5B-2, artifact A4-3 `a4-huy`): NK, NL, PM,
/// CK, DC, TH qua `/kho/docs/{id}/void-request`.
///
/// - Có `kho.close`: "Huỷ phiếu" (ghi lý do ≥ 3 ký tự, huỷ ngay); phiếu đang
///   chờ duyệt huỷ → "Duyệt huỷ" + "Không cho huỷ".
/// - Có `kho.write` / `kho.adjust` mà không `kho.close`: "Xin huỷ phiếu";
///   đang chờ → dòng "Chờ duyệt huỷ" (không bấm).
///
/// [inSheet]: khối nằm trong sheet chi tiết → đóng sheet trước khi mở sheet
/// lý do (một sheet mỗi lúc). [onDone] chạy sau khi ghi xong (mặc định: báo
/// toast).
class KhoVoidSection extends ConsumerStatefulWidget {
  const KhoVoidSection({
    super.key,
    required this.id,
    required this.code,
    this.request,
    this.cancelled = false,
    this.message,
    this.inSheet = false,
    this.onDone,
  });

  final String id;
  final String code;

  /// Yêu cầu huỷ đang chờ (đọc bằng [khoVoidPending]).
  final KhoVoidRequest? request;
  final bool cancelled;

  /// Câu hệ quả trong sheet lý do ("2 món trở về như trước khi ghi phiếu.").
  final String? message;
  final bool inSheet;
  final void Function(String toast)? onDone;

  @override
  ConsumerState<KhoVoidSection> createState() => _KhoVoidSectionState();
}

class _KhoVoidSectionState extends ConsumerState<KhoVoidSection> {
  bool _busy = false;

  /// Đóng sheet đang mở (nếu có) rồi trả ngữ cảnh còn sống + nơi báo toast.
  (BuildContext, ScaffoldMessengerState?) _leave() {
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (widget.inSheet) nav.pop();
    return (widget.inSheet ? nav.context : context, messenger);
  }

  void _done(String text, ScaffoldMessengerState? messenger) {
    if (widget.onDone case final f?) {
      f(text);
    } else {
      showOmniToast(null, text, messenger: messenger);
    }
  }

  Future<void> _void(bool close) async {
    // Lấy trước khi đóng sheet: sau `pop` khối này đã bị gỡ.
    final actions = ref.read(khoVoidActionsProvider);
    final (ctx, messenger) = _leave();
    final text = await showKhoVoidSheet(
      ctx,
      actions: actions,
      close: close,
      id: widget.id,
      code: widget.code,
      message: widget.message,
    );
    if (text != null) _done(text, messenger);
  }

  Future<void> _approve() async {
    final reason = widget.request?.reason ?? '';
    final ok = await showOmniConfirm(
      context: context,
      title: 'Huỷ phiếu ${widget.code}?',
      message: [
        if (reason.isNotEmpty) 'Lý do xin huỷ: $reason.',
        ?widget.message,
      ].join(' '),
      confirmLabel: 'Huỷ phiếu',
      cancelLabel: 'Để sau',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(khoVoidActionsProvider).approve(widget.id);
      if (!mounted) return;
      final (_, messenger) = _leave();
      _done('Đã huỷ ${widget.code}.', messenger);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showOmniToast(context, InvUi.error(e));
    }
  }

  Future<void> _reject() async {
    final actions = ref.read(khoVoidActionsProvider);
    final (ctx, messenger) = _leave();
    final ok = await showKhoNoteSheet(
      ctx,
      title: 'Không cho huỷ ${widget.code}?',
      message: 'Phiếu giữ nguyên.',
      hint: 'Lời nhắn (không bắt buộc)',
      confirmLabel: 'Không cho huỷ',
      fieldKey: const ValueKey('kho-void-reject-note'),
      confirmKey: const ValueKey('kho-void-reject-save'),
      onSubmit: (n) => actions.reject(widget.id, note: n),
    );
    if (ok != true) return;
    _done('${widget.code} giữ nguyên.', messenger);
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoPermsProvider);
    final req = widget.request;
    if (widget.cancelled) return const SizedBox.shrink();
    final rows = <Widget>[
      if (req != null && perms.close) ...[
        OmniGroupRow(
          key: const ValueKey('kho-void-approve'),
          icon: LucideIcons.ban,
          title: 'Duyệt huỷ',
          subtitle: req.reason.isEmpty ? null : 'Lý do xin huỷ: ${req.reason}',
          destructive: true,
          onTap: _busy ? null : _approve,
        ),
        OmniGroupRow(
          key: const ValueKey('kho-void-reject'),
          icon: LucideIcons.undo2,
          title: 'Không cho huỷ',
          onTap: _busy ? null : _reject,
        ),
      ] else if (req != null)
        OmniGroupRow(
          key: const ValueKey('kho-void-pending'),
          icon: LucideIcons.hourglass,
          title: 'Chờ duyệt huỷ',
          subtitle: req.reason.isEmpty ? null : req.reason,
          chevron: false,
        )
      else if (perms.close || perms.write || perms.adjust)
        OmniGroupRow(
          key: const ValueKey('kho-void'),
          icon: LucideIcons.ban,
          title: perms.close ? 'Huỷ phiếu' : 'Xin huỷ phiếu',
          destructive: true,
          onTap: _busy ? null : () => _void(perms.close),
        ),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return OmniGroupSection(children: rows);
  }
}
