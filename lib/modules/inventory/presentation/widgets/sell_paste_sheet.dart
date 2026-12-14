import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/domain/industry_vocabulary.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../application/kho_providers.dart';
import '../../domain/kho_models.dart' show KhoUnit;
import '../../domain/sell_money.dart';
import 'inventory_ui.dart';
import 'kho_ui.dart';

/// Sheet "Thêm nhiều cây bằng serial" của tấm Bán (Tạo đơn 9, artifact app ›
/// serial): dán serial (phẩy, xuống dòng…), kiểm với Kho, thêm cây còn bán;
/// serial bỏ qua kèm lý do. [inCart] = id cây đã có trong tấm. Trả cây thêm
/// được, hoặc null khi đóng.
Future<List<KhoUnit>?> showSellPasteSheet(
  BuildContext context, {
  required Set<String> inCart,
}) => showOmniSheet<List<KhoUnit>>(
  context: context,
  guardInput: true,
  builder: (_) => _SellPasteSheet(inCart: inCart),
);

class _SellPasteSheet extends ConsumerStatefulWidget {
  const _SellPasteSheet({required this.inCart});

  final Set<String> inCart;

  @override
  ConsumerState<_SellPasteSheet> createState() => _SellPasteSheetState();
}

class _SellPasteSheetState extends ConsumerState<_SellPasteSheet> {
  final _text = TextEditingController();
  PastedSerials? _result;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  List<String> get _serials => SellMoney.parseSerials(_text.text);

  Future<void> _check() async {
    final serials = _serials;
    if (serials.isEmpty) {
      setState(() => _error = 'Dán ít nhất một serial.');
      return;
    }
    if (serials.length > SellMoney.maxSerials) {
      setState(
        () => _error =
            'Tối đa ${SellMoney.maxSerials} serial một lượt (đang có ${serials.length}).',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final found = await ref
          .read(khoStockActionsProvider)
          .unitsBySerials(serials);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _result = SellMoney.sortPasted(serials, found, widget.inCart);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = InvUi.error(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    final add = r?.add ?? const <KhoUnit>[];
    final skip = r?.skip ?? const <PasteSkip>[];
    final count = _serials.length;
    final Widget footer = r == null
        ? FilledButton(
            key: const ValueKey('sell-paste-check'),
            onPressed: _busy || count == 0 ? null : _check,
            child: Text(count == 0 ? 'Kiểm tra' : 'Kiểm tra $count serial'),
          )
        : FilledButton(
            key: const ValueKey('sell-paste-add'),
            onPressed: add.isEmpty
                ? null
                : () => Navigator.of(context).pop(add),
            child: Text('Thêm ${add.length} ${Vocab.unit}'),
          );
    return OmniSheetBody(
      header: OmniSheetHeader(title: 'Thêm nhiều ${Vocab.unit}'),
      footer: footer,
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupField(
              key: const ValueKey('sell-paste-field'),
              label: 'Serial',
              hint: 'Mỗi dòng một serial, hoặc cách bằng dấu phẩy',
              error: _error,
              child: TextField(
                key: const ValueKey('sell-paste-input'),
                controller: _text,
                autofocus: true,
                minLines: 3,
                maxLines: 6,
                enabled: !_busy,
                keyboardType: TextInputType.multiline,
                onChanged: (_) => setState(() {
                  // Sửa chữ sau khi kiểm: kiểm lại.
                  _result = null;
                  _error = null;
                }),
                style: OmniType.body.copyWith(fontFeatures: OmniType.tabular),
                decoration: omniBareDecoration(
                  const InputDecoration(hintText: 'KS2F-7231\nU3-4410282'),
                ),
              ),
            ),
          ],
        ),
        if (_busy) const InvSkeleton(count: 2),
        if (r != null && add.isNotEmpty)
          OmniGroupSection(
            key: const ValueKey('sell-paste-found'),
            title: 'Thêm được · ${add.length}',
            dividerIndent: 14,
            children: [
              for (final u in add)
                OmniGroupRow(
                  key: ValueKey('sell-paste-unit-${u.id}'),
                  title: [
                    u.brand,
                    u.model,
                  ].where((s) => s.isNotEmpty).join(' '),
                  subtitle: u.serial,
                  value: u.rt == null ? null : KhoUi.vnd(u.rt),
                  chevron: false,
                ),
            ],
          ),
        if (skip.isNotEmpty)
          Text(
            'Bỏ qua ${skip.length}: ${[for (final s in skip) '${s.serial} ${s.why.label}'].join('; ')}.',
            key: const ValueKey('sell-paste-skipped'),
            style: invMuted(context),
          ),
      ],
    );
  }
}
