import 'order_list.dart';

/// Đàn thu cũ đã trừ vào đơn: khi huỷ thì giữ lại hay trả khách.
typedef CancelTradeIn = ({String docId, String code, int amount});

/// Phiếu thu cũ của đơn, gộp theo phiếu.
List<CancelTradeIn> cancelTradeIns(Iterable<OrderPayment> payments) {
  final byDoc = <String, CancelTradeIn>{};
  for (final p in payments) {
    final id = p.sourceId;
    if (p.method != PaymentMethod.tradeIn || id == null) continue;
    byDoc[id] = (
      docId: id,
      code: p.sourceCode ?? id,
      amount: (byDoc[id]?.amount ?? 0) + p.amount.round(),
    );
  }
  return byDoc.values.toList();
}

/// Cách chia tiền đã thu khi huỷ hoặc từ chối đơn. Phần không hoàn, không giữ
/// là còn nợ khách.
class CancelSplit {
  const CancelSplit({
    required this.paid,
    this.refund,
    this.keep = 0,
    this.accountId,
    this.tradeIns = const [],
    this.returned = const {},
  });

  /// Tiền đã thu của đơn, gồm cả đàn thu cũ.
  final int paid;

  /// null = chưa sửa: hoàn hết phần không giữ lại.
  final int? refund;
  final int keep;
  final String? accountId;
  final List<CancelTradeIn> tradeIns;

  /// Phiếu thu cũ trả lại khách; phiếu khác giữ đàn.
  final Set<String> returned;

  /// Phần tiền phải chia sau khi trả đàn cũ.
  int get money {
    final back = tradeIns
        .where((d) => returned.contains(d.docId))
        .fold<int>(0, (s, d) => s + d.amount);
    return paid > back ? paid - back : 0;
  }

  int get refundNow => refund ?? (money > keep ? money - keep : 0);
  int get owed => money - refundNow - keep;
  bool get over => owed < 0;

  CancelSplit copyWith({
    int? Function()? refund,
    int? keep,
    String? accountId,
    Set<String>? returned,
  }) => CancelSplit(
    paid: paid,
    refund: refund == null ? this.refund : refund(),
    keep: keep ?? this.keep,
    accountId: accountId ?? this.accountId,
    tradeIns: tradeIns,
    returned: returned ?? this.returned,
  );

  Map<String, Object?> _body(String accountKey) => {
    if (paid > 0) ...{'refund': refundNow, 'keep': keep},
    if (refundNow > 0) accountKey: ?accountId,
    if (tradeIns.isNotEmpty)
      'trade_ins': [
        for (final d in tradeIns)
          {
            'doc_id': d.docId,
            'action': returned.contains(d.docId) ? 'return' : 'keep',
          },
      ],
  };

  /// Phần tiền của `POST /orders/{id}/cancel`.
  Map<String, Object?> get cancelBody => _body('account_id');

  /// Khối `settlement` của `PATCH /orders/{id}/status` khi từ chối duyệt.
  Map<String, Object?> settlementBody(String date) => {
    ..._body('money_account_id'),
    'date': date,
  };
}
