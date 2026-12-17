part of 'quote_detail_page.dart';

/// Người dùng giữ đơn đang soạn, không thay bằng báo giá.
class _KeepDraft implements Exception {
  const _KeepDraft();
}

/// Các việc ghi của chi tiết báo giá.
extension _QuoteActions on _QuoteDetailPageState {
  /// Ghi một lần rồi đọc lại; lỗi thì báo câu của máy chủ.
  Future<bool> _write(Future<void> Function() action, [String? done]) async {
    if (_busy) return false;
    _setBusy(true);
    try {
      await action();
      if (!mounted) return false;
      if (done != null) InvUi.toast(context, done);
      return true;
    } on _KeepDraft {
      return false;
    } catch (e) {
      if (mounted) InvUi.toast(context, InvUi.error(e));
      return false;
    } finally {
      if (mounted) {
        bumpQuotes(ref);
        _setBusy(false);
      }
    }
  }

  Future<bool> _saveLines(Quote q, List<QuoteLine> lines, String done) =>
      _write(
        () => updateQuote(ref, q.id, {
          'line_items': [for (final l in lines) l.body],
        }),
        done,
      );

  Future<void> _editLine(Quote q, int i) async {
    final line = q.lines[i];
    final edit = await openQuoteLineSheet(
      context,
      line,
      canRemove: q.lines.length > 1,
    );
    if (edit == null || !mounted) return;
    final lines = [...q.lines];
    switch (edit) {
      case QuoteLineChanged(line: final changed):
        lines[i] = changed;
        await _saveLines(q, lines, 'Đã lưu ${line.name}.');
      case QuoteLineRemove():
        lines.removeAt(i);
        await _saveLines(q, lines, 'Đã bỏ ${line.name}.');
      case QuoteLineSwap():
        final picked = await _pick(q);
        if (picked.isEmpty || !mounted) return;
        lines.replaceRange(i, i + 1, picked);
        await _saveLines(q, lines, 'Đã đổi sang ${picked.first.name}.');
    }
  }

  Future<void> _addUnits(Quote q) async {
    final picked = await _pick(q);
    if (picked.isEmpty || !mounted) return;
    await _saveLines(
      q,
      [...q.lines, ...picked],
      picked.length == 1
          ? 'Đã thêm ${picked.first.name}.'
          : 'Đã thêm ${picked.length} món.',
    );
  }

  /// Hàng chọn từ kho, giá theo bảng giá của báo giá và chiết khấu của khách.
  Future<List<QuoteLine>> _pick(Quote q) async {
    final id = q.customerId;
    final customer = id == null
        ? null
        : ref.read(customerProvider(id)).valueOrNull;
    final picks = await showPickStockSheet(
      context,
      buyer: buyerOf(customer, q.priceMode),
      taken: {
        for (final l in q.lines)
          if (l.refId case final ref?) '${l.kind == 'unit' ? 'u' : 'i'}:$ref',
      },
    );
    return [for (final p in picks ?? const []) QuoteLine(quoteLineOf(p))];
  }

  Future<void> _setValid(Quote q, DateTime day) => _write(
    () => updateQuote(ref, q.id, {
      'valid_until':
          '${day.year}-${'${day.month}'.padLeft(2, '0')}-'
          '${'${day.day}'.padLeft(2, '0')}',
    }),
    'Có giá trị đến ${Formatters.date(day)}.',
  );

