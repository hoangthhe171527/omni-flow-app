import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../inventory/application/kho_moi_providers.dart';
import '../../inventory/domain/inventory_models.dart';
import '../../inventory/presentation/widgets/money_keypad_sheet.dart';
import '../../inventory/routes.dart';
import '../application/nk_providers.dart';
import '../data/nk_api.dart';
import '../domain/nk_format.dart';
import '../domain/nk_models.dart';

/// Chi tiết lô nhập khẩu — MÀN ĐẨY thay khay lô (artifact "Nhập khẩu trên
/// app", duyệt 05/12/2026): Còn trả NCC là số chính; Hành trình; Tiền của lô
/// (Thanh toán, Tờ khai); Cược vỏ container (ghi, hoàn, xoá); Việc theo quy
/// trình; lối sang lô Kho (cây, chứng từ, chốt giá vốn).
///
/// Mỗi thay đổi ghi NGAY (một dòng một lần gửi), không gom "Lưu" như khay cũ:
/// trên màn đẩy không có chỗ cho nút Lưu chung, và rời màn mất thay đổi là
/// kiểu lỗi người dùng không thấy.
class NkLotPage extends ConsumerStatefulWidget {
  const NkLotPage({super.key, required this.lotId});

  final String lotId;

  @override
  ConsumerState<NkLotPage> createState() => _NkLotPageState();
}

class _NkLotPageState extends ConsumerState<NkLotPage> {
  /// Lô server trả sau lần ghi gần nhất — hiện ngay trong lúc tải lại.
  NkLot? _local;

  /// Giá trị provider lúc ghi: provider đổi khác giá trị này là đã tải lại.
  NkLot? _localFor;
  bool _busy = false;

