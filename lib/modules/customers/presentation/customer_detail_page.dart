import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../design/components/components.dart';
import '../../../design/platform/omni_motion_scope.dart';
import '../../../design/tokens/tokens.dart';
import '../../../core/module/customer_opportunities_section.dart';
import '../../../core/module/customer_units_section.dart';
import '../../../security/permissions/access_scope.dart';
import '../../../security/session/sales_policy.dart';
import '../../../security/session/session_controller.dart';
import '../../inventory/routes.dart';
import '../../tasks/domain/task_permissions.dart';
import '../application/customer_editor.dart';
import '../application/customers_providers.dart';
import '../domain/customer.dart';
import '../domain/customer_field.dart';
import '../routes.dart';
import 'widgets/customer_activity_list.dart';
import 'widgets/customer_head.dart';
import 'widgets/customer_money_card.dart';
import 'widgets/customer_overview.dart';
import 'widgets/customer_tier_section.dart';
import 'widgets/merge_customer_sheet.dart';
import 'widgets/owner_picker_sheet.dart';
import 'widgets/tag_picker_sheet.dart';

enum _Tab { overview, units, activity, opportunities }

/// Hồ sơ khách: khối đầu (avatar, tên, bốn nút), thẻ nợ và doanh số, thanh
/// đoạn Tổng quan / Đàn đã mua / Hoạt động / Cơ hội; "Báo giá" và "Tạo đơn" ghim đáy. Trường
/// liên hệ sửa tại chỗ, chỉ một dòng ở chế độ sửa tại một thời điểm.
class CustomerDetailPage extends ConsumerStatefulWidget {
  const CustomerDetailPage({super.key, required this.customerId});

  final String customerId;

  @override
  ConsumerState<CustomerDetailPage> createState() => _CustomerDetailPageState();
}

class _CustomerDetailPageState extends ConsumerState<CustomerDetailPage> {
  _Tab _tab = _Tab.overview;

  /// Trường đang ở chế độ sửa (null = không có).
  CustomerField? _editing;

  /// Bản máy chủ vừa trả sau khi lưu, hiện ngay trong lúc tải lại hồ sơ.
  Customer? _saved;

  /// Bản tải từ máy chủ mà [_saved] được ghi đè lên; hồ sơ tải lại là một
  /// đối tượng khác nên [_saved] tự hết hiệu lực (không cần xoá trong build).
  Customer? _savedBase;

  /// Bản hồ sơ đang hiển thị lấy từ máy chủ (gán trong build, không setState).
  Customer? _lastLoaded;

  String get _id => widget.customerId;

  void _beginEdit(CustomerField field) {
    if (_editing != field) setState(() => _editing = field);
  }

  /// Chỉ đóng khi dòng gọi đúng là dòng đang mở: dòng cũ báo đóng muộn không
  /// được đóng dòng mới.
  void _endEdit(CustomerField field) {
    if (_editing == field) setState(() => _editing = null);
  }

  void _invalidateDetail({required bool activity, required bool opps}) {
    ref.invalidate(customerProvider(_id));
    ref.invalidate(customerSummaryProvider(_id));
    if (activity) ref.invalidate(customerActivityProvider(_id));
    ref
        .read(customerUnitsSectionProvider)
        ?.invalidate(ProviderScope.containerOf(context), _id);
    if (opps) {
      ref
          .read(customerOpportunitiesSectionProvider)
          ?.invalidate(ProviderScope.containerOf(context), _id);
    }
  }

  Future<void> _refresh({required bool activity, required bool opps}) async {
    _invalidateDetail(activity: activity, opps: opps);
    try {
      await ref.read(customerProvider(_id).future);
    } catch (_) {
      // Lỗi hiện qua chính provider; kéo-để-làm-mới chỉ cần kết thúc.
    }
  }

