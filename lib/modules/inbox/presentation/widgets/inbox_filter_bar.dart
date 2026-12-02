import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design/components/components.dart';
import '../../application/inbox_providers.dart';
import '../../domain/inbox_filter.dart';
import '../inbox_page.dart';

/// Hàng tìm kiếm của hộp thư: ô tìm và nút bộ lọc có huy hiệu đếm.
///
/// Bộ lọc không còn là một dải chip luôn hiện; nút mở nó thành menu neo tại
/// nút ([showInboxFilterMenu]).
class InboxSearchRow extends ConsumerWidget implements PreferredSizeWidget {
  const InboxSearchRow({
    super.key,
    required this.filtersOpen,
    required this.onOpenFilters,
  });

  final bool filtersOpen;
  final ValueChanged<Rect> onOpenFilters;

  @override
  // Nằm trong viên kính của OmniTopBar: cao 44, lề ngang nhỏ.
  Size get preferredSize => const Size.fromHeight(44);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(inboxFilterProvider.select((f) => f.menuCount));

    // Nút lọc nằm trong viên thuốc của ô (thanh tìm chung 01/12/2026).
    return _SearchField(
      filter: Builder(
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
      ),
    );
  }
}

/// Ô tìm chuẩn (Chuẩn Mobile UI — SearchBar) theo bộ lọc hộp thư. "Xoá bộ
/// lọc" đặt lại cả khi `search` vốn rỗng (còn lượt gõ đang chờ) — ô được dựng
/// lại theo mỗi lần đặt lại để không giữ chữ cũ.
class _SearchField extends ConsumerWidget {
  const _SearchField({required this.filter});

  final Widget filter;

  @override
  Widget build(BuildContext context, WidgetRef ref) => KeyedSubtree(
    key: ValueKey(ref.watch(inboxFilterResetsProvider)),
    child: OmniSearchField(
      key: const Key('inbox-search-flat'),
      hint: 'Tìm khách, tin nhắn…',
      filter: filter,
      debounce: const Duration(milliseconds: 300),
      value: ref.watch(inboxFilterProvider.select((f) => f.search)),
      onChanged: ref.read(inboxFilterProvider.notifier).setSearch,
    ),
  );
}

/// Nút lọc phẳng 44×44, huy hiệu đỏ đếm số bộ lọc đang bật.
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
    countKey: const Key('inbox-filter-count'),
  );
}

/// Bộ lọc Hộp thư mở cạnh nút giống bộ lọc Khách: không đẩy danh sách xuống,
/// không làm header đổi chiều cao và vẫn giữ toàn bộ tiêu chí tại chỗ.
///
/// Bảng lọc thống nhất (duyệt 26/11/2026): đầu "Lọc" + "Đặt lại", nhãn nhóm
/// chữ HOA, lựa chọn là chip viên mực đặc. Đóng bằng chạm ra ngoài.
Future<void> showInboxFilterMenu({
  required BuildContext context,
  required Rect anchor,
}) => showOmniAnchoredMenu<void>(
  context: context,
  anchor: anchor,
  width: 344,
  menuKey: const Key('inbox-filter-menu'),
  semanticsLabel: 'Bộ lọc hộp thư',
  builder: (_) => const Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [_InboxFilterMenuHeader(), _PanelBody()],
  ),
);

class _InboxFilterMenuHeader extends ConsumerWidget {
  const _InboxFilterMenuHeader();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(inboxFilterProvider.select((f) => f.menuCount));
    // "Đặt lại" luôn ở chỗ cũ, mờ khi chưa bật bộ lọc nào.
    return OmniFilterHeader(
      resetKey: const Key('inbox-filter-clear'),
      onReset: count > 0
          ? ref.read(inboxFilterProvider.notifier).clearMenuFilters
          : null,
    );
  }
}

/// Viên lọc nhanh của Hộp thư theo quyền xem người phụ trách: "Tất cả ·
/// Chưa đọc · Của tôi" (Của tôi = giao cho tôi, `assignee` = tôi). "Chưa gán"
/// ở trong nút phễu.
List<(InboxQuickFilter, String)> inboxQuickSegments(bool showsAssignee) => [
  (InboxQuickFilter.all, 'Tất cả'),
  (InboxQuickFilter.unread, 'Chưa đọc'),
  if (showsAssignee) (InboxQuickFilter.mine, 'Của tôi'),
];

/// Hàng viên lọc nhanh dưới ô tìm Hộp thư (duyệt 02/12/2026). Chỉ "Chưa đọc"
/// có số (facet `unread`). Đang lọc bằng mục trong phễu (Khẩn, Chưa gán…) thì
/// không viên nào sáng.
class InboxQuickPills extends ConsumerWidget implements PreferredSizeWidget {
  const InboxQuickPills({super.key});

