import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../inventory/routes.dart';
import '../application/nk_providers.dart';
import '../domain/nk_format.dart';
import '../domain/nk_models.dart';

/// Mở khay lô (artifact VVbw "Khay lô"). Trả về lô đã lưu, null nếu đóng.
Future<NkLot?> showNkLotSheet(BuildContext context, NkLot lot) =>
    showOmniSheet<NkLot>(
      context: context,
      expand: true,
      guardInput: true,
      builder: (_) => NkLotSheet(lot: lot),
    );

/// Khay lô: trả trước / còn trả NCC + tỉ lệ tạm (chỉ khi có `kho.cost` —
/// API bỏ tiền khi thiếu), lối "Mở lô" sang chi tiết lô Kho mới; hành trình
/// (chặng, ETD / ETA / ATA, tàu, vận đơn, cảng, container · seal, đại lý) —
/// ô trống ghi "Thêm" màu hành động; việc theo quy trình nhóm theo bước.
/// Thay đổi gom lại, "Lưu" gửi một lần (artifact `nhap-khau.html` › App ›
/// Khay lô theo dõi, rà soát 01/12/2026).
///
/// Việc tự đánh dấu (API `proc.items[].auto`, vd ETD, B/L) là ô xám có dấu,
/// không bấm được, đọc "tự động từ dữ liệu lô" (chốt NK-2b 30/11/2026).
class NkLotSheet extends ConsumerStatefulWidget {
  const NkLotSheet({super.key, required this.lot});

  final NkLot lot;

  @override
  ConsumerState<NkLotSheet> createState() => _NkLotSheetState();
}

class _NkLotSheetState extends ConsumerState<NkLotSheet> {
  final _guard = GlobalKey<OmniSheetGuardState>();

  /// Khoá `NkShipRequest` đã đổi → giá trị mới (null = xoá).
  final Map<String, Object?> _ship = {};

  /// Việc tay đã đổi → xong / chưa.
  final Map<String, bool> _proc = {};
  bool _saving = false;

  NkLot get _lot => widget.lot;
  bool get _dirty => _ship.isNotEmpty || _proc.isNotEmpty;

  String? _val(String key, String? current) =>
      _ship.containsKey(key) ? _ship[key] as String? : current;

  NkStage get _stage => _ship.containsKey('stage')
      ? NkStage.of(_ship['stage'] as String?)
      : _lot.stage;

  void _set(String key, Object? value, Object? original) => setState(() {
    if (value == original) {
      _ship.remove(key);
    } else {
      _ship[key] = value;
    }
  });

