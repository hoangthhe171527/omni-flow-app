import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/platform/omni_motion_scope.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../../customers/routes.dart';
import '../../inventory/routes.dart';
import '../../team/team.dart';
import '../application/opportunities_providers.dart';
import '../domain/opportunity.dart';
import '../domain/pipeline_catalog.dart';
import '../opportunities_module.dart';
import 'widgets/stage_picker_sheet.dart';

class OpportunityDetailPage extends ConsumerWidget {
  const OpportunityDetailPage({super.key, required this.opportunityId});

  final String opportunityId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final opportunity = ref.watch(opportunityProvider(opportunityId));
    final access = ref.watch(opportunityAccessProvider);
    final catalog = ref.watch(pipelineCatalogProvider).valueOrNull;
    final scheme = Theme.of(context).colorScheme;

    // Liquid (đợt 2): nền xám, tên + số tiền một nhóm, dải giai đoạn nhóm thứ
    // hai, "Thông tin" nhóm lồng có vạch thụt, ghi chú nhóm riêng.
    return Scaffold(
      appBar: OmniAppBar(
        title: 'Chi tiết cơ hội',
        fallbackBack: () => context.go('/opportunities'),
      ),
      body: OmniAsyncView(
        value: opportunity,
        onRetry: () => ref.invalidate(opportunityProvider(opportunityId)),
        data: (data) => RefreshIndicator.adaptive(
          onRefresh: () =>
              ref.refresh(opportunityProvider(opportunityId).future),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              16,
              12,
              16,
              OmniSpacing.bottomSafe,
            ),
            children: [
              OmniGroupSection(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Header sạch (duyệt 09/12/2026): Sửa ở thẻ đầu.
                        OmniRowActions.trail(
                          Text(
                            data.title,
                            style: OmniType.title.copyWith(
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurface,
                            ),
                          ),
                          [
                            if (access.canUpdate)
                              TextButton(
                                key: const ValueKey('opp-edit'),
                                onPressed: () => context.pushNamed(
                                  OpportunitiesModule.edit,
                                  pathParameters: {'id': opportunityId},
                                ),
                                child: const Text('Sửa'),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          Formatters.vnd(data.value),
                          // Số tiền là DỮ LIỆU, chữ mực — màu chính chỉ cho
                          // hành động.
                          style: OmniType.moneyHero.copyWith(
                            color: scheme.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: OmniGroupSection.gap),
              OmniGroupSection(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 16, 12, 14),
                    child: _StageStepper(
                      opportunity: data,
                      pipeline: catalog?.pipelineOf(data.pipelineCode),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: OmniGroupSection.gap),
              OmniGroupSection(
                title: 'Thông tin',
                dividerIndent: 54,
                children: [
                  OmniGroupRow(
                    icon: LucideIcons.user,
                    title: 'Khách hàng',
                    value: data.customerName ?? '—',
                    onTap: data.customerId == null
                        ? null
                        : () => context.pushNamed(
                            CustomerRoutes.detail,
                            pathParameters: {'id': data.customerId!},
                          ),
                  ),
                  OmniGroupRow(
                    icon: LucideIcons.package,
                    title: 'Sản phẩm',
                    value: data.product ?? '—',
                  ),
                  OmniGroupRow(
                    icon: LucideIcons.chartPie,
                    title: 'Xác suất',
                    value:
                        '${data.displayPercent(catalog?.pipelineOf(data.pipelineCode))}%',
                  ),
                  OmniGroupRow(
                    icon: LucideIcons.calendar,
                    title: 'Dự kiến chốt',
                    trailing: Text(
                      Formatters.date(data.expectedCloseAt),
                      style: OmniType.bodySm.copyWith(
                        color: data.isOverdue
                            ? OmniColors.dangerTextOf(context)
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  OmniGroupRow(
                    icon: LucideIcons.idCard,
                    title: 'Phụ trách',
                    value: _ownerLabel(ref, data),
                  ),
                  OmniGroupRow(
                    icon: LucideIcons.banknote,
                    title: 'Giá trị kỳ vọng',
                    trailing: Text(
                      Formatters.vnd(
                        data.weightedValue(
                          catalog?.pipelineOf(data.pipelineCode),
                        ),
                      ),
                      style: OmniType.body.copyWith(
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                        fontFeatures: OmniType.tabular,
                      ),
                    ),
                  ),
                ],
              ),
              if (data.notes.isNotEmpty) ...[
                const SizedBox(height: OmniGroupSection.gap),
                OmniGroupSection(
                  title: 'Ghi chú',
                  trailingTitle: Text(
                    '${data.notes.length}',
                    style: OmniType.caption.copyWith(
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant,
                      fontFeatures: OmniType.tabular,
                    ),
                  ),
                  dividerIndent: 14,
                  children: [
                    for (final note in data.notes)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              note.content,
                              style: OmniType.bodyStrong.copyWith(
                                fontWeight: FontWeight.w400,
                                height: 22 / 15,
                                color: scheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${note.author ?? "Thành viên"} · ${Formatters.relative(note.at)}',
                              style: OmniType.micro.copyWith(
                                fontWeight: FontWeight.w400,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      bottomNavigationBar: _actionBar(
        context,
        ref,
        canUpdate: access.canUpdate,
        data: opportunity.valueOrNull,
      ),
    );
  }

  /// Đợt 5 (OPP-X2): cơ hội đã HUỶ thì API từ chối (422) cả Thắng lẫn đổi giai
  /// đoạn — không bày nút nào ra. Đã Thắng/Thua thì như web: không còn "Đánh
  /// dấu thắng", nhưng vẫn "Đổi giai đoạn" — đó là đường mở lại cơ hội.
  Widget? _actionBar(
    BuildContext context,
    WidgetRef ref, {
    required bool canUpdate,
    required Opportunity? data,
  }) {
    if (data?.isCancelled ?? false) return null;
    final closed = data?.isClosed ?? false;
    final customerId = data?.customerId;
    // Cơ hội đã Thua thì mở lại trước rồi mới bán.
    final sell =
        data != null &&
        customerId != null &&
        (!closed || data.isWon) &&
        ref.watch(accessProvider).canAll(InventoryRoutes.createOrderNeeds);
    if (!canUpdate && !sell) return null;

    final move = sell
        ? OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)),
            onPressed: () => _moveStage(context, ref),
            child: const Text('Đổi giai đoạn'),
          )
        : FilledButton(
            onPressed: () => _moveStage(context, ref),
            child: const Text('Đổi giai đoạn'),
          );
    final won = OutlinedButton(
      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)),
      onPressed: () => _markWon(context, ref),
      child: const Text('Đánh dấu thắng'),
    );

    // Khay nổi nền đặc (bớt kính mờ 26/11/2026).
    return Padding(
      padding: EdgeInsets.fromLTRB(
        12,
        8,
        12,
        14 + MediaQuery.paddingOf(context).bottom,
      ),
      child: OmniGlass(
        opaque: true,
        radius: 30,
        padding: const EdgeInsets.all(7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (canUpdate)
              Row(
                children: [
                  if (!closed) ...[
                    if (sell) Expanded(child: won) else won,
                    const SizedBox(width: 8),
                  ],
                  Expanded(child: move),
                ],
              ),
            if (sell) ...[
              if (canUpdate) const SizedBox(height: 7),
              FilledButton(
                key: const ValueKey('opp-create-order'),
                onPressed: () =>
                    _createOrderFromOpportunity(context, ref, customerId),
                child: const Text('Tạo đơn'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _createOrderFromOpportunity(
    BuildContext context,
    WidgetRef ref,
    String customerId,
  ) async {
    HapticFeedback.selectionClick();
    final actions = ref.read(opportunityActionsProvider);
    try {
      await actions.toOrderDraft(opportunityId);
    } on RequestRejectedException catch (error) {
      if (!context.mounted) return;
      if (error.code == '409') {
        final replace = await showOmniConfirm(
          context: context,
          title: 'Ghi đè đơn đang soạn?',
          message: error.message.isNotEmpty
              ? error.message
              : 'Bạn đang có đơn soạn dở trong giỏ. Thay thế bằng đơn từ cơ hội này?',
          confirmLabel: 'Thay thế',
          destructive: true,
        );
        if (!replace || !context.mounted) return;
        try {
          await actions.toOrderDraft(opportunityId, replace: true);
        } on AppException catch (retryError) {
          if (!context.mounted) return;
          showOmniToast(context, retryError.message);
          return;
        }
      } else {
        showOmniToast(context, error.message);
        return;
      }
    } on NotFoundException catch (error) {
      if (!error.routeMissing) {
        if (context.mounted) showOmniToast(context, error.message);
        return;
      }
      // API cũ chưa có `/to-draft`: rơi về mở Tạo đơn trực tiếp như trước.
    } on AppException catch (error) {
      if (!context.mounted) return;
      showOmniToast(context, error.message);
      return;
    }
    if (!context.mounted) return;
    await context.pushNamed(
      InventoryRoutes.createOrder,
      queryParameters: {'customer': customerId, 'opportunity': opportunityId},
    );
  }

  Future<void> _moveStage(BuildContext context, WidgetRef ref) async {
    final current = ref.read(opportunityProvider(opportunityId)).valueOrNull;
    if (current == null) return;
    HapticFeedback.selectionClick();

    try {
      final pick = await pickOpportunityStage(context, ref, current);
      if (pick == null) return;
      HapticFeedback.selectionClick();
      await moveOpportunityStage(
        ref,
        current,
        pick.stage.code,
        lostReason: pick.lostReason,
      );
    } on AppException catch (error) {
      if (!context.mounted) return;
      showOmniToast(context, error.message);
    }
  }

  /// Người phụ trách là `owner_user_id`, tên tra trong danh bạ. `metadata.
  /// owner_name` không ai ghi (OPP-X7) — chỉ còn là dự phòng cho bản ghi cũ.
  /// Có người phụ trách mà không tra được tên thì "—", không nói "Chưa gán".
  static String _ownerLabel(WidgetRef ref, Opportunity data) {
    final ownerId = data.ownerId;
    if (ownerId == null || ownerId.isEmpty) return data.ownerName ?? 'Chưa gán';
    // Tra MỘT tên (`teamUserNameProvider`), không kéo cả danh bạ (review I2).
    return ref.watch(teamUserNameProvider(ownerId)).valueOrNull ??
        data.ownerName ??
        '—';
  }

  Future<void> _markWon(BuildContext context, WidgetRef ref) async {
    HapticFeedback.selectionClick();
    final confirmed = await showOmniConfirm(
      context: context,
      title: 'Đánh dấu thắng?',
      message:
          'Cơ hội sẽ chuyển sang Thắng và tạo đơn hàng. Doanh thu chỉ tính khi ghi nhận thu tiền.',
      confirmLabel: 'Xác nhận',
    );
    if (!confirmed) return;

    try {
      final result = await ref
          .read(opportunityActionsProvider)
          .markWon(opportunityId);
      if (!context.mounted) return;
      // App chưa có màn đơn hàng nên không điều hướng — chỉ báo có đơn.
      showOmniToast(
        context,
        result.orderCreated
            ? 'Đã đánh dấu thắng và tạo đơn hàng.'
            : result.orderId != null
            ? 'Đã đánh dấu thắng. Cơ hội đã có đơn hàng.'
            : 'Đã đánh dấu thắng.',
      );
    } on AppException catch (error) {
      if (!context.mounted) return;
      showOmniToast(context, error.message);
    }
  }
}

class _StageStepper extends StatelessWidget {
  const _StageStepper({required this.opportunity, required this.pipeline});

  final Opportunity opportunity;

  /// Quy trình của cơ hội; null khi danh mục chưa tải xong.
  final PipelineDef? pipeline;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final motion = OmniMotion.of(context);

    // Thắng/thua theo `opportunity_status` của máy chủ — một quy trình tuỳ
    // biến gọi giai đoạn Thắng là `da_mua`, không phải `won`.
    if (opportunity.isCancelled) {
      // Nhãn trạng thái (spec phong cách iOS §3.4).
      return const Align(
        alignment: Alignment.centerLeft,
        child: OmniStatusLabel(
          label: 'Đã huỷ',
          tone: OmniTone.neutral,
          icon: LucideIcons.ban,
        ),
      );
    }
    if (opportunity.isClosed) {
      final won = opportunity.isWon;
      return Align(
        alignment: Alignment.centerLeft,
        child: OmniStatusLabel(
          label: won ? 'Đã thắng' : 'Đã thua',
          tone: won ? OmniTone.success : OmniTone.danger,
          icon: won ? LucideIcons.trophy : LucideIcons.circleX,
        ),
      );
    }

    // Won/lost are outcomes, not steps — the path a deal walks is the
    // pipeline's open stages.
    final path = pipeline?.openStages ?? const <PipelineStageDef>[];
    if (path.isEmpty) return const SizedBox(height: 46);
    final currentIndex = path.indexWhere(
      (stage) => stage.code == opportunity.stageCode,
    );

    // Dải giai đoạn: bước đã qua là chấm đặc có dấu tick, bước hiện tại là
    // vòng rỗng viền dày kèm quầng nhạt, bước sau là vòng mảnh. Đường nối
    // dày 3, tô màu chính tới bước hiện tại.
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < path.length; i++) ...[
            if (i > 0)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 10.5),
                  child: AnimatedContainer(
                    duration: motion.fast,
                    height: 3,
                    // Tiến độ không bấm được: mực, không màu nhấn; đoạn chưa
                    // tới viền tương tác ≥ 3:1.
                    color: i <= currentIndex
                        ? scheme.onSurface
                        : scheme.outline,
                  ),
                ),
              ),
            SizedBox(
              // Quy trình nhiều giai đoạn mở hơn bốn vẫn vừa một hàng.
              width: math.min(64, constraints.maxWidth / path.length),
              child: Column(
                children: [
                  _Dot(state: i.compareTo(currentIndex)),
                  const SizedBox(height: 6),
                  Text(
                    path[i].label,
                    textAlign: TextAlign.center,
                    style: OmniType.micro.copyWith(
                      fontWeight: i == currentIndex
                          ? FontWeight.w600
                          : i < currentIndex
                          ? FontWeight.w500
                          : FontWeight.w400,
                      color: i <= currentIndex
                          ? scheme.onSurface
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.state});

  /// < 0 đã qua, 0 hiện tại, > 0 chưa tới.
  final int state;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final motion = OmniMotion.of(context);

    return AnimatedContainer(
      duration: motion.fast,
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        // StepTracker: đã qua / hiện tại = mực, quầng hiện tại = `fill`,
        // chưa tới viền `outline` (≥ 3:1).
        color: state < 0 ? scheme.onSurface : scheme.surface,
        border: state < 0
            ? null
            : Border.all(
                color: state == 0 ? scheme.onSurface : scheme.outline,
                width: state == 0 ? 3 : 2,
              ),
        boxShadow: state == 0
            ? [BoxShadow(color: OmniColors.trackOf(context), spreadRadius: 4)]
            : null,
      ),
      child: state < 0
          ? Icon(
              LucideIcons.check,
              size: OmniIconSize.sm,
              color: scheme.surface,
            )
          : null,
    );
  }
}
