import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../inventory/application/kho_moi_providers.dart';
import '../../../inventory/domain/inventory_models.dart';
import '../../domain/nk_format.dart';

/// Dòng dùng chung của các khay Nhập khẩu (cược, khoản thanh toán).

/// "Thêm" màu hành động cho ô trống sửa được.
class NkAddText extends StatelessWidget {
  const NkAddText({super.key});

  @override
  Widget build(BuildContext context) => Text(
    'Thêm',
    style: OmniType.body.copyWith(
      color: Theme.of(context).colorScheme.primary,
      fontWeight: FontWeight.w600,
    ),
  );
}

class NkDateRow extends StatelessWidget {
  const NkDateRow({
    super.key,
    required this.keyName,
    required this.title,
    required this.value,
    required this.today,
    required this.onPicked,
    this.notAfterToday = false,
  });

  final String keyName;
  final String title;
  final String value;
  final String today;
  final ValueChanged<String> onPicked;

  /// Ngày trả của khoản Đã trả không được sau hôm nay (API `cost_paid_future`).
  final bool notAfterToday;

  @override
  Widget build(BuildContext context) => OmniGroupRow(
    key: ValueKey(keyName),
    title: title,
    value: value == today
        ? 'Hôm nay, ${NkFormat.dayMonth(value)}'
        : NkFormat.date(value),
    onTap: () async {
      final now = NkFormat.parse(today) ?? DateTime.now();
      final d = await pickOmniDate(
        context: context,
        initialDate: () {
          final v = NkFormat.parse(value) ?? now;
          return notAfterToday && v.isAfter(now) ? now : v;
        }(),
        firstDate: DateTime(now.year - 2),
        lastDate: notAfterToday ? now : DateTime(now.year + 1, 12, 31),
        helpText: title,
      );
      if (d != null) onPicked(NkFormat.ymd(d));
    },
  );
}

/// Chọn tài khoản tiền (`GET /kho/money-accounts`); không tải được → không
/// chọn, API nhận thiếu (Sổ quỹ để "Chưa chọn").
class NkAccountRow extends ConsumerWidget {
  const NkAccountRow({
    super.key,
    required this.keyName,
    required this.title,
    required this.account,
    required this.onPicked,
  });

  final String keyName;
  final String title;
  final MoneyAccount? account;
  final ValueChanged<MoneyAccount?> onPicked;

  @override
  Widget build(BuildContext context, WidgetRef ref) => OmniGroupRow(
    key: ValueKey(keyName),
    title: title,
    value: account?.name ?? 'Chưa chọn',
    onTap: () async {
      final all = await khoMoneyAccounts(ref);
      if (!context.mounted) return;
      if (all.isEmpty) {
        showOmniToast(context, 'Chưa có tài khoản tiền để chọn.');
        return;
      }
      final picked = await showOmniSheet<MoneyAccount>(
        context: context,
        builder: (sheet) => OmniSheetBody(
          header: OmniSheetHeader(title: title),
          children: [
            OmniGroupSection(
              children: [
                for (final a in all)
                  OmniGroupRow(
                    key: ValueKey('$keyName-${a.id}'),
                    title: a.name,
                    selected: a.id == account?.id,
                    chevron: false,
                    onTap: () => Navigator.of(sheet).pop(a),
                  ),
              ],
            ),
          ],
        ),
      );
      if (picked != null) onPicked(picked);
    },
  );
}
