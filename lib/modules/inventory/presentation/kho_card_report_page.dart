import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/nav/shell_bar_inset.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/kho_catalog_providers.dart';
import '../application/kho_providers.dart';
import '../application/kho_report_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_models.dart';
import '../domain/kho_report_models.dart';
import '../routes.dart';
import 'kho_new_goods_item_page.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_catalog_ui.dart';
import 'widgets/kho_ui.dart';
import 'widgets/kho_report_ui.dart';

/// Báo cáo Thẻ kho (KHO-7, artifact kho-card + kho-card-pick +
/// kho-card-ledger; web `reports/card-page.tsx`): chọn một cây hoặc một mã
/// hàng mới, kỳ, kho → sổ chuyển động: tồn đầu kỳ, từng phiếu (± và tồn sau),
/// cộng kỳ nhập · xuất, tồn cuối kỳ. ⋯ Đổi cây / hàng, Xuất Excel (đúng cột
/// web). Dòng phiếu dùng chung [KhoCardLedgerRow] với thẻ kho của mã hàng mới.
class KhoCardReportPage extends ConsumerStatefulWidget {
  const KhoCardReportPage({super.key, this.unitId, this.itemId});

  /// Mở sẵn thẻ của một cây / một mã (`?unit=` / `?item=`).
  final String? unitId;
  final String? itemId;

  @override
  ConsumerState<KhoCardReportPage> createState() => _KhoCardReportPageState();
}

class _KhoCardReportPageState extends ConsumerState<KhoCardReportPage> {
  late KhoCardSubject? _subject = widget.unitId != null
      ? KhoCardSubject.unit(widget.unitId!)
      : widget.itemId != null
      ? KhoCardSubject.item(widget.itemId!)
      : null;
  KhoReportFilter? _filter;
  bool _busy = false;

  KhoReportFilter get filter => _filter ??= KhoReportFilter(
    period: KhoPeriod.thisMonth(ref.read(khoTodayProvider)),
  );

  Future<void> _pick() async {
    final s = await showKhoCardPick(context, items: _subject?.isItem ?? false);
    if (s != null && mounted) setState(() => _subject = s);
  }

  Future<void> _pickFilter(KhoMeta meta) async {
    final r = await showKhoReportFilter(
      context,
      initial: filter,
      today: ref.read(khoTodayProvider),
      meta: meta,
      kinds: const [],
      kind: false,
    );
    if (r != null && mounted) setState(() => _filter = r);
  }

  Future<void> _more(BuildContext anchor, KhoCard? card, KhoMeta meta) async {
    final item = _subject?.isItem ?? false;
    final pick = await showKhoMenu(
      anchor,
      [
        khoMenuEntry(
          'pick',
          LucideIcons.arrowLeftRight,
          item ? 'Đổi hàng' : 'Đổi ${Vocab.unit}',
        ),
        khoMenuEntry(
          'export',
          LucideIcons.fileDown,
          'Xuất Excel',
          enabled: card != null && !_busy,
        ),
      ],
      menuKey: const ValueKey('kho-card-more-menu'),
      label: 'Thêm thao tác Thẻ kho',
    );
    if (!mounted) return;
    if (pick == 'pick') return _pick();
    if (pick != 'export' || card == null) return;
    setState(() => _busy = true);
    final f = filter;
    await khoSaveExcel(
      context,
      ref,
      file: khoCardFileName(f.period.from, f.period.to),
      sheet: 'Thẻ kho',
      rows: khoCardExcelRows(
        card,
        money: ref.read(khoPermsProvider).cost && card.openingValue != null,
        from: f.period.from,
        warehouseName: meta.warehouseName,
        docLabel: (t, l) => meta.docTypes[t] ?? l,
      ),
    );
    if (mounted) setState(() => _busy = false);
  }

