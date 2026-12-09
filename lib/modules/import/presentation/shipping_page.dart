import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/files/file_io.dart';
import '../../../core/nav/shell_tab_routes.dart';
import '../../../core/sheet/sheet_file.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/nk_providers.dart';
import '../domain/nk_format.dart';
import '../domain/nk_reports.dart';
import '../routes.dart';
import 'widgets/nk_nav.dart';

/// Vận chuyển (artifact nk-shipping · nk-ship-lots, duyệt 07/12/2026; web
/// `shipping-page.tsx`, API `GET /nk/reports/shipping`, `nk.read` +
/// `kho.cost`). Chỉ đọc.
///
/// Phân đoạn "Công ty": mỗi công ty vận chuyển (chưa gán = "Chưa ghi") có
/// tổng chi phí vận chuyển, số lô, số món, TB một lô, TB một món. Phân đoạn
/// "Từng lô": chi phí vận chuyển của lô + TB một món; chạm lô mở sheet 5 nhóm
/// phí (Cước biển · Vận chuyển nội địa · Phí cảng, lưu kho bãi · Phí hải quan
/// · Phí dịch vụ, khai báo) + "Chi tiết lô". ⇩ Xuất Excel
/// `van-chuyen-nhap-khau` (đúng cột web).
class NkShippingPage extends ConsumerStatefulWidget {
  const NkShippingPage({super.key});

  @override
  ConsumerState<NkShippingPage> createState() => _NkShippingPageState();
}

class _NkShippingPageState extends ConsumerState<NkShippingPage> {
  int _seg = 0;
  bool _saving = false;

