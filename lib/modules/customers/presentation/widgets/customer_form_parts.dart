import 'package:flutter/material.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../data/customers_api.dart';

/// Hai nút đáy form: Huỷ · Lưu.
class CustomerFormBar extends StatelessWidget {
  const CustomerFormBar({
    super.key,
    required this.embedded,
    required this.saving,
    required this.enabled,
    required this.isEdit,
    required this.onCancel,
    required this.onSave,
  });

  final bool embedded;
  final bool saving;
  final bool enabled;
  final bool isEdit;
  final VoidCallback onCancel;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Không vạch ngang phía trên, không nền: hai nút kính nổi trên nền xám.
    return Padding(
      padding: EdgeInsets.fromLTRB(
        OmniSpacing.lg,
        OmniSpacing.sm,
        OmniSpacing.lg,
        OmniSpacing.md + (embedded ? 0 : MediaQuery.paddingOf(context).bottom),
      ),
      child: Row(
        children: [
          OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
            onPressed: saving ? null : onCancel,
            child: const Text('Huỷ'),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton(
              key: const Key('customer-form-save'),
              onPressed: enabled ? onSave : null,
              child: saving
                  ? SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator.adaptive(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation(
                          scheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : Text(isEdit ? 'Lưu thay đổi' : 'Lưu khách hàng'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Số điện thoại đã có ở khách khác.
class CustomerDuplicateNotice extends StatelessWidget {
  const CustomerDuplicateNotice({super.key, required this.match, this.onOpen});

  final DuplicateMatch match;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final (foreground, background) = OmniTone.warning.of(context);
    return Container(
      key: const Key('customer-form-duplicate'),
      padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  const TextSpan(text: 'Số điện thoại này đã tồn tại — '),
                  TextSpan(
                    text: match.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              style: OmniType.body.copyWith(color: foreground),
            ),
          ),
          if (onOpen != null)
            TextButton(
              onPressed: onOpen,
              style: TextButton.styleFrom(foregroundColor: foreground),
              child: const Text('Xem'),
            )
          else
            const SizedBox(width: 10, height: 40),
        ],
      ),
    );
  }
}

/// Khoá lỗi API → ô của form. Tên nhận cả `display_name` (sửa) lẫn
/// `legal_name` (tạo mới).
const customerFormFieldOfError = {
  'display_name': 'name',
  'legal_name': 'name',
  'primary_contact_name': 'contact',
  'primary_contact_phone': 'phone',
  'primary_contact_email': 'email',
  'address': 'address',
  'short_name': 'short',
  'tax_code': 'tax',
  'discount_pct': 'discount',
  'credit_limit': 'credit',
  'metadata.notes': 'note',
  'metadata.note': 'note',
};

/// Tách lỗi 422 thành lỗi từng ô và một câu chung cho snackbar.
({Map<String, String> fields, String? banner}) splitCustomerFormErrors(
  ValidationException error,
) {
  final fields = <String, String>{};
  final rest = <String>[];
  error.errors.forEach((key, messages) {
    final message = messages.firstOrNull;
    if (message == null) return;
    final field = customerFormFieldOfError[key];
    if (field != null) {
      fields.putIfAbsent(field, () => message);
    } else {
      rest.add(message);
    }
  });
  final banner = rest.isNotEmpty
      ? rest.first
      : (fields.isEmpty ? error.message : null);
  return (fields: fields, banner: banner);
}
