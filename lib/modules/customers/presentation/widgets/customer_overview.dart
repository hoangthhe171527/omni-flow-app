import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../domain/customer.dart';
import '../../domain/customer_field.dart';
import 'customer_contact.dart';
import 'inline_edit_row.dart';

/// Các nhóm của thẻ Tổng quan; mỗi trường liên hệ sửa tại chỗ.
class CustomerOverview extends StatelessWidget {
  const CustomerOverview({
    super.key,
    required this.customer,
    required this.canUpdate,
    required this.editing,
    required this.onBeginEdit,
    required this.onEndEdit,
    required this.onSave,
    required this.onPickOwner,
    required this.onPickTags,
    this.onTransferOwner,
    this.onMergeCustomer,
    this.customFields = const [],
    this.onEdit,
    this.sharedPool = false,
  });

  final Customer customer;
  final bool canUpdate;
  final CustomerField? editing;
  final void Function(CustomerField) onBeginEdit;
  final void Function(CustomerField) onEndEdit;
  final Future<void> Function(CustomerField, String) onSave;
  final VoidCallback onPickOwner;
  final VoidCallback onPickTags;
  final VoidCallback? onTransferOwner;
  final VoidCallback? onMergeCustomer;
  final List<CustomerCustomFieldDef> customFields;

  /// Mở form sửa đầy đủ — nhóm Bán hàng sửa ở đó; null = không có quyền.
  final VoidCallback? onEdit;

  /// Chế độ khách dùng chung (`sales_policy.isSharedCustomerPool`): ẩn Phụ trách
  /// & Chuyển phụ trách, hiện danh sách Sale đã bán.
  final bool sharedPool;

  InlineEditRow _row(
    CustomerField field,
    String value, {
    required IconData icon,
    TextInputType? keyboardType,
    int? maxLength,
    bool multiline = false,
    int viewMaxLines = 1,
    Color? valueColor,
    VoidCallback? onTapValue,
  }) => InlineEditRow(
    key: ValueKey('edit-${field.name}'),
    label: field.label,
    value: value,
    icon: icon,
    editable: canUpdate,
    multiline: multiline,
    viewMaxLines: viewMaxLines,
    keyboardType: keyboardType,
    maxLength: maxLength,
    valueColor: valueColor,
    onTapValue: onTapValue,
    isEditing: editing == field,
    onStartEdit: () => onBeginEdit(field),
    onEndEdit: () => onEndEdit(field),
    onSave: (draft) => onSave(field, draft),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final c = customer;
    final phone = c.phone.trim();
    final email = c.email.trim();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          OmniGroupSection(
            title: 'Liên hệ',
            dividerIndent: 54,
            children: [
              _row(
                CustomerField.phone,
                c.phone,
                icon: LucideIcons.phone,
                keyboardType: TextInputType.phone,
                valueColor: scheme.primary,
                onTapValue: phone.isEmpty
                    ? null
                    : () => callPhone(context, phone),
              ),
              _row(
                CustomerField.email,
                c.email,
                icon: LucideIcons.mail,
                keyboardType: TextInputType.emailAddress,
                onTapValue: email.isEmpty
                    ? null
                    : () => launchWithToast(
                        context,
                        Uri(scheme: 'mailto', path: email),
                        'Không mở được ứng dụng email.',
                      ),
              ),
              _row(
                CustomerField.address,
                c.address,
                icon: LucideIcons.mapPin,
                maxLength: 500,
                viewMaxLines: 3,
              ),
              _row(
                CustomerField.note,
                c.note ?? '',
                icon: LucideIcons.notebookText,
                multiline: true,
              ),
            ],
          ),
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupSection(
            title: 'Bán hàng',
            dividerIndent: 14,
            children: [
              for (final (label, value) in [
                ('Loại khách', c.kindText),
                ('Bảng giá', c.isDealer ? 'Giá sỉ' : 'Giá lẻ'),
                (
                  'Hạn mức nợ',
                  c.creditLimit > 0
                      ? Formatters.vnd(c.creditLimit)
                      : 'Không giới hạn',
                ),
                ('Mã số thuế', c.taxCode.isEmpty ? '—' : c.taxCode),
                if (c.invoiceName.isNotEmpty)
                  ('Tên xuất hoá đơn', c.invoiceName),
                if (c.paymentTerms.isNotEmpty)
                  ('Điều khoản thanh toán', c.paymentTerms),
                if (c.referrerName.isNotEmpty)
                  ('Người giới thiệu', c.referrerName),
                ('Tên viết tắt', c.shortName.isEmpty ? '—' : c.shortName),
                if (c.code.isNotEmpty) ('Mã khách', c.code),
              ])
                OmniGroupRow(
                  title: label,
                  value: value,
                  chevron: false,
                  onTap: label == 'Bảng giá' || label == 'Mã khách'
                      ? null
                      : onEdit,
                ),
            ],
          ),
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupSection(
            title: sharedPool ? 'Khách dùng chung' : 'Phân công',
            dividerIndent: 54,
            children: [
              if (sharedPool)
                OmniGroupRow(
                  key: const ValueKey('customer-sold-by'),
                  icon: LucideIcons.users,
                  title: 'Sale đã bán',
                  chevron: false,
                  trailing: c.soldByUsers.isEmpty
                      ? Text(
                          'Chưa có đơn',
                          style: OmniType.bodySm.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        )
                      : null,
                  subtitle: c.soldByUsers.isEmpty
                      ? null
                      : c.soldByUsers
                            .map(
                              (u) => u.orders > 0
                                  ? '${u.name} (${u.orders})'
                                  : u.name,
                            )
                            .join(' · '),
                )
              else
                _PickerRow(
                  icon: LucideIcons.user,
                  label: CustomerField.owner.label,
                  editable: canUpdate,
                  onTap: onPickOwner,
                  child: _OwnerValue(name: c.ownerName),
                ),
              _PickerRow(
                icon: LucideIcons.tag,
                label: CustomerField.tags.label,
                editable: canUpdate,
                onTap: onPickTags,
                child: _TagsValue(tags: c.tags),
              ),
              if (!sharedPool &&
                  canUpdate &&
                  onTransferOwner != null &&
                  c.ownerId != null)
                OmniGroupRow(
                  key: const ValueKey('customer-transfer-owner'),
                  icon: LucideIcons.arrowRightLeft,
                  title: 'Chuyển phụ trách',
                  onTap: onTransferOwner,
                ),
              if (onMergeCustomer != null)
                OmniGroupRow(
                  key: const ValueKey('customer-merge-open'),
                  icon: LucideIcons.merge,
                  title: 'Gộp khách trùng',
                  destructive: true,
                  onTap: onMergeCustomer,
                ),
            ],
          ),
          if (_extraRows(c).isNotEmpty) ...[
            const SizedBox(height: OmniGroupSection.gap),
            OmniGroupSection(
              key: const ValueKey('customer-extra-fields'),
              title: 'Thông tin thêm',
              dividerIndent: 14,
              children: [
                for (final (label, value) in _extraRows(c))
                  OmniGroupRow(title: label, value: value, chevron: false),
              ],
            ),
          ],
        ],
      ),
    );
  }

  List<(String, String)> _extraRows(Customer c) {
    if (c.extra.isEmpty) return const [];
    final labels = {for (final f in customFields) f.key: f.label};
    final out = <(String, String)>[];
    for (final entry in c.extra.entries) {
      final raw = entry.value;
      if (raw == null) continue;
      final text = raw is bool
          ? (raw ? 'Có' : 'Không')
          : raw is List
          ? raw.map((e) => '$e').where((s) => s.trim().isNotEmpty).join(', ')
          : '$raw'.trim();
      if (text.isEmpty) continue;
      out.add((labels[entry.key] ?? entry.key, text));
    }
    return out;
  }
}

