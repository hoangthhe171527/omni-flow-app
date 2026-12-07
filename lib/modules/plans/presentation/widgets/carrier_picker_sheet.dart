import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../domain/work_deliveries.dart';
import 'work_pickers.dart';

/// Kết quả của [showCarrierPickerSheet]: [name] rỗng = bỏ nhà xe.
class CarrierPick {
  const CarrierPick(this.name);

  final String name;
}

/// Sheet "Nhà xe" trong chuyến (artifact viec-giao-chon-xe; web ô nhà xe có
/// gợi ý `<datalist>`): gõ để lọc danh sách nhà xe thuê ngoài, chạm để chọn;
/// tên chưa có → "Dùng “…”" (API tự thêm vào danh sách khi lưu chuyến).
Future<CarrierPick?> showCarrierPickerSheet(
  BuildContext context, {
  required List<String> carriers,
  required String current,
}) => showOmniSheet<CarrierPick>(
  context: context,
  builder: (_) => _CarrierSheet(carriers: carriers, current: current),
);

class _CarrierSheet extends StatefulWidget {
  const _CarrierSheet({required this.carriers, required this.current});

  final List<String> carriers;
  final String current;

  @override
  State<_CarrierSheet> createState() => _CarrierSheetState();
}

class _CarrierSheetState extends State<_CarrierSheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final shown = filterCarriers(widget.carriers, _q);
    final typed = _q.trim();
    final fresh = isNewCarrier(widget.carriers, typed);
    return OmniSheetBody(
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const OmniSheetHeader(title: 'Nhà xe'),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              OmniSpacing.md,
              0,
              OmniSpacing.md,
              OmniSpacing.md,
            ),
            child: OmniSearchField(
              fieldKey: const ValueKey('carrier-search'),
              hint: 'Tìm hoặc gõ tên nhà xe',
              debounce: Duration.zero,
              autofocus: widget.carriers.isEmpty,
              onChanged: (v) => setState(() => _q = v),
            ),
          ),
        ],
      ),
      children: [
        OmniGroupSection(
          children: [
            for (final c in shown)
              OmniGroupRow(
                key: ValueKey('carrier-opt-$c'),
                title: c,
                selected: c == widget.current,
                onTap: () => Navigator.of(context).pop(CarrierPick(c)),
              ),
            if (fresh && typed.length <= 120)
              OmniGroupRow(
                key: const ValueKey('carrier-use-typed'),
                title: 'Dùng “$typed”',
                accent: true,
                chevron: false,
                onTap: () => Navigator.of(context).pop(CarrierPick(typed)),
              ),
            if (widget.current.isNotEmpty && typed.isEmpty)
              OmniGroupRow(
                key: const ValueKey('carrier-clear'),
                title: 'Bỏ nhà xe',
                destructive: true,
                onTap: () => Navigator.of(context).pop(const CarrierPick('')),
              ),
          ],
        ),
        if (shown.isEmpty && !fresh)
          const OmniEmptyState(
            compact: true,
            icon: LucideIcons.truck,
            title: 'Chưa có nhà xe nào. Gõ tên để thêm.',
          ),
        const WorkNoteLine(
          icon: LucideIcons.truck,
          text: 'Sửa danh sách ở Nhà xe thuê ngoài',
        ),
      ],
    );
  }
}
