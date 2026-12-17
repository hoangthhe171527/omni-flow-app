part of 'order_units_page.dart';

/// Các thao tác đổi bước của một đơn — dùng chung cho nút đáy, menu ⋯ và
/// dòng "Huỷ đơn". Mọi lỗi (sai thứ tự, cây chưa giữ / chưa về → 422) hiện
/// câu của server.
class _OrderActions {
  _OrderActions(
    this.context,
    this.ref,
    this.orderId,
    this.d, {
    required this.canWrite,
  });

  final BuildContext context;
  final WidgetRef ref;
  final String orderId;
  final OrderUnits d;

  /// Quyền ghi đơn (`orders.write`): đổi bước, tách, huỷ. In thì ai đọc
  /// được đơn cũng in được.
  final bool canWrite;

  /// Tách đơn (#44): đơn còn mở, có `lines[]` và còn gì để chia.
  bool get canSplit =>
      canWrite && d.status.open && OrderSplitPlan.possible(d.lines);

  /// Khay Tách đơn → đơn mới mở THAY màn này (‹ về danh sách); toast ở lại
  /// với nút "Đơn gốc".
  Future<void> split() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final router = GoRouter.maybeOf(context);
    final id = await openSplitOrderSheet(context, orderId: orderId, order: d);
    if (id == null || !context.mounted) return;
    if (router != null && id.isNotEmpty) {
      router.pushReplacementNamed(
        OrdersRoutes.detail,
        pathParameters: {'orderId': id},
      );
    }
    showOmniToast(
      null,
      'Đã tách thành đơn mới',
      messenger: messenger,
      actionLabel: router == null ? null : 'Đơn gốc',
      onAction: router == null
          ? null
          : () => router.pushNamed(
              OrdersRoutes.detail,
              pathParameters: {'orderId': orderId},
            ),
    );
  }

  /// In / chia sẻ (#47): phiếu A5 dựng từ đơn đang xem.
  Future<void> printSlip() => openOrderPrint(
    context,
    OrderSlip.of(
      d,
      company: ref.read(sessionProvider).tenant?.name ?? '',
      date: ref.read(inventoryTodayProvider),
    ),
  );

  Future<bool> _run(Future<void> Function() write, String done) async {
    try {
      await write();
      if (context.mounted) InvUi.toast(context, done);
      return true;
    } catch (e) {
      if (context.mounted) InvUi.toast(context, InvUi.error(e));
      return false;
    }
  }

  /// Duyệt đơn (`POST /orders/approve`): tấm nêu cảnh báo, có nút Từ chối.
  Future<void> approve() =>
      openApproveOrdersSheet(context, orders: [d.approvable(orderId)]);

  Future<void> pay() async {
    final ok = await openRecordPaymentSheet(
      context,
      orderId: orderId,
      orderCode: d.code,
      remaining: d.remaining,
    );
    if (ok && context.mounted) InvUi.toast(context, 'Đã ghi thu.');
  }

  /// Sheet Giao hàng (KH-17): ngày giao + cảnh báo cây còn ở xưởng; lỗi
  /// hiện trong sheet.
  Future<void> deliver() async {
    final ok = await openDeliverOrderSheet(context, orderId: orderId, order: d);
    if (ok && context.mounted) InvUi.toast(context, 'Đã giao — đã xuất kho.');
  }

  Future<void> reopen() async {
    final ok = await showOmniConfirm(
      context: context,
      title: 'Mở lại đơn ${d.code}?',
      message:
          'Huỷ phiếu xuất: ${Vocab.unit} về Đã giữ cho đơn, hàng mới về kho. '
          'Đơn về Đã xác nhận.',
      confirmLabel: 'Mở lại · trả hàng về kho',
    );
    if (!ok || !context.mounted) return;
    await _run(
      () => updateOrder(ref, orderId, status: OrderStatus.processing),
      'Đơn đã về Đã xác nhận.',
    );
  }

  /// Đơn chưa thu: hộp xác nhận một bước. Đã thu: sheet Hoàn / Giữ lại cọc.
  Future<void> cancel() async {
    if (d.paid <= 0) {
      final ok = await showOmniConfirm(
        context: context,
        title: 'Huỷ đơn ${d.code}?',
        message: d.total > 0
            ? '${d.total} ${Vocab.unit} về Còn bán. Đơn huỷ không sửa được nữa.'
            : 'Đơn huỷ không sửa được nữa.',
        confirmLabel: 'Huỷ đơn',
        cancelLabel: 'Không',
        destructive: true,
      );
      if (!ok || !context.mounted) return;
      await _run(
        () => updateOrder(ref, orderId, status: OrderStatus.cancelled),
        'Đã huỷ đơn ${d.code}.',
      );
      return;
    }
    final done = await openCancelOrderSheet(
      context,
      order: CancelTarget(
        id: orderId,
        code: d.code,
        customerName: d.customerName,
        paid: d.paid,
        units: [for (final u in d.units) u.label].join(', '),
      ),
    );
    if (done && context.mounted) {
      InvUi.toast(context, 'Đã huỷ đơn ${d.code}.');
    }
  }

  Future<void> pickDeliverOn() async {
    final today = ref.read(inventoryTodayProvider);
    final picked = await pickOmniDate(
      context: context,
      initialDate: d.deliverOn ?? today,
      firstDate: today.subtract(const Duration(days: 365)),
      lastDate: today.add(const Duration(days: 365)),
      helpText: 'Hẹn giao',
    );
    if (picked == null || !context.mounted) return;
    await _run(
      () => updateOrder(ref, orderId, deliverOn: picked),
      'Đã hẹn giao ${OrderUi.dmy(picked)}.',
    );
  }

  /// Đổi "Giữ đến" (`PUT hold_until`): từ hôm nay; đơn chưa cọc không gỡ
  /// được hạn (API 422) nên không có lựa chọn bỏ trống.
  Future<void> pickHoldUntil() async {
    final today = ref.read(inventoryTodayProvider);
    final policy = ref.read(salesPolicyProvider);
    final cur = d.holdUntil;
    // Chế độ N ngày: lịch dừng ở hôm nay + N (máy chủ chặn ngày xa hơn).
    final picked = await pickOmniDate(
      context: context,
      initialDate: policy.clampHold(
        cur == null || cur.isBefore(today)
            ? policy.defaultHoldUntil(today) ??
                  today.add(const Duration(days: SalesPolicy.defaultHoldDays))
            : cur,
        today,
      ),
      firstDate: today,
      lastDate: policy.holdLastDate(today),
      helpText: 'Giữ đến',
    );
    if (picked == null || !context.mounted) return;
    await _run(
      () => updateOrder(ref, orderId, holdUntil: picked),
      'Đã giữ đến ${OrderUi.dmy(picked)}.',
    );
  }

  /// Đơn đang gửi đổi yêu cầu Đàn điện: chặn bấm hai lần (đối tượng này
  /// dựng lại mỗi lần vẽ nên giữ ở mức lớp).
  static final _epSaving = <String>{};

  /// Ô "Yêu cầu đàn điện cả đơn" (DD-22, như web #202): chọn một mục của
  /// [orderWorkRequests] (gói `piano`: ba yêu cầu như cũ) hoặc "Chưa chọn";
  /// cây không đặt riêng đổi theo. Lỗi hiện câu của server.
  Future<void> pickEpDefault() async {
    if (_epSaving.contains(orderId)) return;
    final r = await showInvOptions<String>(
      context: context,
      title: 'Yêu cầu ${Vocab.checklistNoun} cả đơn',
      options: orderWorkRequests,
      selected: d.epRequestDefault,
      allLabel: 'Chưa chọn',
    );
    if (r == null || r.value == d.epRequestDefault || !context.mounted) return;
    if (!_epSaving.add(orderId)) return;
    try {
      await _run(
        () => setOrderEpRequestDefault(ref, orderId, r.value),
        r.value == null
            ? 'Đã bỏ yêu cầu mặc định của đơn.'
            : 'Đã đặt cả đơn: ${orderEpRequestLabel(r.value)}.',
      );
    } finally {
      _epSaving.remove(orderId);
    }
  }

  /// Nút chính ghim đáy theo bước: Chờ duyệt → Duyệt đơn (có quyền duyệt) hoặc
  /// Thu cọc; Đã xác nhận → Đã giao. Còn dòng chờ hàng (câu 38: chưa có cây thì
  /// chưa sẵn sàng giao) thì không có "Đã giao" — dòng trạng thái ghi "còn N
  /// dòng chờ hàng".
  OmniBottomDock? dock() {
    final (String label, Future<void> Function() onTap, String key)? a =
        switch (d.status) {
          OrderStatus.newOrder when ref.read(canApproveOrdersProvider) => (
            'Duyệt đơn',
            approve,
            'order-approve',
          ),
          OrderStatus.newOrder when canWrite && d.remaining > 0 => (
            d.paid > 0 ? 'Thu thêm cọc' : 'Thu cọc',
            pay,
            'order-deposit',
          ),
          OrderStatus.processing when canWrite && d.pending.isEmpty => (
            'Đã giao',
            deliver,
            'order-deliver',
          ),
          _ => null,
        };
    if (a == null) return null;
    return OmniBottomDock(
      key: const ValueKey('order-dock'),
      action: OmniTintedButtons(
        child: FilledButton(
          key: ValueKey(a.$3),
          onPressed: a.$2,
          child: Text(a.$1),
        ),
      ),
    );
  }

  Future<void> openMore(BuildContext btn) async {
    final box = btn.findRenderObject() as RenderBox?;
    if (box == null) return;
    final anchor = box.localToGlobal(Offset.zero) & box.size;
    final pick = await showOmniAnchoredMenu<String>(
      context: context,
      anchor: anchor,
      menuKey: const ValueKey('order-more-menu'),
      semanticsLabel: 'Thêm',
      builder: (menu) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (canSplit)
            OmniAnchoredMenuItem(
              key: const ValueKey('order-split'),
              icon: LucideIcons.split,
              label: 'Tách đơn',
              onTap: () => Navigator.of(menu).pop('split'),
            ),
          OmniAnchoredMenuItem(
            key: const ValueKey('order-print'),
            icon: LucideIcons.printer,
            label: 'In / chia sẻ',
            onTap: () => Navigator.of(menu).pop('print'),
          ),
          // Nhóm cuối: đổi bước ngược / huỷ, tách khỏi việc thường.
          if (canWrite && d.status.shipped)
            OmniAnchoredMenuItem(
              key: const ValueKey('order-reopen'),
              icon: LucideIcons.rotateCcw,
              label: 'Mở lại đơn',
              divider: true,
              onTap: () => Navigator.of(menu).pop('reopen'),
            ),
          if (canWrite && d.status.open)
            OmniAnchoredMenuItem(
              key: const ValueKey('order-more-cancel'),
              icon: LucideIcons.circleX,
              label: 'Huỷ đơn',
              destructive: true,
              divider: true,
              onTap: () => Navigator.of(menu).pop('cancel'),
            ),
        ],
      ),
    );
    if (!context.mounted) return;
    switch (pick) {
      case 'split':
        await split();
      case 'print':
        await printSlip();
      case 'reopen':
        await reopen();
      case 'cancel':
        await cancel();
    }
  }
}