  Future<void> _write(Future<NkLot> Function(NkApi api) run) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final next = await run(ref.read(nkApiProvider));
      if (!mounted) return;
      setState(() {
        _localFor = ref.read(nkLotProvider(widget.lotId)).valueOrNull;
        _local = next;
      });
      bumpNk(ref);
    } on Object catch (e) {
      if (mounted) showOmniToast(context, _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _message(Object e) =>
      e is AppException && e.message.trim().isNotEmpty
      ? e.message
      : 'Không lưu được. Thử lại sau.';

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
        appBar: const OmniAppBar(title: 'Lô hàng'),
        body: OmniAsyncView<NkLot>(
          value: async,
          onRetry: () => ref.invalidate(nkLotProvider(widget.lotId)),
          loading: const OmniSkeletonList(count: 6, height: 52),
          data: (_) => const SizedBox.shrink(),
        ),
      );
    }
    return Scaffold(
      appBar: OmniAppBar(
        title: 'Lô ${lot.code}',
        subtitle: [
          ?lot.supplierName,
          if (lot.units > 0) '${NkFormat.number(lot.units)} cây',
        ].join(' · '),
      ),
      body: _Body(lot: lot, busy: _busy, write: _write),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.lot, required this.busy, required this.write});

  final NkLot lot;
  final bool busy;
  final Future<void> Function(Future<NkLot> Function(NkApi api) run) write;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(nkPermsProvider);
    final steps = ref.watch(nkStepsProvider).valueOrNull ?? const <NkStep>[];
    final fwds =
        ref.watch(nkForwardersProvider).valueOrNull ?? const <NkForwarder>[];
    final w = perms.write && !busy;
    final l = lot;
    final received = l.stage == NkStage.received;
    final fwdName = l.forwarderId == null
        ? null
        : fwds.where((f) => f.id == l.forwarderId).firstOrNull?.name;
    final edit = _Edit(context, ref, lot, write);

    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        4,
        16,
        OmniFabLayer.listBottom(context, hasFab: false),
      ),
      children: [
        _hero(context, l),
        const SizedBox(height: OmniGroupSection.gap),
        OmniGroupSection(
          title: 'Hành trình',
          children: [
            OmniGroupRow(
              key: const ValueKey('nk-lot-stage'),
              title: 'Chặng',
              value: l.stage.label,
              onTap: w && !received ? edit.stage : null,
              chevron: w && !received,
            ),
            edit.dateRow('etd', 'ETD', 'Ngày xuất cảng (ETD)', l.etd, w),
            edit.dateRow('eta', 'ETA', 'Dự kiến về (ETA)', l.eta, w),
            edit.dateRow('ata', 'ATA', 'Về cảng thực tế (ATA)', l.ata, w),
            edit.textRow('vessel', 'Tàu, chuyến', l.vessel, w, max: 120),
            edit.textRow('bl', 'Vận đơn (B/L)', l.bl, w),
            edit.textRow('port', 'Cảng đến', l.port, w, max: 80),
            edit.valueRow(
              key: 'container',
              title: 'Container · seal',
              value: [?l.container, ?l.seal].join(' · '),
              w: w,
              onTap: edit.container,
            ),
            edit.valueRow(
              key: 'forwarder',
              title: 'Đại lý hải quan',
              value: fwdName ?? '',
              w: w,
              onTap: () => edit.forwarder(fwds),
            ),
          ],
        ),
        if (l.hasMoney) ...[
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupSection(
            title: 'Tiền của lô',
            children: [
              OmniGroupRow(
                key: const ValueKey('nk-lot-pay'),
                title: 'Thanh toán lô',
                value: l.costCount == 0
                    ? 'Chưa có khoản'
                    : [
                        '${l.costCount} khoản',
                        if (l.costOpen > 0) 'còn ${l.costOpen}',
                      ].join(' · '),
                onTap: () => _openKhoLot(context),
              ),
              OmniGroupRow(
                key: const ValueKey('nk-lot-customs'),
                title: 'Tờ khai hải quan',
                chevron: false,
                trailing: OmniStatusLabel(
                  label: switch (l.customsStatus) {
                    'cleared' => 'Đã thông quan',
                    'declared' => 'Đã khai',
                    _ => 'Chưa khai',
                  },
                  tone: switch (l.customsStatus) {
                    'cleared' => OmniTone.success,
                    _ => OmniTone.neutral,
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupSection(
            key: const ValueKey('nk-lot-deposits'),
            title: 'Cược vỏ container',
            trailingTitle: perms.money && !busy
                ? TextButton(
                    key: const ValueKey('nk-deposit-add'),
                    onPressed: edit.addDeposit,
                    child: const Text('Thêm'),
                  )
                : null,
            children: [
              for (final d in l.deposits)
                _DepositRow(
                  key: ValueKey('nk-deposit-${d.id}'),
                  deposit: d,
                  onTap: perms.money && !busy && d.held
                      ? () => edit.returnDeposit(d)
                      : null,
                ),
              if (l.deposits.isEmpty)
                const OmniGroupRow(title: 'Chưa có cược', chevron: false),
            ],
          ),
        ],
        if (l.proc.items.isNotEmpty) ...[
          const SizedBox(height: OmniGroupSection.gap),
          for (final (i, step) in _stepsOf(steps, l.proc.items).indexed) ...[
            if (i > 0) const SizedBox(height: OmniGroupSection.sheetGap),
            OmniGroupSection(
              key: ValueKey('nk-lot-step-${step.id}'),
              title: [
                if (i == 0)
                  'Việc theo quy trình · ${l.proc.done}/${l.proc.total}',
                '${i + 1}. ${step.name}',
                if (step.id == l.proc.currentStep) 'đang ở bước này',
              ].join(' · '),
              children: [
                for (final item in l.proc.items)
                  if (item.stepId == step.id)
                    _ProcRow(
                      key: ValueKey('nk-proc-${item.key}'),
                      item: item,
                      onTap: w && !item.auto
                          ? () => write(
                              (api) => api.markProc(l.id, item.key, !item.done),
                            )
                          : null,
                    ),
              ],
            ),
          ],
        ],
        const SizedBox(height: OmniGroupSection.gap),
        OmniGroupSection(
          title: 'Khác',
          children: [
            OmniGroupRow(
              key: const ValueKey('nk-lot-open-kho'),
              title: 'Cây, chứng từ, chốt giá vốn',
              value: 'Mở lô',
              onTap: () => _openKhoLot(context),
            ),
          ],
        ),
      ],
    );
  }

  /// Còn trả NCC là số chính (artifact); thiếu `kho.cost` thì chặng + việc.
  Widget _hero(BuildContext context, NkLot l) {
    final date = l.stage == NkStage.received ? l.receivedAt : l.eta;
    final where = [
      l.stage.short,
      if (date != null)
        '${l.stage == NkStage.received ? 'về kho' : 'về'} ${NkFormat.dayMonth(date)}',
    ].join(' · ');
    final procStat = OmniTotalStat(
      key: const ValueKey('nk-lot-proc'),
      value: '${l.proc.done}/${l.proc.total}',
      label: 'Việc xong',
    );
    if (!l.hasMoney) {
      return OmniTotalCard(
        key: const ValueKey('nk-lot-hero'),
        label: 'Chặng',
        trailingLabel: date == null ? null : NkFormat.date(date),
        amount: l.stage.label,
        stats: [procStat],
      );
    }
    final due = l.dueYen!;
    return OmniTotalCard(
      key: const ValueKey('nk-lot-hero'),
      label: due < 0 ? 'Trả trước NCC' : 'Còn trả NCC',
      trailingLabel: where,
      amount: due == 0 ? 'Đã trả đủ' : '${NkFormat.number(due.abs())} ¥',
      stats: [
        if (l.goodsYen case final g?)
          OmniTotalStat(value: '${NkFormat.number(g)} ¥', label: 'Tiền hàng'),
        if (l.rate case final r?)
          OmniTotalStat(value: NkFormat.rate(r), label: 'Tỉ lệ tạm'),
        procStat,
      ],
    );
  }

  void _openKhoLot(BuildContext context) => GoRouter.of(
    context,
  ).pushNamed(InventoryRoutes.khoLot, pathParameters: {'lotId': lot.id});

  /// Bước có việc trên lô, theo thứ tự quy trình; bước không còn trong cài đặt
  /// (đã đổi tên) vẫn hiện bằng mã bước.
  static List<NkStep> _stepsOf(List<NkStep> steps, List<NkProcItem> items) {
    final ids = <String>[];
    for (final i in items) {
      if (!ids.contains(i.stepId)) ids.add(i.stepId);
    }
    return [
      for (final id in ids)
        steps.where((s) => s.id == id).firstOrNull ??
            NkStep(id: id, stage: NkStage.ordered, name: id),
    ];
  }
}

/// Sửa từng dòng của chi tiết lô — mỗi lần chọn là một lần ghi.
class _Edit {
  _Edit(this.context, this.ref, this.lot, this.write);

  final BuildContext context;
  final WidgetRef ref;
  final NkLot lot;
  final Future<void> Function(Future<NkLot> Function(NkApi api) run) write;

  Future<void> _ship(Map<String, Object?> changes) =>
      write((api) => api.updateShip(lot.id, changes));

  Future<void> stage() async {
    final picked = await showOmniSheet<NkStage>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Đang ở bước'),
        children: [
          OmniGroupSection(
            children: [
              // "Đã về kho" chỉ do Nhận lô của Kho đặt.
              for (final s in NkStage.values)
                if (s != NkStage.received)
                  OmniGroupRow(
                    key: ValueKey('nk-lot-stage-${s.key}'),
                    title: s.label,
                    selected: s == lot.stage,
                    chevron: false,
                    onTap: () => Navigator.of(sheet).pop(s),
                  ),
            ],
          ),
        ],
      ),
    );
    if (picked != null && picked != lot.stage) {
      await _ship({'stage': picked.key});
    }
  }

  Future<void> date(String key, String label, String? original) async {
    final today = NkFormat.parse(ref.read(nkTodayProvider)) ?? DateTime.now();
    final d = await pickOmniDate(
      context: context,
      initialDate: NkFormat.parse(original) ?? today,
      firstDate: DateTime(today.year - 2),
      lastDate: DateTime(today.year + 2, 12, 31),
      helpText: label,
    );
    if (d == null) return;
    final v = NkFormat.ymd(d);
    if (v != original) await _ship({key: v});
  }

  Future<void> text(
    String key,
    String label,
    String? original, {
    int maxLength = 60,
  }) async {
    final v = await showOmniPrompt(
      context: context,
      title: label,
      confirmLabel: 'Lưu',
      initialValue: original ?? '',
      maxLength: maxLength,
      optional: true,
      fieldKey: ValueKey('nk-lot-input-$key'),
    );
    if (v == null) return;
    final t = v.trim();
    final next = t.isEmpty ? null : t;
    if (next != original) await _ship({key: next});
  }

  Future<void> container() async {
    final key = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Container · seal'),
        children: [
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('nk-lot-pick-container'),
                title: 'Container',
                value: lot.container ?? 'Thêm',
                onTap: () => Navigator.of(sheet).pop('container'),
              ),
              OmniGroupRow(
                key: const ValueKey('nk-lot-pick-seal'),
                title: 'Seal',
                value: lot.seal ?? 'Thêm',
                onTap: () => Navigator.of(sheet).pop('seal'),
              ),
            ],
          ),
        ],
      ),
    );
    if (key == null || !context.mounted) return;
    await text(
      key,
      key == 'seal' ? 'Seal' : 'Container',
      key == 'seal' ? lot.seal : lot.container,
      maxLength: 40,
    );
  }

  Future<void> forwarder(List<NkForwarder> all) async {
    const none = '';
    final current = lot.forwarderId;
    final picked = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Đại lý hải quan'),
        children: [
          OmniGroupSection(
            children: [
              for (final f in all)
                if (!f.off || f.id == current)
                  OmniGroupRow(
                    key: ValueKey('nk-lot-fwd-${f.id}'),
                    title: f.name,
                    selected: f.id == current,
                    chevron: false,
                    onTap: () => Navigator.of(sheet).pop(f.id),
                  ),
              OmniGroupRow(
                key: const ValueKey('nk-lot-fwd-none'),
                title: 'Chưa chọn',
                selected: current == null,
                chevron: false,
                onTap: () => Navigator.of(sheet).pop(none),
              ),
            ],
          ),
        ],
      ),
    );
    if (picked == null) return;
    final next = picked == none ? null : picked;
    if (next != current) await _ship({'forwarder_id': next});
  }

  /// Dòng có giá trị → chữ xám + ›; trống → "Thêm" màu hành động (sửa được)
  /// hoặc "Chưa có" (chỉ xem).
  Widget valueRow({
    required String key,
    required String title,
    required String value,
    required bool w,
    required VoidCallback onTap,
  }) {
    final empty = value.isEmpty;
    return OmniGroupRow(
      key: ValueKey('nk-lot-$key'),
      title: title,
      value: empty ? (w ? null : 'Chưa có') : value,
      trailing: empty && w
          ? Text(
              'Thêm',
              style: OmniType.body.copyWith(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            )
          : null,
      onTap: w ? onTap : null,
      chevron: w && !empty,
    );
  }

  Widget dateRow(
    String key,
    String title,
    String label,
    String? original,
    bool w,
  ) => valueRow(
    key: key,
    title: title,
    value: original == null ? '' : NkFormat.date(original),
    w: w,
    onTap: () => date(key, label, original),
  );

  Widget textRow(
    String key,
    String title,
    String? original,
    bool w, {
    int max = 60,
  }) => valueRow(
    key: key,
    title: title,
    value: original ?? '',
    w: w,
    onTap: () => text(key, title, original, maxLength: max),
  );

  Future<void> addDeposit() async {
    final fwds =
        ref.read(nkForwardersProvider).valueOrNull ?? const <NkForwarder>[];
    final holder = lot.forwarderId == null
        ? null
        : fwds.where((f) => f.id == lot.forwarderId).firstOrNull?.name;
    final input = await showOmniSheet<_DepositInput>(
      context: context,
      builder: (_) => _DepositSheet(
        lotCode: lot.code,
        today: ref.read(nkTodayProvider),
        holder: holder,
      ),
    );
    if (input == null) return;
    await write(
      (api) => api.addDeposit(
        lot.id,
        amount: input.amount,
        date: input.date,
        holder: input.holder,
        accountId: input.accountId,
        note: input.note,
      ),
    );
  }

  Future<void> returnDeposit(NkDeposit d) async {
    final input = await showOmniSheet<_ReturnInput>(
      context: context,
      builder: (_) =>
          _ReturnSheet(deposit: d, today: ref.read(nkTodayProvider)),
    );
    if (input == null) return;
    if (input.delete) {
      await write((api) => api.deleteDeposit(lot.id, d.id));
      return;
    }
    await write(
      (api) => api.returnDeposit(
        lot.id,
        d.id,
        returned: input.returned,
        date: input.date,
        accountId: input.accountId,
        reason: input.reason,
      ),
    );
  }
}

