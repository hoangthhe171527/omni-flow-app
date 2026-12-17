import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/domain/channel.dart';
import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/customers_providers.dart';
import '../customers_module.dart';
import '../data/customers_api.dart';
import '../domain/customer.dart';
import 'widgets/customer_form_parts.dart';
import 'widgets/customer_sales_fields.dart';

/// Route tạo/sửa khách vẫn tồn tại cho deep link và luồng chỉnh sửa. Nội dung
/// form dùng chung [CustomerFormEditor] với modal trên danh sách để các trường,
/// validation và kiểm tra trùng không bị lệch nhau.
class CustomerFormPage extends ConsumerWidget {
  const CustomerFormPage({super.key, this.customerId});

  final String? customerId;
  bool get isEdit => customerId != null;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Customer? initial;

    if (isEdit) {
      final existing = ref.watch(customerProvider(customerId!));
      initial = existing.valueOrNull;
      if (initial == null) {
        return Scaffold(
          appBar: OmniAppBar(
            title: 'Sửa khách hàng',
            close: true,
            fallbackBack: () => context.go('/customers'),
          ),
          body: OmniAsyncView(value: existing, data: (_) => const SizedBox()),
        );
      }
    }

    return Scaffold(
      appBar: OmniAppBar(
        title: isEdit ? 'Sửa khách hàng' : 'Thêm khách hàng',
        close: true,
        fallbackBack: () => context.go('/customers'),
      ),
      body: CustomerFormEditor(
        key: ValueKey(customerId ?? 'new-customer'),
        customerId: customerId,
        initialCustomer: initial,
        onCancel: () => context.pop(),
        onDuplicateOpen: (match) => context.pushReplacementNamed(
          CustomersModule.detail,
          pathParameters: {'id': match.id},
        ),
        onSaved: (saved) {
          if (isEdit) {
            context.pop();
          } else {
            context.pushReplacementNamed(
              CustomersModule.detail,
              pathParameters: {'id': saved.id},
            );
          }
        },
      ),
    );
  }
}

/// Editor đầy đủ dùng được trong cả page lẫn dialog. Widget tự giữ trạng thái
/// nhập liệu và lưu API; cha chỉ quyết định điều hướng sau khi lưu thành công.
class CustomerFormEditor extends ConsumerStatefulWidget {
  const CustomerFormEditor({
    super.key,
    required this.onSaved,
    required this.onCancel,
    this.customerId,
    this.initialCustomer,
    this.onDuplicateOpen,
    this.embedded = false,
  });

  final String? customerId;
  final Customer? initialCustomer;
  final ValueChanged<Customer> onSaved;
  final VoidCallback onCancel;
  final ValueChanged<DuplicateMatch>? onDuplicateOpen;

  /// true khi nằm trong inset dialog: action bar không cộng safe-area lần hai.
  final bool embedded;

  bool get isEdit => customerId != null;

  @override
  ConsumerState<CustomerFormEditor> createState() => _CustomerFormEditorState();
}

