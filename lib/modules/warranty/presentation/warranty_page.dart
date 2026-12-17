import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/network/paged_list.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../inventory/inventory.dart';
import '../application/warranty_providers.dart';
import '../domain/warranty.dart';
import 'widgets/create_claim_sheet.dart';
import 'widgets/open_claim.dart';
import 'widgets/unit_sheet.dart';
import 'widgets/warranty_ui.dart';

/// Bảo hành (artifact đợt 4, duyệt 17/12/2026): đàn đã bán kèm hạn bảo hành,
/// và các yêu cầu bảo hành theo trạng thái.
class WarrantyPage extends ConsumerStatefulWidget {
  const WarrantyPage({super.key, this.claims = false});

  /// Mở thẳng đoạn "Yêu cầu bảo hành" (`?view=claims`).
  final bool claims;

  @override
  ConsumerState<WarrantyPage> createState() => _WarrantyPageState();
}

class _WarrantyPageState extends ConsumerState<WarrantyPage> {
  late bool _claims = widget.claims;
  UnitTab _unitTab = UnitTab.all;
  ClaimTab _claimTab = ClaimTab.all;
  String _unitQ = '';
  String _claimQ = '';
  String? _techId;

  /// Số đếm gần nhất của từng đoạn: đổi viên lọc không làm số biến mất trong
  /// lúc tải.
  Map<String, int> _unitCounts = const {};
  Map<String, int> _claimCounts = const {};

