import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/nk_providers.dart';
import '../data/nk_api.dart';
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

/// Khay lô: chặng, ETD / ETA / ATA, tàu, vận đơn, cảng, container, đại lý;
/// việc theo quy trình nhóm theo bước. Thay đổi gom lại, "Lưu" gửi một lần.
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
    final api = ref.read(nkApiProvider);
    try {
      var lot = _lot;
      if (_ship.isNotEmpty) lot = await api.updateShip(lot.id, Map.of(_ship));
      for (final e in _proc.entries) {
        lot = await api.markProc(lot.id, e.key, e.value);
      }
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
    String show(String? v) => v ?? 'Chưa có';
    String day(String? v) => v == null ? 'Chưa có' : NkFormat.date(v);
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
            if (l.units > 0) '${NkFormat.number(l.units)} món',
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
            children: [
              OmniGroupRow(
                key: const ValueKey('nk-sheet-stage'),
                title: 'Đang ở bước',
                value: _stage.label,
                onTap: w && !received ? _pickStage : null,
                chevron: w && !received,
              ),
              _dateRow('etd', 'Ngày xuất cảng (ETD)', l.etd, w, day),
              _dateRow('eta', 'Dự kiến về (ETA)', l.eta, w, day),
              _dateRow('ata', 'Về cảng thực tế (ATA)', l.ata, w, day),
              _textRow('vessel', 'Tàu, chuyến', l.vessel, w, show, max: 120),
              _textRow('bl', 'Vận đơn (B/L)', l.bl, w, show),
              _textRow('port', 'Cảng đến', l.port, w, show, max: 80),
              _textRow('container', 'Container', l.container, w, show, max: 40),
              OmniGroupRow(
                key: const ValueKey('nk-sheet-forwarder'),
                title: 'Đại lý hải quan',
                value: fwdName ?? 'Chưa chọn',
                onTap: w ? () => _pickForwarder(fwds) : null,
                chevron: w,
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

  Widget _dateRow(
    String key,
    String label,
    String? original,
    bool w,
    String Function(String?) day,
  ) => OmniGroupRow(
    key: ValueKey('nk-sheet-$key'),
    title: label,
    value: day(_val(key, original)),
    onTap: w ? () => _pickDate(key, label, original) : null,
    chevron: w,
  );

  Widget _textRow(
    String key,
    String label,
    String? original,
    bool w,
    String Function(String?) show, {
    int max = 60,
  }) => OmniGroupRow(
    key: ValueKey('nk-sheet-$key'),
    title: label,
    value: show(_val(key, original)),
    onTap: w ? () => _editText(key, label, original, maxLength: max) : null,
    chevron: w,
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
