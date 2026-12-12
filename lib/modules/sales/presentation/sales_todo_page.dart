import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/nav/shell_bar_inset.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../../orders/orders.dart';
import '../application/sales_providers.dart';
import '../domain/sales_todo.dart';

/// "Đơn cần xử lý" (artifact Bán hàng Đợt 3 `can`, web `/crm/sales-actions`):
/// đơn còn việc do API chia nhóm (`GET /sales/todo`) — Chờ duyệt (nút Duyệt
/// khi có `orders.write`), Giữ hàng quá hạn chưa cọc (chỉ khi xem cả đội),
/// Giao hàng, Thu tiền. Người xem được nhiều sale chọn "Cả đội" hoặc từng
/// người. Chạm dòng mở chi tiết đơn.
class SalesTodoPage extends ConsumerWidget {
  const SalesTodoPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final base = ref.watch(salesTodoProvider(null));
    final pickable = base.valueOrNull?.canPickPeople ?? false;
    final who = pickable ? ref.watch(salesTodoWhoProvider) : null;
    final res = who == null ? base : ref.watch(salesTodoProvider(who));
    final data = res.valueOrNull;
    final team = pickable && who == null;

    final List<Widget> slivers = switch (res) {
      AsyncValue(:final error?) when data == null => [
        SliverToBoxAdapter(
          child: OmniErrorView(
            error: error,
            onRetry: () => ref.invalidate(salesTodoProvider(who)),
          ),
        ),
      ],
      _ when data == null => [
        const SliverToBoxAdapter(
          child: OmniSkeletonList(count: 5, height: 56, inline: true),
        ),
      ],
      _ => _content(context, ref, data, team: team),
    };

    return Scaffold(
      appBar: const OmniAppBar(title: 'Đơn cần xử lý'),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(salesTodoProvider(who).future),
        child: CustomScrollView(
          key: const ValueKey('sales-todo-scroll'),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                OmniSpacing.lg,
                OmniSpacing.sm,
                OmniSpacing.lg,
                ShellBarInset.coveredBottom(context) + OmniSpacing.xxl,
              ),
              sliver: SliverMainAxisGroup(
                slivers: [
                  if (pickable && base.valueOrNull != null)
                    SliverToBoxAdapter(
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: _WhoChip(todo: base.valueOrNull!, who: who),
                      ),
                    ),
                  ...slivers,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _content(
    BuildContext context,
    WidgetRef ref,
    SalesTodo data, {
    required bool team,
  }) {
    final canApprove = ref.watch(salesAccessProvider.select((a) => a.approve));
    // Giữ hàng quá hạn chỉ hiện khi xem cả đội (web: quản lý nhắc sale).
    final kinds = [
      SalesTodoKind.wait,
      if (team) SalesTodoKind.hold,
      SalesTodoKind.ship,
      SalesTodoKind.owe,
    ].where((k) => data.orders(k).isNotEmpty).toList();
    if (kinds.isEmpty) {
      return const [
        SliverToBoxAdapter(
          child: OmniEmptyState(
            key: ValueKey('sales-todo-empty'),
            compact: true,
            icon: LucideIcons.circleCheck,
            title: 'Không có đơn cần xử lý',
            message: 'Đơn chờ duyệt, chưa giao hoặc còn nợ sẽ hiện ở đây.',
          ),
        ),
      ];
    }
    final today = DateTime.now();
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return [
      for (final k in kinds) ...[
        SliverToBoxAdapter(
          child: SizedBox(
            height: k == kinds.first ? OmniSpacing.xs : OmniGroupSection.gap,
          ),
        ),
        OmniSliverGroup(
          key: ValueKey('sales-todo-${k.name}'),
          title: '${k.title} · ${data.count(k)}',
          trailingTitle: switch (k) {
            SalesTodoKind.wait => _sum(
              context,
              data.orders(k).fold(0, (s, o) => s + o.total),
            ),
            SalesTodoKind.owe => _sum(context, data.oweAmount),
            _ => null,
          },
          dividerIndent: 16,
          itemCount: data.orders(k).length,
          itemBuilder: (context, i) => _row(
            context,
            ref,
            k,
            data.orders(k)[i],
            team: team,
            canApprove: canApprove,
            today: today,
          ),
        ),
      ],
      if (data.truncated)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(
              'Mỗi nhóm hiện 200 đơn cũ nhất, số đếm vẫn đủ.',
              style: OmniType.caption.copyWith(color: muted),
            ),
          ),
        ),
    ];
  }

  static Widget _sum(BuildContext context, int amount) => Text(
    Formatters.money(amount),
    style: OmniType.caption.copyWith(
      color: Theme.of(context).colorScheme.onSurface,
      fontWeight: FontWeight.w600,
      fontFeatures: OmniType.tabular,
    ),
  );