String _vnd(num n) => '${NkFormat.number(n)}đ';

/// Một cược: đơn vị giữ · ngày; số tiền; container / ghi chú; nhãn trạng thái.
class _DepositRow extends StatelessWidget {
  const _DepositRow({super.key, required this.deposit, required this.onTap});

  final NkDeposit deposit;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final d = deposit;
    final title = [?d.holder, NkFormat.dayMonth(d.date)].join(' · ');
    final sub = d.held
        ? d.note
        : [
            'Hoàn ${_vnd(d.returned ?? 0)}',
            if (d.deducted > 0) 'trừ ${_vnd(d.deducted)}',
          ].join(' · ');
    return OmniGroupRow(
      title: title,
      subtitle: sub,
      chevron: onTap != null,
      onTap: onTap,
      semanticsLabel: [
        'Cược $title',
        _vnd(d.amount),
        ?sub,
        d.held ? 'chưa hoàn' : 'đã hoàn',
      ].join(', '),
      trailing: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _vnd(d.amount),
            style: OmniType.bodyStrong.copyWith(
              color: Theme.of(context).colorScheme.onSurface,
              fontFeatures: OmniType.tabular,
            ),
          ),
          const SizedBox(height: 2),
          OmniStatusLabel(
            label: d.held ? 'Chưa hoàn' : 'Đã hoàn',
            tone: d.held ? OmniTone.warning : OmniTone.success,
          ),
        ],
      ),
    );
  }
}

