import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../design/components/components.dart';
import '../../../inventory/inventory.dart';
import '../../application/warranty_providers.dart';
import '../../domain/warranty.dart';
import 'warranty_ui.dart';

/// Lệnh trên một yêu cầu bảo hành, mỗi lệnh một tấm.
enum ClaimCommand { assign, reopen, complete, reject, collect, payFee }

Future<void> showClaimSheet(
  BuildContext context,
  WarrantyClaim claim,
  ClaimCommand command,
) => showOmniSheet<void>(
  context: context,
  guardInput: true,
  builder: (_) => switch (command) {
    ClaimCommand.assign => _AssignSheet(claim: claim),
    ClaimCommand.reopen => _AssignSheet(claim: claim, reopen: true),
    ClaimCommand.complete => _CompleteSheet(claim: claim),
    ClaimCommand.reject => _RejectSheet(claim: claim),
    ClaimCommand.collect => _MoneySheet(claim: claim),
    ClaimCommand.payFee => _MoneySheet(claim: claim, payFee: true),
  },
);

/// Gửi một lệnh rồi đóng tấm. Lỗi thuộc ô nào hiện dưới ô đó; yêu cầu vừa đổi
/// ở máy khác (409) thì đóng tấm vì số đang xem đã cũ.
mixin _ClaimRun<W extends ConsumerStatefulWidget> on ConsumerState<W> {
  bool saving = false;
  Map<String, String> errors = const {};

  void fail(Map<String, String> next) => setState(() => errors = next);

  Future<void> run(
    WarrantyClaim claim,
    String action,
    Map<String, Object?> body, {
    required String done,
  }) async {
    if (saving) return;
    setState(() {
      saving = true;
      errors = const {};
    });
    try {
      await runClaim(ref, claim, action, body);
      if (!mounted) return;
      InvUi.toast(context, '$done ${claim.code}');
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      final fields = {
        if (e is ValidationException)
          for (final key in body.keys) key: ?e.firstFor(key),
      };
      setState(() {
        saving = false;
        errors = fields;
      });
      if (fields.isNotEmpty) return;
      InvUi.toast(context, InvUi.error(e));
      if (e is AppException && e.code == '409') Navigator.of(context).pop();
    }
  }
}

class _Brief extends StatelessWidget {
  const _Brief(this.claim);

  final WarrantyClaim claim;

  @override
  Widget build(BuildContext context) => OmniGroupSection(
    children: [
      OmniMoneyRow(
        title: claim.unitLabel,
        amount: claim.code,
        subtitle: Text([?claim.customerName, claim.description].join(' · ')),
        subtitleMaxLines: 3,
      ),
    ],
  );
}

class _ErrorLine extends StatelessWidget {
  const _ErrorLine(this.text);

  final String text;

  @override
  Widget build(BuildContext context) =>
      OmniBanner(tone: OmniBannerTone.danger, message: text);
}

/// Nhận xử lý, Hẹn lại / đổi thợ, Mở lại: chọn thợ và ngày hẹn xong.
class _AssignSheet extends ConsumerStatefulWidget {
  const _AssignSheet({required this.claim, this.reopen = false});

  final WarrantyClaim claim;
  final bool reopen;

  @override
  ConsumerState<_AssignSheet> createState() => _AssignSheetState();
}

class _AssignSheetState extends ConsumerState<_AssignSheet>
    with _ClaimRun<_AssignSheet> {
  late final DateTime _today = DateUtils.dateOnly(
    ref.read(inventoryTodayProvider),
  );
  late String? _tech = widget.claim.assigneeId;
  late DateTime _due = _initialDue();

  bool get _again => widget.claim.status == ClaimStatus.inProgress;

  DateTime _initialDue() {
    final due = widget.claim.dueOn;
    return !widget.reopen && due != null && !due.isBefore(_today)
        ? due
        : DateUtils.addDaysToDate(_today, 2);
  }

  Future<void> _pickDue() async {
    final v = await pickOmniDate(
      context: context,
      initialDate: _due,
      firstDate: _today,
      lastDate: DateTime(_today.year + 1, _today.month, _today.day),
      helpText: 'Hẹn xong',
    );
    if (v != null && mounted) setState(() => _due = v);
  }

  void _save() {
    final tech = _tech;
    if (tech == null) return fail({'assignee_id': 'Chọn thợ.'});
    run(widget.claim, widget.reopen ? 'reopen' : 'assign', {
      'assignee_id': tech,
      'due_on': InventoryFormat.isoDay(_due),
    }, done: widget.reopen ? 'Đã mở lại' : 'Đã giao thợ');
  }

  @override
  Widget build(BuildContext context) {
    final techs = ref.watch(techniciansProvider);
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: widget.reopen
            ? 'Mở lại ${widget.claim.code}'
            : _again
            ? 'Hẹn lại, đổi thợ'
            : 'Nhận xử lý',
      ),
      footer: FilledButton(
        key: const ValueKey('claim-save'),
        onPressed: saving || !techs.hasValue ? null : _save,
        child: Text(
          saving
              ? 'Đang lưu…'
              : widget.reopen
              ? 'Mở lại'
              : _again
              ? 'Lưu hẹn'
              : 'Giao thợ',
        ),
      ),
      children: [
        _Brief(widget.claim),
        if (errors['assignee_id'] case final text?) _ErrorLine(text),
        switch (techs) {
          AsyncData(:final value) when value.isEmpty => const OmniEmptyState(
            compact: true,
            title: 'Chưa có thợ nào nhận được yêu cầu',
          ),
          AsyncData(:final value) => OmniGroupSection(
            title: 'Thợ',
            dividerIndent: 14,
            children: [
              for (final t in value)
                OmniGroupRow(
                  key: ValueKey('claim-tech-${t.id}'),
                  title: t.name,
                  subtitle: t.team,
                  value: '${t.openCount} việc',
                  selected: t.id == _tech,
                  chevron: false,
                  onTap: () => setState(() {
                    _tech = t.id;
                    errors = const {};
                  }),
                ),
            ],
          ),
          AsyncError(:final error) => OmniErrorView(
            error: InvUi.error(error),
            onRetry: () => ref.invalidate(techniciansProvider),
          ),
          _ => const InvSkeleton(count: 3),
        },
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('claim-due'),
              title: 'Hẹn xong',
              value: WarrantyUi.date(_due),
              error: errors['due_on'],
              onTap: _pickDue,
            ),
          ],
        ),
      ],
    );
  }
}

