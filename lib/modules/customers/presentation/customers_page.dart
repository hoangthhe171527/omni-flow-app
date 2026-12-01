import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/module/extra_segment.dart';
import '../../../core/search/omni_fold.dart';
import '../../../design/components/components.dart';
import '../../../design/platform/omni_motion_scope.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/permissions/resource_access.dart';
import '../application/customers_providers.dart';
import '../domain/customer.dart';
import '../routes.dart';
import 'widgets/customer_filter_panel.dart';
import 'widgets/customer_quick_create_menu.dart';
import 'widgets/customer_row.dart';

/// Tab Khách: hai đoạn — danh sách khách và (khi có quyền + cờ bật) đoạn Cơ
/// hội. `/customers?seg=co-hoi` mở thẳng đoạn Cơ hội.
class CustomersPage extends ConsumerStatefulWidget {
  const CustomersPage({super.key, this.initialSegment = 0});

  /// 0 = Khách hàng, 1 = Cơ hội.
  final int initialSegment;

  @override
  ConsumerState<CustomersPage> createState() => _CustomersPageState();
}

class _CustomersPageState extends ConsumerState<CustomersPage> {
  final _scrollController = ScrollController();
  final _addCustomerKey = GlobalKey(debugLabel: 'AddCustomerButton');
  bool _filtersOpen = false;
  late int _segment = widget.initialSegment;