  Widget _row(
    BuildContext context,
    WidgetRef ref,
    SalesTodoKind kind,
    SalesTodoOrder o, {
    required bool team,
    required bool canApprove,
    required DateTime today,
  }) {
    final router = GoRouter.maybeOf(context);
    final danger = OmniColors.dangerTextOf(context);
    final head = [
      o.code ?? 'Đơn chưa có mã',
      if (team) o.repName ?? 'Chưa giao',
    ];
    final Widget subtitle;
    Widget? status;
    switch (kind) {
      case SalesTodoKind.wait:
        subtitle = Text.rich(
          TextSpan(
            text: [...head, ?o.product].join(' · '),
            children: [
              if (o.belowCost)
                TextSpan(
                  text: ' · dưới giá vốn',
                  style: TextStyle(color: danger),
                ),
            ],
          ),
        );
        if (canApprove) {
          status = OutlinedButton(
            key: ValueKey('sales-todo-approve-${o.id}'),
            onPressed: () => _approve(context, ref, o),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 36),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              shape: const StadiumBorder(),
            ),
            child: const Text('Duyệt'),
          );
        }
      case SalesTodoKind.hold:
        subtitle = Text(head.join(' · '));
        final late = o.holdOverdueDays(today);
        status = OmniStatusLabel(
          label: late > 0 ? 'Quá hạn giữ $late ngày' : 'Quá hạn giữ',
          tone: OmniTone.danger,
        );
      case SalesTodoKind.ship:
        subtitle = Text([...head, ?o.product].join(' · '));
        status = OmniStatusLabel(label: o.statusLabel);
      case SalesTodoKind.owe:
        subtitle = Text(
          [
            ...head,
            'Tổng ${Formatters.money(o.total)}',
            'đã thu ${Formatters.money(o.paid)}',
          ].join(' · '),
        );
    }
    return OmniMoneyRow(
      key: ValueKey('sales-todo-${kind.name}-${o.id}'),
      title: o.customerName ?? 'Khách lẻ',
      amount: Formatters.money(
        kind == SalesTodoKind.owe ? o.outstanding : o.total,
      ),
      subtitle: subtitle,
      subtitleMaxLines: 2,
      status: status,
      onTap: router == null || o.id.isEmpty
          ? null
          : () => router.pushNamed(
              OrdersRoutes.detail,
              pathParameters: {'orderId': o.id},
            ),
    );
  }

  /// Duyệt (web `ApproveDialog`): hỏi lại kèm mã đơn, khách, số tiền — việc có
  /// tiền nên hỏi theo hệ quả mức vừa; xong thì nạp lại mọi nhóm.
  Future<void> _approve(
    BuildContext context,
    WidgetRef ref,
    SalesTodoOrder o,
  ) async {
    final code = o.code ?? '';
    final ok = await showOmniConfirm(
      context: context,
      title: 'Duyệt đơn $code?',
      message:
          '${o.customerName ?? 'Khách lẻ'} · ${Formatters.money(o.total)}. '
          'Đơn chuyển sang Đã chốt.',
      confirmLabel: 'Duyệt',
    );
    if (!ok || !context.mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await ref.read(salesActionsProvider).approve(o.id);
      showOmniToast(null, 'Đã duyệt đơn $code', messenger: messenger);
    } on AppException catch (e) {
      showOmniToast(
        null,
        e.message.isEmpty ? 'Không duyệt được đơn.' : e.message,
        messenger: messenger,
      );
    }
  }
}

/// "Xem của Cả đội ⌄": chọn cả đội hoặc một sale có đơn trong các nhóm.
class _WhoChip extends ConsumerWidget {
  const _WhoChip({required this.todo, required this.who});

  final SalesTodo todo;
  final String? who;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(sessionProvider.select((s) => s.user?.id));
    final people = todo.people;
    String nameOf(({String id, String? name}) p) =>
        '${p.name ?? 'Không rõ tên'}${p.id == me ? ' (bạn)' : ''}';
    final current = who == null
        ? 'Cả đội'
        : people.where((p) => p.id == who).map(nameOf).firstOrNull ??
              'Không rõ tên';
    return Padding(
      padding: const EdgeInsets.only(bottom: OmniSpacing.xs),
      child: OmniMenuChip(
        key: const ValueKey('sales-todo-who'),
        label: 'Xem của $current',
        icon: LucideIcons.users,
        onTap: (rect) async {
          final picked = await showOmniAnchoredMenu<String>(
            context: context,
            anchor: rect,
            semanticsLabel: 'Xem của',
            builder: (menu) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                OmniAnchoredMenuItem(
                  icon: LucideIcons.users,
                  label: 'Cả đội',
                  trailing: who == null ? const Icon(LucideIcons.check) : null,
                  onTap: () => Navigator.of(menu).pop(''),
                ),
                for (final p in people)
                  OmniAnchoredMenuItem(
                    icon: LucideIcons.user,
                    label: nameOf(p),
                    trailing: who == p.id
                        ? const Icon(LucideIcons.check)
                        : null,
                    onTap: () => Navigator.of(menu).pop(p.id),
                  ),
              ],
            ),
          );
          if (picked == null) return;
          ref.read(salesTodoWhoProvider.notifier).state = picked.isEmpty
              ? null
              : picked;
        },
      ),
    );
  }
}
