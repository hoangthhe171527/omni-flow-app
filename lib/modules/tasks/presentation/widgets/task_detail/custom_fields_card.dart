import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../core/utils/formatters.dart';
import '../../../application/tasks_providers.dart';
import '../../../domain/custom_field.dart';
import '../../../domain/task.dart';
import '../../../../../design/tokens/tokens.dart';
import 'detail_card.dart';

/// Thẻ Trường tuỳ chỉnh (mẫu đã duyệt "Trường tuỳ chỉnh – chi tiết việc"):
/// định nghĩa lấy từ kế hoạch (`planCustomFieldsProvider`), giá trị từ
/// `task.customFields`. Mỗi dòng 48: biểu tượng kiểu + nhãn 116, giá trị là
/// nút cả dòng; chưa có thì "Nhập {tên}" / "Chọn {tên}" mờ.
///
/// Trang khai báo trường riêng của dự án đã bỏ cùng mục Dự án (15/12/2026):
/// thẻ chỉ hiện trường bảng đã có sẵn.
///
/// Dòng "Khách" chỉ hiện khi việc có `customer_id`: tên khách nếu tài liệu
/// có `customer_name`, nếu không thì "Xem hồ sơ khách".
///
/// Ẩn cả thẻ khi không có trường nào (kế hoạch chưa khai báo, đang tải hoặc
/// lỗi) và không có khách.
class CustomFieldsCard extends ConsumerWidget {
  const CustomFieldsCard({
    super.key,
    required this.task,
    this.onEdit,
    this.onOpenCustomer,
    this.showCustomer = true,
  });

  final Task task;

  /// Chạm một trường để sửa. null = chỉ đọc.
  final ValueChanged<CustomFieldDef>? onEdit;

  /// Mở hồ sơ khách. null = chữ thường, không chạm được.
  final VoidCallback? onOpenCustomer;

  /// false = không vẽ dòng "Khách": việc gắn với cây trong Kho đã có dòng
  /// Khách riêng (khách hiện tại của cây), hai dòng là lặp.
  final bool showCustomer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projectId = task.projectId;
    final loaded = projectId == null
        ? null
        : ref.watch(planCustomFieldsProvider(projectId)).valueOrNull;
    final defs = loaded ?? const <CustomFieldDef>[];
    final customerId = task.customerId;
    final hasCustomer =
        showCustomer && customerId != null && customerId.isNotEmpty;
    if (defs.isEmpty && !hasCustomer) return const SizedBox.shrink();

    final iconColor = OmniTaskTones.of(context).fieldIcon;

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: DetailCard(
        flat: true,
        children: [
          const DetailCardHeader(
            icon: LucideIcons.newspaper,
            title: 'Trường tuỳ chỉnh',
          ),
          for (var i = 0; i < defs.length; i++)
            DetailRow(
              key: ValueKey('custom-field-${defs[i].id}'),
              label: defs[i].name,
              icon: customFieldIcon(defs[i].type),
              iconColor: iconColor,
              divider: true,
              child: _Value(
                text: displayCustomValue(
                  defs[i],
                  task.customFields[defs[i].id],
                ),
                placeholder: customFieldPlaceholder(defs[i]),
                onTap: onEdit == null ? null : () => onEdit!(defs[i]),
              ),
            ),
          if (hasCustomer)
            DetailRow(
              label: 'Khách',
              icon: LucideIcons.user,
              divider: true,
              child: _Customer(name: task.customerName, onTap: onOpenCustomer),
            ),
        ],
      ),
    );
  }
}

/// Biểu tượng của một kiểu trường; bốn kiểu, bốn biểu tượng khác nhau.
IconData customFieldIcon(CustomFieldType type) => switch (type) {
  CustomFieldType.select => LucideIcons.circleChevronDown,
  CustomFieldType.text => LucideIcons.type,
  CustomFieldType.number => LucideIcons.hash,
  CustomFieldType.date => LucideIcons.calendar,
};

/// Chữ mờ khi trường chưa có giá trị: chọn trong danh sách / trên lịch thì
/// "Chọn …", gõ vào thì "Nhập …".
String customFieldPlaceholder(CustomFieldDef def) {
  final name = def.name.toLowerCase();

  return switch (def.type) {
    CustomFieldType.select || CustomFieldType.date => 'Chọn $name',
    CustomFieldType.text || CustomFieldType.number => 'Nhập $name',
  };
}

/// Chữ hiện cho một giá trị: ngày `YYYY-MM-DD` thành `dd/MM/yyyy`, số bỏ
/// `.0` thừa. Rỗng / null thì null.
String? displayCustomValue(CustomFieldDef def, Object? raw) {
  if (raw == null) return null;
  final text = raw.toString().trim();
  if (text.isEmpty) return null;
  switch (def.type) {
    case CustomFieldType.date:
      final date = DateUtilsX.parse(text);
      return date == null ? text : Formatters.date(date);
    case CustomFieldType.number:
      if (raw is double && raw == raw.truncateToDouble()) {
        return raw.toInt().toString();
      }
      return text;
    case CustomFieldType.text:
    case CustomFieldType.select:
      return text;
  }
}

class _Value extends StatelessWidget {
  const _Value({required this.text, required this.placeholder, this.onTap});

  final String? text;
  final String placeholder;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final empty = text == null;
    final faint = OmniTaskTones.of(context).faint;
    final label = Text(
      empty ? (onTap == null ? '—' : placeholder) : text!,
      style: OmniType.bodySm.copyWith(color: empty ? faint : scheme.onSurface),
    );
    final box = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Align(alignment: Alignment.centerLeft, child: label),
    );
    if (onTap == null) return box;

    return InkWell(onTap: onTap, child: box);
  }
}

class _Customer extends StatelessWidget {
  const _Customer({required this.name, required this.onTap});

  final String? name;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shown = (name ?? '').trim().isEmpty ? 'Xem hồ sơ khách' : name!;
    final color = onTap == null ? scheme.onSurface : scheme.primary;
    // Biểu tượng người nằm ở nhãn "Khách" (như các trường), không lặp ở đây.
    final box = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          shown,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: OmniType.bodySm.copyWith(
            color: color,
            fontWeight: onTap == null ? FontWeight.w400 : FontWeight.w500,
          ),
        ),
      ),
    );
    if (onTap == null) return box;

    return Semantics(
      link: true,
      child: InkWell(onTap: onTap, child: box),
    );
  }
}
