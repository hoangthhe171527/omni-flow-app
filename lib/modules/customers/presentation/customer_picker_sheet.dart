import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/module/customer_picker.dart';
import '../../../design/components/components.dart';
import '../application/customers_providers.dart';
import '../data/customers_api.dart';
import '../domain/customer.dart';

/// Searchable customer picker, exported for other modules through
/// `customers.dart`. Owning the picker here means the shape of a customer row is
/// defined once, however many modules need to choose one.
///
/// [allowCreate]: dòng "+ Tạo khách mới" (Tên + SĐT, `POST /customers`) — chỉ
/// hiện với người có quyền tạo khách; khách mới vào danh sách khách Bán hàng và
/// được chọn ngay. [allowClear]: dòng "Không chọn khách" trả [Customer.blank]
/// (id rỗng). Đóng sheet (vuốt / ✕) trả null = không đổi gì.
class CustomerPickerSheet extends ConsumerStatefulWidget {
  const CustomerPickerSheet({
    super.key,
    this.title = 'Chọn khách hàng',
    this.allowCreate = false,
    this.allowClear = false,
    this.selectedId,
  });

  final String title;
  final bool allowCreate;
  final bool allowClear;

  /// Khách đang chọn (đánh dấu ✓ trong danh sách).
  final String? selectedId;

  @override
  ConsumerState<CustomerPickerSheet> createState() =>
      _CustomerPickerSheetState();
}

class _CustomerPickerSheetState extends ConsumerState<CustomerPickerSheet> {
  String _search = '';
  bool _creating = false;
  bool _saving = false;
  String? _nameError;
  final _name = TextEditingController();
  final _phone = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _startCreate() => setState(() {
    _creating = true;
    _nameError = null;
    _name.text = _search.trim();
    _phone.clear();
  });

  Future<void> _create() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = 'Nhập tên khách.');
      return;
    }
    setState(() {
      _saving = true;
      _nameError = null;
    });
    final navigator = Navigator.of(context);
    try {
      final customer = await ref
          .read(customersApiProvider)
          .quickCreate(name: name, phone: _phone.text.trim());
      if (mounted) navigator.pop(customer);
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _nameError = e.errors['legal_name']?.firstOrNull ?? e.message;
      });
    } on Object {
      if (!mounted) return;
      setState(() => _saving = false);
      showOmniToast(context, 'Không tạo được khách. Thử lại.');
    }
  }

  @override
  Widget build(BuildContext context) =>
      _creating ? _createBody(context) : _listBody(context);

  Widget _listBody(BuildContext context) {
    final results = ref.watch(_customerSearchProvider(_search));
    final canCreate =
        widget.allowCreate && ref.watch(customerAccessProvider).canCreate;
    final selected = widget.selectedId ?? '';

    return OmniSheetBody(
      semanticsLabel: widget.title,
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OmniSheetHeader(title: widget.title),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
            child: OmniSearchField(
              key: const Key('customer-picker-search'),
              hint: 'Tìm tên hoặc số điện thoại...',
              onChanged: (value) => setState(() => _search = value),
            ),
          ),
        ],
      ),
      children: [
        if (canCreate)
          OmniGroupSection(
            children: [
              OmniGroupRow.add(
                key: const Key('customer-picker-create'),
                title: 'Tạo khách mới',
                icon: LucideIcons.userPlus,
                onTap: _startCreate,
              ),
            ],
          ),
        OmniAsyncView(
          value: results,
          onRetry: () => ref.invalidate(_customerSearchProvider(_search)),
          loading: const Column(
            children: [
              OmniSkeletonBox(height: 48),
              SizedBox(height: 8),
              OmniSkeletonBox(height: 48),
              SizedBox(height: 8),
              OmniSkeletonBox(height: 48),
            ],
          ),
          isEmpty: (list) => list.isEmpty,
          empty: const OmniEmptyState(
            icon: LucideIcons.userSearch,
            title: 'Không tìm thấy khách hàng',
          ),
          data: (list) => OmniGroupSection(
            dividerIndent: 62,
            children: [
              for (final customer in list)
                OmniGroupRow(
                  key: Key('customer-picker-${customer.id}'),
                  leading: OmniAvatar(name: customer.name, size: 36),
                  title: customer.name,
                  subtitle: customer.phone.isEmpty ? '—' : customer.phone,
                  chevron: false,
                  selected: customer.id == selected,
                  onTap: () => Navigator.pop(context, customer),
                ),
            ],
          ),
        ),
        if (widget.allowClear && selected.isNotEmpty)
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const Key('customer-picker-clear'),
                title: 'Không chọn khách',
                chevron: false,
                onTap: () => Navigator.pop(context, Customer.blank()),
              ),
            ],
          ),
      ],
    );
  }

  Widget _createBody(BuildContext context) => OmniSheetBody(
    semanticsLabel: 'Khách mới',
    // Khay `expand`: lấp hết chiều cao để "Tạo và chọn" ghim đáy (vùng ngón
    // cái), không lơ lửng giữa khay.
    fill: true,
    header: OmniSheetHeader(
      title: 'Khách mới',
      // ‹ thay ✕ ở bên trái: bước con trong cùng khay (như Chọn màn Góp ý).
      closeButton: OmniSheetBackButton(
        key: const Key('customer-picker-back'),
        label: widget.title,
        onPressed: () {
          if (!_saving) setState(() => _creating = false);
        },
      ),
    ),
    footer: FilledButton(
      key: const Key('customer-picker-submit'),
      onPressed: _saving ? null : _create,
      child: _saving
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator.adaptive(strokeWidth: 2),
            )
          : const Text('Tạo và chọn'),
    ),
    children: [
      OmniGroupSection(
        dividerIndent: 14,
        footer: 'Khách mới vào danh sách khách của Bán hàng.',
        children: [
          OmniGroupField(
            label: 'Tên khách',
            required: true,
            error: _nameError,
            child: TextField(
              key: const Key('customer-picker-name'),
              controller: _name,
              autofocus: true,
              maxLength: 255,
              textCapitalization: TextCapitalization.words,
              decoration: omniBareDecoration(
                const InputDecoration(counterText: ''),
              ),
              onChanged: (_) {
                if (_nameError != null) setState(() => _nameError = null);
              },
            ),
          ),
          OmniGroupField(
            label: 'Số điện thoại',
            child: TextField(
              key: const Key('customer-picker-phone'),
              controller: _phone,
              keyboardType: TextInputType.phone,
              maxLength: 32,
              decoration: omniBareDecoration(
                const InputDecoration(counterText: ''),
              ),
            ),
          ),
        ],
      ),
    ],
  );
}

/// Bản [CustomerPicker] của module khách, cắm vào `customerPickerProvider`
/// ở tầng app: tìm / chọn / tạo khách, "Không chọn khách" trả id rỗng.
Future<PickedCustomer?> pickCustomer(
  BuildContext context, {
  String? selectedId,
}) async {
  final picked = await showOmniSheet<Customer>(
    context: context,
    expand: true,
    builder: (_) => CustomerPickerSheet(
      title: 'Chọn khách',
      allowCreate: true,
      allowClear: true,
      selectedId: selectedId,
    ),
  );
  return picked == null
      ? null
      : PickedCustomer(id: picked.id, name: picked.name);
}

final _customerSearchProvider = FutureProvider.autoDispose
    .family<List<Customer>, String>((ref, search) async {
      final page = await ref
          .watch(customersApiProvider)
          .list(query: {if (search.isNotEmpty) 'search': search}, perPage: 20);
      return page.items;
    });
