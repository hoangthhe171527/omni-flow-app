import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design/components/components.dart';
import '../../../../security/permissions/access_scope.dart';
import '../../../../security/session/sales_policy.dart';
import '../../../../security/session/session_controller.dart';
import '../../application/customers_providers.dart';
import 'owner_picker_sheet.dart';

/// Hàng tìm của danh sách khách: ô tìm, nút lọc (huy hiệu đếm) và các nút riêng
/// của màn (Thêm khách) xếp sau. Mẫu của `InboxSearchRow`.
class CustomerSearchRow extends ConsumerWidget implements PreferredSizeWidget {
  const CustomerSearchRow({
    super.key,
    required this.filtersOpen,
    required this.onOpenFilters,
    this.trailing = const [],
  });

  final bool filtersOpen;

  /// Nhận khung của nút lọc để menu lọc neo đúng vào nút.
  final ValueChanged<Rect> onOpenFilters;
  final List<Widget> trailing;

  @override
  // Nằm trong viên kính của OmniTopBar: cao 44, lề ngang nhỏ.
  Size get preferredSize => const Size.fromHeight(44);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(customerFilterProvider.select((f) => f.menuCount));

    // Nút lọc nằm trong viên thuốc của ô (thanh tìm chung 01/12/2026).
    final filter = Builder(
      builder: (buttonContext) => _FilterButton(
        open: filtersOpen,
        count: count,
        onTap: () {
          HapticFeedback.selectionClick();
          final box = buttonContext.findRenderObject() as RenderBox?;
          if (box == null || !box.hasSize) return;
          onOpenFilters(box.localToGlobal(Offset.zero) & box.size);
        },
      ),
    );
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          Expanded(child: _SearchField(filter: filter)),
          ...trailing,
        ],
      ),
    );
  }
}

/// Ô tìm của tab Khách. Kết quả do lớp tìm của `OmniSearchScreen` dựng (lọc
/// tại chỗ + máy chủ), nên ô không đổi bộ lọc danh sách — "Huỷ" trả về đúng
/// chỗ cuộn.
class _SearchField extends StatelessWidget {
  const _SearchField({required this.filter});

  final Widget filter;

  @override
  Widget build(BuildContext context) => OmniSearchField(
    key: const Key('customer-search-flat'),
    hint: 'Tên, tên viết tắt, điện thoại',
    debounce: Duration.zero,
    filter: filter,
    onChanged: (_) {},
  );
}

class _FilterButton extends StatelessWidget {
  const _FilterButton({
    required this.open,
    required this.count,
    required this.onTap,
  });

  final bool open;
  final int count;
  final VoidCallback onTap;

  // Nút lọc chung của ô tìm (rà soát 26/11 mục 6): xám khi chưa lọc; đang
  // lọc thì thành viên mực/trắng kèm số — không còn icon xanh + huy hiệu đỏ.
  @override
  Widget build(BuildContext context) => OmniSearchFilterButton(
    onPressed: onTap,
    activeFilters: count,
    open: open,
    semanticsLabel: 'Bộ lọc',
    countKey: const Key('customer-filter-count'),
  );
}

/// Mở bộ lọc tại đúng nút đã chạm, cùng ngôn ngữ tương tác với menu avatar.
///
/// Bảng lọc thống nhất (duyệt 26/11/2026, rà soát mục 7): đầu "Lọc" + "Đặt
/// lại", thanh chọn "Khách hàng / Cơ hội" ([OmniSegmented]) ngay dưới, rồi
/// nhóm "HIỂN THỊ" với các chip viên mực đặc — bỏ danh sách dấu ✓ xanh. Đóng
/// bằng chạm ra ngoài.
Future<void> showCustomerFilterMenu({
  required BuildContext context,
  required Rect anchor,
  required int segment,
  required List<String> segmentLabels,
  required ValueChanged<int> onSegmentChanged,
  required Widget filterContent,
}) => showOmniAnchoredMenu<void>(
  context: context,
  anchor: anchor,
  width: 320,
  menuKey: const Key('customer-filter-menu'),
  semanticsLabel: 'Bộ lọc khách hàng',
  builder: (menuContext) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _FilterMenuHeader(segment: segment),
      if (segmentLabels.length > 1)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
          child: OmniSegmented(
            labels: segmentLabels,
            index: segment,
            onChanged: (i) {
              if (i == segment) return;
              Navigator.of(menuContext).pop();
              onSegmentChanged(i);
            },
          ),
        ),
      if (segment == 1)
        const OmniFilterGroupLabel(
          title: 'Hiển thị',
          padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
        ),
      filterContent,
      const SizedBox(height: 8),
    ],
  ),
);

/// Đầu bảng: "Lọc" + "Đặt lại" (bỏ hạng và người phụ trách đang lọc). Đoạn Cơ
/// hội có bộ lọc riêng ở dải giai đoạn nên nút mờ.
class _FilterMenuHeader extends ConsumerWidget {
  const _FilterMenuHeader({required this.segment});

  final int segment;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(customerFilterProvider.select((f) => f.menuCount));
    return OmniFilterHeader(
      resetKey: const Key('customer-filter-reset'),
      onReset: segment == 0 && count > 0
          ? ref.read(customerFilterProvider.notifier).clearMenu
          : null,
    );
  }
}

