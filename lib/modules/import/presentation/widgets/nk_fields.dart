import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../inventory/application/kho_moi_providers.dart';
import '../../../inventory/domain/inventory_models.dart';
import '../../domain/nk_format.dart';

/// Dòng dùng chung của các khay Nhập khẩu (cược, khoản thanh toán).

/// Lỗi 422 theo ô (`errors.<field>` của API → câu đầu tiên). Lỗi khác → rỗng.
Map<String, String> nkFieldErrors(Object e) => e is ValidationException
    ? {
        for (final x in e.errors.entries)
          if (x.value.isNotEmpty) x.key: x.value.first,
      }
    : const {};

/// Câu cho người đọc từ một lỗi ghi.
String nkErrorText(Object e) =>
    humanError(e, fallback: 'Không lưu được. Thử lại sau.');

/// Hộp báo một nút "Đã hiểu" (khoá sổ, khoản khoá — artifact nk-pay-states).
Future<void> showNkNotice(
  BuildContext context, {
  required String title,
  required String message,
}) => showOmniGlassDialog<void>(
  context: context,
  builder: (dialog) => OmniGlassAlert(
    title: title,
    message: message,
    actions: [
      OmniAlertAction(
        key: const ValueKey('nk-notice-ok'),
        label: 'Đã hiểu',
        strong: true,
        onPressed: () => Navigator.of(dialog).pop(),
      ),
    ],
  ),
);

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
    this.error,
    this.enabled = true,
  });

  final String keyName;
  final String title;
  final String value;
  final String today;
  final ValueChanged<String> onPicked;

  /// Ngày trả của khoản Đã trả không được sau hôm nay (API `cost_paid_future`).
  final bool notAfterToday;

  /// Lỗi của ô (422 `date`).
  final String? error;
  final bool enabled;

  @override
  Widget build(BuildContext context) => OmniGroupRow(
    key: ValueKey(keyName),
    title: title,
    value: value.isEmpty
        ? 'Chưa chọn'
        : value == today
        ? 'Hôm nay, ${NkFormat.dayMonth(value)}'
        : NkFormat.date(value),
    error: error,
    onTap: !enabled
        ? null
        : () async {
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
    this.error,
    this.enabled = true,
  });

  final String keyName;
  final String title;
  final MoneyAccount? account;
  final ValueChanged<MoneyAccount?> onPicked;

  /// Lỗi của ô (422 `account_id`, hoặc "chọn tài khoản" khi bắt buộc).
  final String? error;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) => OmniGroupRow(
    key: ValueKey(keyName),
    title: title,
    value: account?.name ?? 'Chưa chọn',
    error: error,
    onTap: !enabled
        ? null
        : () async {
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

/// Số tiền là số chính của khay / màn ghi tiền (chạm để sửa): số lớn, dòng nhỏ
/// giải nghĩa, lỗi 422 (`errors.amount`…) đỏ ngay dưới.
class NkAmountHero extends StatelessWidget {
  const NkAmountHero({
    super.key,
    required this.text,
    required this.caption,
    required this.semanticsLabel,
    this.onTap,
    this.empty = false,
    this.error,
  });

  final String text;
  final String caption;
  final String semanticsLabel;
  final VoidCallback? onTap;

  /// Chưa nhập: chữ màu hành động thay cho số.
  final bool empty;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: onTap != null,
      label: [semanticsLabel, ?error].join(', '),
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(OmniRadius.xl),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: OmniSpacing.lg),
          child: Column(
            children: [
              Text(
                text,
                textAlign: TextAlign.center,
                style: (empty ? OmniType.title : OmniType.moneyHero).copyWith(
                  color: empty ? scheme.primary : scheme.onSurface,
                ),
              ),
              const SizedBox(height: OmniSpacing.xs),
              Text(
                caption,
                textAlign: TextAlign.center,
                style: OmniType.caption.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontFeatures: OmniType.tabular,
                ),
              ),
              if (error case final e?) ...[
                const SizedBox(height: OmniSpacing.xs),
                Text(
                  e,
                  textAlign: TextAlign.center,
                  style: OmniType.caption.copyWith(
                    color: OmniColors.dangerTextOf(context),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Dòng chữ tự do (ghi chú, bên giữ cược…): giá trị bên phải hoặc "Thêm";
/// chạm mở hộp nhập.
class NkTextRow extends StatelessWidget {
  const NkTextRow({
    super.key,
    required this.keyName,
    required this.title,
    required this.value,
    required this.onChanged,
    this.maxLength = 500,
    this.error,
    this.enabled = true,
  });

  final String keyName;
  final String title;
  final String? value;
  final ValueChanged<String?> onChanged;
  final int maxLength;
  final String? error;
  final bool enabled;

  @override
  Widget build(BuildContext context) => OmniGroupRow(
    key: ValueKey(keyName),
    title: title,
    value: value ?? (enabled ? null : 'Chưa có'),
    trailing: value == null && enabled ? const NkAddText() : null,
    error: error,
    onTap: !enabled
        ? null
        : () async {
            final v = await showOmniPrompt(
              context: context,
              title: title,
              confirmLabel: 'Xong',
              initialValue: value ?? '',
              maxLength: maxLength,
              optional: true,
              fieldKey: ValueKey('$keyName-input'),
            );
            if (v != null) onChanged(v.trim().isEmpty ? null : v.trim());
          },
  );
}
