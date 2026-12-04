import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../application/kho_moi_providers.dart';
import '../../domain/kho_lot_models.dart';
import 'inventory_ui.dart';

/// Sửa nhà cung cấp bản gọn (duyệt 04/12/2026, artifact app-0412 › Sửa NCC):
/// liên hệ, loại, tiền tệ, MỘT tài khoản (tài khoản đầu), ngừng giao dịch.
/// Điều khoản nhập khẩu (incoterm, nơi giao, tỉ giá đầu) chỉ sửa trên web.
/// Trả `true` khi đã lưu.
Future<bool> showSupplierEditSheet(
  BuildContext context,
  KhoSupplier supplier,
) async =>
    await showOmniSheet<bool>(
      context: context,
      builder: (_) => SupplierEditSheet(supplier: supplier),
    ) ??
    false;

class SupplierEditSheet extends ConsumerStatefulWidget {
  const SupplierEditSheet({super.key, required this.supplier});

  final KhoSupplier supplier;

  @override
  ConsumerState<SupplierEditSheet> createState() => _SupplierEditSheetState();
}

class _SupplierEditSheetState extends ConsumerState<SupplierEditSheet> {
  KhoSupplier get _s => widget.supplier;
  KhoSupplierAccount? get _acct => _s.accounts.firstOrNull;

  late final _name = TextEditingController(text: _s.name);
  late final _contact = TextEditingController(text: _s.contact ?? '');
  late final _phone = TextEditingController(text: _s.phone ?? '');
  late final _email = TextEditingController(text: _s.email ?? '');
  late final _address = TextEditingController(text: _s.address ?? '');
  late final _no = TextEditingController(text: _acct?.no ?? '');
  late final _bank = TextEditingController(text: _acct?.bank ?? '');
  late final _owner = TextEditingController(text: _acct?.owner ?? '');
  late String _type = _s.type == 'domestic' ? 'domestic' : 'import';
  late String _currency = _s.currency == 'VND' ? 'VND' : 'JPY';
  late bool _off = _s.off;

  bool _saving = false;
  Map<String, String> _errors = const {};
  String? _error;

  List<TextEditingController> get _all => [
    _name,
    _contact,
    _phone,
    _email,
    _address,
    _no,
    _bank,
    _owner,
  ];

  @override
  void initState() {
    super.initState();
    for (final c in _all) {
      c.addListener(_changed);
    }
  }