class _DepositInput {
  const _DepositInput({
    required this.amount,
    required this.date,
    this.holder,
    this.accountId,
    this.note,
  });

  final int amount;
  final String date;
  final String? holder;
  final String? accountId;
  final String? note;
}

/// Ghi cược vỏ: số tiền (bàn phím số), đơn vị giữ (mặc định đại lý của lô),
/// ngày, tài khoản chi, ghi chú. Nút nêu việc + số tiền.
class _DepositSheet extends ConsumerStatefulWidget {
  const _DepositSheet({
    required this.lotCode,
    required this.today,
    required this.holder,
  });

  final String lotCode;
  final String today;
  final String? holder;

  @override
  ConsumerState<_DepositSheet> createState() => _DepositSheetState();
}

class _DepositSheetState extends ConsumerState<_DepositSheet> {
  int _amount = 0;
  late String _date = widget.today;
  late String? _holder = widget.holder;
  MoneyAccount? _account;
  String? _note;

  Future<void> _pickAmount() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Số tiền cược',
      initial: _amount,
    );
    if (v != null && mounted) setState(() => _amount = v);
  }

  @override
  Widget build(BuildContext context) {
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Cược vỏ container',
        subtitle: 'Lô ${widget.lotCode}',
      ),
      footer: FilledButton(
        key: const ValueKey('nk-deposit-save'),
        onPressed: _amount > 0
            ? () => Navigator.of(context).pop(
                _DepositInput(
                  amount: _amount,
                  date: _date,
                  holder: _holder,
                  accountId: _account?.id,
                  note: _note,
                ),
              )
            : null,
        child: Text(_amount > 0 ? 'Ghi cược · ${_vnd(_amount)}' : 'Ghi cược'),
      ),
      children: [
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('nk-deposit-amount'),
              title: 'Số tiền',
              value: _amount > 0 ? _vnd(_amount) : null,
              trailing: _amount > 0 ? null : const _AddText(),
              onTap: _pickAmount,
            ),
            OmniGroupRow(
              key: const ValueKey('nk-deposit-holder'),
              title: 'Bên giữ cược',
              value: _holder,
              trailing: _holder == null ? const _AddText() : null,
              onTap: () async {
                final v = await showOmniPrompt(
                  context: context,
                  title: 'Bên giữ cược',
                  confirmLabel: 'Xong',
                  initialValue: _holder ?? '',
                  maxLength: 120,
                  optional: true,
                );
                if (v != null && mounted) {
                  setState(() => _holder = v.trim().isEmpty ? null : v.trim());
                }
              },
            ),
            _DateRow(
              keyName: 'nk-deposit-date',
              title: 'Ngày cược',
              value: _date,
              today: widget.today,
              onPicked: (v) => setState(() => _date = v),
            ),
            _AccountRow(
              keyName: 'nk-deposit-account',
              title: 'Chi từ tài khoản',
              account: _account,
              onPicked: (a) => setState(() => _account = a),
            ),
            OmniGroupRow(
              key: const ValueKey('nk-deposit-note'),
              title: 'Ghi chú',
              value: _note,
              trailing: _note == null ? const _AddText() : null,
              onTap: () async {
                final v = await showOmniPrompt(
                  context: context,
                  title: 'Ghi chú',
                  confirmLabel: 'Xong',
                  initialValue: _note ?? '',
                  maxLength: 500,
                  optional: true,
                );
                if (v != null && mounted) {
                  setState(() => _note = v.trim().isEmpty ? null : v.trim());
                }
              },
            ),
          ],
        ),
      ],
    );
  }
}