  Future<void> _export(List<NkShipLot> lots) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final bytes = buildXlsx('Vận chuyển', nkShippingExportRows(lots));
      final done = await ref.read(bytesFileSaverProvider)(
        fileName: nkShippingExportFile,
        bytes: bytes,
      );
      if (done && mounted) {
        showOmniToast(
          context,
          'Đã lưu $nkShippingExportFile · ${lots.length} lô',
        );
      }
    } on FileAccessError catch (e) {
      if (mounted) showOmniToast(context, e.message);
    } on Object {
      if (mounted) showOmniToast(context, 'Không lưu được tệp Excel.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(nkPermsProvider);
    final view = ref.watch(nkShippingProvider);
    final lots = view.valueOrNull?.lots ?? const <NkShipLot>[];
    final subPage = !ShellTabRoutes.reachable(context, ImportRoutes.shipping);
    // Header sạch (duyệt 09/12/2026): Xuất Excel cuối hàng phân đoạn.
    final export = perms.reports && lots.isNotEmpty
        ? IconButton(
            key: const ValueKey('nk-ship-export'),
            tooltip: 'Xuất Excel',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            onPressed: _saving ? null : () => _export(lots),
            icon: Icon(
              LucideIcons.download,
              size: OmniIconSize.md,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          )
        : null;
    return Scaffold(
      appBar: OmniAppBar(
        title: 'Vận chuyển',
        showAccount: !subPage,
        fallbackBack: subPage
            ? () => GoRouter.maybeOf(context)?.go(ImportRoutes.trackPath)
            : null,
      ),
      body: OmniFabLayer(
        body: !perms.read
            ? const OmniEmptyState(
                icon: LucideIcons.lock,
                tone: OmniEmptyTone.neutral,
                title: 'Chưa có quyền xem Nhập khẩu',
                message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
              )
            : !perms.cost
            ? const OmniEmptyState(
                key: ValueKey('nk-ship-no-cost'),
                icon: LucideIcons.lock,
                tone: OmniEmptyTone.neutral,
                title: 'Cần quyền xem giá vốn để xem số tiền.',
              )
            : OmniAsyncView<NkShipping>(
                value: view,
                onRetry: () => ref.invalidate(nkShippingProvider),
                loading: const OmniSkeletonList(count: 6, height: 72),
                isEmpty: (v) => v.lots.isEmpty,
                empty: const OmniEmptyState(
                  icon: LucideIcons.ship,
                  title: 'Chưa có chi phí vận chuyển',
                  message:
                      'Khoản chi lô có nhóm Cước biển, Vận chuyển nội địa, '
                      'Phí cảng, Phí hải quan, Phí dịch vụ sẽ được tổng hợp '
                      'ở đây.',
                ),
                data: (v) => _body(context, v, export),
              ),
      ),
    );
  }

  static Widget _withExport(Widget seg, Widget? export) =>
      export == null ? seg : OmniRowActions.trail(seg, [export]);

  Widget _body(BuildContext context, NkShipping v, Widget? export) {
    return RefreshIndicator(
      onRefresh: () => ref.refresh(nkShippingProvider.future),
      child: ListView(
        key: const ValueKey('nk-ship-list'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          OmniFabLayer.listBottom(context, hasFab: false),
        ),
        children: [
          _withExport(
            OmniSegmented(
              key: const ValueKey('nk-ship-seg'),
              labels: const ['Công ty', 'Từng lô'],
              counts: [null, v.lots.length],
              index: _seg,
              onChanged: (i) => setState(() => _seg = i),
            ),
            export,
          ),
          const SizedBox(height: OmniGroupSection.gap),
          if (_seg == 0)
            OmniGroupSection(
              key: const ValueKey('nk-ship-fw'),
              title: 'So sánh công ty vận chuyển',
              dividerIndent: 16,
              children: [
                for (final f in v.forwarders)
                  OmniMoneyRow(
                    key: ValueKey('nk-ship-fw-${f.id ?? 'none'}'),
                    title: f.label,
                    amount: NkFormat.vnd(f.total),
                    subtitle: Text(
                      [
                        [
                          '${NkFormat.number(f.lots)} lô',
                          '${NkFormat.number(f.units)} món',
                          'TB một lô ${f.perLot == null ? '—' : NkFormat.vnd(f.perLot!)}',
                        ].join(' · '),
                        'TB một món ${f.perUnit == null ? '—' : NkFormat.vnd(f.perUnit!)}',
                      ].join('\n'),
                    ),
                    subtitleMaxLines: 4,
                  ),
              ],
            )
          else
            OmniGroupSection(
              key: const ValueKey('nk-ship-lots'),
              title: 'Chi phí vận chuyển từng lô',
              footer:
                  'Chi phí lấy từ các khoản trong Chi phí nhập hàng của lô, '
                  'xếp nhóm theo tên khoản (cước biển, vận chuyển nội địa, '
                  'phí cảng, phí dịch vụ). Khoản không khớp tên nào thì không '
                  'tính ở đây.',
              dividerIndent: 16,
              children: [
                for (final l in v.lots)
                  OmniMoneyRow(
                    key: ValueKey('nk-ship-lot-${l.lotId}'),
                    title: '${l.code} · ${l.forwarderLabel}',
                    amount: nkMoneyOrDash(l.total),
                    subtitle: Text(
                      [
                        if (l.eta case final e?) 'ETA ${NkFormat.dayMonth(e)}',
                        '${NkFormat.number(l.units)} món',
                        'TB một món ${l.perUnit == null ? '—' : NkFormat.vnd(l.perUnit!)}',
                      ].join(' · '),
                    ),
                    subtitleMaxLines: 3,
                    onTap: () => _openLot(context, l),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  /// Sheet 5 nhóm phí của một lô (artifact nk-ship-lots) + "Chi tiết lô".
  Future<void> _openLot(BuildContext context, NkShipLot l) =>
      showOmniSheet<void>(
        context: context,
        builder: (sheet) => OmniSheetBody(
          key: const ValueKey('nk-ship-lot-sheet'),
          header: OmniSheetHeader(
            title: '${l.code} · theo nhóm phí',
            subtitle: [
              l.forwarderLabel,
              '${NkFormat.number(l.units)} món',
              if (l.eta case final e?) 'ETA ${NkFormat.date(e)}',
            ].join(' · '),
          ),
          children: [
            OmniGroupSection(
              children: [
                for (final e in nkShippingCats.entries)
                  OmniGroupRow(
                    key: ValueKey('nk-ship-cat-${e.key}'),
                    title: e.value,
                    value: nkMoneyOrDash(l.byCat[e.key]),
                    chevron: false,
                  ),
                OmniGroupRow(
                  key: const ValueKey('nk-ship-cat-total'),
                  title: 'Tổng',
                  value: nkMoneyOrDash(l.total),
                  chevron: false,
                ),
                OmniGroupRow(
                  title: 'TB một món',
                  value: l.perUnit == null ? '—' : NkFormat.vnd(l.perUnit!),
                  chevron: false,
                ),
              ],
            ),
            if (l.lotId.isNotEmpty)
              OmniGroupSection(
                children: [
                  OmniGroupRow(
                    key: const ValueKey('nk-ship-open-lot'),
                    icon: LucideIcons.package,
                    title: 'Chi tiết lô ${l.code}',
                    onTap: () {
                      Navigator.of(sheet).pop();
                      nkPushSub<void>(context, l.lotId);
                    },
                  ),
                ],
              ),
          ],
        ),
      );
}
