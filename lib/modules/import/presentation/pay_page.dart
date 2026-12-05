import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../inventory/application/kho_moi_providers.dart';
import '../../inventory/domain/inventory_models.dart';
import '../../inventory/inventory.dart'
    show
        KhoFileRow,
        openKhoFile,
        pickAndUploadKhoFile,
        showInvOptions,
        showKhoFileSource,
        showMoneyKeypad;
import '../application/nk_actions.dart';
import '../application/nk_providers.dart';
import '../domain/nk_format.dart';
import '../domain/nk_models.dart';
import 'widgets/nk_fields.dart';

/// Thanh toán lô (NK-B, artifact "Nhập khẩu trên app" duyệt 05/12/2026 › Thanh
/// toán lô + Sửa khoản): Còn trả NCC là số chính; Tiền hàng NCC (¥) và Chi phí
/// (₫) theo khoản; chạm một khoản mở khay sửa, + thêm khoản.
///
/// Khác web: không kéo thả đổi thứ tự, không lưới mẫu (`pay_rows`) — app sửa
/// TỪNG khoản (`PUT /kho/lots/{id}/costs/{cid}`), lưu khi bấm Lưu của khay.
/// Khoản từ bảng kê / cược / chia nhiều lô chỉ xem (web `lockOf`).
class NkPayPage extends ConsumerStatefulWidget {
  const NkPayPage({super.key, required this.lotId});

  final String lotId;

  @override
  ConsumerState<NkPayPage> createState() => _NkPayPageState();
}

class _NkPayPageState extends ConsumerState<NkPayPage> {
  NkLot? _local;
  NkLot? _localFor;
  bool _busy = false;

