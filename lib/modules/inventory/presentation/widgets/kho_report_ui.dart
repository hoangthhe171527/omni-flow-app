import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/files/file_io.dart';
import '../../../../core/nav/shell_tab_routes.dart';
import '../../../../core/sheet/sheet_file.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../application/kho_catalog_providers.dart';
import '../../domain/inventory_format.dart';
import '../../domain/kho_models.dart';
import '../../domain/kho_reports.dart';
import '../../routes.dart';
import 'inventory_ui.dart';

/// Mẩu dùng chung của các báo cáo Kho trên app (KHO-7): sheet Kỳ báo cáo
/// (artifact kho-period), viên kỳ + "Kho · Loại", lưu tệp Excel, thanh trên
/// của màn báo cáo.

/// Thanh trên của màn báo cáo: mở từ ngăn ☰ (gốc tab) thì không có ←; mở từ
/// màn khác (vd ô Tồn lâu của Tồn kho) thì ← về Tồn kho.
OmniAppBar khoReportAppBar(
  BuildContext context, {
  required String title,
  required String routeName,
  String? subtitle,
}) {
  final subPage = !ShellTabRoutes.reachable(context, routeName);
  return OmniAppBar(
    title: title,
    subtitle: subtitle,
    showAccount: !subPage,
    tabs: subPage ? null : OmniPageTabs.of(context, routeName),
    fallbackBack: subPage
        ? () => GoRouter.maybeOf(context)?.goNamed(InventoryRoutes.khoStock)
        : null,
  );
}

/// Loại hàng cho sheet lọc (gọi trong callback, không trong build): bản đủ
/// trường đã tải (`/kho/kinds`, gồm loại theo số lượng), chưa có thì của
/// `/kho/meta`.
List<KhoKind> khoKindsNow(WidgetRef ref, KhoMeta meta) {
  final full = ref.read(khoKindsProvider).valueOrNull;
  return full != null && full.isNotEmpty ? full : meta.kinds;
}

/// Lưu bảng [rows] thành tệp Excel (`buildXlsx`) qua bộ lưu / chia sẻ của
/// máy; báo "Đã lưu tên tệp · N dòng". Trả `true` khi đã lưu.
Future<bool> khoSaveExcel(
  BuildContext context,
  WidgetRef ref, {
  required String file,
  required String sheet,
  required List<Map<String, Object?>> rows,
}) async {
  try {
    final done = await ref.read(bytesFileSaverProvider)(
      fileName: file,
      bytes: buildXlsx(sheet, rows),
    );
    if (done && context.mounted) {
      showOmniToast(context, 'Đã lưu $file · ${rows.length} dòng');
    }
    return done;
  } on FileAccessError catch (e) {
    if (context.mounted) showOmniToast(context, e.message);
  } on Object catch (e) {
    if (context.mounted) {
      showOmniToast(context, 'Không xuất được tệp Excel. Thử lại.');
      debugPrint('khoSaveExcel: ${InvUi.error(e)}');
    }
  }
  return false;
}

/// Viên đầu của thanh lọc báo cáo: kỳ (nếu có) + "Kho · Loại" (đếm bộ lọc
/// đang bật). Chạm cả hai mở cùng sheet Kỳ báo cáo.
class KhoReportLead extends StatelessWidget {
  const KhoReportLead({
    super.key,
    required this.filter,
    required this.today,
    required this.onTap,
    this.showPeriod = true,
    this.scopeLabel = 'Kho · Loại',
  });

  final KhoReportFilter filter;
  final String today;
  final VoidCallback onTap;
  final bool showPeriod;
  final String scopeLabel;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (showPeriod) ...[
        OmniPill(
          key: const ValueKey('kho-report-period'),
          label: khoPeriodShort(filter.period, today),
          selected: true,
          onTap: onTap,
        ),
        const SizedBox(width: 8),
      ],
      OmniFilterLeadPill(
        key: const ValueKey('kho-report-scope'),
        label: scopeLabel,
        // Nhãn là giá trị đang chọn → giữ viên chữ.
        iconOnly: false,
        count: filter.scopeCount,
        onTap: onTap,
      ),
    ],
  );
}

/// Mở sheet Kỳ báo cáo (artifact kho-period): kỳ chọn nhanh / tuỳ chọn
/// khoảng ngày, kho (khi có ≥ 2 kho), loại hàng; nút Xem. Trả bộ lọc mới,
/// `null` khi đóng.
Future<KhoReportFilter?> showKhoReportFilter(
  BuildContext context, {
  required KhoReportFilter initial,
  required String today,
  required KhoMeta meta,
  required List<KhoKind> kinds,
  bool period = true,
  bool kind = true,
  bool netHint = true,
  String title = 'Kỳ báo cáo',
}) => showOmniSheet<KhoReportFilter>(
  context: context,
  builder: (_) => _KhoReportFilterSheet(
    initial: initial,
    today: today,
    meta: meta,
    kinds: kinds,
    period: period,
    kind: kind,
    netHint: netHint,
    title: title,
  ),
);