class _CompleteSheet extends ConsumerStatefulWidget {
  const _CompleteSheet({required this.claim});

  final WarrantyClaim claim;

  @override
  ConsumerState<_CompleteSheet> createState() => _CompleteSheetState();
}

class _CompleteSheetState extends ConsumerState<_CompleteSheet>
    with _ClaimRun<_CompleteSheet> {
  final _result = TextEditingController();
  late final _outReason = TextEditingController(
    text: widget.claim.outOfScopeReason ?? '',
  );
  late int _fee = widget.claim.fee ?? 0;
  late int _charge = widget.claim.charge;

  @override
  void dispose() {
    _result.dispose();
    _outReason.dispose();
    super.dispose();
  }

  Future<void> _money(String title, int now, ValueChanged<int> set) async {
    final v = await showMoneyKeypad(
      context: context,
      title: title,
      initial: now,
    );
    if (v != null && mounted) setState(() => set(v));
  }

  void _save() {
    final result = _result.text.trim();
    if (result.isEmpty) return fail({'result': 'Nhập kết quả sửa.'});
    final reason = _outReason.text.trim();
    final inTermCharge = widget.claim.inWarranty && _charge > 0;
    if (inTermCharge && reason.isEmpty) {
      return fail({
        'out_of_scope_reason': 'Nhập lý do ngoài phạm vi bảo hành khi thu phí.',
      });
    }
    run(widget.claim, 'complete', {
      'result': result,
      'technician_fee': _fee,
      if (!widget.claim.inWarranty || _charge > 0) 'customer_charge': _charge,
      if (inTermCharge) 'out_of_scope_reason': reason,
    }, done: 'Đã hoàn tất');
  }

  @override
  Widget build(BuildContext context) => OmniSheetGuard(
    draftKind: 'warranty.complete',
    keepDraft: false,
    length: OmniSheetLength.short,
    listenable: _result,
    isDirty: () => _result.text.trim().isNotEmpty,
    child: OmniSheetBody(
      header: OmniSheetHeader(title: 'Hoàn tất ${widget.claim.code}'),
      footer: FilledButton(
        key: const ValueKey('claim-save'),
        onPressed: saving ? null : _save,
        child: Text(saving ? 'Đang lưu…' : 'Hoàn tất'),
      ),
      children: [
        _Brief(widget.claim),
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            WarrantyTextField(
              label: 'Kết quả',
              controller: _result,
              fieldKey: const ValueKey('claim-result'),
              hint: 'Đã sửa gì, thử lại thế nào',
              maxLength: 1000,
              error: errors['result'],
            ),
            OmniGroupRow(
              key: const ValueKey('claim-fee'),
              title: 'Phí trả thợ',
              value: InvUi.vnd(_fee),
              error: errors['technician_fee'],
              onTap: () => _money('Phí trả thợ', _fee, (v) => _fee = v),
            ),
            OmniGroupRow(
              key: const ValueKey('claim-charge'),
              title: widget.claim.inWarranty
                  ? 'Thu khách ngoài phạm vi'
                  : 'Thu khách',
              value: InvUi.vnd(_charge),
              error: errors['customer_charge'],
              onTap: () => _money('Thu khách', _charge, (v) => _charge = v),
            ),
            if (widget.claim.inWarranty && _charge > 0)
              WarrantyTextField(
                label: 'Lý do ngoài phạm vi bảo hành',
                controller: _outReason,
                fieldKey: const ValueKey('claim-out-reason'),
                hint: 'Ví dụ: Rơi vỡ, vào nước, tác động ngoại lực',
                maxLength: 300,
                error: errors['out_of_scope_reason'],
              ),
          ],
        ),
      ],
    ),
  );
}

