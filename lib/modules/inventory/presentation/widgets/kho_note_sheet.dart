import 'package:flutter/material.dart';

import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import 'inventory_ui.dart';

/// Sheet một ô ghi chú + một nút (artifact `artifact-app-3ab`, duyệt
/// 03/12/2026): "Từ chối đề xuất" (lý do không bắt buộc) và "Khách báo lỗi"
/// (phản hồi bắt buộc). Ghi ngay trong sheet: lỗi của máy chủ hiện dưới ô,
/// sheet ở lại; đang ghi thì nút khoá (bấm hai lần chỉ một lượt). Trả `true`
/// khi đã ghi, `null` khi đóng.
Future<bool?> showKhoNoteSheet(
  BuildContext context, {
  required String title,
  String? subtitle,
  List<Widget> info = const [],
  String? message,
  required String hint,
  required String confirmLabel,
  required Future<void> Function(String note) onSubmit,
  bool required = false,
  int minLength = 1,
  bool destructive = false,
  Key? fieldKey,
  Key? confirmKey,
}) => showOmniSheet<bool>(
  context: context,
  builder: (_) => _KhoNoteSheet(
    title: title,
    subtitle: subtitle,
    info: info,
    message: message,
    hint: hint,
    confirmLabel: confirmLabel,
    onSubmit: onSubmit,
    required: required,
    minLength: minLength,
    destructive: destructive,
    fieldKey: fieldKey,
    confirmKey: confirmKey,
  ),
);

class _KhoNoteSheet extends StatefulWidget {
  const _KhoNoteSheet({
    required this.title,
    required this.hint,
    required this.confirmLabel,
    required this.onSubmit,
    required this.required,
    required this.destructive,
    this.minLength = 1,
    this.subtitle,
    this.info = const [],
    this.message,
    this.fieldKey,
    this.confirmKey,
  });

  final String title;
  final String? subtitle;
  final List<Widget> info;
  final String? message;
  final String hint;
  final String confirmLabel;
  final Future<void> Function(String note) onSubmit;
  final bool required;

  /// Số ký tự tối thiểu khi [required] (từ chối điều chỉnh: 3, như API).
  final int minLength;
  final bool destructive;
  final Key? fieldKey;
  final Key? confirmKey;

  @override
  State<_KhoNoteSheet> createState() => _KhoNoteSheetState();
}

class _KhoNoteSheetState extends State<_KhoNoteSheet> {
  final _note = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  bool get _ready =>
      !_busy &&
      (!widget.required || _note.text.trim().length >= widget.minLength);

  Future<void> _submit() async {
    if (!_ready) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSubmit(_note.text.trim());
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = InvUi.error(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return OmniSheetBody(
      header: OmniSheetHeader(title: widget.title, subtitle: widget.subtitle),
      footer: FilledButton(
        key: widget.confirmKey,
        style: widget.destructive
            ? FilledButton.styleFrom(
                backgroundColor: OmniColors.dangerSurface,
                foregroundColor: OmniColors.primaryForeground,
              )
            : null,
        onPressed: _ready ? _submit : null,
        child: Text(widget.confirmLabel),
      ),
      children: [
        if (widget.info.isNotEmpty)
          OmniGroupSection(dividerIndent: 14, children: widget.info),
        if (widget.message case final m?)
          Text(
            m,
            style: OmniType.bodySm.copyWith(color: scheme.onSurfaceVariant),
          ),
        TextField(
          key: widget.fieldKey,
          controller: _note,
          minLines: 3,
          maxLines: 6,
          maxLength: 500,
          enabled: !_busy,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            hintText: widget.hint,
            counterText: '',
            errorText: _error,
            errorMaxLines: 3,
          ),
          onChanged: (_) => setState(() => _error = null),
        ),
      ],
    );
  }
}