class _KhoReportFilterSheet extends StatefulWidget {
  const _KhoReportFilterSheet({
    required this.initial,
    required this.today,
    required this.meta,
    required this.kinds,
    required this.period,
    required this.kind,
    required this.netHint,
    required this.title,
  });

  final KhoReportFilter initial;
  final String today;
  final KhoMeta meta;
  final List<KhoKind> kinds;
  final bool period;
  final bool kind;
  final bool netHint;
  final String title;

  @override
  State<_KhoReportFilterSheet> createState() => _KhoReportFilterSheetState();
}

class _KhoReportFilterSheetState extends State<_KhoReportFilterSheet> {
  late KhoReportFilter _f = widget.initial;
  late bool _custom = !khoPeriodPresets(
    widget.today,
  ).any((p) => p.period == widget.initial.period);

  DateTime _day(String iso) => DateTime.parse(iso);

  Future<void> _pickDay({required bool from}) async {
    final p = _f.period;
    final today = _day(widget.today);
    final v = await pickOmniDate(
      context: context,
      initialDate: _day(from ? p.from : p.to),
      firstDate: from ? DateTime(2000) : _day(p.from),
      lastDate: from ? _day(p.to) : today,
      helpText: from ? 'Từ ngày' : 'Đến ngày',
      quickPicks: false,
    );
    if (v == null || !mounted) return;
    final iso = InventoryFormat.isoDay(v);
    setState(
      () => _f = _f.copyWith(
        period: from ? KhoPeriod(iso, p.to) : KhoPeriod(p.from, iso),
      ),
    );
  }

  Future<void> _pickWarehouse() async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Kho',
      allLabel: 'Tất cả kho',
      options: [
        for (final w in widget.meta.warehouses)
          if (!w.off || w.id == _f.warehouseId) (w.id, w.name),
      ],
      selected: _f.warehouseId,
    );
    if (r != null && mounted) {
      setState(() => _f = _f.copyWith(warehouseId: r.value));
    }
  }

  Future<void> _pickKind() async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Loại hàng',
      allLabel: 'Tất cả',
      options: [for (final k in widget.kinds) (k.id, k.name)],
      selected: _f.kindId,
    );
    if (r != null && mounted) setState(() => _f = _f.copyWith(kindId: r.value));
  }

  @override
  Widget build(BuildContext context) {
    final presets = khoPeriodPresets(widget.today);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final multi = widget.meta.multiWarehouse;
    return OmniSheetBody(
      header: OmniSheetHeader(title: widget.title),
      children: [
        if (widget.period) ...[
          Semantics(
            container: true,
            label: 'Kỳ',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in presets)
                  OmniChoicePill(
                    key: ValueKey('kho-period-${p.period.from}-${p.period.to}'),
                    label: p.label,
                    selected: !_custom && _f.period == p.period,
                    onTap: () => setState(() {
                      _custom = false;
                      _f = _f.copyWith(period: p.period);
                    }),
                  ),
                OmniChoicePill(
                  key: const ValueKey('kho-period-custom'),
                  label: 'Tuỳ chọn khoảng ngày',
                  selected: _custom,
                  onTap: () => setState(() => _custom = true),
                ),
              ],
            ),
          ),
          const SizedBox(height: OmniGroupSection.sheetGap),
        ],
        OmniGroupSection(
          dividerIndent: 16,
          children: [
            if (widget.period && _custom) ...[
              OmniGroupRow(
                key: const ValueKey('kho-period-from'),
                title: 'Từ ngày',
                value: InventoryFormat.dmy(_f.period.from),
                onTap: () => _pickDay(from: true),
              ),
              OmniGroupRow(
                key: const ValueKey('kho-period-to'),
                title: 'Đến ngày',
                value: InventoryFormat.dmy(_f.period.to),
                onTap: () => _pickDay(from: false),
              ),
            ] else if (widget.period)
              OmniGroupRow(
                title: 'Từ · Đến',
                value: _f.period.range,
                chevron: false,
              ),
            if (multi)
              OmniGroupRow(
                key: const ValueKey('kho-report-wh'),
                title: 'Kho',
                value: _f.warehouseId == null
                    ? 'Tất cả kho'
                    : widget.meta.warehouseName(_f.warehouseId) ?? 'Kho',
                onTap: _pickWarehouse,
              ),
            if (widget.kind)
              OmniGroupRow(
                key: const ValueKey('kho-report-kind'),
                title: 'Loại hàng',
                value: _f.kindId == null
                    ? 'Tất cả'
                    : widget.kinds
                              .where((k) => k.id == _f.kindId)
                              .firstOrNull
                              ?.name ??
                          'Loại',
                onTap: _pickKind,
              ),
          ],
        ),
        if (widget.netHint && multi && _f.warehouseId == null) ...[
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              'Tất cả kho: chuyển kho tự triệt tiêu, không tính nhập / xuất',
              style: OmniType.caption.copyWith(color: muted),
            ),
          ),
        ],
        const SizedBox(height: OmniGroupSection.sheetGap),
        FilledButton(
          key: const ValueKey('kho-report-apply'),
          onPressed: () => Navigator.of(context).pop(_f),
          child: const Text('Xem', maxLines: 1),
        ),
      ],
    );
  }
}
