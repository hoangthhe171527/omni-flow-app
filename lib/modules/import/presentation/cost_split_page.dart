import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/fx_money.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../inventory/inventory.dart';
import '../application/nk_actions.dart';
import '../application/nk_cost_providers.dart';
import '../application/nk_providers.dart';
import '../domain/nk_costs.dart';
import '../domain/nk_format.dart';
import '../domain/nk_pay.dart' show nkMonthOf;
import '../domain/nk_pay_sources.dart';
import '../routes.dart';
import 'widgets/nk_fields.dart';
import 'widgets/nk_nav.dart';
import 'widgets/nk_pay_sources.dart';

/// Khoản chia nhiều lô (artifact nk-splits, web bảng `costSplit.list` của
/// `costs-page.tsx`): tên · ngày, số tiền, cách chia + các lô, Đã trả / Dự
/// kiến. Chạm mở Sửa (có Xoá khoản chia); + Chia khoản mới.
class NkCostSplitsPage extends ConsumerWidget {
  const NkCostSplitsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(nkCostPermsProvider);
    final async = ref.watch(nkCostSplitsProvider);
    final n = async.valueOrNull?.length;
    return Scaffold(
      appBar: OmniAppBar(
        title: 'Khoản chia nhiều lô',
        subtitle: n == null ? null : '$n khoản',
      ),
      body: OmniDockLayer(
        // Header sạch (duyệt 09/12/2026): nút tạo ở đáy, không trên thanh trên.
        dock: !perms.split
            ? null
            : OmniBottomDock(
                action: FilledButton(
                  key: const ValueKey('nk-splits-new'),
                  onPressed: () =>
                      nkPushSub<void>(context, ImportRoutes.newSplit),
                  child: const Text('Chia khoản mới', maxLines: 1),
                ),
              ),
        body: !perms.split
            ? const OmniEmptyState(
                icon: LucideIcons.lock,
                tone: OmniEmptyTone.neutral,
                title: 'Bạn chưa có quyền chia khoản chi',
                message:
                    'Cần quyền “Lập phiếu nhập…” hoặc “Sổ chi phí…”, kèm “Xem giá '
                    'Yên, giá vốn”.',
              )
            : OmniAsyncView<List<NkCostSplit>>(
                value: async,
                onRetry: () => ref.invalidate(nkCostSplitsProvider),
                loading: const OmniSkeletonList(count: 4, height: 72),
                data: (all) => RefreshIndicator.adaptive(
                  onRefresh: () => ref.refresh(nkCostSplitsProvider.future),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(
                      16,
                      4,
                      16,
                      OmniDockLayer.listBottom(context),
                    ),
                    children: [
                      if (all.isEmpty)
                        OmniEmptyState(
                          compact: true,
                          icon: LucideIcons.split,
                          title: 'Chưa có khoản chia nhiều lô',
                          message:
                              'Dùng khi bên dịch vụ báo phí gộp sau vài lô, ví '
                              'dụ phí dịch vụ hải quan.',
                          actionLabel: 'Chia khoản chi cho nhiều lô',
                          onAction: () =>
                              nkPushSub<void>(context, ImportRoutes.newSplit),
                        )
                      else ...[
                        OmniGroupSection(
                          dividerIndent: 16,
                          children: [
                            for (final g in all)
                              OmniMoneyRow(
                                key: ValueKey('nk-split-${g.id}'),
                                title: [
                                  g.name,
                                  if (g.date != null)
                                    NkFormat.dayMonth(g.date!),
                                ].join(' · '),
                                amount: NkFormat.vnd(g.amount),
                                subtitle: Text(
                                  [
                                    g.by.label,
                                    for (final x in g.lots) x.code,
                                  ].join(' · '),
                                  maxLines: 2,
                                  style: TextStyle(
                                    fontFeatures: OmniType.tabular,
                                  ),
                                ),
                                subtitleMaxLines: 2,
                                status: OmniStatusLabel(
                                  label: g.paid ? 'Đã trả' : 'Dự kiến',
                                  tone: g.paid
                                      ? OmniTone.success
                                      : OmniTone.warning,
                                ),
                                onTap: () => nkPushSub<void>(context, g.id),
                              ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                          child: Text(
                            'Chạm để sửa hoặc xoá khoản chia.',
                            style: OmniType.caption.copyWith(
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

/// Chia khoản chi cho nhiều lô (artifact nk-split · nk-money-del, web
/// `CostSplitDialog`): số tiền (₫) là số chính; Đã trả | Dự kiến; loại chi
/// phí (gợi ý), tài khoản, ngày báo phí; cách chia Theo tiền yên · Theo số
/// món · Tự nhập; các lô (mặc định mọi lô chưa chốt có tiền hàng) với phần
/// chia tính đúng như API; "Đã chia X trên Y". Khoản tên "dịch vụ hải quan":
/// lô đã có phí dịch vụ hải quan bị chặn. `POST|PUT /kho/cost-splits`
/// (Idempotency-Key), 422 dưới đúng ô; tháng khoá sổ chặn như Thanh toán lô.
class NkCostSplitPage extends ConsumerStatefulWidget {
  const NkCostSplitPage({super.key, required this.sid});

  /// `new` = khoản mới.
  final String sid;

  @override
  ConsumerState<NkCostSplitPage> createState() => _NkCostSplitPageState();
}

class _NkCostSplitPageState extends ConsumerState<NkCostSplitPage> {
  bool _ready = false;
  NkCostSplit? _group;

  String _name = nkSplitSuggest.first;
  int _amount = 0;
  String _date = '';
  bool _paid = true;
  String? _accountId;
  List<MoneyAccount> _accounts = const [];

  /// Bản Chính đợt 5: trả từ nhiều tài khoản; `null` = một tài khoản.
  List<NkPaySrc>? _multi;
  NkSplitBy _by = NkSplitBy.yen;
  Set<String>? _picked;
  Map<String, int> _manual = const {};

  bool _touched = false;
  bool _busy = false;
  bool _saved = false;
  Map<String, String> _errors = const {};
  String? _formError;

  bool get _isNew => widget.sid == ImportRoutes.newSplit;

  void _init(NkCostSplit? g, String today) {
    _ready = true;
    _group = g;
    _date = today;
    if (g != null) {
      _name = g.name;
      _amount = g.amount;
      _date = g.date ?? today;
      _paid = g.paid;
      _accountId = g.accountId;
      if (g.pays.length > 1) _multi = [...g.pays];
      _by = g.by;
      _picked = {for (final x in g.lots) x.lotId};
      _manual = {for (final x in g.lots) x.lotId: x.amount};
    }
    khoMoneyAccounts(ref).then((all) {
      if (mounted) setState(() => _accounts = all);
    });
  }

  List<NkPaySrc> get _payRows =>
      _multi ??
      [NkPaySrc(id: _group?.pays.firstOrNull?.id, accountId: _accountId)];

  void _edit(VoidCallback f) => setState(() {
    f();
    _touched = true;
  });

  NkSplitPlan _plan(List<KhoLot> rows) => NkSplitPlan(
    rows: rows,
    picked: _picked,
    by: _by,
    manual: _manual,
    amount: _amount,
    name: _name,
    sid: _group?.id,
  );

  Future<void> _pickName() async {
    final pick = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Loại chi phí'),
        children: [
          OmniGroupSection(
            children: [
              for (final s in nkSplitSuggest)
                OmniGroupRow(
                  key: ValueKey('nk-split-name-$s'),
                  title: s,
                  selected: s == _name,
                  chevron: false,
                  onTap: () => Navigator.of(sheet).pop(s),
                ),
              OmniGroupRow(
                key: const ValueKey('nk-split-name-other'),
                title: 'Tên khác…',
                onTap: () => Navigator.of(sheet).pop(''),
              ),
            ],
          ),
        ],
      ),
    );
    if (pick == null || !mounted) return;
    if (pick.isNotEmpty) {
      _edit(() => _name = pick);
      return;
    }
    final v = await showOmniPrompt(
      context: context,
      title: 'Loại chi phí',
      confirmLabel: 'Xong',
      hintText: 'Ví dụ: Bảo hiểm hàng hóa',
      initialValue: nkSplitSuggest.contains(_name) ? '' : _name,
      maxLength: 120,
      fieldKey: const ValueKey('nk-split-name-input'),
    );
    if (v != null && v.trim().isNotEmpty && mounted) {
      _edit(() => _name = v.trim());
    }
  }

  Future<void> _pickAmount() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Số tiền (₫)',
      initial: _amount,
    );
    if (v != null && mounted) _edit(() => _amount = v);
  }

  Future<void> _pickPart(KhoLot l, int current) async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Phần chia cho lô ${l.code}',
      subtitle: 'Số tiền ${NkFormat.vnd(_amount)}',
      initial: current,
    );
    if (v != null && mounted) _edit(() => _manual = {..._manual, l.id: v});
  }

  Future<void> _pickLots(NkSplitPlan plan) async {
    final picked = await showOmniSheet<Set<String>>(
      context: context,
      builder: (_) => _LotPicker(plan: plan),
    );
    if (picked != null && mounted) _edit(() => _picked = picked);
  }

  /// Kiểm như API trước khi gửi (ngày tương lai / tháng khoá sổ của khoản
  /// Đã trả); trả lỗi theo ô.
  Map<String, String> _problems(String today, String? locked) => {
    if (_name.trim().isEmpty) 'name': 'Nhập loại chi phí.',
    if (_amount <= 0) 'amount': 'Nhập số tiền lớn hơn 0.',
    if (_paid && _date.compareTo(today) > 0)
      'date':
          'Khoản ghi Đã trả nhưng ngày trả chưa tới. Đổi sang Dự kiến, hoặc '
          'sửa ngày trả.',
    if (_paid && nkMonthLocked(_date, locked)) 'date': _lockedText(locked!),
    if (_paid && _multi != null) 'pays': ?nkPaySourcesProblem(_multi!, _amount),
  };

  static String _lockedText(String locked) =>
      'Sổ đã khóa đến hết tháng ${nkMonthOf(locked)}. Nhờ admin mở khóa ở '
      'Tài chính › Khóa sổ nếu cần sửa.';

  Future<void> _save(NkSplitPlan plan) async {
    final today = ref.read(nkTodayProvider);
    final locked = ref.read(nkLockedThroughProvider);
    final probs = _problems(today, locked);
    if (probs.isNotEmpty) {
      setState(() {
        _errors = probs;
        _formError = probs.values.first;
      });
      return;
    }
    setState(() {
      _busy = true;
      _errors = const {};
      _formError = null;
    });
    final closed = plan.on.where((l) => l.closed).isNotEmpty;
    try {
      await ref.read(nkActionsProvider).saveCostSplit(_group?.id, {
        ...plan.body(date: _date, paid: _paid, accountId: _accountId),
        if (_paid)
          ...nkPaySourcesFields(
            rows: _payRows,
            total: plan.amount,
            paidOn: _date,
            prevCount: _group?.pays.length ?? 0,
          ),
      });
      if (!mounted) return;
      setState(() => _saved = true);
      showOmniToast(
        context,
        'Đã chia ${NkFormat.vnd(plan.amount)} cho ${plan.count} lô.'
        '${closed ? ' Lô cần chốt lại giá vốn.' : ''}',
      );
      Navigator.of(context).pop();
    } on Object catch (e) {
      if (!mounted) return;
      final errs = nkFieldErrors(e);
      setState(() {
        _busy = false;
        _errors = {
          for (final x in errs.entries)
            // `lots.0.lot_id` → dưới mục Các lô.
            x.key.startsWith('lots') ? 'lots' : x.key: x.value,
        };
        _formError = errs.isEmpty ? nkErrorText(e) : errs.values.first;
      });
    }
  }

  Future<void> _delete(NkCostSplit g) async {
    final ok = await showOmniConfirm(
      context: context,
      title: 'Xoá khoản "${g.name}" khỏi ${g.lots.length} lô?',
      message:
          '${NkFormat.vnd(g.amount)} · '
          '${g.lots.map((x) => x.code).join(', ')}',
      confirmLabel: 'Xoá',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _formError = null;
    });
    try {
      await ref.read(nkActionsProvider).deleteCostSplit(g.id);
      if (!mounted) return;
      setState(() => _saved = true);
      showOmniToast(
        context,
        g.lots.any((x) => x.closed)
            ? 'Đã xoá khoản chia. Lô cần chốt lại giá vốn.'
            : 'Đã xoá khoản chia.',
      );
      Navigator.of(context).pop();
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _formError = nkErrorText(e);
      });
    }
  }

  Future<void> _confirmLeave() async {
    final ok = await showOmniConfirm(
      context: context,
      title: 'Rời trang?',
      message: 'Các thay đổi chưa lưu sẽ mất.',
      confirmLabel: 'Rời trang',
      destructive: true,
    );
    if (ok && mounted) {
      setState(() => _saved = true);
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(nkCostPermsProvider);
    final lots = ref.watch(nkCostLotsProvider);
    final splits = ref.watch(nkCostSplitsProvider);
    final title = _isNew
        ? 'Chia khoản chi cho nhiều lô'
        : 'Sửa khoản chia nhiều lô';
    if (!perms.split) {
      return Scaffold(
        appBar: OmniAppBar(title: title),
        body: OmniEmptyState(
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Bạn chưa có quyền chia khoản chi',
          message:
              'Cần quyền “Lập phiếu nhập…” hoặc “Sổ chi phí…”, kèm “Xem giá '
              'Yên, giá vốn”.',
          actionLabel: 'Quay lại',
          onAction: () => Navigator.of(context).maybePop(),
        ),
      );
    }
    final waiting =
        !lots.hasValue || (!_isNew && !splits.hasValue && !splits.hasError);
    if (!_ready && !waiting) {
      final g = _isNew
          ? null
          : splits.valueOrNull?.where((x) => x.id == widget.sid).firstOrNull;
      if (_isNew || g != null) _init(g, ref.read(nkTodayProvider));
    }
    if (!_ready) {
      final failed = lots.hasError || (!_isNew && splits.hasError);
      final missing = !waiting && !failed;
      return Scaffold(
        appBar: OmniAppBar(title: title),
        body: failed
            ? OmniEmptyState(
                icon: LucideIcons.circleAlert,
                tone: OmniEmptyTone.neutral,
                title: 'Không tải được khoản chia',
                message: 'Máy chủ đang bận hoặc mất kết nối.',
                actionLabel: 'Thử lại',
                onAction: () => ref
                  ..invalidate(nkCostLotsProvider)
                  ..invalidate(nkCostSplitsProvider),
              )
            : missing
            ? OmniEmptyState(
                icon: LucideIcons.searchX,
                tone: OmniEmptyTone.neutral,
                title: 'Không tìm thấy khoản chia này',
                message: 'Khoản có thể đã bị xoá.',
                actionLabel: 'Quay lại',
                onAction: () => Navigator.of(context).maybePop(),
              )
            : const OmniSkeletonList(count: 6, height: 56),
      );
    }
    return PopScope(
      canPop: _saved || !_touched || _busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: OmniAppBar(title: title),
        body: _form(context, lots.value!),
      ),
    );
  }

  Widget _form(BuildContext context, List<KhoLot> all) {
    final today = ref.watch(nkTodayProvider);
    final locked = ref.watch(nkLockedThroughProvider);
    final g = _group;
    // Khoản đã trả trong tháng khoá sổ: API chặn sửa / xoá (`without`).
    final lockedGroup = g != null && g.paid && nkMonthLocked(g.date, locked);
    final ro = lockedGroup || _busy;
    final rows = nkSplitCandidates(all, g);
    final plan = _plan(rows);
    final dateLocked = _paid && nkMonthLocked(_date, locked);
    final scheme = Theme.of(context).colorScheme;
    final danger = OmniColors.dangerTextOf(context);
    final ok = plan.valid && !dateLocked && _date.isNotEmpty;
    final dock = lockedGroup
        ? null
        : OmniBottomDock(
            key: const ValueKey('nk-split-dock'),
            action: OmniTintedButtons(
              child: FilledButton(
                key: const ValueKey('nk-split-save'),
                onPressed: ok && !_busy ? () => _save(plan) : null,
                child: Text(
                  _busy
                      ? 'Đang ghi…'
                      : plan.count > 0 && _amount > 0
                      ? 'Ghi vào ${plan.count} lô · ${NkFormat.vnd(_amount)}'
                      : 'Ghi vào các lô',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          );
    final diff = plan.diff;
    return OmniDockLayer(
      dock: dock,
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          dock == null
              ? OmniFabLayer.listBottom(context, hasFab: false)
              : OmniDockLayer.listBottom(context),
        ),
        children: [
          if (_formError case final e?) ...[
            OmniBanner(
              key: const ValueKey('nk-split-error'),
              tone: OmniBannerTone.danger,
              title: 'Chưa lưu được',
              message: e,
            ),
            const SizedBox(height: OmniSpacing.md),
          ],
          if (lockedGroup) ...[
            OmniBanner(
              key: const ValueKey('nk-split-locked'),
              tone: OmniBannerTone.warning,
              icon: LucideIcons.lock,
              title: 'Tháng ${nkMonthOf(locked!)} đã khoá sổ.',
              message:
                  'Khoản chia đã trả trong tháng này chỉ xem. Muốn sửa, nhờ kế '
                  'toán mở khoá tháng ở Tài chính.',
            ),
            const SizedBox(height: OmniSpacing.md),
          ],
          NkAmountHero(
            key: const ValueKey('nk-split-amount'),
            text: _amount == 0 ? 'Nhập số tiền' : NkFormat.vnd(_amount),
            empty: _amount == 0,
            caption: 'Số tiền (₫) · chạm để sửa',
            semanticsLabel: 'Số tiền ${NkFormat.vnd(_amount)}',
            error: _errors['amount'],
            onTap: ro ? null : _pickAmount,
          ),
          OmniSegmented(
            key: const ValueKey('nk-split-status'),
            labels: const ['Đã trả', 'Dự kiến'],
            index: _paid ? 0 : 1,
            onChanged: (i) {
              if (ro) return;
              _edit(() {
                _paid = i == 0;
                if (_paid && _date.compareTo(today) > 0) _date = today;
              });
            },
          ),
          const SizedBox(height: OmniSpacing.md),
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('nk-split-name'),
                title: 'Loại chi phí',
                value: _name.isEmpty ? null : _name,
                trailing: _name.isEmpty && !ro ? const NkAddText() : null,
                error: _errors['name'],
                onTap: ro ? null : _pickName,
              ),
              ...nkPaySourceRows(
                context,
                keyPrefix: 'nk-split-pay',
                singleKey: 'nk-split-account',
                title: 'Trả từ tài khoản',
                rows: _payRows,
                total: _paid ? _amount : 0,
                accounts: _accounts,
                enabled: !ro,
                error: _multi == null
                    ? _errors['account_id']
                    : _errors['pays'] ?? nkPaySourcesProblem(_multi!, _amount),
                onChanged: (v) => _edit(() {
                  _multi = v.length > 1 ? v : null;
                  _accountId = v.first.accountId;
                }),
              ),
              NkDateRow(
                keyName: 'nk-split-date',
                title: 'Ngày báo phí',
                value: _date,
                today: today,
                notAfterToday: _paid,
                enabled: !ro,
                error:
                    _errors['date'] ??
                    (dateLocked ? _lockedText(locked!) : null),
                onPicked: (v) => _edit(() => _date = v),
              ),
            ],
          ),
          const SizedBox(height: OmniGroupSection.gap),
          const OmniGroupHeader(title: 'Cách chia'),
          OmniSegmented(
            key: const ValueKey('nk-split-by'),
            labels: [for (final b in NkSplitBy.values) b.label],
            index: _by.index,
            onChanged: (i) {
              if (ro) return;
              _edit(() {
                final next = NkSplitBy.values[i];
                // Sang Tự nhập: điền sẵn phần đang chia để sửa tiếp.
                if (next == NkSplitBy.manual && _by != next) {
                  _manual = {
                    ..._manual,
                    for (final l in plan.on) l.id: plan.partOf(l),
                  };
                }
                _by = next;
              });
            },
          ),
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupSection(
            key: const ValueKey('nk-split-lots'),
            title: '${plan.on.length} lô',
            trailingTitle: ro
                ? null
                : TextButton(
                    key: const ValueKey('nk-split-pick'),
                    onPressed: () => _pickLots(plan),
                    child: const Text('Chọn lô'),
                  ),
            children: [
              for (final l in plan.on)
                () {
                  final part = plan.partOf(l);
                  final yen = nkLotYen(l);
                  final manual = _by == NkSplitBy.manual;
                  return OmniGroupRow(
                    key: ValueKey('nk-split-lot-${l.id}'),
                    title: l.code,
                    subtitle: [
                      '${NkFormat.fx(yen, l.fxCurrency)} · ${NkFormat.number(nkLotUnits(l))} ${Vocab.unit}',
                      if (part > 0 && yen > 0)
                        '+${NkFormat.rate(FxMoney.perMajor(part, yen, exponent: l.fxExponent))} '
                            '${NkFormat.perFx(l.fxCurrency)}',
                      if (l.closed) 'Lô đã chốt: chốt lại để tính lại giá vốn',
                    ].join(' · '),
                    value: part > 0 ? NkFormat.vnd(part) : '—',
                    chevron: manual && !ro,
                    onTap: manual && !ro ? () => _pickPart(l, part) : null,
                  );
                }(),
              if (plan.on.isEmpty)
                OmniGroupRow(
                  title: rows.isEmpty
                      ? 'Chưa có lô nào có danh sách hàng để chia.'
                      : 'Chưa chọn lô',
                  chevron: false,
                ),
            ],
          ),
          Padding(
            key: const ValueKey('nk-split-sum'),
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text:
                        'Đã chia ${NkFormat.vnd(plan.used)} trên '
                        '${NkFormat.vnd(_amount)}',
                  ),
                  if (_amount > 0 && diff != 0)
                    TextSpan(
                      text:
                          ' · lệch ${diff > 0 ? '+' : '−'}'
                          '${NkFormat.vnd(diff.abs())}',
                      style: TextStyle(color: danger),
                    ),
                ],
              ),
              style: OmniType.caption.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
                fontFeatures: OmniType.tabular,
              ),
            ),
          ),
          if (plan.mixedFx) ...[
            const SizedBox(height: OmniSpacing.md),
            const OmniBanner(
              key: ValueKey('nk-split-mixed-fx'),
              tone: OmniBannerTone.danger,
              message:
                  'Các lô đã chọn khác ngoại tệ, không chia theo tiền hàng '
                  'được. Chọn cách chia Theo số món hoặc Tự nhập.',
            ),
          ],
          if (plan.noBase) ...[
            const SizedBox(height: OmniSpacing.md),
            const OmniBanner(
              key: ValueKey('nk-split-nobase'),
              tone: OmniBannerTone.danger,
              message:
                  'Các lô đã chọn chưa có tiền hàng / số món để chia. Chọn '
                  'cách chia Tự nhập.',
            ),
          ],
          if (_errors['lots'] case final e?) ...[
            const SizedBox(height: OmniSpacing.md),
            OmniBanner(
              key: const ValueKey('nk-split-lots-error'),
              tone: OmniBannerTone.danger,
              message: e,
            ),
          ],
          if (g != null && !lockedGroup) ...[
            const SizedBox(height: OmniSpacing.sm),
            Center(
              child: TextButton(
                key: const ValueKey('nk-split-delete'),
                onPressed: _busy ? null : () => _delete(g),
                style: TextButton.styleFrom(foregroundColor: danger),
                child: const Text('Xoá khoản chia'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Chọn lô để chia (web bảng có ô tích): lô bị chặn (đã có phí dịch vụ hải
/// quan) không tích được; lô đã chốt ghi "chốt lại". Trả tập lô đã chọn.
class _LotPicker extends StatefulWidget {
  const _LotPicker({required this.plan});

  final NkSplitPlan plan;

  @override
  State<_LotPicker> createState() => _LotPickerState();
}

class _LotPickerState extends State<_LotPicker> {
  late final Set<String> _on = {for (final l in widget.plan.on) l.id};

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Chọn lô',
        subtitle: '${_on.length} lô đã chọn',
      ),
      footer: FilledButton(
        key: const ValueKey('nk-split-pick-done'),
        onPressed: () => Navigator.of(context).pop({..._on}),
        child: Text('Xong · ${_on.length} lô'),
      ),
      children: [
        OmniGroupSection(
          children: [
            for (final l in plan.rows)
              () {
                final b = plan.blocked(l);
                final on = !b && _on.contains(l.id);
                return OmniGroupRow(
                  key: ValueKey('nk-split-pick-${l.id}'),
                  leading: OmniCheckMark(checked: on, enabled: !b),
                  title: [l.code, ?l.supplierName].join(' · '),
                  subtitle: b
                      ? 'Đã có phí dịch vụ hải quan, không chia thêm'
                      : l.closed
                      ? 'Lô đã chốt: chốt lại để tính lại giá vốn'
                      : '${NkFormat.fx(nkLotYen(l), l.fxCurrency)} · '
                            '${nkCostStatusLabel(l)}',
                  chevron: false,
                  semanticsLabel: [
                    l.code,
                    if (b) 'không chọn được' else if (on) 'đã chọn',
                  ].join(', '),
                  onTap: b
                      ? null
                      : () => setState(
                          () => on ? _on.remove(l.id) : _on.add(l.id),
                        ),
                );
              }(),
          ],
        ),
      ],
    );
  }
}
