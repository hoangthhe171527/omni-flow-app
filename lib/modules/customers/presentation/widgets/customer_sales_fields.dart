import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/thousands_input_formatter.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../domain/customer.dart';

/// Các ô bán hàng của form khách đang gõ.
class CustomerSalesDraft {
  CustomerSalesDraft(Customer c)
    : kind = c.priceTier,
      shortName = TextEditingController(text: c.shortName),
      taxCode = TextEditingController(text: c.taxCode),
      discount = TextEditingController(
        text: c.discountPct > 0 ? '${c.discountPct}' : '',
      ),
      credit = TextEditingController(
        text: c.creditLimit > 0 ? Formatters.number(c.creditLimit) : '',
      );

  PriceTierOfCustomer? kind;
  final TextEditingController shortName;
  final TextEditingController taxCode;
  final TextEditingController discount;
  final TextEditingController credit;

  int get discountPct => int.tryParse(discount.text.trim()) ?? 0;
  int get creditLimit =>
      int.tryParse(credit.text.replaceAll(RegExp(r'\D'), '')) ?? 0;

  void dispose() {
    for (final c in [shortName, taxCode, discount, credit]) {
      c.dispose();
    }
  }
}

/// Nhóm "Bán hàng" của form khách: loại khách, tên viết tắt, chiết khấu đại
/// lý, hạn mức nợ, mã số thuế.
class CustomerSalesFields extends StatelessWidget {
  const CustomerSalesFields({
    super.key,
    required this.draft,
    required this.errors,
    required this.onChanged,
    required this.onEdited,
  });

  final CustomerSalesDraft draft;
  final Map<String, String> errors;

  /// Loại khách vừa đổi: form dựng lại.
  final VoidCallback onChanged;

  /// Ô [field] vừa gõ: bỏ lỗi máy chủ của ô đó.
  final ValueChanged<String> onEdited;

  Widget _field(
    String field,
    String label,
    TextEditingController controller, {
    String hint = '',
    int? max,
    List<TextInputFormatter> format = const [],
    TextInputType? keyboard,
    FormFieldValidator<String>? validator,
  }) => OmniGroupField(
    label: label,
    error: errors[field],
    child: TextFormField(
      key: Key('customer-form-$field'),
      controller: controller,
      keyboardType: keyboard,
      textInputAction: TextInputAction.next,
      inputFormatters: [
        ...format,
        if (max != null) LengthLimitingTextInputFormatter(max),
      ],
      onChanged: (_) => onEdited(field),
      decoration: omniBareDecoration(InputDecoration(hintText: hint)),
      validator: validator,
    ),
  );

  @override
  Widget build(BuildContext context) => OmniGroupSection(
    title: 'Bán hàng',
    dividerIndent: 14,
    children: [
      OmniGroupField(
        label: 'Loại khách',
        child: Wrap(
          spacing: OmniSpacing.sm,
          runSpacing: OmniSpacing.sm,
          children: [
            for (final kind in PriceTierOfCustomer.values)
              OmniChoicePill(
                key: ValueKey('customer-form-kind-${kind.wire}'),
                label: kind.label,
                selected: (draft.kind ?? PriceTierOfCustomer.retail) == kind,
                onTap: () {
                  draft.kind = kind;
                  onChanged();
                },
              ),
          ],
        ),
      ),
      if (draft.kind == PriceTierOfCustomer.dealer)
        _field(
          'discount',
          'Chiết khấu đại lý (%)',
          draft.discount,
          hint: '0',
          max: 2,
          format: [FilteringTextInputFormatter.digitsOnly],
          keyboard: TextInputType.number,
          validator: (_) => draft.discountPct > 50 ? 'Tối đa 50%' : null,
        ),
      _field(
        'short',
        'Tên viết tắt',
        draft.shortName,
        hint: 'Hiện ở bảng và lịch',
        max: 24,
      ),
      _field(
        'credit',
        'Hạn mức nợ (₫)',
        draft.credit,
        hint: 'Không giới hạn',
        max: 18,
        format: const [ThousandsInputFormatter()],
        keyboard: TextInputType.number,
      ),
      _field('tax', 'Mã số thuế', draft.taxCode, max: 20),
    ],
  );
}