/// Dòng chạm-để-chọn (Phụ trách, Nhãn): cùng khung với [InlineEditRow].
class _PickerRow extends StatelessWidget {
  const _PickerRow({
    required this.icon,
    required this.label,
    required this.editable,
    required this.onTap,
    required this.child,
  });

  final IconData icon;
  final String label;
  final bool editable;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return InkWell(
      onTap: editable ? onTap : null,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              OmniIconTile(icon),
              const SizedBox(width: 12),
              SizedBox(
                width: 92,
                child: Text(
                  label,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              Expanded(
                child: Align(alignment: Alignment.centerRight, child: child),
              ),
              if (editable) ...[
                const SizedBox(width: 6),
                Icon(
                  LucideIcons.chevronRight,
                  size: 18,
                  color: OmniTaskTones.of(context).chevron,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _OwnerValue extends StatelessWidget {
  const _OwnerValue({required this.name});

  final String? name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final has = name != null && name!.trim().isNotEmpty;
    if (!has) {
      return Text(
        'Chưa gán',
        style: theme.textTheme.bodyMedium?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        OmniAvatar(name: name!, size: 24),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            name!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w500,
              color: scheme.onSurface,
            ),
          ),
        ),
      ],
    );
  }
}

class _TagsValue extends StatelessWidget {
  const _TagsValue({required this.tags});

  final List<String> tags;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (tags.isEmpty) {
      return Text(
        '—',
        style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurface),
      );
    }
    return Wrap(
      alignment: WrapAlignment.end,
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final tag in tags)
          // Nhãn thẻ nền xám đặc bo 6 (spec phong cách iOS §3.1, §3.5).
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(
              color: scheme.onSurface.withValues(
                alpha: theme.brightness == Brightness.dark ? .12 : .06,
              ),
              borderRadius: OmniRadius.smAll,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: OmniLabelColors.of(tag),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  tag,
                  style: OmniType.chip.copyWith(
                    fontWeight: FontWeight.w500,
                    color: scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
