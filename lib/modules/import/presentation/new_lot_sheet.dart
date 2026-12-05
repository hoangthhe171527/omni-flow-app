import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../inventory/application/kho_moi_providers.dart';
import '../../inventory/domain/kho_lot_models.dart';
import '../application/nk_providers.dart';
import '../application/nk_actions.dart';
import '../domain/nk_format.dart';
import '../domain/nk_models.dart';

/// Lô mới (nút + của Theo dõi lô, `kho.write`): mã lô, nhà cung cấp, ngày dự
/// kiến về. Cây và hàng mới thêm sau ở lô Kho / trên web. Trả lô vừa tạo.
Future<NkLot?> showNkNewLotSheet(BuildContext context) => showOmniSheet<NkLot>(
  context: context,
  builder: (_) => const _NewLotSheet(),
);

class _NewLotSheet extends ConsumerStatefulWidget {
  const _NewLotSheet();

  @override
  ConsumerState<_NewLotSheet> createState() => _NewLotSheetState();
}

class _NewLotSheetState extends ConsumerState<_NewLotSheet> {
  String _code = '';
  KhoSupplier? _supplier;
  String? _eta;
  bool _saving = false;

  bool get _ready => _code.isNotEmpty && _supplier != null && !_saving;

  Future<void> _pickCode() async {
    final v = await showOmniPrompt(
      context: context,
      title: 'Mã lô',
      confirmLabel: 'Xong',
      hintText: 'EP 68',
      initialValue: _code,
      maxLength: 60,
      fieldKey: const ValueKey('nk-new-code-input'),
    );
    if (v != null && mounted) setState(() => _code = v.trim());
  }

  Future<void> _pickSupplier() async {
    final all = await ref.read(khoSuppliersProvider.future);
    if (!mounted) return;
    final shown = [
      for (final s in all)
        if (!s.off) s,
    ];
    if (shown.isEmpty) {
      showOmniToast(
        context,
        'Chưa có nhà cung cấp. Thêm ở Kho → Nhà cung cấp.',
      );
      return;
    }
    final picked = await showOmniSheet<KhoSupplier>(
      context: context,
      expand: shown.length > 8,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Nhà cung cấp'),
        children: [
          OmniGroupSection(
            children: [
              for (final s in shown)
                OmniGroupRow(
                  key: ValueKey('nk-new-supplier-${s.id}'),
                  title: s.name,
                  selected: s.id == _supplier?.id,
                  chevron: false,
                  onTap: () => Navigator.of(sheet).pop(s),
                ),
            ],
          ),
        ],
      ),
    );
    if (picked != null && mounted) setState(() => _supplier = picked);
  }

  Future<void> _pickEta() async {
    final today = NkFormat.parse(ref.read(nkTodayProvider)) ?? DateTime.now();
    final d = await pickOmniDate(
      context: context,
      initialDate: NkFormat.parse(_eta) ?? today,
      firstDate: DateTime(today.year - 1),
      lastDate: DateTime(today.year + 2, 12, 31),
      helpText: 'Dự kiến về (ETA)',
    );
    if (d != null && mounted) setState(() => _eta = NkFormat.ymd(d));
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final lot = await ref
          .read(nkActionsProvider)
          .createLot(code: _code, supplierId: _supplier!.id, eta: _eta);
      if (mounted) Navigator.of(context).pop(lot);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showOmniToast(
        context,
        e is AppException && e.message.trim().isNotEmpty
            ? e.message
            : 'Không tạo được lô. Thử lại sau.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // Giữ danh sách NCC sống (provider tự huỷ) và tải sẵn trước khi chạm.
    ref.watch(khoSuppliersProvider);
    final add = Text(
      'Thêm',
      style: OmniType.body.copyWith(
        color: Theme.of(context).colorScheme.primary,
        fontWeight: FontWeight.w600,
      ),
    );
    return OmniSheetBody(
      header: const OmniSheetHeader(title: 'Lô mới'),
      footer: FilledButton(
        key: const ValueKey('nk-new-save'),
        onPressed: _ready ? _save : null,
        child: Text(_saving ? 'Đang tạo…' : 'Tạo lô'),
      ),
      children: [
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('nk-new-code'),
              title: 'Mã lô',
              value: _code.isEmpty ? null : _code,
              trailing: _code.isEmpty ? add : null,
              onTap: _pickCode,
            ),
            OmniGroupRow(
              key: const ValueKey('nk-new-supplier'),
              title: 'Nhà cung cấp',
              value: _supplier?.name,
              trailing: _supplier == null ? add : null,
              onTap: _pickSupplier,
            ),
            OmniGroupRow(
              key: const ValueKey('nk-new-eta'),
              title: 'Dự kiến về',
              value: _eta == null ? null : NkFormat.date(_eta!),
              trailing: _eta == null ? add : null,
              onTap: _pickEta,
            ),
          ],
        ),
      ],
    );
  }
}
