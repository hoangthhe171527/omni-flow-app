import 'package:flutter/material.dart';

import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../inventory/inventory.dart' show InvUi;
import '../../domain/warranty.dart';

/// Mẩu chữ + nhãn dùng chung của Bảo hành.
abstract final class WarrantyUi {
  static String date(DateTime? d) => d == null ? '—' : Formatters.date(d);

  static Widget state(WarrantyState s) => OmniStatusLabel(
    label: s.label,
    tone: switch (s) {
      WarrantyState.inTerm => OmniTone.success,
      WarrantyState.soon => OmniTone.warning,
      WarrantyState.out || WarrantyState.none => OmniTone.neutral,
    },
  );

  static Widget claim(WarrantyClaim c, {Key? key}) => OmniStatusLabel(
    key: key,
    label: c.statusLabel,
    tone: c.late
        ? OmniTone.danger
        : switch (c.status) {
            ClaimStatus.fresh => OmniTone.warning,
            ClaimStatus.inProgress => OmniTone.info,
            ClaimStatus.done => OmniTone.success,
            ClaimStatus.rejected => OmniTone.neutral,
          },
  );

  /// Hẹn so với hôm nay: Trễ N ngày, Hôm nay, Ngày mai, Còn N ngày.
  static String due(DateTime on, DateTime today) {
    final n = DateTime.utc(
      on.year,
      on.month,
      on.day,
    ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
    return switch (n) {
      0 => 'Hôm nay',
      1 => 'Ngày mai',
      < 0 => 'Trễ ${-n} ngày',
      _ => 'Còn $n ngày',
    };
  }
}

/// Một cây đã giao: tên · hạn; dưới là serial, khách, ngày giao, yêu cầu đang
/// mở; nhãn tình trạng.
class WarrantyUnitRow extends StatelessWidget {
  const WarrantyUnitRow({
    super.key,
    required this.unit,
    this.onTap,
    this.showCustomer = true,
  });

  final WarrantyUnit unit;
  final VoidCallback? onTap;

  /// Tắt ở Hồ sơ khách.
  final bool showCustomer;

  @override
  Widget build(BuildContext context) {
    final u = unit;
    final who = [?u.serial, if (showCustomer) ?u.customerName].join(' · ');
    return OmniMoneyRow(
      title: u.label,
      amount: WarrantyUi.date(u.until),
      subtitleMaxLines: 4,
      subtitle: Text.rich(
        TextSpan(
          children: [
            if (who.isNotEmpty) TextSpan(text: '$who\n'),
            TextSpan(text: 'Giao ${WarrantyUi.date(u.deliveredOn)}'),
            if (u.openClaim case final c?)
              TextSpan(
                text: ' · ${c.code} đang mở',
                style: TextStyle(color: OmniColors.warningTextOf(context)),
              ),
          ],
        ),
      ),
      status: WarrantyUi.state(u.state),
      onTap: onTap,
    );
  }
}

/// Một yêu cầu: cây · ngày hẹn (đang xử lý) hoặc mã; dưới là khách, thợ, lỗi
/// và tiền khách phải trả khi hết bảo hành.
class WarrantyClaimRow extends StatelessWidget {
  const WarrantyClaimRow({super.key, required this.claim, this.onTap});

  final WarrantyClaim claim;
  final VoidCallback? onTap;

  static String? _charge(WarrantyClaim c) {
    if (c.inWarranty) return null;
    if (c.charge <= 0) return 'Hết bảo hành';
    final verb = c.chargeDue > 0
        ? 'chưa thu'
        : c.status == ClaimStatus.done
        ? 'đã thu'
        : 'thu';
    return 'Hết bảo hành, $verb ${InvUi.vnd(c.charge)}';
  }

  @override
  Widget build(BuildContext context) {
    final c = claim;
    final doing = c.status == ClaimStatus.inProgress;
    final due = doing ? c.dueOn : null;
    final opened = c.openedOn;
    return OmniMoneyRow(
      title: c.unitLabel,
      amount: due == null ? c.code : Formatters.dayMonth(due),
      amountColor: c.late ? OmniColors.dangerTextOf(context) : null,
      subtitleMaxLines: 6,
      subtitle: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: [
                ?c.customerName,
                if (due != null) c.code,
                if (doing)
                  ?c.assigneeName
                else if (opened != null)
                  Formatters.dayMonth(opened),
              ].join(' · '),
            ),
            TextSpan(text: '\n${c.description}'),
            if (_charge(c) case final text?)
              TextSpan(
                text: '\n$text',
                style: TextStyle(color: OmniColors.warningTextOf(context)),
              ),
          ],
        ),
      ),
      status: WarrantyUi.claim(c),
      onTap: onTap,
    );
  }
}

/// Ô chữ nhiều dòng trong nhóm.
class WarrantyTextField extends StatelessWidget {
  const WarrantyTextField({
    super.key,
    required this.label,
    required this.controller,
    required this.fieldKey,
    required this.hint,
    required this.maxLength,
    this.error,
  });

  final String label;
  final TextEditingController controller;
  final Key fieldKey;
  final String hint;
  final int maxLength;
  final String? error;

  @override
  Widget build(BuildContext context) => OmniGroupField(
    label: label,
    error: error,
    child: TextField(
      key: fieldKey,
      controller: controller,
      minLines: 2,
      maxLines: 6,
      maxLength: maxLength,
      buildCounter:
          (_, {required currentLength, required isFocused, maxLength}) => null,
      textCapitalization: TextCapitalization.sentences,
      style: OmniType.body.copyWith(
        color: Theme.of(context).colorScheme.onSurface,
      ),
      decoration: omniBareDecoration(InputDecoration(hintText: hint)),
    ),
  );
}
