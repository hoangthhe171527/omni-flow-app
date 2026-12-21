import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../data/customers_api.dart';
import '../../domain/customer.dart';

Future<bool> showMergeCustomerSheet(
  BuildContext context, {
  required Customer target,
}) async =>
    await showOmniSheet<bool>(
      context: context,
      guardInput: true,
      builder: (_) => _MergeCustomerSheet(target: target),
    ) ??
    false;

class _MergeCustomerSheet extends ConsumerStatefulWidget {
  const _MergeCustomerSheet({required this.target});

  final Customer target;

  @override
  ConsumerState<_MergeCustomerSheet> createState() =>
      _MergeCustomerSheetState();
}

class _MergeCustomerSheetState extends ConsumerState<_MergeCustomerSheet> {
  final _search = TextEditingController();
  List<Customer> _results = const [];
  Customer? _selected;
  bool _loading = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load('');
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load(String q) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await ref
          .read(customersApiProvider)
          .list(
            query: {if (q.trim().isNotEmpty) 'search': q.trim()},
            perPage: 15,
          );
      if (!mounted) return;
      setState(() {
        _results = [
          for (final c in page.items)
            if (c.id != widget.target.id) c,
        ];
        _loading = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is AppException ? e.message : 'Không tải được danh sách.';
      });
    }
  }

  Future<void> _confirm() async {
    final source = _selected;
    if (source == null || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(customersApiProvider)
          .merge(widget.target.id, sourceId: source.id);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e is AppException ? e.message : 'Không gộp được khách hàng.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final source = _selected;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Gộp khách trùng',
        subtitle: 'Giữ hồ sơ: ${widget.target.name}',
      ),
      footer: FilledButton(
        key: const ValueKey('customer-merge-confirm'),
        style: FilledButton.styleFrom(
          backgroundColor: OmniColors.dangerSurface,
          foregroundColor: Colors.white,
        ),
        onPressed: source == null || _saving ? null : _confirm,
        child: Text(
          _saving
              ? 'Đang gộp…'
              : source == null
              ? 'Chọn khách trùng'
              : 'Gộp vào ${widget.target.name}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      children: [
        if (source != null) ...[
          OmniBanner(
            tone: OmniBannerTone.warning,
            message:
                'Toàn bộ đơn hàng, cơ hội và lịch sử của "${source.name}" '
                'sẽ chuyển sang "${widget.target.name}". Thao tác không thể hoàn tác.',
          ),
          const SizedBox(height: OmniGroupSection.sheetGap),
        ],
        if (_error case final err?) ...[
          OmniBanner(tone: OmniBannerTone.danger, message: err),
          const SizedBox(height: OmniGroupSection.sheetGap),
        ],
        OmniGroupSection(
          title: 'CHỌN HỒ SƠ TRÙNG SẼ BỊ GỘP',
          dividerIndent: 16,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: OmniSpacing.md,
                vertical: OmniSpacing.xs,
              ),
              child: TextField(
                key: const ValueKey('customer-merge-search'),
                controller: _search,
                decoration: const InputDecoration(
                  prefixIcon: Icon(LucideIcons.search, size: 18),
                  hintText: 'Tìm tên, số điện thoại…',
                  border: InputBorder.none,
                  isDense: true,
                ),
                onSubmitted: _load,
              ),
            ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(OmniSpacing.md),
                child: Center(
                  child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                ),
              )
            else if (_results.isEmpty)
              const Padding(
                padding: EdgeInsets.all(OmniSpacing.md),
                child: Text('Không tìm thấy khách hàng khác'),
              )
            else
              for (final c in _results)
                OmniGroupRow(
                  key: ValueKey('customer-merge-opt-${c.id}'),
                  title: c.name,
                  subtitle: c.phone.isNotEmpty ? c.phone : null,
                  chevron: false,
                  trailing: Icon(
                    _selected?.id == c.id
                        ? LucideIcons.circleCheck
                        : LucideIcons.circle,
                    color: _selected?.id == c.id
                        ? scheme.primary
                        : scheme.outlineVariant,
                    size: 20,
                  ),
                  onTap: () => setState(() => _selected = c),
                ),
          ],
        ),
      ],
    );
  }
}
