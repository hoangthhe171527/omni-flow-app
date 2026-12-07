import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';

/// Mẩu giao diện dùng chung của Kho: thông báo ngắn, câu lỗi, tiền, dòng phụ.
abstract final class InvUi {
  static void toast(BuildContext context, String message) {
    showOmniToast(context, message);
  }

  static String error(Object e) =>
      e is AppException && e.message.trim().isNotEmpty
      ? e.message
      : 'Không lưu được. Thử lại sau.';

  /// Tiền đồng luôn đủ số (`12.500.000đ`).
  static String vnd(num? n) => Formatters.vnd(n?.round());
}

/// Chữ phụ màu chuẩn của dòng.
TextStyle invMuted(BuildContext context) => OmniType.caption.copyWith(
  color: Theme.of(context).colorScheme.onSurfaceVariant,
);

/// Dòng chữ mờ trong nhóm ("Chưa vào xưởng") — không bấm được.
class InvMutedRow extends StatelessWidget {
  const InvMutedRow(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 48),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          text,
          style: OmniType.body.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    ),
  );
}

/// Bộ đếm −  n  + (số lượng cây) — [OmniStepper] của thư viện.
class InvStepper extends StatelessWidget {
  const InvStepper({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.suffix,
  });

  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;
  final String? suffix;

  @override
  Widget build(BuildContext context) => OmniStepper(
    value: value,
    min: min,
    max: max,
    onChanged: onChanged,
    suffix: suffix,
  );
}

/// Kết quả chọn của [showInvOptions]: `value == null` là "Tất cả".
typedef InvPicked<T> = ({T? value});

/// Sheet chọn một trong danh sách (thay DropdownButton). [allLabel] khác null
/// thì có dòng "Tất cả" đầu danh sách.
Future<InvPicked<T>?> showInvOptions<T>({
  required BuildContext context,
  required String title,
  required List<(T, String)> options,
  T? selected,
  String? allLabel,
}) {
  return showOmniSheet<InvPicked<T>>(
    context: context,
    builder: (sheet) => OmniSheetBody(
      header: OmniSheetHeader(title: title),
      children: [
        OmniGroupSection(
          children: [
            if (allLabel != null)
              OmniGroupRow(
                title: allLabel,
                selected: selected == null,
                chevron: false,
                onTap: () => Navigator.of(sheet).pop((value: null)),
              ),
            for (final (v, label) in options)
              OmniGroupRow(
                title: label,
                selected: v == selected,
                chevron: false,
                onTap: () => Navigator.of(sheet).pop((value: v)),
              ),
          ],
        ),
      ],
    ),
  );
}

/// Ô nhập một dòng trong nhóm: nhãn nhỏ trên, chữ nhập dưới, không viền.
class InvInputRow extends StatelessWidget {
  const InvInputRow({
    super.key,
    required this.label,
    required this.controller,
    required this.fieldKey,
    this.hint,
    this.phone = false,
    this.caps = false,
    this.keyboardType,
    this.onChanged,
    this.inputFormatters,
  });

  final String label;
  final TextEditingController controller;
  final Key fieldKey;
  final String? hint;
  final bool phone;

  /// Viết hoa toàn bộ (hãng, serial).
  final bool caps;

  /// Bàn phím riêng (vd. số thập phân cho tỷ lệ) — mặc định theo [phone].
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;
  final List<TextInputFormatter>? inputFormatters;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Ô trong nhóm thẻ chuẩn (Chuẩn Mobile UI — FormField, Đợt A5).
    return OmniGroupField(
      label: label,
      child: TextField(
        key: fieldKey,
        controller: controller,
        keyboardType:
            keyboardType ?? (phone ? TextInputType.phone : TextInputType.name),
        autocorrect: !caps,
        inputFormatters: inputFormatters,
        maxLines: keyboardType == TextInputType.multiline ? null : 1,
        textCapitalization: phone
            ? TextCapitalization.none
            : caps
            ? TextCapitalization.characters
            : TextCapitalization.words,
        style: OmniType.body.copyWith(color: scheme.onSurface),
        decoration: omniBareDecoration(InputDecoration(hintText: hint)),
        onChanged: onChanged,
      ),
    );
  }
}

/// Khung chờ trong một danh sách đã cuộn (OmniSkeletonList là ListView — lồng
/// vào ListView khác sẽ vỡ chiều cao).
class InvSkeleton extends StatelessWidget {
  const InvSkeleton({super.key, this.count = 5, this.height = 56});

  final int count;
  final double height;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var i = 0; i < count; i++) ...[
        if (i > 0) const SizedBox(height: 8),
        OmniSkeletonBox(height: height),
      ],
    ],
  );
}
