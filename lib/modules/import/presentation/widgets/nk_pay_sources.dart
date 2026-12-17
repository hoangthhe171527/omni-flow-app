import 'package:flutter/material.dart';

import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../inventory/inventory.dart';
import '../../domain/nk_format.dart';
import '../../domain/nk_forwarders.dart' show nkPaySumLine;
import '../../domain/nk_pay_sources.dart';
import 'nk_fields.dart';

/// Các dòng "Trả từ tài khoản" của một khoản đã trả (Bản Chính đợt 5,
/// artifact A5-6 `tra-khoan-chi`): một dòng = ô tài khoản như cũ (số tiền là
/// cả khoản) + "Trả từ nhiều tài khoản"; nhiều dòng = mỗi dòng tài khoản +
/// số tiền, bỏ dòng, thêm tài khoản (≤ 10), câu đủ / thiếu / thừa. Trả về
/// các dòng để đặt trong một [OmniGroupSection] của form.
List<Widget> nkPaySourceRows(
  BuildContext context, {
  required String keyPrefix,
  required String title,
  required List<NkPaySrc> rows,
  required int total,
  required List<MoneyAccount> accounts,
  required ValueChanged<List<NkPaySrc>> onChanged,
  String? singleKey,
  String? error,
  bool enabled = true,
}) {
  MoneyAccount? account(String? id) => id == null
      ? null
      : accounts.where((a) => a.id == id).firstOrNull ??
            MoneyAccount(id: id, name: 'Tài khoản đã chọn');
  void set(int i, NkPaySrc r) => onChanged([...rows]..[i] = r);
  final many = rows.length > 1;
  final sum = nkPaySourcesSum(rows);
  if (!many) {
    final r = rows.isEmpty ? const NkPaySrc() : rows.first;
    return [
      NkAccountRow(
        keyName: singleKey ?? '$keyPrefix-acc-0',
        title: title,
        account: account(r.accountId),
        enabled: enabled,
        error: error,
        onPicked: (a) => onChanged([r.copyWith(accountId: () => a?.id)]),
      ),
      if (enabled && total > 0)
        OmniGroupRow.add(
          key: ValueKey('$keyPrefix-multi'),
          title: 'Trả từ nhiều tài khoản',
          onTap: () => onChanged([r.copyWith(amount: total), const NkPaySrc()]),
        ),
    ];
  }
  return [
    for (var i = 0; i < rows.length; i++) ...[
      NkAccountRow(
        keyName: '$keyPrefix-acc-$i',
        title: '$title ${i + 1}',
        account: account(rows[i].accountId),
        enabled: enabled,
        onPicked: (a) => set(i, rows[i].copyWith(accountId: () => a?.id)),
      ),
      OmniGroupRow(
        key: ValueKey('$keyPrefix-amt-$i'),
        title: 'Số tiền',
        value: rows[i].amount > 0 ? NkFormat.vnd(rows[i].amount) : null,
        trailing: rows[i].amount > 0 || !enabled ? null : const NkAddText(),
        onTap: !enabled
            ? null
            : () async {
                final v = await showMoneyKeypad(
                  context: context,
                  title: 'Số tiền',
                  subtitle: 'Cả khoản ${NkFormat.vnd(total)}',
                  initial: rows[i].amount,
                );
                if (v != null) set(i, rows[i].copyWith(amount: v));
              },
      ),
      OmniGroupRow(
        key: ValueKey('$keyPrefix-del-$i'),
        title: 'Bỏ dòng ${i + 1}',
        destructive: true,
        chevron: false,
        onTap: !enabled
            ? null
            : () {
                final next = [...rows]..removeAt(i);
                // Còn một dòng: dòng đó là cả khoản.
                onChanged(
                  next.length == 1
                      ? [next.single.copyWith(amount: total)]
                      : next,
                );
              },
      ),
    ],
    if (enabled && rows.length < nkPaySourcesMax)
      OmniGroupRow.add(
        key: ValueKey('$keyPrefix-add'),
        title: 'Thêm tài khoản',
        onTap: () => onChanged([
          ...rows,
          NkPaySrc(amount: total - sum > 0 ? total - sum : 0),
        ]),
      ),
    Padding(
      key: ValueKey('$keyPrefix-sum'),
      padding: const EdgeInsets.fromLTRB(
        OmniSpacing.lg,
        OmniSpacing.sm,
        OmniSpacing.lg,
        OmniSpacing.sm,
      ),
      child: Text(
        error ?? nkPaySumLine(total, sum),
        style: OmniType.caption.copyWith(
          color: error != null || sum != total
              ? OmniColors.dangerTextOf(context)
              : Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    ),
  ];
}