  Future<void> _write(Future<NkLot> Function(NkActions a) run) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final next = await run(ref.read(nkActionsProvider));
      if (!mounted) return;
      setState(() {
        _localFor = ref.read(nkLotProvider(widget.lotId)).valueOrNull;
        _local = next;
      });
    } on Object catch (e) {
      if (mounted) {
        showOmniToast(
          context,
          e is AppException && e.message.trim().isNotEmpty
              ? e.message
              : 'Không lưu được. Thử lại sau.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(NkLot lot, NkCost? cost) async {
    final perms = ref.read(nkPermsProvider);
    final result = await showOmniSheet<_CostResult>(
      context: context,
      guardInput: true,
      builder: (_) => _CostSheet(
        lot: lot,
        cost: cost,
        today: ref.read(nkTodayProvider),
        canFiles: perms.files,
      ),
    );
    if (result == null) return;
    if (cost == null) {
      await _write((a) => a.addCost(lot.id, result.body));
    } else if (result.delete) {
      await _write((a) => a.deleteCost(lot.id, cost.cid));
    } else if (result.body.isNotEmpty) {
      await _write((a) => a.updateCost(lot.id, cost.cid, result.body));
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(nkLotProvider(widget.lotId));
    final fresh = async.valueOrNull;
    if (_local != null && fresh != null && !identical(fresh, _localFor)) {
      _local = null;
    }
    final lot = _local ?? fresh;
    if (lot == null) {
      return Scaffold(
        appBar: const OmniAppBar(title: 'Thanh toán lô'),
        body: OmniAsyncView<NkLot>(
          value: async,
          onRetry: () => ref.invalidate(nkLotProvider(widget.lotId)),
          loading: const OmniSkeletonList(count: 6, height: 60),
          data: (_) => const SizedBox.shrink(),
        ),
      );
    }
    final perms = ref.watch(nkPermsProvider);
    final edit = perms.payEdit && !_busy;
    return Scaffold(
      appBar: OmniAppBar(
        title: 'Thanh toán lô',
        subtitle: 'Lô ${lot.code}',
        actions: [
          if (lot.hasMoney && perms.payEdit)
            IconButton(
              key: const ValueKey('nk-pay-add'),
              tooltip: 'Thêm khoản',
              onPressed: edit ? () => _open(lot, null) : null,
              icon: const Icon(LucideIcons.plus),
            ),
        ],
      ),
      body: !lot.hasMoney
          ? const OmniEmptyState(
              icon: LucideIcons.lock,
              title: 'Chưa có quyền xem tiền của lô',
            )
          : _body(context, lot, edit),
    );
  }

  Widget _body(BuildContext context, NkLot lot, bool edit) {
    final goods = [
      for (final c in lot.costs)
        if (c.yen) c,
    ];
    final fees = [
      for (final c in lot.costs)
        if (!c.yen) c,
    ];
    int sum(Iterable<NkCost> cs, int Function(NkCost) of) =>
        cs.fold(0, (s, c) => s + (c.refund ? -of(c) : of(c)));

    VoidCallback? tapOf(NkCost c) {
      if (c.lock case final lock?) {
        return () => showOmniToast(context, lock.hint);
      }
      return edit ? () => _open(lot, c) : null;
    }

    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        4,
        16,
        OmniFabLayer.listBottom(context, hasFab: false),
      ),
      children: [
        _hero(lot),
        const SizedBox(height: OmniGroupSection.gap),
        OmniGroupSection(
          key: const ValueKey('nk-pay-goods'),
          title: 'Tiền hàng NCC',
          trailingTitle: _Sum('${NkFormat.number(sum(goods, (c) => c.jpy))} ¥'),
          children: [
            for (final c in goods)
              _CostRow(
                key: ValueKey('nk-cost-${c.cid}'),
                cost: c,
                onTap: tapOf(c),
              ),
            if (goods.isEmpty)
              const OmniGroupRow(title: 'Chưa có khoản', chevron: false),
          ],
        ),
        const SizedBox(height: OmniGroupSection.gap),
        OmniGroupSection(
          key: const ValueKey('nk-pay-fees'),
          title: 'Chi phí',
          trailingTitle: _Sum(_vnd(sum(fees, (c) => c.vnd))),
          children: [
            for (final c in fees)
              _CostRow(
                key: ValueKey('nk-cost-${c.cid}'),
                cost: c,
                onTap: tapOf(c),
              ),
            if (fees.isEmpty)
              const OmniGroupRow(title: 'Chưa có khoản', chevron: false),
          ],
        ),
      ],
    );
  }

  Widget _hero(NkLot l) {
    final due = l.dueYen!;
    final open = l.costOpen;
    return OmniTotalCard(
      key: const ValueKey('nk-pay-hero'),
      label: due < 0 ? 'Trả trước NCC' : 'Còn trả NCC',
      trailingLabel: open > 0 ? '$open khoản chưa trả' : 'Đã trả hết',
      amount: due == 0 ? 'Đã trả đủ' : '${NkFormat.number(due.abs())} ¥',
      stats: [
        if (l.goodsYen case final g?)
          OmniTotalStat(value: '${NkFormat.number(g)} ¥', label: 'Tiền hàng'),
        if (l.paidYen case final p?)
          OmniTotalStat(value: '${NkFormat.number(p)} ¥', label: 'Đã trả NCC'),
        if (l.rate case final r?)
          OmniTotalStat(value: NkFormat.rate(r), label: 'Tỉ lệ'),
      ],
    );
  }
}

String _vnd(num n) => '${NkFormat.number(n)}đ';
String _yenText(num n) => '${NkFormat.number(n)} ¥';

class _Sum extends StatelessWidget {
  const _Sum(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: OmniType.caption.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.w600,
      fontFeatures: OmniType.tabular,
    ),
  );
}

/// Một khoản: tên; dòng nhỏ (ngày trả · tỉ lệ / hạn / nguồn / tệp); số tiền +
/// nhãn trạng thái bên phải.
class _CostRow extends StatelessWidget {
  const _CostRow({super.key, required this.cost, required this.onTap});

