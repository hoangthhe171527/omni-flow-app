import 'package:flutter/material.dart';

import '../../../../core/utils/text_search.dart';
import '../../../../design/components/components.dart';
import '../../domain/ap_refurb.dart';

/// Sheet Lọc của Đàn cơ (artifact PGyjCfWxvS2uweCee55odf, duyệt 14/12/2026;
/// thêm Huỷ 15/12): khách (ô tìm khách, "Chưa có khách" cuối), chỉ cây trễ
/// hạn, sắp xếp. Áp cho cả bảng; nút đáy "Xem N cây" đếm sống. Trả bộ lọc
/// mới, `null` = huỷ.
Future<ApFilter?> showApFilterSheet(
  BuildContext context, {
  required ApFilter filter,
  required List<ApRow> rows,
  required DateTime today,
}) => showOmniSheet<ApFilter>(
  context: context,
  radius: OmniFilterHeader.sheetRadius,
  showDragHandle: true,
  maxHeight: MediaQuery.sizeOf(context).height * .86,
  builder: (_) => _ApFilterSheet(filter: filter, rows: rows, today: today),
);

class _ApFilterSheet extends StatefulWidget {
  const _ApFilterSheet({
    required this.filter,
    required this.rows,
    required this.today,
  });

  final ApFilter filter;
  final List<ApRow> rows;
  final DateTime today;

  @override
  State<_ApFilterSheet> createState() => _ApFilterSheetState();
}

class _ApFilterSheetState extends State<_ApFilterSheet> {
  late ApFilter _f = widget.filter;
  String _find = '';

  /// Tên khách trên bảng, xếp theo ABC tiếng Việt.
  late final List<String> _customers = () {
    final names = {for (final r in widget.rows) ?r.ap.customer}.toList()
      ..sort((a, b) => foldDiacritics(a).compareTo(foldDiacritics(b)));
    return names;
  }();

  int _count(ApFilter f) =>
      widget.rows.where((r) => f.accepts(r, widget.today)).length;

  @override
  Widget build(BuildContext context) {
    final n = _count(_f);
    final find = foldDiacritics(_find.trim());
    final options = <(String?, String)>[
      (null, 'Tất cả khách'),
      for (final c in _customers)
        if (find.isEmpty || foldDiacritics(c).contains(find)) (c, c),
      if (find.isEmpty || foldDiacritics('chưa có khách').contains(find))
        (ApFilter.noCustomer, 'Chưa có khách'),
    ];
    final lateCount = _count(_f.copyWith(lateOnly: true));

    return OmniSheetBody(
      // Huỷ trái (đóng, giữ lọc cũ) · Lọc giữa · Đặt lại phải (D18).
      header: OmniSheetHeader(
        title: 'Lọc',
        closeLabel: 'Huỷ',
        trailing: OmniSheetTextAction(
          key: const Key('ap-filter-reset'),
          label: 'Đặt lại',
          onPressed: _f.sheetCount > 0 || _f.sort != ApSort.late
              ? () => setState(() => _f = ApFilter(query: _f.query))
              : null,
        ),
      ),
      footer: FilledButton(
        key: const Key('ap-filter-apply'),
        onPressed: () => Navigator.of(context).pop(_f),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        child: Text(n == 0 ? 'Không có cây' : 'Xem $n cây'),
      ),
      children: [
        const OmniFilterGroupLabel(
          title: 'Khách',
          padding: EdgeInsets.fromLTRB(18, 12, 18, 6),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: OmniSearchField(
            fieldKey: const Key('ap-filter-customer-find'),
            hint: 'Tìm khách',
            debounce: Duration.zero,
            onChanged: (v) => setState(() => _find = v),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: OmniGroupSection(
            dividerIndent: 14,
            children: [
              for (final (value, label) in options)
                OmniGroupRow(
                  key: Key('ap-cust-${value ?? 'all'}'),
                  title: label,
                  // Số theo đúng lọc đang có (tìm, trễ hạn) nếu chọn khách
                  // này — cùng cách đếm với nút "Xem N cây".
                  subtitle:
                      '${_count(value == null ? _f.copyWith(clearCustomer: true) : _f.copyWith(customer: value))} cây',
                  // Dòng chọn (không mở màn): ✓ ở dòng đang chọn, không ›.
                  selected: _f.customer == value,
                  chevron: false,
                  onTap: () => setState(
                    () => _f = value == null
                        ? _f.copyWith(clearCustomer: true)
                        : _f.copyWith(customer: value),
                  ),
                ),
            ],
          ),
        ),
        const OmniFilterGroupLabel(
          title: 'Tình trạng',
          padding: EdgeInsets.fromLTRB(18, 18, 18, 6),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: OmniGroupSection(
            dividerIndent: 14,
            children: [
              OmniGroupRow(
                title: 'Chỉ cây trễ hạn',
                subtitle: '$lateCount cây',
                trailing: Switch.adaptive(
                  key: const Key('ap-filter-late'),
                  value: _f.lateOnly,
                  onChanged: (v) =>
                      setState(() => _f = _f.copyWith(lateOnly: v)),
                ),
                onTap: () =>
                    setState(() => _f = _f.copyWith(lateOnly: !_f.lateOnly)),
              ),
            ],
          ),
        ),
        const OmniFilterGroupLabel(
          title: 'Sắp xếp',
          padding: EdgeInsets.fromLTRB(18, 18, 18, 6),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: OmniSegmented(
            labels: [for (final s in ApSort.values) s.label],
            index: _f.sort.index,
            onChanged: (i) =>
                setState(() => _f = _f.copyWith(sort: ApSort.values[i])),
          ),
        ),
      ],
    );
  }
}

// ── Cài đặt bảng ─────────────────────────────────────────────────────────────

// ── Sửa một giai đoạn ────────────────────────────────────────────────────────