  @override
  Size get preferredSize => const Size.fromHeight(OmniPillFilter.height);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quick = ref.watch(inboxFilterProvider.select((f) => f.quick));
    final access = ref.watch(inboxAccessProvider);
    final unread = ref.watch(inboxFacetsProvider).valueOrNull?.unread ?? 0;
    final items = inboxQuickSegments(access.showsAssigneeFilter);
    return OmniPillFilter(
      key: const Key('inbox-quick-pills'),
      items: [
        for (final (f, label) in items)
          OmniPillFilterItem(
            label,
            count: f == InboxQuickFilter.unread ? unread : null,
            key: ValueKey('inbox-pill-${f.name}'),
          ),
      ],
      index: items.indexWhere((e) => e.$1 == quick),
      onChanged: (i) =>
          ref.read(inboxFilterProvider.notifier).setQuick(items[i].$1),
    );
  }
}

class _PanelBody extends ConsumerWidget {
  const _PanelBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(inboxFilterProvider);
    final controller = ref.read(inboxFilterProvider.notifier);
    final facets = ref.watch(inboxFacetsProvider).valueOrNull;
    final access = ref.watch(inboxAccessProvider);

    final hasChannelList = facets != null && facets.channels.isNotEmpty;
    final channels = [
      for (final channel in inboxChannelOrder)
        if (!hasChannelList ||
            facets.channels[channel.slug] != null ||
            filter.channel == channel)
          channel,
    ];

    // Nhãn theo facet (nhiều hội thoại nhất trước), giữ nhãn đang chọn.
    final labelCounts = [...?facets?.labels.entries]
      ..sort((a, b) => b.value.compareTo(a.value));
    final labels = [for (final e in labelCounts.take(12)) e.key];
    if (filter.label != null && !labels.contains(filter.label)) {
      labels.add(filter.label!);
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (channels.isNotEmpty) ...[
            _FilterSection(
              key: const Key('inbox-filter-section-channel'),
              label: 'Kênh',
              child: Wrap(
                spacing: 8,
                children: [
                  for (final channel in channels)
                    _ChoiceChip(
                      label: channel.meta.short,
                      selected: filter.channel == channel,
                      onTap: () => controller.setChannel(
                        filter.channel == channel ? null : channel,
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (labels.isNotEmpty)
            _FilterSection(
              key: const Key('inbox-filter-section-label'),
              label: 'Nhãn',
              child: Wrap(
                spacing: 8,
                children: [
                  for (final label in labels)
                    _ChoiceChip(
                      label: label,
                      selected: filter.label == label,
                      onTap: () => controller.setLabel(
                        filter.label == label ? null : label,
                      ),
                    ),
                ],
              ),
            ),
          _FilterSection(
            key: const Key('inbox-filter-section-state'),
            label: 'Tình trạng',
            child: Wrap(
              spacing: 8,
              children: [
                if (access.showsAssigneeFilter)
                  _ChoiceChip(
                    key: const ValueKey('inbox-filter-quick-unassigned'),
                    label: InboxQuickFilter.unassigned.label,
                    selected: filter.quick == InboxQuickFilter.unassigned,
                    onTap: () => controller.setQuick(
                      filter.quick == InboxQuickFilter.unassigned
                          ? InboxQuickFilter.all
                          : InboxQuickFilter.unassigned,
                    ),
                  ),
                _ChoiceChip(
                  label: 'Khẩn',
                  selected: filter.quick == InboxQuickFilter.urgent,
                  onTap: () => controller.setQuick(
                    filter.quick == InboxQuickFilter.urgent
                        ? InboxQuickFilter.all
                        : InboxQuickFilter.urgent,
                  ),
                ),
                _ChoiceChip(
                  label: 'Đã lưu trữ',
                  selected: filter.quick == InboxQuickFilter.closed,
                  onTap: () => controller.setQuick(
                    filter.quick == InboxQuickFilter.closed
                        ? InboxQuickFilter.all
                        : InboxQuickFilter.closed,
                  ),
                ),
                // Đường duy nhất tới "Bỏ chặn": hội thoại đã chặn ẩn khỏi
                // mọi danh sách khác. Không có số vì facet không đếm mục chặn.
                if (access.canBlock)
                  _ChoiceChip(
                    label: InboxQuickFilter.blocked.label,
                    selected: filter.quick == InboxQuickFilter.blocked,
                    onTap: () => controller.setQuick(
                      filter.quick == InboxQuickFilter.blocked
                          ? InboxQuickFilter.all
                          : InboxQuickFilter.blocked,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterSection extends StatelessWidget {
  const _FilterSection({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Nhãn nhóm chữ HOA 12/700 xám (bảng lọc thống nhất).
        OmniFilterGroupLabel(title: label),
        child,
      ],
    ),
  );
}

/// Chip lựa chọn: viên mực đặc [OmniFilterPill] (duyệt 26/11/2026) — chọn =
/// nền mực chữ trắng (tối: nền trắng chữ đen), chưa chọn = nền xám nhạt. Viên
/// tự có vùng chạm 44.
class _ChoiceChip extends StatelessWidget {
  const _ChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) =>
      OmniFilterPill(label: label, selected: selected, onTap: onTap);
}