  final NkCost cost;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = cost;
    final amount = c.yen ? _yenText(c.jpy) : _vnd(c.vnd);
    final sub = [
      if (c.paid && c.date != null) 'Trả ${NkFormat.dayMonth(c.date!)}',
      if (c.rate case final r?) '${NkFormat.rate(r)} đ/¥',
      if (!c.paid && c.dueDate != null) 'Hạn ${NkFormat.dayMonth(c.dueDate!)}',
      if (c.lock case final l?) l.label,
      if (c.lock == null && c.fromCustoms) 'Từ tờ khai',
      if (c.files.isNotEmpty) '${c.files.length} tệp',
    ].join(' · ');
    final (label, tone) = c.paid
        ? ('Đã trả', OmniTone.success)
        : c.fromCustoms && c.status == NkCostStatus.planned
        ? ('Dự kiến', OmniTone.neutral)
        : ('Chưa trả', OmniTone.warning);
    return OmniGroupRow(
      title: c.refund ? '${c.name} (hoàn)' : c.name,
      subtitle: sub.isEmpty ? null : sub,
      chevron: onTap != null,
      onTap: onTap,
      semanticsLabel: [
        c.name,
        '${c.refund ? 'trừ ' : ''}$amount',
        if (sub.isNotEmpty) sub,
        label,
      ].join(', '),
      trailing: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (c.lock != null) ...[
                Icon(
                  LucideIcons.lock,
                  size: 13,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
              ],
              Text(
                '${c.refund ? '−' : ''}$amount',
                style: OmniType.bodyStrong.copyWith(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontFeatures: OmniType.tabular,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          OmniStatusLabel(label: label, tone: tone),
        ],
      ),
    );
  }
}

class _CostResult {
  const _CostResult(this.body, {this.delete = false});

  /// Khoản mới: thân `POST`; khoản có sẵn: chỉ trường đã đổi.
  final Map<String, Object?> body;
  final bool delete;
}

/// Khay sửa / thêm một khoản (artifact "Sửa khoản"): số tiền là số chính
/// (chạm mở bàn phím), Chưa trả | Đã trả, ngày trả + tài khoản (Đã trả) hoặc
/// hạn trả (Chưa trả), số ₫ đã trả cho khoản ¥, tệp đính kèm, Xoá khoản.
class _CostSheet extends ConsumerStatefulWidget {
  const _CostSheet({
    required this.lot,
    required this.cost,
    required this.today,
    required this.canFiles,
  });

  final NkLot lot;
  final NkCost? cost;
  final String today;
  final bool canFiles;

  @override
  ConsumerState<_CostSheet> createState() => _CostSheetState();
}

class _CostSheetState extends ConsumerState<_CostSheet> {
  late final NkCost? _orig = widget.cost;
  late String _name = _orig?.name ?? '';
  late bool _yen = _orig?.yen ?? true;
  late int _amount = _orig == null ? 0 : (_yen ? _orig.jpy : _orig.vnd);
  late int _vndPaid = _orig != null && _orig.yen ? _orig.vnd : 0;
  late bool _paid = _orig?.paid ?? false;
  late String _date = _orig?.date ?? widget.today;
  late String? _due = _orig?.dueDate;
  MoneyAccount? _account;
  late String? _accountId = _orig?.accountId;
  late List<KhoFile> _files = [...?_orig?.files];
  bool _uploading = false;

  bool get _isNew => _orig == null;

  @override
  void initState() {
    super.initState();
    if (_accountId != null) {
      khoMoneyAccounts(ref).then((all) {
        if (!mounted) return;
        setState(
          () => _account = all.where((a) => a.id == _accountId).firstOrNull,
        );
      });
    }
  }

  /// Giá trị hiện tại theo từng trường API (khoản ₫ không gửi `jpy`).
  Map<String, Object?> _current() => {
    'name': _name.trim(),
    if (_yen) 'jpy': _amount,
    'vnd': _yen ? _vndPaid : _amount,
    'status': _paid ? 'paid' : 'planned',
    'date': _paid ? _date : _orig?.date,
    'due_date': _paid ? _orig?.dueDate : _due,
    'account_id': _paid ? _accountId : _orig?.accountId,
    'files': [for (final f in _files) f.toJson()],
  };

  Map<String, Object?> _original(NkCost c) => {
    'name': c.name,
    if (c.yen) 'jpy': c.jpy,
    'vnd': c.vnd,
    'status': c.paid ? 'paid' : 'planned',
    'date': c.date,
    'due_date': c.dueDate,
    'account_id': c.accountId,
    'files': [for (final f in c.files) f.toJson()],
  };

  Map<String, Object?> _changes() {
    final cur = _current();
    final c = _orig;
    if (c == null) {
      return {
        for (final e in cur.entries)
          if (e.value != null &&
              !(e.key == 'files' && (e.value! as List).isEmpty))
            e.key: e.value,
      };
    }
    final old = _original(c);
    String norm(Object? v) => v is List
        ? v.map((f) => (f as Map)['url']).join('|')
        : (v ?? '').toString();
    return {
      for (final e in cur.entries)
        if (norm(e.value) != norm(old[e.key])) e.key: e.value,
    };
  }