  Future<void> _pickValid(Quote q) async {
    final today = ref.read(inventoryTodayProvider);
    final picked = await pickOmniDate(
      context: context,
      initialDate: q.validUntil ?? today,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365)),
      helpText: 'Có giá trị đến',
    );
    if (picked != null && mounted) await _setValid(q, picked);
  }

  /// Bản in gửi khách; báo giá nháp chia sẻ xong thì chuyển sang Đã gửi.
  Future<void> _print(Quote q) async {
    final id = q.customerId;
    final customer = id == null
        ? null
        : ref.read(customerProvider(id)).valueOrNull;
    var shared = false;
    await openQuotePrint(
      context,
      q,
      company: ref.read(sessionProvider).tenant?.name ?? '',
      phone: customer?.phone,
      address: customer?.address,
      taxCode: customer?.taxCode,
      onShared: () => shared = true,
    );
    if (!shared ||
        !mounted ||
        q.status != QuoteStatus.draft ||
        q.hasOrder ||
        !ref.read(quoteAccessProvider).update) {
      return;
    }
    await _write(
      () => updateQuote(ref, q.id, {'status': 'sent'}),
      '${q.no} đã chuyển sang Đã gửi.',
    );
  }

  /// Đưa báo giá vào đơn đang soạn rồi mở Tạo đơn. Đang soạn dở đơn khác thì
  /// hỏi trước khi thay.
  Future<void> _convert(Quote q) async {
    final draft = ref.read(orderDraftProvider.notifier);
    final ok = await _write(() async {
      try {
        await draft.takeQuote(q.id);
      } catch (e) {
        if (e is! RequestRejectedException ||
            e.reason != draftInUse ||
            !mounted) {
          rethrow;
        }
        final replace = await showOmniConfirm(
          context: context,
          title: 'Thay đơn đang soạn?',
          message: 'Các món đang soạn sẽ bị bỏ, thay bằng hàng của ${q.no}.',
          confirmLabel: 'Thay bằng ${q.no}',
          cancelLabel: 'Giữ lại',
          destructive: true,
        );
        if (!replace) throw const _KeepDraft();
        await draft.takeQuote(q.id, replace: true);
      }
    });
    if (ok && mounted) openCreateOrder(context, ref);
  }

  Future<void> _copy(Quote q) async {
    Quote? made;
    final ok = await _write(() async => made = await copyQuote(ref, q));
    final n = made;
    if (!ok || n == null || !mounted) return;
    InvUi.toast(context, 'Đã tạo ${n.no}.');
    GoRouter.maybeOf(context)?.pushReplacementNamed(
      QuotesRoutes.detail,
      pathParameters: {'quoteId': n.id},
    );
  }

  Future<void> _delete(Quote q) async {
    final ok = await showOmniConfirm(
      context: context,
      title: 'Xoá ${q.no}?',
      message: [
        'Báo giá ${QuoteUi.vnd(q.total)}',
        if (q.customerName.isNotEmpty) 'cho ${q.customerName}',
      ].join(' '),
      confirmLabel: 'Xoá báo giá',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final gone = await _write(() => deleteQuote(ref, q.id), 'Đã xoá ${q.no}.');
    if (!gone || !mounted) return;
    final router = GoRouter.maybeOf(context);
    router == null || router.canPop()
        ? Navigator.of(context).pop()
        : router.go(QuotesRoutes.listPath);
  }

  Future<void> _more(BuildContext btn, Quote q) async {
    final box = btn.findRenderObject() as RenderBox?;
    if (box == null) return;
    final can = ref.read(quoteAccessProvider);
    final answer = can.answer && !q.hasOrder;
    final items = <({String id, IconData icon, String label, bool danger})>[
      (
        id: 'print',
        icon: LucideIcons.share2,
        label: 'Xem và chia sẻ bản in',
        danger: false,
      ),
      if (answer && q.status == QuoteStatus.sent) ...[
        (
          id: 'approve',
          icon: LucideIcons.circleCheck,
          label: 'Khách đồng ý',
          danger: false,
        ),
        (
          id: 'reject',
          icon: LucideIcons.circleX,
          label: 'Khách từ chối',
          danger: false,
        ),
      ],
      // Nháp / hết hạn: nút đáy là việc khác, chuyển thành đơn vẫn được.
      if (answer &&
          ref.read(inventoryPermsProvider).sell &&
          (q.status == QuoteStatus.draft || q.status == QuoteStatus.expired))
        (
          id: 'convert',
          icon: LucideIcons.receiptText,
          label: 'Chuyển thành đơn',
          danger: false,
        ),
      if (can.create)
        (
          id: 'copy',
          icon: LucideIcons.copy,
          label: 'Sao thành báo giá mới',
          danger: false,
        ),
      if (can.delete && !q.hasOrder)
        (
          id: 'delete',
          icon: LucideIcons.trash2,
          label: 'Xoá báo giá',
          danger: true,
        ),
    ];
    final pick = await showOmniAnchoredMenu<String>(
      context: context,
      anchor: box.localToGlobal(Offset.zero) & box.size,
      menuKey: const ValueKey('quote-more-menu'),
      semanticsLabel: 'Thêm',
      builder: (menu) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final m in items)
            OmniAnchoredMenuItem(
              key: ValueKey('quote-menu-${m.id}'),
              icon: m.icon,
              label: m.label,
              divider: m.danger,
              destructive: m.danger,
              onTap: () => Navigator.of(menu).pop(m.id),
            ),
        ],
      ),
    );
    if (!mounted) return;
    switch (pick) {
      case 'print':
        await _print(q);
      case 'approve':
        await _write(() => approveQuote(ref, q.id), 'Đã ghi khách đồng ý.');
      case 'reject':
        if (await openRejectQuoteSheet(context, q) && mounted) {
          InvUi.toast(context, 'Đã ghi khách từ chối.');
        }
      case 'convert':
        await _convert(q);
      case 'copy':
        await _copy(q);
      case 'delete':
        await _delete(q);
    }
  }
}