class _CustomerFormEditorState extends ConsumerState<CustomerFormEditor> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _contact;
  late final TextEditingController _phone;
  late final TextEditingController _email;
  late final TextEditingController _address;
  late final TextEditingController _note;
  late final CustomerSalesDraft _sales;

  late Channel _source;
  late CustomerStatus _status;
  bool _saving = false;
  bool _checkingDuplicate = false;
  DuplicateMatch? _duplicate;
  Timer? _duplicateTimer;
  Map<String, String> _fieldErrors = const {};

  Customer get _base => widget.initialCustomer ?? Customer.blank();

  bool get _canSave =>
      !_saving && !_checkingDuplicate && (widget.isEdit || _duplicate == null);

  @override
  void initState() {
    super.initState();
    final customer = _base;
    _name = TextEditingController(text: customer.name);
    _contact = TextEditingController(text: customer.contactName);
    _phone = TextEditingController(text: customer.phone);
    _email = TextEditingController(text: customer.email);
    _address = TextEditingController(text: customer.address);
    _note = TextEditingController(text: customer.note ?? '');
    _sales = CustomerSalesDraft(customer);
    _source = customer.source;
    _status = customer.status;
  }

  @override
  void dispose() {
    _duplicateTimer?.cancel();
    _sales.dispose();
    for (final controller in [
      _name,
      _contact,
      _phone,
      _email,
      _address,
      _note,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _clearFieldError(String field) {
    if (!_fieldErrors.containsKey(field)) return;
    setState(() => _fieldErrors = {..._fieldErrors}..remove(field));
  }

  void _onPhoneChanged(String raw) {
    _clearFieldError('phone');
    _duplicateTimer?.cancel();
    final phone = raw.trim();

    if (widget.isEdit || phone.length < 8) {
      if (_duplicate != null || _checkingDuplicate) {
        setState(() {
          _duplicate = null;
          _checkingDuplicate = false;
        });
      }
      return;
    }

    setState(() {
      _duplicate = null;
      _checkingDuplicate = true;
    });
    _duplicateTimer = Timer(const Duration(milliseconds: 500), () async {
      try {
        final match = await ref
            .read(customersApiProvider)
            .checkDuplicate(phone: phone);
        if (!mounted || _phone.text.trim() != phone) return;
        setState(() {
          _duplicate = match;
          _checkingDuplicate = false;
        });
      } on AppException {
        if (!mounted || _phone.text.trim() != phone) return;
        // Kiểm tra trùng là lớp bảo vệ bổ sung; lỗi mạng không chặn lưu.
        setState(() => _checkingDuplicate = false);
      } catch (_) {
        if (!mounted || _phone.text.trim() != phone) return;
        setState(() => _checkingDuplicate = false);
      }
    });
  }

  Future<void> _save() async {
    if (!_canSave) return;
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _fieldErrors = const {};
    });

    final draft = _base.applyForm(
      name: _name.text.trim(),
      contactName: _contact.text.trim(),
      phone: _phone.text.trim(),
      email: _email.text.trim(),
      address: _address.text.trim(),
      source: _source,
      status: _status,
      note: _note.text.trim().isEmpty ? null : _note.text.trim(),
      taxCode: _sales.taxCode.text.trim(),
      shortName: _sales.shortName.text.trim(),
      priceTier: _sales.kind,
      discountPct: _sales.discountPct,
      creditLimit: _sales.creditLimit,
    );

    try {
      final api = ref.read(customersApiProvider);
      final saved = widget.isEdit
          ? await api.update(widget.customerId!, draft)
          : await api.create(draft);
      refreshCustomers(ref.invalidate);
      if (widget.customerId case final id?) {
        ref.invalidate(customerProvider(id));
        ref.invalidate(customerSummaryProvider(id));
      }
      if (!mounted) return;
      widget.onSaved(saved);
    } on ValidationException catch (error) {
      final split = splitCustomerFormErrors(error);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _fieldErrors = split.fields;
      });
      if (split.banner != null) _showMessage(split.banner!);
    } on AppException catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showMessage(error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showMessage('Không thể lưu khách hàng lúc này. Vui lòng thử lại.');
    }
  }

  void _showMessage(String message) {
    showOmniToast(context, message);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: Form(
            key: _formKey,
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                OmniGroupSection(
                  title: 'Thông tin cơ bản',
                  dividerIndent: 14,
                  children: [
                    OmniGroupField(
                      label: 'Tên khách hàng',
                      required: true,
                      error: _fieldErrors['name'],
                      child: TextFormField(
                        key: const Key('customer-form-name'),
                        controller: _name,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.name],
                        onChanged: (_) => _clearFieldError('name'),
                        decoration: omniBareDecoration(
                          const InputDecoration(hintText: 'VD: Nguyễn Thu Hà'),
                        ),
                        validator: (value) => (value ?? '').trim().isEmpty
                            ? 'Vui lòng nhập tên'
                            : null,
                      ),
                    ),
                    OmniGroupField(
                      label: 'Người liên hệ',
                      error: _fieldErrors['contact'],
                      child: TextFormField(
                        key: const Key('customer-form-contact'),
                        controller: _contact,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.next,
                        onChanged: (_) => _clearFieldError('contact'),
                        decoration: omniBareDecoration(
                          const InputDecoration(hintText: 'Nếu khác tên trên'),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: OmniGroupSection.gap),
                OmniGroupSection(
                  title: 'Liên hệ',
                  dividerIndent: 14,
                  children: [
                    OmniGroupField(
                      label: 'Số điện thoại',
                      required: true,
                      error: _fieldErrors['phone'],
                      child: TextFormField(
                        key: const Key('customer-form-phone'),
                        controller: _phone,
                        keyboardType: TextInputType.phone,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.telephoneNumber],
                        onChanged: _onPhoneChanged,
                        decoration: omniBareDecoration(
                          InputDecoration(
                            hintText: '09xx xxx xxx',
                            suffixIcon: _checkingDuplicate
                                ? const Padding(
                                    padding: EdgeInsets.all(8),
                                    child: SizedBox.square(
                                      dimension: 16,
                                      child: CircularProgressIndicator.adaptive(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                  )
                                : null,
                          ),
                        ),
                        validator: (value) => (value ?? '').trim().length < 8
                            ? 'Số điện thoại chưa hợp lệ'
                            : null,
                      ),
                    ),
                    if (_duplicate != null)
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: CustomerDuplicateNotice(
                          match: _duplicate!,
                          onOpen:
                              _duplicate!.inScope &&
                                  widget.onDuplicateOpen != null
                              ? () => widget.onDuplicateOpen!(_duplicate!)
                              : null,
                        ),
                      ),
                    OmniGroupField(
                      label: 'Email',
                      error: _fieldErrors['email'],
                      child: TextFormField(
                        key: const Key('customer-form-email'),
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.email],
                        onChanged: (_) => _clearFieldError('email'),
                        decoration: omniBareDecoration(
                          const InputDecoration(hintText: 'ten@email.com'),
                        ),
                        validator: (value) {
                          final text = (value ?? '').trim();
                          if (text.isEmpty) return null;
                          return text.contains('@')
                              ? null
                              : 'Email chưa hợp lệ';
                        },
                      ),
                    ),
                    OmniGroupField(
                      label: 'Địa chỉ',
                      error: _fieldErrors['address'],
                      child: TextFormField(
                        key: const Key('customer-form-address'),
                        controller: _address,
                        maxLines: 2,
                        textCapitalization: TextCapitalization.sentences,
                        onChanged: (_) => _clearFieldError('address'),
                        decoration: omniBareDecoration(
                          const InputDecoration(
                            hintText: 'Số nhà, đường, quận, tỉnh/thành',
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: OmniGroupSection.gap),
                CustomerSalesFields(
                  draft: _sales,
                  errors: _fieldErrors,
                  onChanged: () => setState(() {}),
                  onEdited: _clearFieldError,
                ),
                const SizedBox(height: OmniGroupSection.gap),
                OmniGroupSection(
                  title: 'Phân loại',
                  dividerIndent: 14,
                  children: [
                    OmniGroupField(
                      label: 'Nguồn khách',
                      child: Wrap(
                        spacing: OmniSpacing.sm,
                        runSpacing: OmniSpacing.sm,
                        children: [
                          for (final channel in const [
                            Channel.zalo,
                            Channel.zaloPersonal,
                            Channel.facebook,
                            Channel.tiktok,
                            Channel.web,
                          ])
                            OmniChoicePill(
                              label: channel.meta.short,
                              selected: _source == channel,
                              onTap: () => setState(() => _source = channel),
                            ),
                        ],
                      ),
                    ),
                    OmniGroupField(
                      label: 'Trạng thái',
                      child: Wrap(
                        spacing: OmniSpacing.sm,
                        runSpacing: OmniSpacing.sm,
                        children: [
                          for (final status in CustomerStatus.values)
                            OmniChoicePill(
                              label: status.label,
                              selected: _status == status,
                              onTap: () => setState(() => _status = status),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: OmniGroupSection.gap),
                OmniGroupSection(
                  title: 'Ghi chú',
                  dividerIndent: 14,
                  children: [
                    OmniGroupField(
                      label: 'Ghi chú',
                      error: _fieldErrors['note'],
                      child: TextFormField(
                        key: const Key('customer-form-note'),
                        controller: _note,
                        maxLines: 3,
                        textCapitalization: TextCapitalization.sentences,
                        onChanged: (_) => _clearFieldError('note'),
                        decoration: omniBareDecoration(
                          const InputDecoration(
                            hintText: 'Thông tin cần nhớ về khách này',
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        CustomerFormBar(
          embedded: widget.embedded,
          saving: _saving,
          enabled: _canSave,
          isEdit: widget.isEdit,
          onCancel: widget.onCancel,
          onSave: _save,
        ),
      ],
    );
  }
}