class _RejectSheet extends ConsumerStatefulWidget {
  const _RejectSheet({required this.claim});

  final WarrantyClaim claim;

  @override
  ConsumerState<_RejectSheet> createState() => _RejectSheetState();
}

class _RejectSheetState extends ConsumerState<_RejectSheet>
    with _ClaimRun<_RejectSheet> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _save() {
    final reason = _reason.text.trim();
    if (reason.isEmpty) return fail({'reason': 'Nhập lý do từ chối.'});
    run(widget.claim, 'reject', {'reason': reason}, done: 'Đã từ chối');
  }

  @override
  Widget build(BuildContext context) => OmniSheetGuard(
    draftKind: 'warranty.reject',
    keepDraft: false,
    length: OmniSheetLength.short,
    listenable: _reason,
    isDirty: () => _reason.text.trim().isNotEmpty,
    child: OmniSheetBody(
      header: OmniSheetHeader(title: 'Từ chối ${widget.claim.code}'),
      footer: FilledButton(
        key: const ValueKey('claim-save'),
        onPressed: saving ? null : _save,
        child: Text(saving ? 'Đang lưu…' : 'Từ chối yêu cầu'),
      ),
      children: [
        _Brief(widget.claim),
        OmniGroupSection(
          children: [
            WarrantyTextField(
              label: 'Lý do',
              controller: _reason,
              fieldKey: const ValueKey('claim-reason'),
              hint: 'Gửi cho khách và người tạo',
              maxLength: 500,
              error: errors['reason'],
            ),
          ],
        ),
      ],
    ),
  );
}

/// Thu tiền khách / Trả phí thợ: số tiền lấy từ yêu cầu, chỉ chọn tài khoản và
/// ngày.
class _MoneySheet extends ConsumerStatefulWidget {
  const _MoneySheet({required this.claim, this.payFee = false});

  final WarrantyClaim claim;
  final bool payFee;

  @override
  ConsumerState<_MoneySheet> createState() => _MoneySheetState();
}

class _MoneySheetState extends ConsumerState<_MoneySheet>
    with _ClaimRun<_MoneySheet> {
  late DateTime _on = ref.read(inventoryTodayProvider);
  String? _account;

  Future<void> _pickDate() async {
    final today = ref.read(inventoryTodayProvider);
    final v = await pickOmniDate(
      context: context,
      initialDate: _on,
      firstDate: DateTime(today.year - 1),
      lastDate: today,
      helpText: widget.payFee ? 'Ngày trả' : 'Ngày thu',
    );
    if (v != null && mounted) setState(() => _on = v);
  }

  void _save(String? account) {
    if (account == null) return fail({'account_id': 'Chọn tài khoản.'});
    run(widget.claim, widget.payFee ? 'pay-fee' : 'collect', {
      'account_id': account,
      'date': InventoryFormat.isoDay(_on),
    }, done: widget.payFee ? 'Đã trả thợ' : 'Đã thu tiền');
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.claim;
    final res = ref.watch(khoMoneyAccountsProvider);
    final accounts = res.valueOrNull ?? const <MoneyAccount>[];
    final account =
        _account ?? (accounts.length == 1 ? accounts.single.id : null);
    final verb = widget.payFee ? 'Trả thợ' : 'Thu tiền';
    final amount = InvUi.vnd(widget.payFee ? c.feeDue : c.chargeDue);
    return OmniSheetBody(
      header: OmniSheetHeader(title: '$verb ${c.code}'),
      footer: FilledButton(
        key: const ValueKey('claim-save'),
        onPressed: saving || accounts.isEmpty ? null : () => _save(account),
        child: Text(saving ? 'Đang ghi…' : '$verb · $amount'),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupRow(
              title: widget.payFee ? 'Thợ' : 'Khách hàng',
              value: (widget.payFee ? c.assigneeName : c.customerName) ?? '—',
            ),
            OmniGroupRow(title: 'Số tiền', value: amount),
          ],
        ),
        if (errors['account_id'] case final text?) _ErrorLine(text),
        if (res.isLoading)
          const InvSkeleton(count: 2)
        else if (accounts.isEmpty)
          OmniEmptyState(
            compact: true,
            title: 'Không tải được tài khoản tiền',
            actionLabel: 'Thử lại',
            onAction: () => ref.invalidate(khoMoneyAccountsProvider),
          )
        else
          OmniGroupSection(
            title: widget.payFee ? 'Trả từ' : 'Tiền vào',
            dividerIndent: 14,
            children: [
              for (final a in accounts)
                OmniGroupRow(
                  key: ValueKey('claim-account-${a.id}'),
                  title: a.name,
                  selected: a.id == account,
                  chevron: false,
                  onTap: () => setState(() {
                    _account = a.id;
                    errors = const {};
                  }),
                ),
            ],
          ),
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('claim-date'),
              title: widget.payFee ? 'Ngày trả' : 'Ngày thu',
              value: WarrantyUi.date(_on),
              error: errors['date'],
              onTap: _pickDate,
            ),
          ],
        ),
      ],
    );
  }
}
