import 'package:flutter/foundation.dart';

/// Một trường khách sửa tại chỗ (từng ô một). `apiKey` là khoá của
/// `UpdateCustomerRequest` (omni-flow-api) mà ô đó ghi — `note` và `tags` cùng
/// nằm trong `metadata` (máy chủ gộp NÔNG từng khoá con).
enum CustomerField {
  phone,
  email,
  address,
  note,
  owner,
  tags;

  String get label => switch (this) {
    CustomerField.phone => 'Điện thoại',
    CustomerField.email => 'Email',
    CustomerField.address => 'Địa chỉ',
    CustomerField.note => 'Ghi chú',
    CustomerField.owner => 'Phụ trách',
    CustomerField.tags => 'Nhãn',
  };

  String get apiKey => switch (this) {
    CustomerField.phone => 'primary_contact_phone',
    CustomerField.email => 'primary_contact_email',
    CustomerField.address => 'address',
    CustomerField.note => 'metadata',
    CustomerField.owner => 'assigned_sales_rep_id',
    CustomerField.tags => 'metadata',
  };
}

/// Định nghĩa một trường thông tin thêm của khách hàng (`settings.crm_customer_custom_fields`,
/// trả về trong `custom_fields[]` của `GET /crm/customer-field-config`).
@immutable
class CustomerCustomFieldDef {
  const CustomerCustomFieldDef({
    required this.key,
    required this.label,
    this.type = 'text',
    this.options = const [],
    this.filterable = false,
    this.showInTable = false,
  });

  static final _keyRe = RegExp(r'^[a-z][a-z0-9_]{0,31}$');

  static CustomerCustomFieldDef? maybe(Object? raw) {
    if (raw is! Map) return null;
    final key = raw['key'] is String ? (raw['key'] as String).trim() : '';
    final label = raw['label'] is String ? (raw['label'] as String).trim() : '';
    if (!_keyRe.hasMatch(key) || label.isEmpty) return null;
    final type = switch (raw['type']) {
      'number' => 'number',
      'select' => 'select',
      _ => 'text',
    };
    final options = <String>[
      if (type == 'select' && raw['options'] is List)
        for (final o in raw['options'] as List)
          if (o is String && o.trim().isNotEmpty) o.trim(),
    ];
    return CustomerCustomFieldDef(
      key: key,
      label: label,
      type: type,
      options: options,
      filterable: raw['filterable'] == true,
      showInTable: raw['show_in_table'] == true,
    );
  }

  static List<CustomerCustomFieldDef> listOf(Object? raw) {
    if (raw is! List) return const [];
    final seen = <String>{};
    final out = <CustomerCustomFieldDef>[];
    for (final item in raw) {
      final def = maybe(item);
      if (def != null && seen.add(def.key)) out.add(def);
    }
    return out;
  }

  final String key;
  final String label;
  final String type;
  final List<String> options;
  final bool filterable;
  final bool showInTable;
}