  Future<void> _pickStage() async {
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
                    key: ValueKey('nk-sheet-stage-${s.key}'),
                    title: s.label,
                    selected: s == _stage,
                    chevron: false,
                    onTap: () => Navigator.of(sheet).pop(s),
                  ),
            ],
          ),
        ],
      ),
    );
    if (picked != null && mounted) {
      _set('stage', picked.key, _lot.stage.key);
    }
  }

  Future<void> _pickDate(String key, String label, String? original) async {
    final today = NkFormat.parse(ref.read(nkTodayProvider)) ?? DateTime.now();
    final current = NkFormat.parse(_val(key, original));
    final d = await pickOmniDate(
      context: context,
      initialDate: current ?? today,
      firstDate: DateTime(today.year - 2),
      lastDate: DateTime(today.year + 2, 12, 31),
      helpText: label,
    );
    if (d != null && mounted) _set(key, NkFormat.ymd(d), original);
  }

  Future<void> _editText(
    String key,
    String label,
    String? original, {
    int maxLength = 60,
  }) async {
    final v = await showOmniPrompt(
      context: context,
      title: label,
      confirmLabel: 'Xong',
      initialValue: _val(key, original) ?? '',
      maxLength: maxLength,
      fieldKey: ValueKey('nk-sheet-input-$key'),
    );
    if (v == null || !mounted) return;
    final t = v.trim();
    _set(key, t.isEmpty ? null : t, original);
  }

  /// "Container · seal": một dòng, chọn sửa ô nào.
  Future<void> _editContainer() async {
    final key = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Container · seal'),
        children: [
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('nk-sheet-pick-container'),
                title: 'Container',
                value: _val('container', _lot.container) ?? 'Thêm',
                onTap: () => Navigator.of(sheet).pop('container'),
              ),
              OmniGroupRow(
                key: const ValueKey('nk-sheet-pick-seal'),
                title: 'Seal',
                value: _val('seal', _lot.seal) ?? 'Thêm',
                onTap: () => Navigator.of(sheet).pop('seal'),
              ),
            ],
          ),
        ],
      ),
    );
    if (key == null || !mounted) return;
    await _editText(
      key,
      key == 'seal' ? 'Seal' : 'Container',
      key == 'seal' ? _lot.seal : _lot.container,
      maxLength: 40,
    );
  }

  /// Mở chi tiết lô Kho mới (cây, chi phí) — đóng khay trước; còn thay đổi
  /// chưa lưu thì hỏi bỏ như kéo đóng.
  Future<void> _openLot() async {
    final router = GoRouter.maybeOf(context);
    if (router == null) return;
    if (_dirty) {
      final ok = await showOmniConfirm(
        context: context,
        title: 'Bỏ thay đổi của lô ${_lot.code}?',
        message: 'Thay đổi chưa lưu sẽ mất.',
        confirmLabel: 'Bỏ thay đổi',
        destructive: true,
      );
      if (!ok || !mounted) return;
    }
    _guard.currentState?.release();
    Navigator.of(context).pop();
    router.pushNamed(
      InventoryRoutes.khoLot,
      pathParameters: {'lotId': _lot.id},
    );
  }

  Future<void> _pickForwarder(List<NkForwarder> all) async {
    final current = _val('forwarder_id', _lot.forwarderId);
    const none = '';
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
                    key: ValueKey('nk-sheet-fwd-${f.id}'),
                    title: f.name,
                    selected: f.id == current,
                    chevron: false,
                    onTap: () => Navigator.of(sheet).pop(f.id),
                  ),
              OmniGroupRow(
                key: const ValueKey('nk-sheet-fwd-none'),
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
    if (picked != null && mounted) {
      _set('forwarder_id', picked == none ? null : picked, _lot.forwarderId);
    }
  }

  void _toggle(NkProcItem item) => setState(() {
    final next = !(_proc[item.key] ?? item.done);
    if (next == item.done) {
      _proc.remove(item.key);
    } else {
      _proc[item.key] = next;
    }
  });

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final lot = await ref
          .read(nkLotSaverProvider)
          .save(_lot, ship: _ship, proc: _proc);
      bumpNk(ref);
      if (!mounted) return;
      _guard.currentState?.release();
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop(lot);
      showOmniToast(null, 'Đã lưu lô ${lot.code}', messenger: messenger);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      // Một phần có thể đã lưu (vd hành trình xong, việc lỗi): tải lại danh sách.
      bumpNk(ref);
      showOmniToast(
        context,
        e is AppException && e.message.trim().isNotEmpty
            ? e.message
            : 'Không lưu được. Thử lại sau.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(nkPermsProvider);
    final steps = ref.watch(nkStepsProvider).valueOrNull ?? const <NkStep>[];
    final fwds =
        ref.watch(nkForwardersProvider).valueOrNull ?? const <NkForwarder>[];
    final w = perms.write && !_saving;
    final l = _lot;
    final received = l.stage == NkStage.received;
    final fwdId = _val('forwarder_id', l.forwarderId);
    final fwdName = fwdId == null
        ? null
        : fwds.where((f) => f.id == fwdId).firstOrNull?.name;
    final done = [
      for (final i in l.proc.items)
        if (_proc[i.key] ?? i.done) i,
    ].length;

    return OmniSheetGuard(
      key: _guard,
      draftKind: 'import.lot',
      keepDraft: false,
      length: OmniSheetLength.short,
      isDirty: () => _dirty,
      discardPrompt: 'Bỏ thay đổi của lô ${l.code}?',
      child: OmniSheetBody(
        header: OmniSheetHeader(
          title: 'Lô ${l.code}',
          subtitle: [
            ?l.supplierName,
            if (l.units > 0) '${NkFormat.number(l.units)} cây',
          ].join(' · '),
        ),
        footer: perms.write
            ? FilledButton(
                key: const ValueKey('nk-sheet-save'),
                onPressed: _dirty && !_saving ? _save : null,
                child: Text(_saving ? 'Đang lưu…' : 'Lưu'),
              )
            : null,
        children: [
          OmniGroupSection(
            key: const ValueKey('nk-sheet-money'),
            children: [
              if (l.dueYen case final due?)
                OmniGroupRow(
                  key: const ValueKey('nk-sheet-due'),
                  title: due < 0 ? 'Trả trước NCC' : 'Còn trả NCC',
                  chevron: false,
                  trailing: Text(
                    due == 0 ? 'Đã trả đủ' : '${NkFormat.number(due.abs())} ¥',
                    style: OmniType.bodyStrong.copyWith(
                      color: due < 0
                          ? OmniColors.successTextOf(context)
                          : due == 0
                          ? Theme.of(context).colorScheme.onSurfaceVariant
                          : Theme.of(context).colorScheme.onSurface,
                      fontFeatures: OmniType.tabular,
                    ),
                  ),
                ),
              if (l.rate case final r?)
                OmniGroupRow(
                  key: const ValueKey('nk-sheet-rate'),
                  title: 'Tỉ lệ tạm',
                  chevron: false,
                  trailing: Text(
                    NkFormat.rate(r),
                    style: OmniType.bodyStrong.copyWith(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontFeatures: OmniType.tabular,
                    ),
                  ),
                ),
              OmniGroupRow(
                key: const ValueKey('nk-sheet-open-lot'),
                title: 'Mở lô',
                value: 'Cây, chi phí',
                onTap: _saving ? null : _openLot,
              ),
            ],
          ),
          const SizedBox(height: OmniGroupSection.sheetGap),
          OmniGroupSection(
            title: 'Hành trình',
            children: [
              OmniGroupRow(
                key: const ValueKey('nk-sheet-stage'),
                title: 'Chặng',
                value: _stage.label,
                onTap: w && !received ? _pickStage : null,
                chevron: w && !received,
              ),
              _dateRow('etd', 'ETD', 'Ngày xuất cảng (ETD)', l.etd, w),
              _dateRow('eta', 'ETA', 'Dự kiến về (ETA)', l.eta, w),
              _dateRow('ata', 'ATA', 'Về cảng thực tế (ATA)', l.ata, w),
              _textRow('vessel', 'Tàu, chuyến', l.vessel, w, max: 120),
              _textRow('bl', 'Vận đơn (B/L)', l.bl, w),
              _textRow('port', 'Cảng đến', l.port, w, max: 80),
              _valueRow(
                key: 'container',
                title: 'Container · seal',
                value: [
                  ?_val('container', l.container),
                  ?_val('seal', l.seal),
                ].join(' · '),
                w: w,
                onTap: _editContainer,
              ),
              _valueRow(
                key: 'forwarder',
                title: 'Đại lý hải quan',
                value: fwdName ?? '',
                w: w,
                onTap: () => _pickForwarder(fwds),
              ),
            ],
          ),
          if (l.proc.items.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 20, 4, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        'Việc theo quy trình',
                        style: OmniType.section.copyWith(
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ),
                  Text(
                    '$done/${l.proc.total}',
                    key: const ValueKey('nk-sheet-proc-count'),
                    semanticsLabel: 'Đã xong $done trên ${l.proc.total} việc',
                    style: OmniType.bodyStrong.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            for (final (i, step) in _stepsOf(steps, l.proc.items).indexed) ...[
              const SizedBox(height: OmniGroupSection.sheetGap),
              OmniGroupSection(
                key: ValueKey('nk-sheet-step-${step.id}'),
                title: [
                  '${i + 1}. ${step.name}',
                  if (step.id == l.proc.currentStep) 'đang ở bước này',
                ].join(' · '),
                children: [
                  for (final item in l.proc.items)
                    if (item.stepId == step.id)
                      _ProcRow(
                        key: ValueKey('nk-proc-${item.key}'),
                        item: item,
                        done: _proc[item.key] ?? item.done,
                        changed: _proc.containsKey(item.key),
                        onTap: w && !item.auto ? () => _toggle(item) : null,
                      ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }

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

  /// Dòng hành trình: có giá trị → chữ xám + ›; trống → "Thêm" màu hành
  /// động (sửa được) hoặc "Chưa có" (chỉ xem).
  Widget _valueRow({
    required String key,
    required String title,
    required String value,
    required bool w,
    required VoidCallback onTap,
  }) {
    final empty = value.isEmpty;
    return OmniGroupRow(
      key: ValueKey('nk-sheet-$key'),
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

  Widget _dateRow(
    String key,
    String title,
    String label,
    String? original,
    bool w,
  ) {
    final v = _val(key, original);
    return _valueRow(
      key: key,
      title: title,
      value: v == null ? '' : NkFormat.date(v),
      w: w,
      onTap: () => _pickDate(key, label, original),
    );
  }

  Widget _textRow(
    String key,
    String title,
    String? original,
    bool w, {
    int max = 60,
  }) => _valueRow(
    key: key,
    title: title,
    value: _val(key, original) ?? '',
    w: w,
    onTap: () => _editText(key, title, original, maxLength: max),
  );
}

/// Một việc quy trình: ô đánh dấu + tên + dòng nhỏ (tự động / ngày đánh dấu).
class _ProcRow extends StatelessWidget {
  const _ProcRow({
    super.key,
    required this.item,
    required this.done,
    required this.changed,
    required this.onTap,
  });

  final NkProcItem item;
  final bool done;
  final bool changed;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final at = item.at == null ? null : NkFormat.dayMonth(item.at!);
    final sub = item.auto
        ? ['tự động', ?at].join(' · ')
        : changed
        ? (done ? 'sẽ đánh dấu khi lưu' : 'sẽ bỏ dấu khi lưu')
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
          borderRadius: const BorderRadius.all(Radius.circular(6)),
        ),
        child: done ? Icon(LucideIcons.check, size: 14, color: mark) : null,
      ),
    );
  }
}