/// Viên lọc theo loại khách và công nợ, dưới ô tìm. Số là số khách của viên.
class CustomerQuickPills extends ConsumerWidget implements PreferredSizeWidget {
  const CustomerQuickPills({super.key});

  @override
  Size get preferredSize => const Size.fromHeight(OmniPillFilter.height);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quick = ref.watch(customerFilterProvider.select((f) => f.quick));
    final counts = ref.watch(customerCountsProvider).valueOrNull;
    return OmniPillFilter(
      key: const Key('customer-quick-pills'),
      items: [
        for (final q in CustomerQuickFilter.values)
          OmniPillFilterItem(
            q.label,
            tally: counts?[q.wire],
            key: ValueKey('customer-pill-${q.name}'),
          ),
      ],
      index: quick.index,
      onChanged: (i) => ref
          .read(customerFilterProvider.notifier)
          .setQuick(CustomerQuickFilter.values[i]),
    );
  }
}

/// Nội dung lọc riêng của danh sách khách trong popover chung của tab: Hạng,
/// và Phụ trách khi người xem thấy khách của người khác.
class CustomerFilterMenuContent extends ConsumerWidget {
  const CustomerFilterMenuContent({super.key});

  Future<void> _pickOwner(BuildContext context, WidgetRef ref) async {
    final owner = ref.read(customerFilterProvider).owner;
    final picked = await showOwnerPicker(
      context,
      currentId: owner?.id,
      clearLabel: 'Mọi người',
    );
    if (picked == null) return;
    ref.read(customerFilterProvider.notifier).setOwner(switch (picked) {
      (id: final id?, name: final name) => (id: id, name: name ?? ''),
      _ => null,
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(customerFilterProvider);
    final controller = ref.read(customerFilterProvider.notifier);
    final tiers = ref.watch(salesPolicyProvider.select((p) => p.customerTiers));
    final sharedPool = ref.watch(
      salesPolicyProvider.select((p) => p.isSharedCustomerPool),
    );
    final ownOnly =
        ref.watch(customerAccessProvider).readScope == AccessScope.own;
    final me = ref.watch(sessionProvider.select((s) => s.user?.id));
    final owner = filter.owner;
    final customFields =
        ref.watch(customerCustomFieldsProvider).valueOrNull ?? const [];
    final filterableFields = [
      for (final f in customFields)
        if (f.filterable && f.type == 'select' && f.options.isNotEmpty) f,
    ];

    Widget group(String title, List<Widget> pills) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        OmniFilterGroupLabel(
          title: title,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(spacing: 8, runSpacing: 6, children: pills),
        ),
      ],
    );

    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 420),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (tiers.isNotEmpty)
              group('Hạng', [
                OmniFilterPill(
                  label: 'Mọi hạng',
                  selected: filter.tier == null,
                  onTap: () => controller.setTier(null),
                ),
                for (final t in tiers)
                  OmniFilterPill(
                    key: ValueKey('customer-filter-tier-${t.code}'),
                    label: t.name,
                    selected: filter.tier == t.code,
                    onTap: () => controller.setTier(t.code),
                  ),
              ]),
            if (!ownOnly && !sharedPool)
              group('Phụ trách', [
                OmniFilterPill(
                  label: 'Mọi người',
                  selected: owner == null,
                  onTap: () => controller.setOwner(null),
                ),
                if (me != null)
                  OmniFilterPill(
                    key: const ValueKey('customer-filter-mine'),
                    label: 'Của tôi',
                    selected: owner?.id == me,
                    onTap: () => controller.setOwner((id: me, name: 'Của tôi')),
                  ),
                OmniFilterPill(
                  key: const ValueKey('customer-filter-owner'),
                  label: owner == null || owner.id == me
                      ? 'Chọn người…'
                      : owner.name,
                  selected: owner != null && owner.id != me,
                  onTap: () => _pickOwner(context, ref),
                ),
              ]),
            group('Dữ liệu', [
              OmniFilterPill(
                key: const ValueKey('customer-filter-missing-info'),
                label: 'Thiếu thông tin',
                selected: filter.missingInfo,
                onTap: () => controller.setMissingInfo(!filter.missingInfo),
              ),
            ]),
            group('Sắp xếp', [
              for (final s in CustomerSort.values)
                OmniFilterPill(
                  key: ValueKey('customer-filter-sort-${s.name}'),
                  label: s.label,
                  selected: filter.sort == s,
                  onTap: () => controller.setSort(filter.sort == s ? null : s),
                ),
            ]),
            for (final cf in filterableFields)
              group(cf.label, [
                OmniFilterPill(
                  label: 'Tất cả',
                  selected: !filter.extraFilters.containsKey(cf.key),
                  onTap: () => controller.setExtraFilter(cf.key, null),
                ),
                for (final opt in cf.options)
                  OmniFilterPill(
                    key: ValueKey('customer-filter-extra-${cf.key}-$opt'),
                    label: opt,
                    selected: filter.extraFilters[cf.key] == opt,
                    onTap: () => controller.setExtraFilter(
                      cf.key,
                      filter.extraFilters[cf.key] == opt ? null : opt,
                    ),
                  ),
              ]),
          ],
        ),
      ),
    );
  }
}
