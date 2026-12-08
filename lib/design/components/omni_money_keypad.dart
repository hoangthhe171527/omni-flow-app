import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../tokens/tokens.dart';
import 'omni_feedback.dart';
import 'omni_group.dart';
import 'omni_inputs.dart';

/// Bàn phím số cho một khoản tiền (giá chốt, cọc, giá ¥, số ₫, cước, phí
/// dịch vụ). Trả số nguyên đã nhập, null khi đóng không lưu. Số luôn hiện đủ
/// chữ số. Dùng chung nhiều module (Kho, Nhập khẩu, Công việc) nên ở đây.
///
/// [decimals] > 0 (ngoại tệ có đơn vị nhỏ, vd USD 2 — đa ngành Đợt 4): số gõ
/// và số trả là ĐƠN VỊ NHỎ (gõ `1234` hiện `12,34`), như máy tính tiền.
/// Mặc định 0: y như trước.
///
/// Tuỳ chọn (đổi ngoại tệ của lô, artifact da-nganh-ui B): [caption] dòng nhỏ
/// dưới số; [notice] một dòng nhắc (banner vàng) trên nút; [confirmLabel]
/// chữ nút thay "Xong"; [requirePositive] khoá nút khi số còn 0.
Future<int?> showOmniMoneyKeypad({
  required BuildContext context,
  required String title,
  String? subtitle,
  num? initial,
  String unit = 'đ',
  int decimals = 0,
  String? caption,
  String? notice,
  String confirmLabel = 'Xong',
  bool requirePositive = false,
}) {
  return showOmniSheet<int>(
    context: context,
    builder: (_) => _MoneyKeypad(
      title: title,
      subtitle: subtitle,
      initial: initial == null || initial <= 0 ? '' : '${initial.round()}',
      unit: unit,
      decimals: decimals,
      caption: caption,
      notice: notice,
      confirmLabel: confirmLabel,
      requirePositive: requirePositive,
    ),
  );
}

class _MoneyKeypad extends StatefulWidget {
  const _MoneyKeypad({
    required this.title,
    required this.subtitle,
    required this.initial,
    required this.unit,
    this.decimals = 0,
    this.caption,
    this.notice,
    this.confirmLabel = 'Xong',
    this.requirePositive = false,
  });

  final String title;
  final String? subtitle;
  final String initial;
  final String unit;
  final int decimals;
  final String? caption;
  final String? notice;
  final String confirmLabel;
  final bool requirePositive;

  @override
  State<_MoneyKeypad> createState() => _MoneyKeypadState();
}

/// Số đủ chữ số, dấu chấm hàng nghìn (`1.850.000`) — không rút gọn.
final _group = NumberFormat('#,##0', 'vi_VN');

/// [n] đơn vị nhỏ có [decimals] chữ số lẻ → `1.234,56` (0 → `1.234` như cũ).
String _amount(int n, int decimals) {
  if (decimals <= 0) return _group.format(n);
  var p = 1;
  for (var i = 0; i < decimals; i++) {
    p *= 10;
  }
  final frac = (n % p).toString().padLeft(decimals, '0');
  return '${_group.format(n ~/ p)},$frac';
}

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
        onPressed: widget.requirePositive && n <= 0
            ? null
            : () => Navigator.of(context).pop(n),
        child: Text(widget.confirmLabel),
      ),
      children: [
        Semantics(
          liveRegion: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.unit.isEmpty
                      ? _amount(n, widget.decimals)
                      : '${_amount(n, widget.decimals)} ${widget.unit}',
                  key: const ValueKey('inv-keypad-amount'),
                  textAlign: TextAlign.center,
                  style: OmniType.moneyHero.copyWith(
                    color: scheme.onSurface,
                    fontFeatures: OmniType.tabular,
                  ),
                ),
                if (widget.caption case final c?)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      c,
                      textAlign: TextAlign.center,
                      style: OmniType.bodySm.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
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
        if (widget.notice case final note?)
          OmniBanner(
            key: const ValueKey('inv-keypad-notice'),
            tone: OmniBannerTone.warning,
            message: note,
          ),
      ],
    );
  }
}
