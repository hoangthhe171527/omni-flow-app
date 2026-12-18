import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../design/components/components.dart';
import '../../application/kho_inbound_providers.dart';
import 'inventory_ui.dart';
import 'kho_catalog_ui.dart';
import 'kho_ui.dart';

/// Một dòng cần giá của phiếu chờ giá: cây (`qty` 1, [serial]) hoặc hàng
/// theo số lượng (đơn giá một chiếc).
typedef KhoPriceLine = ({String name, String serial, int qty});

/// Sheet "Giá nhập" (Bản Chính 5B-3, artifact A4-3 `a4-gia-nhap`): một ô đơn
/// giá mỗi dòng của phiếu NK / PM đang chờ giá; "Lưu · tổng" sáng khi mọi ô
/// từ 1đ. `PUT /kho/docs/{id}/prices` (`kho.cost`, `idempotency`) — phiếu
/// ghi sổ, cây bán được. Lỗi của máy chủ hiện trong sheet, sheet ở lại. Trả
/// true khi đã lưu.
Future<bool?> showKhoDocPricesSheet(
  BuildContext context, {
  required String id,
  required String code,
  required List<KhoPriceLine> lines,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final ok = await showOmniSheet<bool>(
    context: context,
    builder: (_) => _DocPricesSheet(id: id, code: code, lines: lines),
  );
  if (ok == true) {
    showOmniToast(null, 'Đã lưu giá nhập $code.', messenger: messenger);
  }
  return ok;
}

class _DocPricesSheet extends ConsumerStatefulWidget {
  const _DocPricesSheet({
    required this.id,
    required this.code,
    required this.lines,
  });

  final String id;
  final String code;
  final List<KhoPriceLine> lines;

  @override
  ConsumerState<_DocPricesSheet> createState() => _DocPricesSheetState();
}

class _DocPricesSheetState extends ConsumerState<_DocPricesSheet> {
  late final _prices = [for (final _ in widget.lines) TextEditingController()];
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in _prices) {
      c.dispose();
    }
    super.dispose();
  }

  List<int> get _values => [for (final c in _prices) khoParseInt(c.text) ?? 0];

  Future<void> _save() async {
    final values = _values;
    setState(() => _busy = true);
    try {
      await ref
          .read(khoInboundActionsProvider)
          .fillDocPrices(widget.id, values);
      if (mounted) Navigator.of(context).pop(true);
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = khoFieldErrors(e).values.firstOrNull ?? e.message;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = InvUi.error(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final values = _values;
    final ready = values.every((v) => v >= 1);
    var total = 0;
    for (final (i, l) in widget.lines.indexed) {
      total += values[i] * l.qty;
    }
    return OmniSheetBody(
      header: OmniSheetHeader(title: 'Giá nhập', subtitle: widget.code),
      footer: FilledButton(
        key: const ValueKey('kho-prices-save'),
        onPressed: ready && !_busy ? _save : null,
        child: Text(
          _busy ? 'Đang lưu…' : 'Lưu · ${KhoUi.vnd(total)}',
          maxLines: 1,
        ),
      ),
      children: [
        if (_error case final e?)
          OmniBanner(
            key: const ValueKey('kho-prices-error'),
            tone: OmniBannerTone.danger,
            title: 'Chưa lưu được',
            message: e,
          ),
        OmniGroupSection(
          key: const ValueKey('kho-prices-lines'),
          dividerIndent: 14,
          children: [
            for (final (i, l) in widget.lines.indexed)
              KhoTextField(
                label: l.serial.isEmpty ? l.name : '${l.name} · ${l.serial}',
                controller: _prices[i],
                fieldKey: ValueKey('kho-prices-$i'),
                money: true,
                required: true,
                placeholder: '0',
                suffix: l.qty > 1 ? 'đ / chiếc' : 'đ',
                hint: l.qty > 1 ? KhoUi.pieces(l.qty) : null,
                enabled: !_busy,
                // Chỉ khi người dùng gõ: ô tiền tự định dạng lại chữ không
                // được xoá lỗi máy chủ vừa trả.
                onChanged: (_) => setState(() => _error = null),
              ),
          ],
        ),
      ],
    );
  }
}
