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

  /// Quyền ghi đơn (`orders.write`): đổi bước, chia đợt, huỷ. In thì ai đọc
  /// được đơn cũng in được.
  final bool canWrite;

  /// Chia đợt giao (Bản Chính đợt 3): đơn còn mở và có từ hai món trở lên.
  bool get canBatch =>
      canWrite && d.status.open && OrderBatchPlan.possible(d.lines, d.batches);

  Future<void> editBatches() async {
    final done = await openEditBatchesSheet(
      context,
      orderId: orderId,
      order: d,
    );
    if (done != null && context.mounted) InvUi.toast(context, done);
  }

  /// Chứng từ: hoá đơn bán hàng, phiếu xuất kho, phiếu bảo hành.
  Future<void> docs() =>
      openOrderDocsSheet(context, orderId: orderId, order: d);

  Future<void> printBatch(int no) => openOrderPrint(
    context,
    orderId: orderId,
    order: d,
    type: OrderDocType.delivery,
    batchNo: no,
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
      suggestions: d.suggestions,
    );
    if (ok && context.mounted) InvUi.toast(context, 'Đã ghi thu.');
  }

  /// Sheet Giao hàng (KH-17): cả đơn, hoặc một đợt khi có [batch]; lỗi giao
  /// hiện trong sheet. Hàng đã giao mà chưa ghi được tiền thu thì báo rõ.
  Future<void> deliver([OrderBatch? batch]) async {
    final done = await openDeliverOrderSheet(
      context,
      orderId: orderId,
      order: d,
      batch: batch,
      canPay: canWrite,
    );
    if (done == null || !context.mounted) return;
    if (done.payError case final error?) {
      showOmniToast(
        context,
        'Đã giao hàng nhưng chưa ghi được tiền thu: $error',
        persist: true,
        actionLabel: 'Ghi thu',
        onAction: pay,
      );
      return;
    }
    InvUi.toast(
      context,
      [
        batch == null ? 'Đã giao' : 'Đã giao đợt ${batch.no}',
        if (done.collected > 0) 'thu ${OrderUi.vnd(done.collected)}',
        'đã xuất kho.',
      ].join(', '),
    );
  }

  /// Bỏ giao đợt gần nhất: hàng về kho, vẫn giữ cho đơn.
  Future<void> undeliver(OrderBatch b) async {
    final ok = await showOmniConfirm(
      context: context,
      title: 'Bỏ giao đợt ${b.no}?',
      message: [
        'Hàng về kho và vẫn giữ cho đơn.',
        if (b.docCode case final code?) 'Phiếu xuất $code bị huỷ.',
        'Tiền đã thu giữ nguyên.',
      ].join(' '),
      confirmLabel: 'Bỏ giao',
      cancelLabel: 'Không',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    await _run(
      () => undeliverOrderBatch(ref, orderId, b.no),
      'Đã bỏ giao đợt ${b.no}.',
    );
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

  /// Huỷ đơn (Bản Chính đợt 3): luôn hỏi lý do, đơn đã thu thì chia tiền.
  Future<void> cancel() async {
    final done = await openCancelOrderSheet(context, orderId: orderId);
    if (done != null && context.mounted) InvUi.toast(context, done);
  }

  /// Lịch thu: lập được cả khi đơn đã giao mà còn nợ.
  bool get canPlan =>
      canWrite && !d.dead && (d.remaining > 0 || d.plan.isNotEmpty);

  bool get canEditVat => canWrite && !d.dead;

  Future<void> editVat() async {
    final done = await openEditOrderVatSheet(
      context,
      orderId: orderId,
      order: d,
    );
    if (done != null && context.mounted) InvUi.toast(context, done);
  }

  bool get canEditShipTo => canWrite && !d.dead;

  Future<void> editShipTo() async {
    final done = await openEditOrderShipToSheet(
      context,
      orderId: orderId,
      order: d,
    );
    if (done != null && context.mounted) InvUi.toast(context, done);
  }

  /// Đổi Sale phụ trách đơn (`orders.approve`): có xác nhận 2 bước khi chạm
  /// tháng lương đã chốt (`422 owner_reassignment_confirm_required`).
  bool get canReassignOwner =>
      canWrite && !d.dead && ref.read(canApproveOrdersProvider);

  Future<void> reassignOwner() async {
    final picked = await showOwnerPicker(
      context,
      currentId: d.ownerId,
      currentName: d.ownerName,
    );
    final nextId = picked?.id;
    if (nextId == null || nextId == d.ownerId || !context.mounted) return;
    final nextName = picked?.name ?? 'Sale mới';
    try {
      await updateOrder(ref, orderId, ownerId: nextId);
      if (context.mounted) InvUi.toast(context, 'Đã đổi Sale sang $nextName.');
    } on ValidationException catch (e) {
      if (!context.mounted) return;
      final needsConfirm =
          e.reason == 'owner_reassignment_confirm_required' ||
          e.errors.containsKey('confirm_owner_change');
      if (!needsConfirm) {
        InvUi.toast(context, InvUi.error(e));
        return;
      }
      final ok = await showOmniConfirm(
        context: context,
        title: 'Xác nhận đổi Sale?',
        message: e.message.isNotEmpty
            ? e.message
            : 'Đơn này liên quan đến kỳ lương đã chốt. Vẫn đổi Sale sang $nextName?',
        confirmLabel: 'Vẫn đổi Sale',
        destructive: true,
      );
      if (!ok || !context.mounted) return;
      await _run(
        () => updateOrder(
          ref,
          orderId,
          ownerId: nextId,
          confirmOwnerChange: true,
        ),
        'Đã đổi Sale sang $nextName.',
      );
    } catch (e) {
      if (context.mounted) InvUi.toast(context, InvUi.error(e));
    }
  }

  Future<void> editPlan() async {
    final done = await openPaymentPlanSheet(
      context,
      orderId: orderId,
      order: d,
    );
    if (done != null && context.mounted) InvUi.toast(context, done);
  }

  /// Gộp: đơn còn mở, chưa giao đợt nào, có khách.
  bool get canMerge =>
      canWrite &&
      d.status.open &&
      d.customerId != null &&
      !d.batches.any((b) => b.delivered);

  Future<void> merge() => openMergeOrdersSheet(
    context,
    orderIds: [orderId],
    customerName: d.customerName,
    replace: true,
  );

  /// Đơn huỷ còn nợ khách.
  bool get canRefund => canWrite && (d.settlement?.owed ?? 0) > 0;

  Future<void> refund() async {
    final amount = await openCancelRefundSheet(
      context,
      orderId: orderId,
      order: d,
    );
    if (amount != null && context.mounted) {
      InvUi.toast(context, 'Đã hoàn khách ${OrderUi.vnd(amount)}.');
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

  /// Hàng đang giữ của đơn, cho sheet Gia hạn: "Tên · serial".
  List<String> get _heldItems => [
    for (final u in d.units) [u.label, ?u.serial].join(' · '),
  ];

  /// Gia hạn giữ hàng (Bản Chính 6A, `POST /orders/{id}/extend-hold`).
  Future<void> extendHold() => showExtendHoldSheet(
    context,
    orderId: orderId,
    code: d.code,
    holdUntil: d.holdUntil,
    items: _heldItems,
  );

  /// Nhả hàng của đơn quá hạn giữ, chưa cọc: đơn huỷ, hàng mở bán lại.
  Future<void> releaseHold() => confirmReleaseHold(
    context,
    ref,
    orderId: orderId,
    code: d.code,
    customerName: d.customerName,
    count: d.units.isEmpty ? 1 : d.units.length,
  );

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
  /// Thu cọc; Đã xác nhận → Đã giao, đơn chia đợt thì "Giao đợt n" của đợt giao
  /// được đầu tiên. Đơn giao một lần còn dòng chờ hàng (câu 38: chưa có cây thì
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
          OrderStatus.processing when canWrite && d.batches.isNotEmpty =>
            switch (d.nextBatch) {
              final b? => (
                'Giao đợt ${b.no}',
                () => deliver(b),
                'order-deliver',
              ),
              null => null,
            },
          OrderStatus.processing when canWrite && d.pending.isEmpty => (
            'Đã giao',
            deliver,
            'order-deliver',
          ),
          _ when canRefund => ('Hoàn tiền khách', refund, 'order-refund'),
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
          if (canBatch)
            OmniAnchoredMenuItem(
              key: const ValueKey('order-batches'),
              icon: LucideIcons.calendarRange,
              label: d.batches.isEmpty ? 'Chia đợt giao' : 'Sửa các đợt giao',
              onTap: () => Navigator.of(menu).pop('batches'),
            ),
          if (canPlan)
            OmniAnchoredMenuItem(
              key: const ValueKey('order-plan-menu'),
              icon: LucideIcons.calendarClock,
              label: 'Lịch thu tiền',
              onTap: () => Navigator.of(menu).pop('plan'),
            ),
          if (canMerge)
            OmniAnchoredMenuItem(
              key: const ValueKey('order-merge'),
              icon: LucideIcons.combine,
              label: 'Gộp với đơn khác',
              onTap: () => Navigator.of(menu).pop('merge'),
            ),
          OmniAnchoredMenuItem(
            key: const ValueKey('order-print'),
            icon: LucideIcons.printer,
            label: 'Chứng từ',
            onTap: () => Navigator.of(menu).pop('print'),
          ),
          // Nhóm cuối: đổi bước ngược / huỷ, tách khỏi việc thường.
          // Đơn chia đợt lùi từng đợt bằng "Bỏ giao đợt n".
          if (canWrite && d.status.shipped && d.batches.isEmpty)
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
      case 'batches':
        await editBatches();
      case 'plan':
        await editPlan();
      case 'merge':
        await merge();
      case 'print':
        await docs();
      case 'reopen':
        await reopen();
      case 'cancel':
        await cancel();
    }
  }
}