class _ReturnInput {
  const _ReturnInput({
    this.returned = 0,
    this.date = '',
    this.accountId,
    this.reason,
    this.delete = false,
  });

  final int returned;
  final String date;
  final String? accountId;
  final String? reason;
  final bool delete;
}

/// Hoàn cược (artifact): số hoàn là số chính, phần trừ thành khoản chi của
/// lô; nút nêu việc + số tiền. "Xoá cược" (ghi nhầm) hỏi lại trước.
class _ReturnSheet extends ConsumerStatefulWidget {
  const _ReturnSheet({required this.deposit, required this.today});

  final NkDeposit deposit;
  final String today;

  @override
  ConsumerState<_ReturnSheet> createState() => _ReturnSheetState();
}

class _ReturnSheetState extends ConsumerState<_ReturnSheet> {
  late int _returned = widget.deposit.amount;
  late String _date = widget.today;
  MoneyAccount? _account;
  String? _reason;

  int get _deducted => widget.deposit.amount - _returned;

  Future<void> _pickAmount() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Số tiền hoàn',
      subtitle: 'Cược ${_vnd(widget.deposit.amount)}',
      initial: _returned,
    );
    if (v == null || !mounted) return;
    if (v > widget.deposit.amount) {
      showOmniToast(context, 'Số hoàn không quá số cược.');
      return;
    }
    setState(() => _returned = v);
  }

  Future<void> _delete() async {
    final ok = await showOmniConfirm(
      context: context,
      title: 'Xoá cược ${_vnd(widget.deposit.amount)}?',
      message: 'Dùng khi ghi nhầm. Cược đã hoàn thì không xoá được.',
      confirmLabel: 'Xoá cược',
      destructive: true,
    );
    if (ok && mounted) {
      Navigator.of(context).pop(const _ReturnInput(delete: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final d = widget.deposit;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Hoàn cược',
        subtitle: [?d.holder, 'cược ${_vnd(d.amount)}'].join(' · '),
      ),
      footer: FilledButton(
        key: const ValueKey('nk-return-save'),
        onPressed: () => Navigator.of(context).pop(
          _ReturnInput(
            returned: _returned,
            date: _date,
            accountId: _account?.id,
            reason: _deducted > 0 ? _reason : null,
          ),
        ),
        child: Text('Ghi hoàn · ${_vnd(_returned)}'),
      ),
      children: [
        Semantics(
          button: true,
          label: 'Số tiền hoàn ${_vnd(_returned)}',
          excludeSemantics: true,
          child: InkWell(
            key: const ValueKey('nk-return-amount'),
            onTap: _pickAmount,
            borderRadius: BorderRadius.circular(OmniRadius.xl),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: OmniSpacing.lg),
              child: Column(
                children: [
                  Text(
                    _vnd(_returned),
                    style: OmniType.moneyHero.copyWith(color: scheme.onSurface),
                  ),
                  if (_deducted > 0)
                    Text(
                      'trừ ${_vnd(_deducted)} thành khoản chi của lô',
                      key: const ValueKey('nk-return-deducted'),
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
        OmniGroupSection(
          children: [
            _DateRow(
              keyName: 'nk-return-date',
              title: 'Ngày hoàn',
              value: _date,
              today: widget.today,
              onPicked: (v) => setState(() => _date = v),
            ),
            _AccountRow(
              keyName: 'nk-return-account',
              title: 'Vào tài khoản',
              account: _account,
              onPicked: (a) => setState(() => _account = a),
            ),
            if (_deducted > 0)
              OmniGroupRow(
                key: const ValueKey('nk-return-reason'),
                title: 'Lý do trừ',
                value: _reason,
                trailing: _reason == null ? const _AddText() : null,
                onTap: () async {
                  final v = await showOmniPrompt(
                    context: context,
                    title: 'Lý do trừ',
                    confirmLabel: 'Xong',
                    initialValue: _reason ?? '',
                    maxLength: 500,
                    optional: true,
                  );
                  if (v != null && mounted) {
                    setState(
                      () => _reason = v.trim().isEmpty ? null : v.trim(),
                    );
                  }
                },
              ),
          ],
        ),
        const SizedBox(height: OmniSpacing.sm),
        Center(
          child: TextButton(
            key: const ValueKey('nk-deposit-delete'),
            onPressed: _delete,
            style: TextButton.styleFrom(
              foregroundColor: OmniColors.dangerTextOf(context),
            ),
            child: const Text('Xoá cược'),
          ),
        ),
      ],
    );
  }
}

/// "Thêm" màu hành động cho ô trống sửa được.
class _AddText extends StatelessWidget {
  const _AddText();

  @override
  Widget build(BuildContext context) => Text(
    'Thêm',
    style: OmniType.body.copyWith(
      color: Theme.of(context).colorScheme.primary,
      fontWeight: FontWeight.w600,
    ),
  );
}

class _DateRow extends StatelessWidget {
  const _DateRow({
    required this.keyName,
    required this.title,
    required this.value,
    required this.today,
    required this.onPicked,
  });

  final String keyName;
  final String title;
  final String value;
  final String today;
  final ValueChanged<String> onPicked;

  @override
  Widget build(BuildContext context) => OmniGroupRow(
    key: ValueKey(keyName),
    title: title,
    value: value == today
        ? 'Hôm nay, ${NkFormat.dayMonth(value)}'
        : NkFormat.date(value),
    onTap: () async {
      final now = NkFormat.parse(today) ?? DateTime.now();
      final d = await pickOmniDate(
        context: context,
        initialDate: NkFormat.parse(value) ?? now,
        firstDate: DateTime(now.year - 2),
        lastDate: DateTime(now.year + 1, 12, 31),
        helpText: title,
      );
      if (d != null) onPicked(NkFormat.ymd(d));
    },
  );
}

/// Chọn tài khoản tiền (`GET /kho/money-accounts`); không tải được → không
/// chọn, API nhận thiếu (Sổ quỹ để "Chưa chọn").
class _AccountRow extends ConsumerWidget {
  const _AccountRow({
    required this.keyName,
    required this.title,
    required this.account,
    required this.onPicked,
  });

  final String keyName;
  final String title;
  final MoneyAccount? account;
  final ValueChanged<MoneyAccount?> onPicked;

  @override
  Widget build(BuildContext context, WidgetRef ref) => OmniGroupRow(
    key: ValueKey(keyName),
    title: title,
    value: account?.name ?? 'Chưa chọn',
    onTap: () async {
      final all = await khoMoneyAccounts(ref);
      if (!context.mounted) return;
      if (all.isEmpty) {
        showOmniToast(context, 'Chưa có tài khoản tiền để chọn.');
        return;
      }
      final picked = await showOmniSheet<MoneyAccount>(
        context: context,
        builder: (sheet) => OmniSheetBody(
          header: OmniSheetHeader(title: title),
          children: [
            OmniGroupSection(
              children: [
                for (final a in all)
                  OmniGroupRow(
                    key: ValueKey('$keyName-${a.id}'),
                    title: a.name,
                    selected: a.id == account?.id,
                    chevron: false,
                    onTap: () => Navigator.of(sheet).pop(a),
                  ),
              ],
            ),
          ],
        ),
      );
      if (picked != null) onPicked(picked);
    },
  );
}

/// Một việc quy trình: ô đánh dấu + tên + dòng nhỏ (tự động / ngày đánh dấu).
class _ProcRow extends StatelessWidget {
  const _ProcRow({super.key, required this.item, required this.onTap});

  final NkProcItem item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final done = item.done;
    final at = item.at == null ? null : NkFormat.dayMonth(item.at!);
    final sub = item.auto
        ? ['tự động', ?at].join(' · ')
        : done && at != null
        ? 'đã đánh dấu · $at'
        : null;
    final Color fill;
    final Color border;
    final Color mark;
    if (item.auto) {
      fill = OmniColors.trackOf(context);
      border = OmniColors.trackOf(context);
      mark = scheme.onSurfaceVariant;
    } else if (done) {
      fill = scheme.primary;
      border = scheme.primary;
      mark = scheme.onPrimary;
    } else {
      fill = Colors.transparent;
      border = OmniColors.controlBorderOf(context);
      mark = Colors.transparent;
    }
    return OmniGroupRow(
      title: item.doc,
      subtitle: sub,
      chevron: false,
      onTap: onTap,
      semanticsLabel: [
        item.doc,
        done ? 'đã xong' : 'chưa xong',
        if (item.auto) 'tự động từ dữ liệu lô',
      ].join(', '),
      leading: Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          color: fill,
          border: Border.all(color: border, width: 2),
          borderRadius: const BorderRadius.all(Radius.circular(OmniRadius.xs)),
        ),
        child: done ? Icon(LucideIcons.check, size: 14, color: mark) : null,
      ),
    );
  }
}
