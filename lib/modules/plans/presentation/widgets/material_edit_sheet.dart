import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../application/work_materials_providers.dart';
import '../../domain/work_materials.dart';
import 'work_pickers.dart';

/// Kết quả của [showMaterialEditSheet]: đã lưu, hoặc người dùng bấm "Nhập
/// thêm" (màn mở Ghi vật tư — Nhập với vật tư này).
enum MaterialEditResult { saved, receive }

/// Sheet "Sửa vật tư" (artifact viec-vattu-sua; web `MaterialEditDialog`):
/// đầu sheet tên + "Tồn 4 cuộn · 85.000đ / cuộn · 340.000đ" (tiền khi có
/// `kho.cost`); ô Tên vật tư · Đơn vị · Tồn tối thiểu (để nhắc). Khay: "Nhập
/// thêm" cạnh "Lưu". `PUT /kho/materials/{id}` kèm `Idempotency-Key`; 422
/// (tên trùng…) dưới đúng ô.
Future<MaterialEditResult?> showMaterialEditSheet(
  BuildContext context,
  WorkMaterial material,
) => showOmniSheet<MaterialEditResult>(
  context: context,
  builder: (_) => _EditSheet(material: material),
);

class _EditSheet extends ConsumerStatefulWidget {
  const _EditSheet({required this.material});

  final WorkMaterial material;

  @override
  ConsumerState<_EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends ConsumerState<_EditSheet> {
  late final _name = TextEditingController(text: widget.material.name);
  late final _unit = TextEditingController(text: widget.material.unit);
  late final _min = TextEditingController(text: '${widget.material.min}');
  bool _busy = false;
  Map<String, String> _errors = const {};
  String? _general;

  @override
  void dispose() {
    _name.dispose();
    _unit.dispose();
    _min.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _errors = {'name': 'Ghi tên vật tư.'});
      return;
    }
    if (_busy) return;
    setState(() {
      _busy = true;
      _errors = const {};
      _general = null;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    try {
      await ref
          .read(workMaterialsActionsProvider)
          .update(
            widget.material.id,
            materialInfoBody(
              name: _name.text,
              unit: _unit.text,
              min: int.tryParse(_min.text) ?? 0,
            ),
          );
      showOmniToast(null, 'Đã lưu.', messenger: messenger);
      navigator.pop(MaterialEditResult.saved);
    } on ValidationException catch (e) {
      if (!mounted) return;
      final byField = {
        for (final f in e.errors.keys) f: e.errors[f]!.firstOrNull ?? '',
      };
      setState(() {
        _busy = false;
        _errors = byField;
        _general = byField.keys.any(const {'name', 'unit', 'min'}.contains)
            ? null
            : humanError(e);
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _general = humanError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.material;
    Widget field(
      TextEditingController c, {
      required String key,
      int maxLength = 120,
      bool digits = false,
    }) => TextField(
      key: ValueKey('mat-edit-$key'),
      controller: c,
      enabled: !_busy,
      maxLength: maxLength,
      keyboardType: digits ? TextInputType.number : TextInputType.text,
      inputFormatters: digits
          ? [FilteringTextInputFormatter.digitsOnly]
          : const <TextInputFormatter>[],
      style: digits ? OmniType.money : OmniType.body,
      decoration: omniBareDecoration(const InputDecoration(counterText: '')),
    );

    return OmniSheetBody(
      key: const ValueKey('mat-edit-sheet'),
      header: OmniSheetHeader(
        title: m.name,
        subtitle: [
          'Tồn ${materialQty(m.qty, m.unit)}',
          if (m.avg != null) '${Formatters.vnd(m.avg)} / ${m.unit}',
          if (m.value != null) Formatters.vnd(m.value),
        ].join(' · '),
      ),
      footer: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              key: const ValueKey('mat-edit-receive'),
              onPressed: _busy
                  ? null
                  : () => Navigator.of(context).pop(MaterialEditResult.receive),
              child: const Text('Nhập thêm', maxLines: 1),
            ),
          ),
          const SizedBox(width: OmniSpacing.sm),
          Expanded(
            child: FilledButton(
              key: const ValueKey('mat-edit-save'),
              onPressed: _busy ? null : _save,
              child: const Text('Lưu', maxLines: 1),
            ),
          ),
        ],
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupField(
              key: const ValueKey('mat-edit-name-field'),
              label: 'Tên vật tư',
              required: true,
              error: _errors['name'],
              child: field(_name, key: 'name'),
            ),
            OmniGroupField(
              key: const ValueKey('mat-edit-unit-field'),
              label: 'Đơn vị',
              error: _errors['unit'],
              child: field(_unit, key: 'unit', maxLength: 20),
            ),
            OmniGroupField(
              key: const ValueKey('mat-edit-min-field'),
              label: 'Tồn tối thiểu (để nhắc)',
              error: _errors['min'],
              child: field(_min, key: 'min', maxLength: 7, digits: true),
            ),
          ],
        ),
        if (_general != null) WorkErrorLine(text: _general!),
      ],
    );
  }
}