  Future<void> _filterTech() async {
    final List<Technician> techs;
    try {
      techs = await ref.read(techniciansProvider.future);
    } catch (e) {
      if (mounted) InvUi.toast(context, InvUi.error(e));
      return;
    }
    if (!mounted) return;
    final picked = await showInvOptions<String>(
      context: context,
      title: 'Thợ',
      allLabel: 'Mọi thợ',
      selected: _techId,
      options: [for (final t in techs) (t.id, t.name)],
    );
    if (picked != null && mounted) setState(() => _techId = picked.value);
  }

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(warrantyAccessProvider);
    final summary = ref.watch(warrantySummaryProvider).valueOrNull;
    final list = [
      SliverToBoxAdapter(
        child: OmniSegmented(
          key: const ValueKey('warranty-view'),
          labels: ['${Vocab.goodsCap} đã bán', 'Yêu cầu bảo hành'],
          index: _claims ? 1 : 0,
          onChanged: (i) => setState(() => _claims = i == 1),
        ),
      ),
      ...(_claims ? _claimSlivers(summary) : _unitSlivers(summary)),
    ];

    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: OmniAppBar(
        title: 'Bảo hành',
        bottom: _claims
            ? OmniSearchBottom(
                key: const ValueKey('warranty-search-claims'),
                hint: 'Mã, ${Vocab.unit}, khách, lỗi',
                initialValue: _claimQ,
                onChanged: (v) => setState(() => _claimQ = v.trim()),
                onFilter: access.manage ? _filterTech : null,
                activeFilters: _techId == null ? 0 : 1,
                filterKey: const ValueKey('warranty-filter'),
              )
            : OmniSearchBottom(
                key: const ValueKey('warranty-search-units'),
                hint: 'Model, số serial, khách',
                initialValue: _unitQ,
                onChanged: (v) => setState(() => _unitQ = v.trim()),
              ),
      ),
      body: OmniFabLayer(
        fab: access.write
            ? OmniLiquidFab(
                key: const ValueKey('warranty-create'),
                tooltip: 'Tạo yêu cầu bảo hành',
                onPressed: (_) => createClaim(context),
              )
            : null,
        body: OmniTopBarOverlap.wrap(
          child: Builder(
            builder: (context) {
              final topInset = OmniTopBarOverlap.of(context);
              return RefreshIndicator(
                edgeOffset: topInset,
                onRefresh: () async {
                  refreshWarranty(ref);
                  await ref
                      .read(warrantySummaryProvider.future)
                      .then((_) {}, onError: (_) {});
                },
                child: CustomScrollView(
                  key: ValueKey('warranty-scroll-$_claims'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        topInset + 4,
                        16,
                        OmniFabLayer.listBottom(context, hasFab: access.write),
                      ),
                      sliver: SliverMainAxisGroup(
                        slivers: [
                          for (final (i, s) in list.indexed) ...[
                            if (i > 0)
                              const SliverToBoxAdapter(
                                child: SizedBox(height: OmniGroupSection.gap),
                              ),
                            s,
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  List<Widget> _unitSlivers(WarrantySummary? s) {
    final provider = warrantyUnitsProvider((
      tab: _unitTab,
      q: _unitQ,
      customerId: null,
    ));
    final res = ref.watch(provider);
    if (res.valueOrNull case final data?) _unitCounts = data.counts;
    return [
      SliverToBoxAdapter(
        child: OmniPillFilter(
          key: const ValueKey('warranty-unit-tabs'),
          padding: EdgeInsets.zero,
          items: [
            for (final t in UnitTab.values)
              OmniPillFilterItem(t.label, tally: _unitCounts[t.wire]),
          ],
          index: _unitTab.index,
          onChanged: (i) => setState(() => _unitTab = UnitTab.values[i]),
        ),
      ),
      if (s != null && s.sold > 0)
        SliverToBoxAdapter(
          child: OmniStatStrip(
            key: const ValueKey('warranty-summary'),
            stats: [
              OmniGridStat(
                label: 'Còn bảo hành',
                value: '${s.covered}',
                hint: s.soon > 0 ? '${s.soon} gần hết' : null,
              ),
              OmniGridStat(label: 'Yêu cầu mới', value: '${s.fresh}'),
              OmniGridStat(
                label: 'Đang xử lý',
                value: '${s.inProgress}',
                hint: s.late > 0 ? '${s.late} quá hẹn' : null,
                tone: s.late > 0 ? OmniTone.danger : OmniTone.neutral,
              ),
            ],
          ),
        ),
      ..._rows(
        res: res,
        onRetry: () => ref.invalidate(provider),
        onMore: () => ref.read(provider.notifier).loadMore(),
        empty: _empty(
          none: 'Chưa có ${Vocab.goods} nào đã giao',
          icon: LucideIcons.shieldCheck,
          noMatch: 'Không có ${Vocab.unit} nào khớp',
          searching: _unitQ.isNotEmpty,
          clear: _unitTab == UnitTab.all
              ? null
              : () => setState(() => _unitTab = UnitTab.all),
        ),
        title: (n) => '$n ${Vocab.unit}',
        trailing: 'Bảo hành đến',
        row: (u) => WarrantyUnitRow(
          key: ValueKey('warranty-unit-${u.id}'),
          unit: u,
          onTap: () => showWarrantyUnitSheet(context, u),
        ),
      ),
    ];
  }

  List<Widget> _claimSlivers(WarrantySummary? s) {
    final provider = warrantyClaimsProvider((
      tab: _claimTab,
      q: _claimQ,
      assigneeId: _techId,
    ));
    final res = ref.watch(provider);
    if (res.valueOrNull case final data?) _claimCounts = data.counts;
    final fee = s?.feeMonth;
    return [
      SliverToBoxAdapter(
        child: OmniPillFilter(
          key: const ValueKey('warranty-claim-tabs'),
          padding: EdgeInsets.zero,
          items: [
            for (final t in ClaimTab.values)
              OmniPillFilterItem(t.label, tally: _claimCounts[t.wire]),
          ],
          index: _claimTab.index,
          onChanged: (i) => setState(() => _claimTab = ClaimTab.values[i]),
        ),
      ),
      ..._rows(
        res: res,
        onRetry: () => ref.invalidate(provider),
        onMore: () => ref.read(provider.notifier).loadMore(),
        empty: _empty(
          none: 'Chưa có yêu cầu bảo hành',
          icon: LucideIcons.wrench,
          noMatch: 'Không có yêu cầu nào khớp',
          searching: _claimQ.isNotEmpty,
          clear: _claimTab == ClaimTab.all && _techId == null
              ? null
              : () => setState(() {
                  _claimTab = ClaimTab.all;
                  _techId = null;
                }),
        ),
        title: (n) => '$n yêu cầu',
        trailing: fee == null ? null : 'Phí thợ tháng này ${InvUi.vnd(fee)}',
        row: (c) => WarrantyClaimRow(
          key: ValueKey('warranty-claim-${c.id}'),
          claim: c,
          onTap: () => openWarrantyClaim(context, c.id),
        ),
      ),
    ];
  }

  /// [clear] khác null = đang lọc, có nút "Bỏ lọc".
  Widget _empty({
    required String none,
    required IconData icon,
    required String noMatch,
    required bool searching,
    required VoidCallback? clear,
  }) => !searching && clear == null
      ? OmniEmptyState(compact: true, icon: icon, title: none)
      : OmniEmptyState.filtered(
          title: noMatch,
          actionLabel: clear == null ? null : 'Bỏ lọc',
          onAction: clear,
        );

  List<Widget> _rows<T>({
    required AsyncValue<PagedListState<T>> res,
    required VoidCallback onRetry,
    required VoidCallback onMore,
    required Widget empty,
    required String Function(int total) title,
    required String? trailing,
    required Widget Function(T row) row,
  }) {
    final data = res.valueOrNull;
    if (data == null) {
      return [
        SliverToBoxAdapter(
          child: res.hasError
              ? OmniErrorView(error: InvUi.error(res.error!), onRetry: onRetry)
              : const InvSkeleton(count: 5, height: 72),
        ),
      ];
    }
    if (data.rows.isEmpty) return [SliverToBoxAdapter(child: empty)];
    return [
      OmniSliverGroup(
        key: const ValueKey('warranty-rows'),
        title: title(data.total),
        trailingTitle: trailing == null
            ? null
            // Chữ cỡ lớn: xuống dòng thay vì tràn khỏi đầu nhóm.
            : ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * .6,
                ),
                child: Text(
                  trailing,
                  textAlign: TextAlign.end,
                  style: OmniType.caption.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontFeatures: OmniType.tabular,
                  ),
                ),
              ),
        dividerIndent: 14,
        itemCount: data.rows.length,
        itemBuilder: (context, i) => row(data.rows[i]),
      ),
      if (data.hasMore)
        SliverToBoxAdapter(
          child: OmniLoadMoreTail(
            key: const ValueKey('warranty-load-more'),
            failed: data.loadFailed,
            onLoad: onMore,
          ),
        ),
    ];
  }
}