  @override
  void dispose() {
    for (final c in _all) {
      c.dispose();
    }
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  /// Chỉ trường đổi (server gộp với hồ sơ đang có). `accts` thay cả danh
  /// sách: sửa tài khoản đầu, giữ nguyên các tài khoản sau (web chỉ gửi một).
  Map<String, Object?> get _changes {
    final m = <String, Object?>{};
    void text(String key, TextEditingController c, String? was) {
      final v = c.text.trim();
      if (v != (was ?? '').trim()) m[key] = v.isEmpty ? null : v;
    }

    final name = _name.text.trim();
    if (name != _s.name.trim()) m['name'] = name;
    text('contact', _contact, _s.contact);
    text('phone', _phone, _s.phone);
    text('email', _email, _s.email);
    text('address', _address, _s.address);
    if (_type != _s.type) m['type'] = _type;
    if (_currency != _s.currency) m['currency'] = _currency;
    if (_off != _s.off) m['off'] = _off;

    String? norm(String? v) {
      final t = v?.trim() ?? '';
      return t.isEmpty ? null : t;
    }

    String? opt(TextEditingController c) => norm(c.text);
    final a = _acct;
    final no = _no.text.trim();
    final changed =
        no != (a?.no ?? '').trim() ||
        opt(_bank) != norm(a?.bank) ||
        opt(_owner) != norm(a?.owner);
    if (changed) {
      Map<String, Object?> wire(KhoSupplierAccount x) => {
        'kind': x.kind,
        'no': x.no,
        'owner': x.owner,
        'bank': x.bank,
        'swift': x.swift,
      };
      m['accts'] = [
        if (no.isNotEmpty)
          {
            'kind': a?.kind ?? 'company',
            'no': no,
            'owner': opt(_owner),
            'bank': opt(_bank),
            'swift': a?.swift,
          },
        for (final x in _s.accounts.skip(1)) wire(x),
      ];
    }
    return m;
  }

  static const _fields = {
    'name',
    'contact',
    'phone',
    'email',
    'address',
    'type',
    'currency',
    'off',
  };

  Future<void> _save() async {
    if (_saving) return;
    final changes = _changes;
    if (changes.isEmpty) {
      Navigator.of(context).pop(false);
      return;
    }
    if (changes['name'] == '') {
      setState(() => _errors = {'name': 'Nhập tên nhà cung cấp.'});
      return;
    }
    setState(() {
      _saving = true;
      _errors = const {};
      _error = null;
    });
    try {
      await ref.read(khoDot4ActionsProvider).updateSupplier(_s.id, changes);
      if (mounted) Navigator.of(context).pop(true);
    } on ValidationException catch (e) {
      if (!mounted) return;
      final fields = <String, String>{
        for (final MapEntry(:key, :value) in e.errors.entries)
          if (value.isNotEmpty)
            (key.startsWith('accts.0.') ? key.substring(8) : key): value.first,
      };
      const acct = {'no', 'bank', 'owner'};
      final rest = fields.entries.where(
        (f) => !_fields.contains(f.key) && !acct.contains(f.key),
      );
      setState(() {
        _saving = false;
        _errors = fields;
        _error = fields.isEmpty
            ? e.message
            : rest.isEmpty
            ? null
            : rest.first.value;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = InvUi.error(e);
      });
    }
  }

  Widget _field(
    String key,
    String label,
    TextEditingController c, {
    TextInputType? keyboard,
    bool last = false,
    String? hint,
  }) => OmniGroupField(
    key: ValueKey('sup-edit-$key'),
    label: label,
    error: _errors[key],
    child: TextField(
      key: ValueKey('sup-edit-$key-input'),
      controller: c,
      readOnly: _saving,
      keyboardType: keyboard,
      textInputAction: last ? TextInputAction.done : TextInputAction.next,
      onChanged: (_) {
        if (_errors.containsKey(key)) {
          setState(() => _errors = {..._errors}..remove(key));
        }
      },
      style: OmniType.body,
      decoration: omniBareDecoration(InputDecoration(hintText: hint)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return OmniSheetBody(
      header: const OmniSheetHeader(title: 'Sửa nhà cung cấp'),
      footer: FilledButton(
        key: const ValueKey('sup-edit-save'),
        onPressed: _saving ? null : _save,
        child: const Text('Lưu'),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            _field('name', 'Tên', _name),
            _field('contact', 'Liên hệ', _contact),
            _field(
              'phone',
              'Điện thoại',
              _phone,
              keyboard: TextInputType.phone,
            ),
            _field(
              'email',
              'Email',
              _email,
              keyboard: TextInputType.emailAddress,
              hint: 'ten@congty.com',
            ),
            _field(
              'address',
              'Địa chỉ',
              _address,
              keyboard: TextInputType.streetAddress,
              hint: 'Số nhà, đường, thành phố',
            ),
          ],
        ),
        // Loại và Tiền tệ mỗi bộ một hàng, có nhãn; bộ chọn cao 44.
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupField(
              label: 'Loại',
              child: OmniSegmented(
                key: const ValueKey('sup-edit-type'),
                labels: const ['Nhập khẩu', 'Trong nước'],
                index: _type == 'domestic' ? 1 : 0,
                onChanged: _saving
                    ? (_) {}
                    : (i) => setState(
                        () => _type = i == 1 ? 'domestic' : 'import',
                      ),
              ),
            ),
            OmniGroupField(
              label: 'Tiền tệ',
              child: OmniSegmented(
                key: const ValueKey('sup-edit-currency'),
                labels: const ['JPY', 'VND'],
                index: _currency == 'VND' ? 1 : 0,
                onChanged: _saving
                    ? (_) {}
                    : (i) => setState(() => _currency = i == 1 ? 'VND' : 'JPY'),
              ),
            ),
          ],
        ),
        OmniGroupSection(
          title: 'Tài khoản',
          dividerIndent: 14,
          children: [
            _field('no', 'Số tài khoản', _no),
            _field('bank', 'Ngân hàng', _bank),
            _field('owner', 'Chủ tài khoản', _owner, last: true),
          ],
        ),
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupRow(
              key: const ValueKey('sup-edit-off'),
              title: 'Ngừng giao dịch',
              trailing: Switch.adaptive(
                key: const ValueKey('sup-edit-off-switch'),
                value: _off,
                onChanged: _saving ? null : (v) => setState(() => _off = v),
              ),
            ),
          ],
        ),
        if (_error case final e?)
          Text(
            e,
            key: const ValueKey('sup-edit-error'),
            style: OmniType.bodySm.copyWith(
              color: OmniColors.dangerTextOf(context),
            ),
          ),
      ],
    );
  }
}