  /// Chỉ một dòng mở hàng thao tác nhanh một lúc.
  String? _openId;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(() {
      if (_scrollController.position.extentAfter < 400) {
        ref.read(customerListProvider.notifier).loadMore();
      }
    });
  }

  @override
  void didUpdateWidget(CustomersPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Đường dẫn sâu đổi `?seg=` khi màn đã mở.
    if (oldWidget.initialSegment != widget.initialSegment) {
      _segment = widget.initialSegment;
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _openQuickCreate() async {
    final saved = await showCustomerCreateDialog(context);
    if (saved == null || !mounted) return;
    ref.invalidate(customerListProvider);
    showOmniToast(context, 'Đã thêm ${saved.name}.');
  }

  Future<void> _openFilters({
    required Rect anchor,
    required int segment,
    required List<String> labels,
    required Widget filterContent,
  }) async {
    if (_filtersOpen) return;
    HapticFeedback.selectionClick();
    setState(() => _filtersOpen = true);
    await showCustomerFilterMenu(
      context: context,
      anchor: anchor,
      segment: segment,
      segmentLabels: labels,
      onSegmentChanged: (next) {
        HapticFeedback.selectionClick();
        if (mounted) setState(() => _segment = next);
      },
      filterContent: filterContent,
    );
    if (mounted) setState(() => _filtersOpen = false);
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(customerListProvider);
    final filter = ref.watch(customerFilterProvider);
    final access = ref.watch(customerAccessProvider);

    // Đổi lọc/tìm kiếm là danh sách khác: dòng đang mở không còn nghĩa.
    ref.listen(customerFilterProvider, (_, _) {
      if (_openId != null) setState(() => _openId = null);
    });

    // Đoạn Cơ hội chỉ khi được đọc cơ hội VÀ workspace bật tính năng; không
    // thì không có thanh chọn đoạn, kể cả khi đường dẫn đòi `?seg=co-hoi`.
    final extra = ref.watch(khachExtraSegmentProvider);
    final showSegments = extra != null && extra.visible(ref);
    final segment = showSegments ? _segment.clamp(0, 1) : 0;
    final customerTotal = list.valueOrNull?.pagination.total;
    final labels = [
      customerTotal == null ? 'Khách hàng' : 'Khách hàng · $customerTotal',
      if (showSegments) extra.label(ref),
    ];

    // Thanh tìm chung (01/12/2026): đoạn Khách hàng lọc không dấu tại chỗ
    // trên khách đã tải + hỏi máy chủ; đoạn Cơ hội tự lọc tại chỗ.
    OmniSearchItem<Customer> item(Customer c) => OmniSearchItem<Customer>(
      id: c.id,
      title: c.name,
      subtitle: [c.phone, c.code].where((s) => s.isNotEmpty).join(' · '),
      value: c,
      wordStart: true,
    );
    bool hit(Customer c, String q) =>
        omniMatches(c.name, q, wordStart: true) ||
        omniMatchesAny([c.phone, c.code, c.contactName], q);
    final loaded = list.valueOrNull?.items ?? const <Customer>[];

    return OmniSearchScreen<Customer>(
      key: ValueKey('khach-search-$segment'),
      id: segment == 1 ? 'opportunities' : 'customers',
      onOpen: (it) => context.pushNamed(
        CustomerRoutes.detail,
        pathParameters: {'id': it.id},
      ),
      suggestions: segment == 1
          ? null
          : () => [for (final c in loaded.take(5)) item(c)],
      local: segment == 1
          ? null
          : (q) => [
              OmniSearchGroup('Khách hàng', [
                for (final c in loaded)
                  if (hit(c, q)) item(c),
              ]),
            ],
      remote: segment == 1
          ? null
          : (q) async {
              final found = await ref.read(
                customerQuickSearchProvider(q.trim()).future,
              );
              return [
                OmniSearchGroup('Trên máy chủ', [
                  for (final c in found) item(c),
                ]),
              ];
            },
      child: _scaffold(list, filter, access, segment, extra, labels),
    );
  }

  Widget _scaffold(
    AsyncValue<CustomerListState> list,
    CustomerFilter filter,
    ResourceAccess access,
    int segment,
    ExtraSegment? extra,
    List<String> labels,
  ) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      // Nền xám để thẻ nhóm lồng của danh sách nổi lên.
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: OmniTopBar(
        semanticsTitle: 'Khách',
        bottom: segment == 1
            ? extra!.searchRow(
                _filtersOpen,
                (anchor) => _openFilters(
                  anchor: anchor,
                  segment: segment,
                  labels: labels,
                  filterContent: extra.filterContent(),
                ),
              )
            : CustomerSearchRow(
                filtersOpen: _filtersOpen,
                onOpenFilters: (anchor) => _openFilters(
                  anchor: anchor,
                  segment: segment,
                  labels: labels,
                  filterContent: const CustomerFilterMenuContent(),
                ),
              ),
      ),
      body: OmniTopBarOverlap.wrap(
        child: Builder(
          builder: (context) {
            final topInset = OmniTopBarOverlap.of(context);
            return _SegmentSwitcher(
              segment: segment,
              child: segment == 1
                  // Đoạn Cơ hội có bảng lọc + hàng giai đoạn ở đầu: dời xuống dưới
                  // thanh, không cuộn dưới kính.
                  ? Padding(
                      padding: EdgeInsets.only(top: topInset),
                      child: MediaQuery.removePadding(
                        context: context,
                        removeTop: true,
                        child: OmniTopBarOverlap.wrap(
                          child: extra!.body(false),
                        ),
                      ),
                    )
                  : _customersBody(list, filter, access, topInset),
            );
          },
        ),
      ),
    );
  }

  Widget _customersBody(
    AsyncValue<CustomerListState> list,
    CustomerFilter filter,
    ResourceAccess access,
    double topInset,
  ) {
    // Thêm khách: nút + kính góc phải dưới (rà soát 12/11), không nằm trong ô
    // tìm nữa — ô tìm chỉ còn tìm + lọc.
    return OmniFabLayer(
      key: const ValueKey('khach-seg-khach-hang'),
      fab: access.canCreate
          ? OmniLiquidFab(
              key: _addCustomerKey,
              tooltip: 'Thêm khách',
              onPressed: (_) => _openQuickCreate(),
            )
          : null,
      body: Column(
        children: [
          Expanded(
            child: RefreshIndicator.adaptive(
              edgeOffset: topInset,
              onRefresh: () {
                setState(() => _openId = null);
                return ref.read(customerListProvider.notifier).refresh();
              },
              child: OmniAsyncView(
                value: list,
                onRetry: () => ref.invalidate(customerListProvider),
                isEmpty: (state) => state.items.isEmpty,
                empty: OmniEmptyState(
                  icon: LucideIcons.users,
                  title: filter.search.isEmpty
                      ? 'Chưa có khách hàng'
                      : 'Không tìm thấy khách hàng',
                  message: filter.search.isEmpty
                      ? 'Khách từ hộp thư sẽ tự động xuất hiện ở đây khi được chuyển đổi.'
                      : 'Thử từ khoá khác hoặc bỏ bớt bộ lọc.',
                  actionLabel: access.canCreate ? 'Thêm khách hàng' : null,
                  onAction: _openQuickCreate,
                ),
                data: (state) => ListView.builder(
                  controller: _scrollController,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.only(
                    top: topInset,
                    bottom: OmniFabLayer.listBottom(
                      context,
                      hasFab: access.canCreate,
                    ),
                  ),
                  itemCount: state.items.length + (state.hasMore ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index >= state.items.length) {
                      return const Padding(
                        padding: EdgeInsets.all(OmniSpacing.lg),
                        child: Center(
                          child: SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator.adaptive(
                              strokeWidth: 2,
                            ),
                          ),
                        ),
                      );
                    }
                    final customer = state.items[index];
                    // Nhóm lồng (viomni-apple-uiux.html `.group`): cả danh sách
                    // là một thẻ bo 16 cách mép 16 trên nền xám.
                    const r = Radius.circular(16);
                    final first = index == 0;
                    final last =
                        index == state.items.length - 1 && !state.hasMore;
                    return Padding(
                      padding: EdgeInsets.fromLTRB(16, first ? 8 : 0, 16, 0),
                      child: ClipRRect(
                        borderRadius: BorderRadius.vertical(
                          top: first ? r : Radius.zero,
                          bottom: last ? r : Radius.zero,
                        ),
                        child: CustomerRow(
                          customer: customer,
                          divider: !first,
                          expanded: _openId == customer.id,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(
                              () => _openId = _openId == customer.id
                                  ? null
                                  : customer.id,
                            );
                          },
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Chuyển đoạn: đoạn mới trượt vào 24px từ phía chuyển tới, đoạn cũ trượt ra
/// phía ngược lại. Tắt chuyển động thì đổi ngay.
class _SegmentSwitcher extends StatelessWidget {
  const _SegmentSwitcher({required this.segment, required this.child});

  final int segment;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = OmniMotion.enabled(context);
    final width = MediaQuery.sizeOf(context).width;
    // Đoạn 1 vào từ phải (+), đoạn 0 vào từ trái (-).
    final direction = segment == 1 ? 1.0 : -1.0;
    final shift = width == 0 ? 0.0 : 24 / width;

    return AnimatedSwitcher(
      duration: motion ? const Duration(milliseconds: 250) : Duration.zero,
      switchInCurve: OmniCurves.standard,
      switchOutCurve: OmniCurves.standard,
      layoutBuilder: (current, previous) => Stack(
        children: [
          for (final widget in [...previous, ?current])
            Positioned.fill(child: widget),
        ],
      ),
      transitionBuilder: (child, animation) {
        final incoming = child.key == this.child.key;
        final begin = Offset((incoming ? direction : -direction) * shift, 0);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween(begin: begin, end: Offset.zero).animate(animation),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

/// Huy hiệu trạng thái trên dòng khách: VIP vàng, Mới xanh dương, Ngưng xám.
/// "Đang hoạt động" là trạng thái thường — không cần huy hiệu.
Widget? customerStatusBadge(CustomerStatus status, {bool large = false}) =>
    switch (status) {
      CustomerStatus.vip => OmniBadge(
        label: 'VIP',
        tone: OmniTone.warning,
        icon: large ? Icons.star_rounded : null,
        large: large,
      ),
      CustomerStatus.fresh => OmniBadge(
        label: 'Mới',
        tone: OmniTone.info,
        large: large,
      ),
      CustomerStatus.inactive => OmniBadge(label: 'Ngưng', large: large),
      CustomerStatus.active => null,
    };
