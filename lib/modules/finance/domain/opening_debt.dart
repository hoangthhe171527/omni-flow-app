import 'package:flutter/foundation.dart';

import '../../../core/utils/json.dart';

/// Loại công nợ đầu kỳ (`GET/POST /finance/opening-debts`).
enum OpeningDebtKind {
  receivable('receivable', 'Phải thu khách'),
  payable('payable', 'Phải trả NCC');

  const OpeningDebtKind(this.wire, this.label);
  final String wire;
  final String label;

  String get paidLabel => this == receivable ? 'Đã thu' : 'Đã trả';
  String get heroLabel =>
      this == receivable ? 'Còn phải thu đầu kỳ' : 'Còn phải trả NCC đầu kỳ';
  String get payActionLabel =>
      this == receivable ? 'Ghi thu đầu kỳ' : 'Ghi trả NCC đầu kỳ';

  static OpeningDebtKind parse(Object? raw) =>
      raw == 'payable' ? payable : receivable;
}

/// Một đợt thu / trả gắn với khoản công nợ đầu kỳ.
@immutable
class OpeningDebtPayment {
  const OpeningDebtPayment({
    required this.id,
    required this.date,
    required this.amount,
    this.accountId,
    this.note,
  });

  factory OpeningDebtPayment.fromJson(Map<String, dynamic> j) =>
      OpeningDebtPayment(
        id: j.strOr('id', ''),
        date: j.strOr('date', ''),
        amount: j.intOr('amount'),
        accountId: j.str('account_id'),
        note: j.str('note'),
      );

  final String id;
  final String date;
  final int amount;
  final String? accountId;
  final String? note;
}

/// Một khoản công nợ đầu kỳ (`OpeningDebtController`).
@immutable
class OpeningDebt {
  const OpeningDebt({
    required this.id,
    required this.kind,
    required this.partyName,
    required this.amount,
    required this.paidAmount,
    required this.remaining,
    required this.asOfDate,
    this.partyType,
    this.partyId,
    this.note,
    this.payments = const [],
  });

  factory OpeningDebt.fromJson(Map<String, dynamic> j) {
    final amount = j.intOr('amount');
    final paid = j.intOr('paid_amount');
    final rem = j.containsKey('remaining')
        ? j.intOr('remaining')
        : (amount - paid).clamp(0, amount);
    return OpeningDebt(
      id: j.strOr('id', ''),
      kind: OpeningDebtKind.parse(j['kind']),
      partyType: j.str('party_type'),
      partyId: j.str('party_id'),
      partyName: j.strOr('party_name', ''),
      amount: amount,
      paidAmount: paid,
      remaining: rem < 0 ? 0 : rem,
      asOfDate: j.strOr('as_of_date', ''),
      note: j.str('note'),
      payments: [
        for (final p in j.mapList('payments')) OpeningDebtPayment.fromJson(p),
      ],
    );
  }

  final String id;
  final OpeningDebtKind kind;
  final String? partyType;
  final String? partyId;
  final String partyName;
  final int amount;
  final int paidAmount;
  final int remaining;
  final String asOfDate;
  final String? note;
  final List<OpeningDebtPayment> payments;

  bool get settled => remaining <= 0;

  double get progress => amount <= 0 ? 0 : (paidAmount / amount).clamp(0, 1);

  String get displayDate {
    final parts = asOfDate.split('-');
    if (parts.length == 3) return '${parts[2]}/${parts[1]}/${parts[0]}';
    return asOfDate;
  }
}