  /// Ghi MỘT trường. Bắt `messenger`/`router`/`container` TRƯỚC `await`: sau đó
  /// trang có thể đã đóng.
  Future<void> _save(
    Customer c,
    CustomerField f,
    Object? v, {
    required bool activity,
    required bool opps,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final container = ProviderScope.containerOf(context);
    final saved = await container.read(customerEditorProvider).save(c, f, v);
    final me = container.read(sessionProvider).user?.id;
    final ownScope =
        container.read(customerAccessProvider).readScope == AccessScope.own;
    if (f == CustomerField.owner && ownScope && saved.ownerId != me) {
      // Không còn quyền đọc hồ sơ này.
      if (router.canPop()) {
        router.pop();
      } else {
        router.go('/customers');
      }
      showOmniToast(
        null,
        'Đã giao khách cho ${saved.ownerName ?? 'người khác'}.',
        messenger: messenger,
      );
      return;
    }
    container.invalidate(customerProvider(c.id));
    container.invalidate(customerSummaryProvider(c.id));
    if (activity) container.invalidate(customerActivityProvider(c.id));
    if (opps) {
      container
          .read(customerOpportunitiesSectionProvider)
          ?.invalidate(container, c.id);
    }
    if (mounted) {
      setState(() {
        _saved = saved;
        _savedBase = _lastLoaded;
      });
    }
  }

  Future<void> _savePicked(
    Customer c,
    CustomerField f,
    Object? v, {
    required bool activity,
    required bool opps,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _save(c, f, v, activity: activity, opps: opps);
    } catch (_) {
      showOmniToast(null, 'Không lưu được.', messenger: messenger);
    }
  }

  Future<void> _pickOwner(
    Customer c, {
    required bool activity,
    required bool opps,
  }) async {
    setState(() => _editing = null);
    final picked = await showOwnerPicker(
      context,
      currentId: c.ownerId,
      currentName: c.ownerName,
    );
    if (picked == null || !mounted) return;
    await _savePicked(
      c,
      CustomerField.owner,
      picked,
      activity: activity,
      opps: opps,
    );
  }

  Future<void> _transferOwner(
    Customer c, {
    required bool activity,
    required bool opps,
  }) async {
    setState(() => _editing = null);
    final picked = await showOwnerPicker(
      context,
      currentId: c.ownerId,
      currentName: c.ownerName,
    );
    final targetId = picked?.id;
    if (targetId == null || targetId == c.ownerId || !mounted) return;
    final targetName = picked?.name ?? 'người mới';
    final confirmed = await showOmniConfirm(
      context: context,
      title: 'Chuyển phụ trách?',
      message:
          'Chuyển khách sang $targetName. Các đơn hàng đã tạo trước đây vẫn tính cho người phụ trách cũ.',
      confirmLabel: 'Chuyển phụ trách',
    );
    if (!confirmed || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final container = ProviderScope.containerOf(context);
    try {
      final saved = await container
          .read(customerEditorProvider)
          .transferOwner(c.id, ownerId: targetId);
      final me = container.read(sessionProvider).user?.id;
      final ownScope =
          container.read(customerAccessProvider).readScope == AccessScope.own;
      if (ownScope && saved.ownerId != me) {
        if (router.canPop()) {
          router.pop();
        } else {
          router.go('/customers');
        }
        showOmniToast(
          null,
          'Đã chuyển khách cho ${saved.ownerName ?? targetName}.',
          messenger: messenger,
        );
        return;
      }
      if (activity) container.invalidate(customerActivityProvider(c.id));
      if (opps) {
        container
            .read(customerOpportunitiesSectionProvider)
            ?.invalidate(container, c.id);
      }
      if (mounted) {
        setState(() {
          _saved = saved;
          _savedBase = _lastLoaded;
        });
        showOmniToast(
          context,
          'Đã chuyển phụ trách sang ${saved.ownerName ?? targetName}.',
        );
      }
    } catch (_) {
      showOmniToast(null, 'Không chuyển phụ trách được.', messenger: messenger);
    }
  }

  Future<void> _pickTags(
    Customer c, {
    required bool activity,
    required bool opps,
  }) async {
    setState(() => _editing = null);
    final picked = await showTagPicker(
      context,
      current: c.tags,
      draftScope: c.id,
    );
    if (picked == null || !mounted) return;
    await _savePicked(
      c,
      CustomerField.tags,
      picked,
      activity: activity,
      opps: opps,
    );
  }

  /// Hai nút cùng mở Tạo đơn với khách chọn sẵn; báo giá tạo từ đơn đang soạn.
  OmniBottomDock _sellDock(String id) {
    Future<void> open() async {
      await context.pushNamed(
        InventoryRoutes.createOrder,
        queryParameters: {'customer': id},
      );
      if (mounted) _invalidateDetail(activity: false, opps: false);
    }

    return OmniBottomDock(
      action: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              key: const ValueKey('customer-quote'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
              ),
              onPressed: open,
              child: const Text('Báo giá'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton(
              key: const ValueKey('customer-order'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
              ),
              onPressed: open,
              child: const Text('Tạo đơn'),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final customer = ref.watch(customerProvider(_id));
    final access = ref.watch(customerAccessProvider);
    final activityOn = ref.watch(customerActivityAccessProvider);
    final policy = ref.watch(accessProvider);
    final taskWrite = policy.can(TaskPermissions.write);
    final canSell = policy.canAll(InventoryRoutes.createOrderNeeds);
    final summary = ref.watch(customerSummaryProvider(_id)).valueOrNull;
    // Cơ hội do module opportunities cắm vào (tránh vòng phụ thuộc). Chỉ gọi
    // API cơ hội khi được đọc VÀ workspace bật tính năng.
    final section = ref.watch(customerOpportunitiesSectionProvider);
    final oppsOn = section != null && section.visible(ref);
    final canCreateOpp = section != null && section.canCreate(ref);
    final oppStats = oppsOn ? section.stats(ref, _id) : null;

    final units = ref.watch(customerUnitsSectionProvider);
    final unitsOn = units != null && units.visible(ref);
    final unitCount = unitsOn ? units.count(ref, _id) : null;

    final tabs = [
      _Tab.overview,
      if (unitsOn) _Tab.units,
      if (activityOn) _Tab.activity,
      if (oppsOn) _Tab.opportunities,
    ];
    final tab = tabs.contains(_tab) ? _tab : _Tab.overview;
    final oppCount = summary?.opportunitiesCount ?? oppStats?.count;

    return Scaffold(
      extendBodyBehindAppBar: true,
      // Nền xám để các thẻ nhóm lồng nổi lên.
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: OmniAppBar(
        title: 'Khách hàng',
        fallbackBack: () => context.go('/customers'),
      ),
      body: OmniTopBarOverlap.wrap(
        child: Builder(
          builder: (context) {
            final topInset = OmniTopBarOverlap.of(context);
            return OmniAsyncView(
              value: customer,
              onRetry: () => ref.invalidate(customerProvider(_id)),
              data: (loaded) {
                _lastLoaded = loaded;
                final data = _saved != null && identical(_savedBase, loaded)
                    ? _saved!
                    : loaded;
                final canUpdate = access.canUpdate;
                Future<void> save(CustomerField f, String draft) =>
                    _save(data, f, draft, activity: activityOn, opps: oppsOn);

                final edit = !canUpdate
                    ? null
                    : () async {
                        await context.pushNamed(
                          CustomerRoutes.edit,
                          pathParameters: {'id': _id},
                        );
                        if (!mounted) return;
                        _invalidateDetail(activity: activityOn, opps: oppsOn);
                      };
                final pane = switch (tab) {
                  _Tab.overview => Column(
                    children: [
                      if (summary != null)
                        CustomerTierSection(
                          customer: data,
                          summary: summary,
                          canChange: canUpdate && policy.can('orders.approve'),
                        ),
                      CustomerOverview(
                        customer: data,
                        canUpdate: canUpdate,
                        editing: _editing,
                        onBeginEdit: _beginEdit,
                        onEndEdit: _endEdit,
                        onSave: save,
                        onEdit: edit,
                        sharedPool: ref
                            .watch(salesPolicyProvider)
                            .isSharedCustomerPool,
                        customFields:
                            ref
                                .watch(customerCustomFieldsProvider)
                                .valueOrNull ??
                            const [],
                        onPickOwner: () => _pickOwner(
                          data,
                          activity: activityOn,
                          opps: oppsOn,
                        ),
                        onTransferOwner:
                            ref.watch(salesPolicyProvider).isSharedCustomerPool
                            ? null
                            : () => _transferOwner(
                                data,
                                activity: activityOn,
                                opps: oppsOn,
                              ),
                        onMergeCustomer: policy.can('crm.customers.delete')
                            ? () async {
                                final messenger = ScaffoldMessenger.maybeOf(
                                  context,
                                );
                                final merged = await showMergeCustomerSheet(
                                  context,
                                  target: data,
                                );
                                if (!merged || !mounted) return;
                                ref
                                    .read(
                                      customerRealtimeSignalProvider.notifier,
                                    )
                                    .bump();
                                _invalidateDetail(
                                  activity: activityOn,
                                  opps: oppsOn,
                                );
                                showOmniToast(
                                  null,
                                  'Đã gộp khách vào ${data.name}.',
                                  messenger: messenger,
                                );
                              }
                            : null,
                        onPickTags: () =>
                            _pickTags(data, activity: activityOn, opps: oppsOn),
                      ),
                    ],
                  ),
                  _Tab.units => units!.body(_id),
                  _Tab.activity => _ActivityTab(customerId: _id),
                  _Tab.opportunities => section!.body(_id),
                };

                final content = RefreshIndicator.adaptive(
                  edgeOffset: topInset,
                  onRefresh: () => _refresh(activity: activityOn, opps: oppsOn),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.only(
                      top: topInset,
                      bottom: canSell
                          ? OmniDockLayer.listBottom(context)
                          : OmniSpacing.bottomSafe,
                    ),
                    children: [
                      CustomerHead(
                        customer: data,
                        tier: summary?.tier,
                        // Header sạch (duyệt 09/12/2026): Sửa ở thẻ đầu khách.
                        onEdit: edit,
                      ),
                      CustomerActions(
                        customer: data,
                        canCreateTask: taskWrite,
                        canCreateOpportunity: canCreateOpp,
                      ),
                      if (summary != null) CustomerMoneyCard(summary: summary),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                        child: OmniPillFilter(
                          key: const ValueKey('customer-tabs'),
                          padding: EdgeInsets.zero,
                          items: [
                            for (final t in tabs)
                              switch (t) {
                                _Tab.overview => const OmniPillFilterItem(
                                  'Tổng quan',
                                ),
                                _Tab.units => OmniPillFilterItem(
                                  units!.label(),
                                  tally: unitCount,
                                ),
                                _Tab.activity => const OmniPillFilterItem(
                                  'Hoạt động',
                                ),
                                _Tab.opportunities => OmniPillFilterItem(
                                  'Cơ hội',
                                  tally: oppCount,
                                ),
                              },
                          ],
                          index: tabs.indexOf(tab),
                          onChanged: (i) => setState(() {
                            _tab = tabs[i];
                            _editing = null;
                          }),
                        ),
                      ),
                      if (OmniMotion.enabled(context))
                        AnimatedSize(
                          duration: OmniMotion.of(context).fast,
                          curve: Curves.easeOutCubic,
                          alignment: Alignment.topCenter,
                          child: pane,
                        )
                      else
                        pane,
                    ],
                  ),
                );
                return OmniDockLayer(
                  body: content,
                  dock: canSell ? _sellDock(data.id) : null,
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// Đoạn Hoạt động: chỉ dựng (và chỉ gọi API) khi có quyền đọc nhật ký.
class _ActivityTab extends ConsumerWidget {
  const _ActivityTab({required this.customerId});

  final String customerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final activities = ref.watch(customerActivityProvider(customerId));

    return activities.when(
      data: (items) => CustomerActivityList(items: items),
      loading: () => const Padding(
        padding: EdgeInsets.all(OmniSpacing.section),
        child: Center(child: CircularProgressIndicator.adaptive()),
      ),
      error: (_, _) => Padding(
        padding: const EdgeInsets.all(OmniSpacing.section),
        child: Column(
          children: [
            Text(
              'Không tải được hoạt động.',
              textAlign: TextAlign.center,
              style: OmniType.body.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () =>
                  ref.invalidate(customerActivityProvider(customerId)),
              style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
              child: const Text('Thử lại'),
            ),
          ],
        ),
      ),
    );
  }
}
