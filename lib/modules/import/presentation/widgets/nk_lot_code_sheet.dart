import 'package:flutter/material.dart';

import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';

/// Việc phá huỷ mức cao trên lô (huỷ nhập kho, xoá lô): nêu hệ quả, gõ lại mã
/// lô mới bật nút. Trả mã đã gõ (gửi kèm `confirm_code`), `null` khi đóng.
Future<String?> showNkLotCodeSheet(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  required String lotCode,
  required String keyPrefix,
}) => showOmniSheet<String>(
  context: context,
  builder: (_) => _LotCodeSheet(
    title: title,
    message: message,
    confirmLabel: confirmLabel,
    lotCode: lotCode,
    keyPrefix: keyPrefix,
  ),
);

class _LotCodeSheet extends StatefulWidget {
  const _LotCodeSheet({
    required this.title,
    required this.message,
    required this.confirmLabel,
    required this.lotCode,
    required this.keyPrefix,
  });

  final String title;
  final String message;
  final String confirmLabel;
  final String lotCode;
  final String keyPrefix;

  @override
  State<_LotCodeSheet> createState() => _LotCodeSheetState();
}

class _LotCodeSheetState extends State<_LotCodeSheet> {
  String _typed = '';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // So như API (`LotRecords::assertConfirmCode`): bỏ khoảng trắng hai đầu,
    // không phân biệt hoa thường.
    final ok =
        _typed.trim().toLowerCase() == widget.lotCode.trim().toLowerCase();
    return OmniSheetBody(
      header: OmniSheetHeader(title: widget.title),
      footer: FilledButton(
        key: ValueKey('${widget.keyPrefix}-confirm'),
        style: FilledButton.styleFrom(
          backgroundColor: scheme.error,
          foregroundColor: scheme.onError,
        ),
        onPressed: ok ? () => Navigator.of(context).pop(_typed.trim()) : null,
        child: Text(widget.confirmLabel),
      ),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: OmniSpacing.md),
          child: Text(widget.message, style: OmniType.body),
        ),
        OmniGroupField(
          label: 'Gõ lại mã lô “${widget.lotCode}” để xác nhận',
          child: TextField(
            key: ValueKey('${widget.keyPrefix}-code'),
            autofocus: true,
            autocorrect: false,
            textCapitalization: TextCapitalization.characters,
            onChanged: (v) => setState(() => _typed = v),
          ),
        ),
      ],
    );
  }
}
