import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../tokens/tokens.dart';
import 'omni_group.dart';
import 'omni_inputs.dart';

/// Bàn phím số cho một khoản tiền (giá chốt, cọc, giá ¥, số ₫, cước, phí
/// dịch vụ). Trả số nguyên đã nhập, null khi đóng không lưu. Số luôn hiện đủ
/// chữ số. Dùng chung nhiều module (Kho, Nhập khẩu, Công việc) nên ở đây.
Future<int?> showOmniMoneyKeypad({
  required BuildContext context,
  required String title,
  String? subtitle,
  num? initial,
  String unit = 'đ',
}) {
  return showOmniSheet<int>(
    context: context,
    builder: (_) => _MoneyKeypad(
      title: title,
      subtitle: subtitle,
      initial: initial == null || initial <= 0 ? '' : '${initial.round()}',
      unit: unit,
    ),
  );
}

class _MoneyKeypad extends StatefulWidget {
  const _MoneyKeypad({
    required this.title,
    required this.subtitle,
    required this.initial,
    required this.unit,
  });

  final String title;
  final String? subtitle;
  final String initial;
  final String unit;

  @override
  State<_MoneyKeypad> createState() => _MoneyKeypadState();
}

/// Số đủ chữ số, dấu chấm hàng nghìn (`1.850.000`) — không rút gọn.
final _group = NumberFormat('#,##0', 'vi_VN');

class _MoneyKeypadState extends State<_MoneyKeypad> {
  late String _v = widget.initial;

  void _key(String k) {
    HapticFeedback.selectionClick();
    setState(() {
      if (k == 'del') {
        _v = _v.isEmpty ? '' : _v.substring(0, _v.length - 1);
      } else if ((_v + k).length <= 12) {
        _v = (_v + k).replaceFirst(RegExp(r'^0+'), '');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final n = int.tryParse(_v) ?? 0;
    const keys = [
      '1',
      '2',
      '3',
      '4',
      '5',
      '6',
      '7',
      '8',
      '9',
      '000',
      '0',
      'del',
    ];
    return OmniSheetBody(
      header: OmniSheetHeader(title: widget.title, subtitle: widget.subtitle),
      footer: FilledButton(
        key: const ValueKey('inv-keypad-done'),
        onPressed: () => Navigator.of(context).pop(n),
        child: const Text('Xong'),
      ),
      children: [
        Semantics(
          liveRegion: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              '${_group.format(n)} ${widget.unit}',
              key: const ValueKey('inv-keypad-amount'),
              textAlign: TextAlign.center,
              style: OmniType.moneyHero.copyWith(
                color: scheme.onSurface,
                fontFeatures: OmniType.tabular,
              ),
            ),
          ),
        ),
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 2.2,
          children: [
            for (final k in keys)
              // Phím: nền xám đặc bo 10, không kính (spec §3.1, §3.5).
              Material(
                color: scheme.onSurface.withValues(
                  alpha: Theme.of(context).brightness == Brightness.dark
                      ? .12
                      : .06,
                ),
                borderRadius: BorderRadius.circular(10),
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    key: ValueKey('inv-key-$k'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => _key(k),
                    child: Center(
                      child: k == 'del'
                          ? Icon(
                              LucideIcons.delete,
                              size: 20,
                              semanticLabel: 'Xoá',
                              color: scheme.onSurface,
                            )
                          : Text(
                              k,
                              style: OmniType.title.copyWith(
                                color: scheme.onSurface,
                              ),
                            ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
