import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/domain/industry_vocabulary.dart';
import '../../../../core/utils/fx_money.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../application/inventory_providers.dart';
import '../../application/kho_moi_providers.dart';
import '../../application/order_unit_removal.dart';
import '../../domain/inventory_format.dart';
import '../../domain/kho_moi_models.dart';
import 'inventory_ui.dart';
import 'kho_moi_ui.dart';
import 'kho_note_sheet.dart';
import 'money_keypad_sheet.dart';

/// Tên cây kèm serial ("YAMAHA U1H 4410023") cho câu hỏi / thông báo.
String khoUnitLabel(KhoUnit u) =>
    u.serial.isEmpty ? u.name : '${u.name} ${u.serial}';

/// Khối số tiền lớn giữa sheet (artifact `.amtbox`): số đủ, câu phụ xám.
class KhoSheetAmount extends StatelessWidget {
  const KhoSheetAmount({super.key, required this.amount, this.caption});

  final String amount;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: OmniSpacing.xs),
      child: Column(
        children: [
          Text(
            amount,
            textAlign: TextAlign.center,
            style: OmniType.moneySheet.copyWith(color: scheme.onSurface),
          ),
          if (caption case final c?) ...[
            const SizedBox(height: OmniSpacing.xxs),
            Text(
              c,
              textAlign: TextAlign.center,
              style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Giá vốn đủ (kho-unit-cost)
// ---------------------------------------------------------------------------

/// Sheet "Giá vốn đủ" (artifact kho-unit-cost, web `unit-page.tsx` khối Giá
/// vốn): số đủ ở giữa, câu lô đã chốt / tạm tính, đủ 7 thành phần như web.
/// [canEdit] (`kho.adjust`): nút "Sửa giá vốn" — trả `true` khi bấm.
Future<bool> showKhoUnitCostSheet(
  BuildContext context,
  KhoUnitDetail d, {
  required bool canEdit,
}) async =>
    await showOmniSheet<bool>(
      context: context,
      builder: (sheet) => _CostSheet(d: d, canEdit: canEdit),
    ) ??
    false;

class _CostSheet extends StatelessWidget {
  const _CostSheet({required this.d, required this.canEdit});

  final KhoUnitDetail d;
  final bool canEdit;

  @override
  Widget build(BuildContext context) {
    final u = d.unit;
    final f = u.costFull;
    final base = f?.base ?? u.cost;
    final refurb = f?.refurb ?? u.refurbCost;
    final materials = f?.materials ?? u.materialsCost ?? 0;
    final loose = f?.loose ?? u.looseCost ?? 0;
    final alloc = f?.alloc ?? 0;
    final full = f?.full ?? u.cost;
    final lot = d.lot;
    final lotCode = lot?.code.isNotEmpty == true ? lot!.code : u.lotText;
    final caption = lot == null
        ? (u.costFinal ? null : 'Giá vốn tạm tính')
        : lot.closed
        ? 'Lô $lotCode đã chốt · giá vốn đã khóa'
        : 'Lô $lotCode chưa chốt · giá vốn tạm tính';
    final yen = [
      if (u.yen != null) KhoUi.fx(u.yen, u.fxCurrency),
      if (lot?.rate != null) KhoUi.rate(lot!.rate),
    ];
    // Đa ngành Đợt 4: nhãn theo ngoại tệ của cây (thiếu = ¥, chữ cũ).
    final fxLegacy = FxMoney.isLegacy(u.fxCurrency);
    final priceLabel = fxLegacy ? 'Giá Yên' : 'Giá ${u.fxCurrency}';
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Giá vốn đủ',
        subtitle: [u.name, if (u.serial.isNotEmpty) u.serial].join(' · '),
      ),
      footer: canEdit
          ? OutlinedButton(
              key: const ValueKey('kho-cost-edit'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Sửa giá vốn'),
            )
          : null,
      children: [
        KhoSheetAmount(
          key: const ValueKey('kho-cost-full'),
          amount: KhoUi.vnd(full),
          caption: caption,
        ),
        OmniGroupSection(
          key: const ValueKey('kho-cost-parts'),
          dividerIndent: 14,
          children: [
            if (yen.isNotEmpty)
              OmniGroupRow(
                title: lot?.rate == null
                    ? priceLabel
                    : '$priceLabel · Tỉ lệ của lô',
                value: yen.join(' · '),
                chevron: false,
              ),
            OmniGroupRow(
              title: 'Giá vốn',
              value: KhoUi.vnd(base),
              chevron: false,
            ),
            OmniGroupRow(
              title: 'Chi phí ${Vocab.refurb}',
              value: refurb == null ? '—' : KhoUi.vnd(refurb),
              chevron: false,
            ),
            if (materials > 0)
              OmniGroupRow(
                title: 'Vật tư xưởng đã dùng',
                value: KhoUi.vnd(materials),
                chevron: false,
              ),
            if (loose > 0)
              OmniGroupRow(
                title: 'Việc lẻ (vật tư, thuê ngoài)',
                value: KhoUi.vnd(loose),
                chevron: false,
              ),
            if (alloc > 0)
              OmniGroupRow(
                title: 'Phân bổ ${Vocab.refurb}',
                value: KhoUi.vnd(alloc),
                chevron: false,
              ),
            OmniGroupRow(
              title: fxLegacy
                  ? 'Giá Invoice (JPY)'
                  : 'Giá Invoice (${u.fxCurrency})',
              value: u.invoiceYen == null
                  ? '—'
                  : KhoUi.fx(u.invoiceYen, u.fxCurrency),
              chevron: false,
            ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Đưa vào tân trang đàn điện (kho-unit-refurb)
// ---------------------------------------------------------------------------

/// DỰ PHÒNG — yêu cầu với cây đàn điện của gói `piano` (web `EP_REQUESTS`,
/// nhãn `tasks.json ep.request`), đúng chữ trước Đợt 3b. Chỉ dùng khi API
/// chưa gửi `industry.catalogs.workflows` hoặc gửi hỏng; có thì dùng
/// [khoRefurbRequests].
const khoEpRequests = [
  ('dung', 'Dựng đàn'),
  ('k2', 'Đóng kiện 2 đầu'),
  ('kall', 'Đóng kiện toàn bộ'),
];

/// Yêu cầu (mã, nhãn) của quy trình checklist của gói (Đợt 3b
/// `04-QUY-TRINH.md` §5): mã từ `workflows[flow=checklist].requests`, nhãn từ
/// `work_requests`; vắng → [khoEpRequests].
List<(String, String)> get khoRefurbRequests {
  final keys = Vocab.catalogs.checklistRequests;
  if (keys == null) return khoEpRequests;
  return [
    for (final k in keys)
      (
        k,
        Vocab.catalogs.workRequestLabel(k) ??
            khoEpRequests.where((r) => r.$1 == k).firstOrNull?.$2 ??
            k,
      ),
  ];
}

/// "tân trang đàn điện" (piano, API cũ) / tên quy trình checklist viết
/// thường đầu ("xử lý hàng") — câu báo sau khi đưa cây vào quy trình.
String _refurbListName() {
  final wf = Vocab.catalogs.workflowOf(IndustryFlow.checklist);
  final name = wf?.name;
  if (wf == null || wf.key == 'ep_refurb' || name == null) {
    return '${Vocab.refurb} đàn điện';
  }
  return '${name.substring(0, 1).toLowerCase()}${name.substring(1)}';
}

/// Sheet "Đưa vào tân trang" (artifact kho-unit-refurb, web `unit-refurb.tsx`):
/// ba yêu cầu chọn một chạm, nêu sẵn lý do không đưa được; ghi `POST
/// /tasks/ep/from-units`. Không tạo được việc → câu lý do ngay trong sheet.
/// Trả `true` khi đã tạo việc.
Future<bool> showKhoRefurbSheet(BuildContext context, KhoUnit unit) async =>
    await showOmniSheet<bool>(
      context: context,
      builder: (_) => _RefurbSheet(unit: unit),
    ) ??
    false;

class _RefurbSheet extends ConsumerStatefulWidget {
  const _RefurbSheet({required this.unit});
  final KhoUnit unit;

  @override
  ConsumerState<_RefurbSheet> createState() => _RefurbSheetState();
}

class _RefurbSheetState extends ConsumerState<_RefurbSheet> {
  String _req = Vocab.catalogs.checklistDefaultRequest ?? 'dung';
  bool _busy = false;
  String? _error;

  Future<void> _save() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final u = widget.unit;
    try {
      final r = await ref.read(khoUnitActionsProvider).refurb(u.id, _req);
      if (!mounted) return;
      if (r.created > 0) {
        final req =
            khoRefurbRequests.where((x) => x.$1 == _req).firstOrNull?.$2 ??
            _req;
        final messenger = ScaffoldMessenger.maybeOf(context);
        Navigator.of(context).pop(true);
        showOmniToast(
          null,
          'Đã đưa ${u.name} vào danh sách ${_refurbListName()} · $req.',
          messenger: messenger,
        );
      } else {
        setState(() {
          _busy = false;
          _error = r.reason;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = InvUi.error(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.unit;
    final scheme = Theme.of(context).colorScheme;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Đưa vào ${Vocab.refurb}',
        subtitle: [u.name, if (u.serial.isNotEmpty) u.serial].join(' · '),
      ),
      footer: FilledButton(
        key: const ValueKey('kho-refurb-save'),
        onPressed: _busy ? null : _save,
        child: Text('Đưa vào ${Vocab.refurb}'),
      ),
      children: [
        Semantics(
          header: true,
          child: Text(
            'Yêu cầu với ${Vocab.unit} này',
            style: OmniType.bodySm.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
        Wrap(
          key: const ValueKey('kho-refurb-requests'),
          spacing: OmniSpacing.sm,
          runSpacing: OmniSpacing.sm,
          children: [
            for (final (wire, label) in khoRefurbRequests)
              OmniChoicePill(
                key: ValueKey('kho-refurb-$wire'),
                label: label,
                selected: _req == wire,
                onTap: _busy ? null : () => setState(() => _req = wire),
              ),
          ],
        ),
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('kho-refurb-why'),
              icon: LucideIcons.ban,
              title: 'Không đưa được khi',
              subtitle:
                  'đã ${Vocab.refurb} xong · đã giao · không phải đàn điện · mẫu '
                  'Không ${Vocab.refurb} · đã có việc',
              error: _error,
              chevron: false,
            ),
          ],
        ),
      ],
    );
  }
}

/// Sheet "Mở lại để sửa" (artifact kho-unit-reopen, web `unit-refurb.tsx`):
/// lý do không bắt buộc; ghi `POST /tasks/{id}/ep/reopen`. Trả `true` khi đã
/// mở lại.
Future<bool> showKhoReopenSheet(
  BuildContext context,
  WidgetRef ref,
  KhoUnit unit,
  String taskId,
) async {
  final done = await showKhoNoteSheet(
    context,
    title: 'Mở lại để sửa',
    subtitle: '${unit.name} · đã ${Vocab.refurb} xong',
    message:
        '${Vocab.unitCap} quay về danh sách cần làm với tình trạng Chờ làm, yêu cầu giữ '
        'nguyên.',
    hint: 'Cần sửa lại gì (không bắt buộc) · Ví dụ: khách báo rè loa trái',
    confirmLabel: 'Mở lại ${Vocab.refurb}',
    fieldKey: const ValueKey('kho-reopen-note'),
    confirmKey: const ValueKey('kho-reopen-save'),
    onSubmit: (note) => ref.read(khoUnitActionsProvider).reopen(taskId, note),
  );
  if (done == true && context.mounted) {
    InvUi.toast(
      context,
      'Đã mở lại ${unit.name}. ${Vocab.unitCap} nằm đầu danh sách cần làm.',
    );
  }
  return done == true;
}

// ---------------------------------------------------------------------------
// Gỡ cây khỏi đơn (kho-unit-remove)
// ---------------------------------------------------------------------------

/// Sheet "Gỡ … khỏi đơn …?" (artifact kho-unit-remove, web
/// `remove-order-unit-dialog.tsx`): đọc bản xem trước của server — giá cây
/// bị trừ, giá trị đơn cũ → mới, đã thu, cảnh báo cọc lớn hơn giá trị mới.
/// Bị chặn → câu của server, nút gỡ tắt. Lệnh gỡ lỗi → câu trong sheet.
/// Trả `true` khi đã gỡ.
Future<bool> showKhoRemoveFromOrderSheet(
  BuildContext context, {
  required KhoUnit unit,
  required String orderId,
  String? orderCode,
}) async =>
    await showOmniSheet<bool>(
      context: context,
      builder: (_) =>
          _RemoveSheet(unit: unit, orderId: orderId, orderCode: orderCode),
    ) ??
    false;

class _RemoveSheet extends ConsumerStatefulWidget {
  const _RemoveSheet({
    required this.unit,
    required this.orderId,
    this.orderCode,
  });

  final KhoUnit unit;
  final String orderId;
  final String? orderCode;

  @override
  ConsumerState<_RemoveSheet> createState() => _RemoveSheetState();
}

class _RemoveSheetState extends ConsumerState<_RemoveSheet> {
  late final Future<OrderUnitRemoval> _preview = ref
      .read(orderUnitRemovalProvider)
      .preview(widget.orderId, widget.unit.id);
  bool _busy = false;
  String? _error;

  Future<void> _remove() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final label = khoUnitLabel(widget.unit);
    try {
      final done = await ref
          .read(orderUnitRemovalProvider)
          .remove(widget.orderId, widget.unit.id);
      bumpInventory(ref);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop(true);
      showOmniToast(
        null,
        'Đã gỡ $label · giá trị đơn còn ${KhoUi.vnd(done.valueAfter)}',
        messenger: messenger,
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = InvUi.error(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.unit;
    final scheme = Theme.of(context).colorScheme;
    final code = widget.orderCode;
    return FutureBuilder<OrderUnitRemoval>(
      future: _preview,
      builder: (context, snap) {
        final p = snap.data;
        final loadError = snap.hasError ? InvUi.error(snap.error!) : null;
        final blocked = p?.blocked;
        return OmniSheetBody(
          header: OmniSheetHeader(
            title: code == null || code.isEmpty
                ? 'Gỡ ${u.name} khỏi đơn?'
                : 'Gỡ ${u.name} khỏi đơn $code?',
            subtitle: u.serial.isEmpty ? null : u.serial,
          ),
          footer: OutlinedButton(
            key: const ValueKey('kho-remove-save'),
            style: OutlinedButton.styleFrom(
              foregroundColor: OmniColors.dangerTextOf(context),
            ),
            onPressed: p == null || blocked != null || _busy ? null : _remove,
            child: Text(_busy ? 'Đang gỡ…' : 'Gỡ khỏi đơn'),
          ),
          children: [
            if (loadError != null)
              OmniBanner(
                tone: OmniBannerTone.danger,
                message: loadError.isEmpty
                    ? 'Không tải được số của đơn.'
                    : loadError,
              )
            else if (p == null)
              const InvSkeleton(count: 3, height: 44)
            else ...[
              OmniGroupSection(
                key: const ValueKey('kho-remove-numbers'),
                dividerIndent: 14,
                children: [
                  OmniGroupRow(
                    title: 'Giá ${Vocab.unit} bị trừ',
                    value: '−${KhoUi.vnd(p.price)}',
                    chevron: false,
                  ),
                  OmniGroupRow(
                    title: 'Giá trị đơn',
                    value:
                        '${KhoUi.vnd(p.valueBefore)} thành '
                        '${KhoUi.vnd(p.valueAfter)}',
                    chevron: false,
                  ),
                  OmniGroupRow(
                    title: 'Đã thu',
                    value: KhoUi.vnd(p.paid),
                    chevron: false,
                  ),
                ],
              ),
              if (p.depositOverValue && blocked == null)
                OmniBanner(
                  key: const ValueKey('kho-remove-deposit'),
                  tone: OmniBannerTone.warning,
                  message:
                      'Cọc ${KhoUi.vnd(p.deposit)} lớn hơn giá trị mới. Cọc '
                      'giữ nguyên trên đơn, không chia lại theo ${Vocab.unit}.',
                ),
              if (blocked != null)
                OmniBanner(
                  key: const ValueKey('kho-remove-blocked'),
                  tone: OmniBannerTone.danger,
                  message: blocked,
                ),
            ],
            if (_error case final e?)
              OmniBanner(
                key: const ValueKey('kho-remove-error'),
                tone: OmniBannerTone.danger,
                message: e,
              ),
            Text(
              '${Vocab.unitCap} về Còn bán ở Tồn kho. Việc xưởng của ${Vocab.unit} giữ nguyên.',
              style: OmniType.bodySm.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Tạo việc lẻ gắn cây (parity 101)
// ---------------------------------------------------------------------------

/// Loại việc lẻ (web `LOOSE_KINDS`, nhãn `tasks.json loose.kind`).
const khoLooseKinds = [
  ('repair', 'Sửa chữa'),
  ('polish', 'Vệ sinh · đánh bóng'),
  ('warranty', 'Bảo hành'),
  ('other', 'Khác'),
];

/// Sheet "Tạo việc" từ trang cây (web `UnitTaskButton` → `LooseTaskDialog`
/// với cây gắn sẵn): Việc cần làm (bắt buộc), Cây đàn, Loại việc, Hạn, Chi
/// phí vật tư, thuê ngoài. Tạo việc lẻ rồi gắn cây. Trả id việc khi đã tạo.
Future<String?> showKhoUnitTaskSheet(BuildContext context, KhoUnit unit) =>
    showOmniSheet<String>(
      context: context,
      guardInput: true,
      builder: (_) => _TaskSheet(unit: unit),
    );

class _TaskSheet extends ConsumerStatefulWidget {
  const _TaskSheet({required this.unit});
  final KhoUnit unit;

  @override
  ConsumerState<_TaskSheet> createState() => _TaskSheetState();
}

class _TaskSheetState extends ConsumerState<_TaskSheet> {
  final _title = TextEditingController();
  String _kind = 'repair';
  DateTime? _due;
  int? _cost;
  bool _busy = false;
  String? _titleError;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _pickDue() async {
    final now = ref.read(inventoryTodayProvider);
    final today = DateTime(now.year, now.month, now.day);
    final d = await pickOmniDate(
      context: context,
      initialDate: _due ?? today,
      firstDate: today.subtract(const Duration(days: 365)),
      lastDate: today.add(const Duration(days: 365)),
      helpText: 'Hạn',
    );
    if (d != null && mounted) setState(() => _due = d);
  }

  Future<void> _pickCost() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Chi phí vật tư, thuê ngoài',
      subtitle: widget.unit.name,
      initial: _cost,
    );
    if (v != null && mounted) setState(() => _cost = v);
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _titleError = 'Cần nhập việc cần làm.');
      return;
    }
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final id = await ref
          .read(khoUnitActionsProvider)
          .createTask(
            unitId: widget.unit.id,
            title: title,
            kind: _kind,
            dueDate: _due == null ? null : InventoryFormat.isoDay(_due!),
            cost: _cost != null && _cost! > 0 ? _cost : null,
          );
      if (!mounted) return;
      Navigator.of(context).pop(id);
      showOmniToast(null, 'Đã tạo việc.', messenger: messenger);
    } on KhoTaskSubjectError catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop(e.taskId);
      showOmniToast(
        null,
        'Đã tạo việc nhưng chưa lưu được ${Vocab.unit} đàn. Mở việc để sửa lại.',
        messenger: messenger,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      InvUi.toast(context, InvUi.error(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.unit;
    return OmniSheetBody(
      header: const OmniSheetHeader(
        title: 'Tạo việc',
        subtitle: 'Việc lẻ ngoài quy trình, vẫn tính điểm KPI',
      ),
      footer: FilledButton(
        key: const ValueKey('kho-task-save'),
        onPressed: _busy ? null : _save,
        child: const Text('Lưu'),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupField(
              key: const ValueKey('kho-task-title'),
              label: 'Việc cần làm',
              required: true,
              error: _titleError,
              child: TextField(
                key: const ValueKey('kho-task-title-input'),
                controller: _title,
                maxLength: 255,
                enabled: !_busy,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) {
                  if (_titleError != null) setState(() => _titleError = null);
                },
                style: OmniType.body,
                decoration: omniBareDecoration(
                  const InputDecoration(
                    hintText: 'Thay 2 búa mòn ở quãng cao',
                    counterText: '',
                  ),
                ),
              ),
            ),
            OmniGroupRow(
              title: '${Vocab.unitCap} đàn',
              value: [u.name, if (u.serial.isNotEmpty) u.serial].join(' · '),
              chevron: false,
            ),
          ],
        ),
        Wrap(
          key: const ValueKey('kho-task-kinds'),
          spacing: OmniSpacing.sm,
          runSpacing: OmniSpacing.sm,
          children: [
            for (final (wire, label) in khoLooseKinds)
              OmniChoicePill(
                key: ValueKey('kho-task-kind-$wire'),
                label: label,
                selected: _kind == wire,
                onTap: _busy ? null : () => setState(() => _kind = wire),
              ),
          ],
        ),
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupRow(
              key: const ValueKey('kho-task-due'),
              title: 'Hạn',
              value: _due == null
                  ? 'Chọn'
                  : InventoryFormat.dmy(InventoryFormat.isoDay(_due!)),
              onTap: _busy ? null : _pickDue,
            ),
            OmniGroupRow(
              key: const ValueKey('kho-task-cost'),
              title: 'Chi phí vật tư, thuê ngoài',
              subtitle: 'Tự cộng vào chi phí ${Vocab.refurb} của ${Vocab.unit}',
              value: _cost == null ? 'Thêm' : KhoUi.vnd(_cost),
              onTap: _busy ? null : _pickCost,
            ),
          ],
        ),
      ],
    );
  }
}