  /// Tên + dòng phụ của chủ thể (từ thẻ, không có thì từ cây / mã).
  (String, String?) _title(KhoCard? card, KhoMeta meta) {
    final s = _subject;
    if (s == null) return ('Thẻ kho', null);
    final wh = filter.warehouseId == null
        ? 'Tất cả kho'
        : meta.warehouseName(filter.warehouseId) ?? 'Kho';
    if (s.isItem) {
      final i = ref.watch(khoItemProvider(s.id)).valueOrNull?.item;
      final name = i?.fullName ?? card?.subjectLabel ?? 'Thẻ kho';
      return (
        name,
        [if (i != null && i.code.isNotEmpty) i.code, wh].join(' · '),
      );
    }
    final u = ref.watch(khoUnitProvider(s.id)).valueOrNull?.unit;
    final name = u?.name ?? card?.subjectLabel ?? 'Thẻ kho';
    final serial = u?.serial ?? card?.subjectSerial;
    return (
      name,
      [if (serial != null && serial.isNotEmpty) serial, wh].join(' · '),
    );
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoPermsProvider);
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final subject = _subject;
    final query = subject == null
        ? null
        : (
            subject: subject,
            period: filter.period,
            warehouseId: filter.warehouseId,
          );
    final res = perms.read && query != null
        ? ref.watch(khoCardReportProvider(query))
        : null;
    final card = res?.valueOrNull;
    final (title, subtitle) = _title(card, meta);
    // Header sạch (duyệt 09/12/2026): ⋮ cuối hàng lọc, không trên thanh trên.
    final more = perms.read && subject != null
        ? KhoMoreButton(
            key: const ValueKey('kho-card-more'),
            onOpen: (a) => _more(a, card, meta),
          )
        : null;
    final appBar = khoReportAppBar(
      context,
      title: title,
      subtitle: subtitle,
      routeName: InventoryRoutes.khoCard,
    );
    if (!perms.read) {
      return Scaffold(
        appBar: appBar,
        body: const OmniEmptyState(
          key: ValueKey('kho-card-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền xem Kho',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    if (subject == null) {
      return Scaffold(
        appBar: appBar,
        body: OmniEmptyState(
          key: const ValueKey('kho-card-pick-empty'),
          icon: LucideIcons.notebookTabs,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa chọn hàng',
          message:
              'Chọn một ${Vocab.unit} hoặc một mã hàng mới để xem thẻ kho.',
          actionLabel: 'Chọn hàng',
          onAction: _pick,
        ),
      );
    }
    final cost = perms.cost;
    final word = subject.isItem ? 'chiếc' : Vocab.unit;
    final rows = card?.rows.reversed.toList();

    final List<Widget> body = switch (res!) {
      AsyncValue(:final error?) when card == null => [
        SliverToBoxAdapter(
          child: OmniErrorView(
            error: error,
            onRetry: () => ref.invalidate(khoCardReportProvider(query!)),
          ),
        ),
      ],
      _ when rows == null => [
        const SliverToBoxAdapter(child: InvSkeleton(count: 5, height: 64)),
      ],
      _ => [
        SliverToBoxAdapter(
          child: OmniTotalCard(
            key: const ValueKey('kho-card-hero'),
            label: 'Tồn cuối kỳ',
            trailingLabel: [
              'đầu kỳ ${InventoryFormat.number(card!.openingQty)}',
              if (cost && card.openingValue != null)
                KhoUi.vnd(card.openingValue),
            ].join(' · '),
            amount: '${InventoryFormat.number(card.closingQty)} $word',
            stats: [
              if (cost && card.closingValue != null)
                OmniTotalStat(
                  value: KhoUi.vnd(card.closingValue),
                  label: 'Giá trị cuối kỳ',
                ),
              OmniTotalStat(
                value:
                    '${khoSignedQty(card.inQty)} · '
                    '${khoSignedQty(-card.outQty)}',
                label: 'Cộng kỳ nhập · xuất',
              ),
            ],
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: OmniGroupSection.gap)),
        if (rows.isEmpty)
          const SliverToBoxAdapter(
            child: OmniEmptyState(
              key: ValueKey('kho-card-no-moves'),
              compact: true,
              icon: LucideIcons.fileText,
              title: 'Không có chuyển động trong kỳ.',
            ),
          )
        else
          OmniSliverGroup(
            key: const ValueKey('kho-card-ledger'),
            dividerIndent: 16,
            itemCount: rows.length,
            itemBuilder: (context, i) =>
                KhoCardLedgerRow(row: rows[i], meta: meta, cost: cost),
          ),
        if (card.truncated)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'Sổ trong kỳ quá dài, chỉ hiện 5.000 dòng đầu. Chọn kỳ ngắn hơn.',
                textAlign: TextAlign.center,
                style: OmniType.caption.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
      ],
    };

    return Scaffold(
      appBar: appBar,
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(khoCardReportProvider(query!).future),
        child: CustomScrollView(
          key: const ValueKey('kho-card-scroll'),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                16,
                8,
                16,
                ShellBarInset.coveredBottom(context) + 24,
              ),
              sliver: SliverMainAxisGroup(
                slivers: [
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: OmniPillFilter.height,
                      child: OmniRowActions.trail(
                        Align(
                          alignment: Alignment.centerLeft,
                          child: KhoReportLead(
                            filter: filter,
                            today: ref.watch(khoTodayProvider),
                            scopeLabel: 'Kho',
                            onTap: () => _pickFilter(meta),
                          ),
                        ),
                        [?more],
                      ),
                    ),
                  ),
                  const SliverToBoxAdapter(
                    child: SizedBox(height: OmniGroupSection.gap),
                  ),
                  ...body,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sheet "Xem thẻ kho của" (artifact kho-card-pick; web `SubjectPicker`):
/// Cây | Hàng mới, ô tìm (serial / model hoặc mã / model), danh sách khớp.
/// Trả chủ thể đã chọn, `null` khi đóng.
Future<KhoCardSubject?> showKhoCardPick(
  BuildContext context, {
  bool items = false,
}) => showOmniSheet<KhoCardSubject>(
  context: context,
  builder: (_) => _KhoCardPickSheet(items: items),
);

class _KhoCardPickSheet extends ConsumerStatefulWidget {
  const _KhoCardPickSheet({required this.items});

  final bool items;

  @override
  ConsumerState<_KhoCardPickSheet> createState() => _KhoCardPickSheetState();
}

class _KhoCardPickSheetState extends ConsumerState<_KhoCardPickSheet> {
  late bool _items = widget.items;
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final res = ref.watch(khoCardPickProvider((items: _items, q: _q)));
    final list = res.valueOrNull;
    return OmniSheetBody(
      header: const OmniSheetHeader(title: 'Xem thẻ kho của'),
      children: [
        OmniSegmented(
          key: const ValueKey('kho-card-pick-type'),
          labels: [Vocab.unitCap, 'Hàng mới'],
          index: _items ? 1 : 0,
          onChanged: (i) => setState(() => _items = i == 1),
        ),
        const SizedBox(height: 12),
        OmniSearchField(
          key: ValueKey('kho-card-pick-q-$_items'),
          hint: _items ? 'Mã, model…' : 'Serial, model…',
          onChanged: (v) => setState(() => _q = v.trim()),
        ),
        const SizedBox(height: OmniGroupSection.sheetGap),
        switch (res) {
          AsyncValue(:final error?) when list == null => OmniErrorView(
            error: error,
            onRetry: () =>
                ref.invalidate(khoCardPickProvider((items: _items, q: _q))),
          ),
          _ when list == null => const InvSkeleton(count: 3, height: 56),
          _ when list.isEmpty => const OmniEmptyState(
            compact: true,
            icon: LucideIcons.searchX,
            tone: OmniEmptyTone.neutral,
            title: 'Không tìm thấy.',
          ),
          _ => OmniGroupSection(
            key: const ValueKey('kho-card-pick-list'),
            dividerIndent: 16,
            children: [
              for (final r in list)
                OmniGroupRow(
                  key: ValueKey('kho-card-pick-${r.subject.id}'),
                  title: r.title,
                  subtitle: r.subtitle.isEmpty ? null : r.subtitle,
                  value: r.trailing,
                  chevron: false,
                  onTap: () => Navigator.of(context).pop(r.subject),
                ),
            ],
          ),
        },
      ],
    );
  }
}