  bool get _valid =>
      _name.trim().isNotEmpty &&
      _amount > 0 &&
      (!_paid || _date.isNotEmpty) &&
      !_uploading;

  Future<void> _pickAmount() async {
    final v = await showMoneyKeypad(
      context: context,
      title: _yen ? 'Số tiền ¥' : 'Số tiền',
      initial: _amount,
      unit: _yen ? ' ¥' : 'đ',
    );
    if (v != null && mounted) setState(() => _amount = v);
  }

  Future<void> _pickVndPaid() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Số đ đã trả',
      subtitle: _yenText(_amount),
      initial: _vndPaid,
    );
    if (v != null && mounted) setState(() => _vndPaid = v);
  }

  Future<void> _pickName() async {
    final v = await showOmniPrompt(
      context: context,
      title: 'Tên khoản',
      confirmLabel: 'Xong',
      hintText: _yen ? 'Tiền hàng đợt 2' : 'Cước biển',
      initialValue: _name,
      maxLength: 160,
      fieldKey: const ValueKey('nk-cost-name-input'),
    );
    if (v != null && mounted) setState(() => _name = v.trim());
  }

  Future<void> _pickDue() async {
    final now = NkFormat.parse(widget.today) ?? DateTime.now();
    final d = await pickOmniDate(
      context: context,
      initialDate: NkFormat.parse(_due) ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2, 12, 31),
      helpText: 'Hạn trả',
    );
    if (d != null && mounted) setState(() => _due = NkFormat.ymd(d));
  }

  Future<void> _addFile() async {
    final source = await showKhoFileSource(context);
    if (source == null || !mounted) return;
    setState(() => _uploading = true);
    final f = await pickAndUploadKhoFile(context, ref, source);
    if (!mounted) return;
    setState(() {
      _uploading = false;
      if (f != null) _files = [..._files, f];
    });
  }

  Future<void> _fileTap(KhoFile f) async {
    if (!widget.canFiles) return openKhoFile(context, f);
    final pick = await showInvOptions<String>(
      context: context,
      title: f.name,
      options: const [('open', 'Mở tệp'), ('remove', 'Gỡ khỏi khoản')],
    );
    if (!mounted) return;
    switch (pick?.value) {
      case 'open':
        await openKhoFile(context, f);
      case 'remove':
        setState(
          () => _files = [
            for (final x in _files)
              if (x != f) x,
          ],
        );
    }
  }

  Future<void> _delete() async {
    final ok = await showOmniConfirm(
      context: context,
      title: 'Xoá khoản "${_orig!.name}"?',
      message: _orig.paid
          ? 'Khoản đã trả: số dư tài khoản đổi theo.'
          : 'Khoản biến mất khỏi lô.',
      confirmLabel: 'Xoá khoản',
      destructive: true,
    );
    if (ok && mounted) {
      Navigator.of(context).pop(const _CostResult({}, delete: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final rate = widget.lot.rate;
    final hint = !_yen || _amount == 0
        ? null
        : _paid && _vndPaid > 0
        ? 'Đã trả ${_vnd(_vndPaid)} · ${NkFormat.rate(_vndPaid / _amount)} đ/¥'
        : rate != null
        ? '≈ ${_vnd((_amount * rate).round())} theo ${NkFormat.rate(rate)} đ/¥'
        : null;
    final changes = _changes();
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: _isNew ? 'Khoản mới' : _orig!.name,
        subtitle:
            '${_yen ? 'Tiền hàng NCC' : 'Chi phí'} · Lô ${widget.lot.code}',
      ),
      footer: FilledButton(
        key: const ValueKey('nk-cost-save'),
        onPressed: _valid && (_isNew || changes.isNotEmpty)
            ? () => Navigator.of(context).pop(_CostResult(changes))
            : null,
        child: Text(_isNew ? 'Thêm khoản' : 'Lưu'),
      ),
      children: [
        if (_isNew) ...[
          OmniSegmented(
            key: const ValueKey('nk-cost-kind'),
            labels: const ['Tiền hàng ¥', 'Chi phí ₫'],
            index: _yen ? 0 : 1,
            onChanged: (i) => setState(() {
              _yen = i == 0;
              _vndPaid = 0;
            }),
          ),
          const SizedBox(height: OmniSpacing.md),
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('nk-cost-name'),
                title: 'Tên khoản',
                value: _name.isEmpty ? null : _name,
                trailing: _name.isEmpty ? const NkAddText() : null,
                onTap: _pickName,
              ),
            ],
          ),
        ],
        Semantics(
          button: true,
          label: 'Số tiền ${_yen ? _yenText(_amount) : _vnd(_amount)}',
          excludeSemantics: true,
          child: InkWell(
            key: const ValueKey('nk-cost-amount'),
            onTap: _pickAmount,
            borderRadius: BorderRadius.circular(OmniRadius.xl),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: OmniSpacing.lg),
              child: Column(
                children: [
                  Text(
                    _amount == 0
                        ? 'Nhập số tiền'
                        : (_yen ? _yenText(_amount) : _vnd(_amount)),
                    style: (_amount == 0 ? OmniType.title : OmniType.moneyHero)
                        .copyWith(
                          color: _amount == 0
                              ? scheme.primary
                              : scheme.onSurface,
                        ),
                  ),
                  if (hint != null)
                    Text(
                      hint,
                      key: const ValueKey('nk-cost-hint'),
                      style: OmniType.caption.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontFeatures: OmniType.tabular,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        OmniSegmented(
          key: const ValueKey('nk-cost-status'),
          labels: const ['Chưa trả', 'Đã trả'],
          index: _paid ? 1 : 0,
          onChanged: (i) => setState(() {
            _paid = i == 1;
            // Ngày trả mặc định hôm nay; ngày cũ sau hôm nay không hợp lệ.
            if (_paid && (_date.isEmpty || _date.compareTo(widget.today) > 0)) {
              _date = widget.today;
            }
          }),
        ),
        const SizedBox(height: OmniSpacing.md),
        OmniGroupSection(
          children: [
            if (_paid) ...[
              NkDateRow(
                keyName: 'nk-cost-date',
                title: 'Ngày trả',
                value: _date,
                today: widget.today,
                notAfterToday: true,
                onPicked: (v) => setState(() => _date = v),
              ),
              if (_yen)
                OmniGroupRow(
                  key: const ValueKey('nk-cost-vnd'),
                  title: 'Số đ đã trả',
                  value: _vndPaid > 0 ? _vnd(_vndPaid) : null,
                  trailing: _vndPaid > 0 ? null : const NkAddText(),
                  onTap: _pickVndPaid,
                ),
              NkAccountRow(
                keyName: 'nk-cost-account',
                title: 'Từ tài khoản',
                account: _account,
                onPicked: (a) => setState(() {
                  _account = a;
                  _accountId = a?.id;
                }),
              ),
            ] else
              OmniGroupRow(
                key: const ValueKey('nk-cost-due'),
                title: 'Hạn trả',
                value: _due == null ? null : NkFormat.date(_due!),
                trailing: _due == null ? const NkAddText() : null,
                onTap: _pickDue,
              ),
          ],
        ),
        if (_files.isNotEmpty || widget.canFiles) ...[
          const SizedBox(height: OmniGroupSection.sheetGap),
          OmniGroupSection(
            key: const ValueKey('nk-cost-files'),
            title: 'Tệp đính kèm · ${_files.length}',
            trailingTitle: widget.canFiles
                ? TextButton(
                    key: const ValueKey('nk-cost-file-add'),
                    onPressed: _uploading ? null : _addFile,
                    child: Text(_uploading ? 'Đang tải…' : 'Thêm'),
                  )
                : null,
            children: [
              for (final f in _files)
                KhoFileRow(
                  key: ValueKey('nk-cost-file-${f.id.isEmpty ? f.url : f.id}'),
                  file: f,
                  onTap: () => _fileTap(f),
                ),
              if (_files.isEmpty)
                const OmniGroupRow(title: 'Chưa có tệp', chevron: false),
            ],
          ),
        ],
        if (!_isNew) ...[
          const SizedBox(height: OmniSpacing.sm),
          Center(
            child: TextButton(
              key: const ValueKey('nk-cost-delete'),
              onPressed: _delete,
              style: TextButton.styleFrom(
                foregroundColor: OmniColors.dangerTextOf(context),
              ),
              child: const Text('Xoá khoản'),
            ),
          ),
        ],
      ],
    );
  }
}
