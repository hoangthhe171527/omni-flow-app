import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/domain/industry_vocabulary.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../inventory/inventory.dart';
import '../../application/quotes_providers.dart';
import '../../domain/quote.dart';
import 'quote_ui.dart';

/// Việc chọn ở tấm sửa món.
sealed class QuoteLineEdit {
  const QuoteLineEdit();
}

class QuoteLineChanged extends QuoteLineEdit {
  const QuoteLineChanged(this.line);
  final QuoteLine line;
}

class QuoteLineSwap extends QuoteLineEdit {
  const QuoteLineSwap();
}

class QuoteLineRemove extends QuoteLineEdit {
  const QuoteLineRemove();
}

/// Sửa một món của báo giá: đơn giá, số lượng, chọn cây khác, bỏ món.
Future<QuoteLineEdit?> openQuoteLineSheet(
  BuildContext context,
  QuoteLine line, {
  required bool canRemove,
}) => showOmniSheet<QuoteLineEdit>(
  context: context,
  builder: (_) => _QuoteLineSheet(line: line, canRemove: canRemove),
);

class _QuoteLineSheet extends StatefulWidget {
  const _QuoteLineSheet({required this.line, required this.canRemove});

  final QuoteLine line;
  final bool canRemove;

  @override
  State<_QuoteLineSheet> createState() => _QuoteLineSheetState();
}

class _QuoteLineSheetState extends State<_QuoteLineSheet> {
  late int _price = widget.line.unitPrice;
  late int _qty = widget.line.qty;

  Future<void> _editPrice() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Đơn giá',
      subtitle: widget.line.name,
      initial: _price,
    );
    if (v != null && mounted) setState(() => _price = v);
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.line;
    final changed = _price != l.unitPrice || _qty != l.qty;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: l.name,
        closeButton: const OmniSheetCloseButton(
          key: ValueKey('quote-line-close'),
        ),
      ),
      footer: FilledButton(
        key: const ValueKey('quote-line-save'),
        onPressed: changed
            ? () => Navigator.of(
                context,
              ).pop(QuoteLineChanged(l.copyWith(qty: _qty, unitPrice: _price)))
            : null,
        child: const Text('Lưu'),
      ),
      children: [
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('quote-line-price'),
              title: 'Đơn giá',
              value: QuoteUi.vnd(_price),
              onTap: _editPrice,
            ),
            if (!l.single)
              OmniGroupRow(
                title: 'Số lượng',
                trailing: InvStepper(
                  value: _qty,
                  min: 1,
                  max: 100000,
                  onChanged: (v) => setState(() => _qty = v),
                ),
              ),
          ],
        ),
        OmniGroupSection(
          children: [
            if (l.kind == 'unit')
              OmniGroupRow(
                key: const ValueKey('quote-line-swap'),
                icon: LucideIcons.arrowLeftRight,
                title: 'Chọn ${Vocab.unit} khác',
                onTap: () => Navigator.of(context).pop(const QuoteLineSwap()),
              ),
            if (widget.canRemove)
              OmniGroupRow(
                key: const ValueKey('quote-line-remove'),
                icon: LucideIcons.trash2,
                title: 'Bỏ món này',
                destructive: true,
                onTap: () => Navigator.of(context).pop(const QuoteLineRemove()),
              ),
          ],
        ),
      ],
    );
  }
}

/// "Khách từ chối": ghi lý do rồi chuyển báo giá sang Từ chối.
Future<bool> openRejectQuoteSheet(BuildContext context, Quote quote) async =>
    await showOmniSheet<bool>(
      context: context,
      guardInput: true,
      builder: (_) => _RejectQuoteSheet(quote: quote),
    ) ??
    false;

class _RejectQuoteSheet extends ConsumerStatefulWidget {
  const _RejectQuoteSheet({required this.quote});

  final Quote quote;

  @override
  ConsumerState<_RejectQuoteSheet> createState() => _RejectQuoteSheetState();
}

class _RejectQuoteSheetState extends ConsumerState<_RejectQuoteSheet> {
  static const _quick = ['Giá cao', 'Mua nơi khác', 'Chưa cần nữa'];

  final _reason = TextEditingController();
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final reason = _reason.text.trim();
    if (reason.isEmpty) {
      setState(() => _error = 'Nhập lý do khách từ chối.');
      return;
    }
    setState(() => _saving = true);
    try {
      await rejectQuote(ref, widget.quote.id, reason);
      if (!mounted) return;
      bumpQuotes(ref);
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = InvUi.error(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) => OmniSheetGuard(
    draftKind: 'quotes.reject',
    keepDraft: false,
    length: OmniSheetLength.short,
    listenable: _reason,
    isDirty: () => _reason.text.trim().isNotEmpty,
    child: OmniSheetBody(
      header: const OmniSheetHeader(
        title: 'Khách từ chối',
        closeButton: OmniSheetCloseButton(key: ValueKey('quote-reject-close')),
      ),
      footer: FilledButton(
        key: const ValueKey('quote-reject-save'),
        onPressed: _saving ? null : _save,
        child: Text(_saving ? 'Đang lưu…' : 'Ghi khách từ chối'),
      ),
      children: [
        OmniGroupSection(
          children: [
            OmniGroupField(
              label: 'Lý do',
              required: true,
              error: _error,
              child: TextField(
                key: const ValueKey('quote-reject-reason'),
                controller: _reason,
                maxLength: 500,
                minLines: 2,
                maxLines: 5,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                style: OmniType.body,
                decoration: omniBareDecoration(
                  const InputDecoration(counterText: ''),
                ),
              ),
            ),
          ],
        ),
        Wrap(
          spacing: OmniSpacing.sm,
          runSpacing: OmniSpacing.sm,
          children: [
            for (final q in _quick)
              OmniChoicePill(
                label: q,
                selected: false,
                onTap: () => setState(() {
                  _reason.text = q;
                  _error = null;
                }),
              ),
          ],
        ),
      ],
    ),
  );
}
