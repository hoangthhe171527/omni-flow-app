import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/domain/industry_vocabulary.dart';
import '../../../../core/error/app_exception.dart';
import '../../../../core/search/omni_fold.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../application/ep_refurb_providers.dart';
import '../../domain/ep_refurb.dart';

/// Câu báo cho một lượt ghi Đàn điện hỏng: lời của API (422 "Cây đã được
/// duyệt…", "Cây đã giao cho khách…", 403…) — KHÔNG nuốt lý do thành một câu
/// chung (lệch cũ `ep_refurb_detail_page.dart:70-82`). Mất mạng / hết giờ thì
/// câu chung của web `ep.toast.failed`.
String epFailText(Object error) => error is AppException
    ? failureText(error, 'Chưa lưu được. Thử lại.')
    : 'Chưa lưu được. Thử lại.';

/// Mở màn con theo ĐƯỜNG DẪN TƯƠNG ĐỐI với màn đang đứng: Đàn điện nằm cả ở
/// `/work/electric` lẫn bản sao tab `/a/work/electric` — đẩy theo tên route
/// cố định thì rơi khỏi nhánh tab và thanh tab nhảy mục. [context] phải là
/// context của MÀN (không phải của sheet).
Future<T?> epPushSub<T extends Object?>(
  BuildContext context,
  String sub, {
  Map<String, String> query = const {},
}) {
  final base = GoRouterState.of(context).matchedLocation;
  final path = base.endsWith('/') ? '$base$sub' : '$base/$sub';
  final uri = Uri(path: path, queryParameters: query.isEmpty ? null : query);
  return GoRouter.of(context).push<T>(uri.toString());
}

/// Tình trạng bên phải dòng: "Chờ làm" chữ xám; Chờ duyệt / Lỗi / Không thấy /
/// Sẵn sàng có nhãn màu (Lỗi đỏ, Không thấy xám — hai kết quả khác nhau).
class EpStatusOf extends StatelessWidget {
  const EpStatusOf({super.key, required this.row});

  final EpRow row;

  @override
  Widget build(BuildContext context) {
    if (row.done) {
      return const OmniStatusLabel(
        label: 'Sẵn sàng',
        tone: OmniTone.success,
        icon: LucideIcons.check,
      );
    }
    return switch (row.mark) {
      EpMark.todo => Text(
        EpMark.todo.label,
        style: OmniType.bodySm.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
      EpMark.ready => OmniStatusLabel(
        label: EpMark.ready.label,
        tone: OmniTone.warning,
        icon: LucideIcons.check,
      ),
      EpMark.error => OmniStatusLabel(
        label: EpMark.error.label,
        tone: OmniTone.danger,
        icon: LucideIcons.triangleAlert,
      ),
      EpMark.missing => OmniStatusLabel(
        label: EpMark.missing.label,
        icon: LucideIcons.searchX,
      ),
    };
  }
}

/// Bốn ô tình trạng (artifact viec-dien-cay: "Bốn nút 56 dễ bấm").
List<OmniChoiceTile> epMarkTiles() => [
  for (final m in EpMark.values)
    OmniChoiceTile(
      m.choice,
      key: ValueKey('ep-mark-${m.name}'),
      icon: switch (m) {
        EpMark.ready => LucideIcons.check,
        EpMark.error => LucideIcons.triangleAlert,
        EpMark.missing => LucideIcons.searchX,
        EpMark.todo => null,
      },
    ),
];

// ── Đổi yêu cầu (viec-dien-yeu-cau) ────────────────────────────────────────

/// Sheet "Đổi yêu cầu" cho [count] cây đã chọn: 3 nút to + "Đổi cho n cây".
Future<EpRequest?> showEpRequestSheet(
  BuildContext context, {
  required int count,
  EpRequest? current,
}) => showOmniSheet<EpRequest>(
  context: context,
  builder: (_) => _RequestSheet(count: count, current: current),
);

class _RequestSheet extends StatefulWidget {
  const _RequestSheet({required this.count, this.current});

  final int count;
  final EpRequest? current;

  @override
  State<_RequestSheet> createState() => _RequestSheetState();
}

class _RequestSheetState extends State<_RequestSheet> {
  late EpRequest? _pick = widget.current;

  @override
  Widget build(BuildContext context) => OmniSheetBody(
    key: const ValueKey('ep-request-sheet'),
    header: OmniSheetHeader(
      title: 'Đổi yêu cầu',
      subtitle: widget.count == 1
          ? null
          : '${widget.count} ${Vocab.unit} đã chọn',
    ),
    footer: FilledButton(
      key: const ValueKey('ep-request-apply'),
      onPressed: _pick == null || _pick == widget.current
          ? null
          : () => Navigator.of(context).pop(_pick),
      child: Text(
        widget.count == 1
            ? 'Đổi yêu cầu'
            : 'Đổi cho ${widget.count} ${Vocab.unit}',
        maxLines: 1,
      ),
    ),
    children: [
      OmniChoiceTiles(
        columns: 1,
        tiles: [
          for (final r in EpRequest.values)
            OmniChoiceTile(r.label, key: ValueKey('ep-req-${r.name}')),
        ],
        selected: _pick == null ? null : EpRequest.values.indexOf(_pick!),
        onSelected: (i) => setState(() => _pick = EpRequest.values[i]),
      ),
    ],
  );
}

// ── ⋯ của cây (viec-dien-menu) ─────────────────────────────────────────────

/// Lựa chọn của sheet ⋯.
sealed class EpMenuPick {
  const EpMenuPick();
}

class EpPickTop extends EpMenuPick {
  const EpPickTop();
}

class EpPickGroupTop extends EpMenuPick {
  const EpPickGroupTop();
}

class EpPickCopySerial extends EpMenuPick {
  const EpPickCopySerial();
}

class EpPickGallery extends EpMenuPick {
  const EpPickGallery();
}

class EpPickMark extends EpMenuPick {
  const EpPickMark(this.mark);
  final EpMark mark;
}

class EpPickRemove extends EpMenuPick {
  const EpPickRemove();
}

class EpPickReopen extends EpMenuPick {
  const EpPickReopen();
}

class EpPickDefect extends EpMenuPick {
  const EpPickDefect();
}

class EpPickArchive extends EpMenuPick {
  const EpPickArchive(this.archived);
  final bool archived;
}

/// Sheet ⋯ (artifact viec-dien-menu, B8): cây chưa duyệt — Đưa lên đầu, Ưu
/// tiên cả đơn, Chép serial · Đổi tình trạng thay thợ (Chờ làm · Lỗi · Không
/// thấy, A17) · Bỏ khỏi danh sách (đỏ); cây đã duyệt — Mở lại để sửa (đã giao
/// thì khoá + nói lý do), Khách báo lỗi. Thao tác admin cần `manage.all`.
Future<EpMenuPick?> showEpMenuSheet(
  BuildContext context, {
  required EpRow row,
  required bool manager,
  required bool canWrite,
  String? groupLabel,
}) {
  final status = row.archived
      ? 'Đã lưu trữ'
      : row.done
      ? 'Sẵn sàng'
      : row.mark.label;
  return showOmniSheet<EpMenuPick>(
    context: context,
    builder: (sheet) {
      void pick(EpMenuPick p) => Navigator.of(sheet).pop(p);
      return OmniSheetBody(
        key: const ValueKey('ep-more-menu'),
        header: OmniSheetHeader(
          title: row.name,
          subtitle: [?row.serial, status].join(' · '),
        ),
        children: [
          OmniGroupSection(
            children: [
              if (manager && !row.done && !row.archived) ...[
                OmniGroupRow(
                  key: const ValueKey('ep-menu-top'),
                  icon: LucideIcons.arrowUpToLine,
                  title: 'Đưa lên đầu',
                  chevron: false,
                  onTap: () => pick(const EpPickTop()),
                ),
                if (groupLabel != null)
                  OmniGroupRow(
                    key: const ValueKey('ep-menu-group'),
                    icon: LucideIcons.arrowUpToLine,
                    title: groupLabel,
                    chevron: false,
                    onTap: () => pick(const EpPickGroupTop()),
                  ),
              ],
              if (row.serial case final s?)
                OmniGroupRow(
                  key: const ValueKey('ep-menu-copy'),
                  icon: LucideIcons.copy,
                  title: 'Chép serial $s',
                  chevron: false,
                  onTap: () => pick(const EpPickCopySerial()),
                ),
              if (canWrite && !row.archived)
                OmniGroupRow(
                  key: const ValueKey('ep-menu-gallery'),
                  icon: LucideIcons.images,
                  title: 'Thêm ảnh từ thư viện',
                  chevron: false,
                  onTap: () => pick(const EpPickGallery()),
                ),
            ],
          ),
          if (manager && row.archived)
            OmniGroupSection(
              children: [
                OmniGroupRow(
                  key: const ValueKey('ep-menu-unarchive'),
                  icon: LucideIcons.archiveRestore,
                  title: 'Bỏ lưu trữ',
                  value: 'có Hoàn tác',
                  chevron: false,
                  onTap: () => pick(const EpPickArchive(false)),
                ),
              ],
            ),
          if (manager && !row.done && !row.archived) ...[
            const OmniGroupHeader(title: 'Đổi tình trạng thay thợ'),
            OmniChoiceTiles(
              columns: 3,
              tiles: [
                for (final m in const [
                  EpMark.todo,
                  EpMark.error,
                  EpMark.missing,
                ])
                  OmniChoiceTile(m.choice, key: ValueKey('ep-menu-${m.name}')),
              ],
              selected: switch (row.mark) {
                EpMark.todo => 0,
                EpMark.error => 1,
                EpMark.missing => 2,
                EpMark.ready => null,
              },
              onSelected: (i) {
                final m = const [EpMark.todo, EpMark.error, EpMark.missing][i];
                if (m != row.mark) pick(EpPickMark(m));
              },
            ),
            OmniGroupSection(
              children: [
                OmniGroupRow(
                  key: const ValueKey('ep-menu-archive'),
                  icon: LucideIcons.archive,
                  title: 'Lưu trữ',
                  value: 'có Hoàn tác',
                  chevron: false,
                  onTap: () => pick(const EpPickArchive(true)),
                ),
                OmniGroupRow(
                  key: const ValueKey('ep-menu-remove'),
                  icon: LucideIcons.trash2,
                  title: 'Bỏ khỏi danh sách',
                  value: 'có Hoàn tác',
                  destructive: true,
                  onTap: () => pick(const EpPickRemove()),
                ),
              ],
            ),
          ],
          if (manager && row.done && !row.archived) ...[
            OmniGroupHeader(title: 'Khi ${Vocab.unit} đã duyệt'),
            OmniGroupSection(
              children: [
                OmniGroupRow(
                  key: const ValueKey('ep-menu-reopen'),
                  icon: LucideIcons.rotateCcw,
                  title: 'Mở lại để sửa',
                  // Cây đã giao: API từ chối (`delivered`) — khoá + nói lý do.
                  subtitle: row.delivered
                      ? 'Đã giao cho khách, không mở lại được'
                      : null,
                  chevron: false,
                  onTap: row.delivered
                      ? null
                      : () => pick(const EpPickReopen()),
                ),
                OmniGroupRow(
                  key: const ValueKey('ep-menu-defect'),
                  icon: LucideIcons.messageSquareWarning,
                  title: 'Khách báo lỗi',
                  chevron: false,
                  onTap: () => pick(const EpPickDefect()),
                ),
              ],
            ),
          ],
        ],
      );
    },
  );
}

// ── Mở lại / Khách báo lỗi (viec-dien-mo-lai, viec-dien-loi) ───────────────

/// Sheet có một ô chữ + nút gửi. Lượt gửi chạy TRONG sheet: nút khoá khi
/// đang gửi, lỗi API (vd "Cây đã giao cho khách, không mở lại được") hiện
/// ngay dưới ô, sheet chỉ đóng khi thành công (trả true).
Future<bool?> showEpNoteSheet(
  BuildContext context, {
  required String title,
  required String subtitle,
  required String fieldLabel,
  required String hint,
  required String submitLabel,
  required Future<void> Function(String text) onSubmit,
  String? lead,
  bool warning = false,
  int minLength = 0,
  Key? fieldKey,
  Key? submitKey,
}) => showOmniSheet<bool>(
  context: context,
  builder: (_) => _NoteSheet(
    title: title,
    subtitle: subtitle,
    fieldLabel: fieldLabel,
    hint: hint,
    submitLabel: submitLabel,
    onSubmit: onSubmit,
    lead: lead,
    warning: warning,
    minLength: minLength,
    fieldKey: fieldKey,
    submitKey: submitKey,
  ),
);

class _NoteSheet extends StatefulWidget {
  const _NoteSheet({
    required this.title,
    required this.subtitle,
    required this.fieldLabel,
    required this.hint,
    required this.submitLabel,
    required this.onSubmit,
    this.lead,
    this.warning = false,
    this.minLength = 0,
    this.fieldKey,
    this.submitKey,
  });

  final String title;
  final String subtitle;
  final String fieldLabel;
  final String hint;
  final String submitLabel;
  final Future<void> Function(String text) onSubmit;
  final String? lead;
  final bool warning;
  final int minLength;
  final Key? fieldKey;
  final Key? submitKey;

  @override
  State<_NoteSheet> createState() => _NoteSheetState();
}

class _NoteSheetState extends State<_NoteSheet> {
  final _text = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSubmit(_text.text.trim());
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (e) {
      if (mounted) setState(() => _error = epFailText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ok = _text.text.trim().length >= widget.minLength;
    return OmniSheetBody(
      header: OmniSheetHeader(title: widget.title, subtitle: widget.subtitle),
      footer: FilledButton(
        key: widget.submitKey,
        onPressed: _busy || !ok ? null : _submit,
        child: Text(widget.submitLabel, maxLines: 1),
      ),
      children: [
        if (widget.lead case final lead?)
          widget.warning
              ? OmniBanner(
                  tone: OmniBannerTone.warning,
                  icon: LucideIcons.triangleAlert,
                  message: lead,
                )
              : Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: OmniSpacing.xs,
                  ),
                  child: Text(
                    lead,
                    style: OmniType.bodySm.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
        OmniGroupSection(
          children: [
            OmniGroupField(
              label: widget.fieldLabel,
              error: _error,
              child: TextField(
                key: widget.fieldKey,
                controller: _text,
                minLines: 2,
                maxLines: 5,
                maxLength: 500,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: widget.hint,
                  counterText: '',
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ── Lọc và sắp xếp (viec-loc-cot) ──────────────────────────────────────────

typedef EpColPick = ({EpColView view, EpRowShow show});

/// Sheet "Lọc và sắp xếp" dùng chung cho bảng Đàn điện: chọn cột · A–Z /
/// Z–A / Thứ tự ưu tiên · tìm giá trị · tích giá trị (kèm số cây) · Hiện trên
/// dòng · "Xem n cây". "Bỏ lọc" về mặc định.
Future<EpColPick?> showEpColSheet(
  BuildContext context, {
  required List<EpRow> rows,
  required EpColView view,
  required EpRowShow show,
}) => showOmniSheet<EpColPick>(
  context: context,
  builder: (_) => _ColSheet(rows: rows, view: view, show: show),
);

class _ColSheet extends StatefulWidget {
  const _ColSheet({required this.rows, required this.view, required this.show});

  final List<EpRow> rows;
  final EpColView view;
  final EpRowShow show;

  @override
  State<_ColSheet> createState() => _ColSheetState();
}

class _ColSheetState extends State<_ColSheet> {
  late EpColView _view = widget.view;
  late EpRowShow _show = widget.show;
  EpCol _col = EpCol.customer;
  String _q = '';

  @override
  void initState() {
    super.initState();
    final touched = EpCol.values.where(widget.view.touches).firstOrNull;
    if (touched != null) _col = touched;
  }

  @override
  Widget build(BuildContext context) {
    final values = epColValues(widget.rows, _col);
    final hidden = _view.hide[_col] ?? const <String>{};
    final shown = [
      for (final v in values)
        if (_q.isEmpty || omniMatchesValue(v.$1, _q)) v,
    ];
    final result = _view.apply(widget.rows).length;
    final sortIndex = _view.sort != _col ? 2 : (_view.desc ? 1 : 0);
    return OmniSheetBody(
      key: const ValueKey('ep-col-sheet'),
      header: OmniSheetHeader(
        title: 'Lọc và sắp xếp',
        trailing: OmniSheetTextAction(
          key: const ValueKey('ep-col-clear'),
          label: 'Bỏ lọc',
          onPressed: _view.active
              ? () => setState(() => _view = const EpColView())
              : null,
        ),
      ),
      footer: FilledButton(
        key: const ValueKey('ep-col-apply'),
        onPressed: () => Navigator.of(context).pop((view: _view, show: _show)),
        child: Text('Xem $result ${Vocab.unit}', maxLines: 1),
      ),
      children: [
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final c in EpCol.values)
                Padding(
                  padding: const EdgeInsets.only(right: OmniSpacing.sm),
                  child: OmniPill(
                    key: ValueKey('ep-col-${c.name}'),
                    label: c.label,
                    selected: _col == c,
                    leading: _view.touches(c) ? const OmniUnreadDot() : null,
                    onTap: () => setState(() {
                      _col = c;
                      _q = '';
                    }),
                  ),
                ),
            ],
          ),
        ),
        OmniSegmented(
          key: const ValueKey('ep-col-sort'),
          labels: const ['A – Z', 'Z – A', 'Thứ tự ưu tiên'],
          index: sortIndex,
          onChanged: (i) => setState(
            () => _view = i == 2
                ? (_view.sort == _col ? _view.sorted(null) : _view)
                : _view.sorted(_col, desc: i == 1),
          ),
        ),
        OmniSearchField(
          key: ValueKey('ep-col-search-${_col.name}'),
          hint: 'Tìm giá trị',
          dense: true,
          debounce: Duration.zero,
          onChanged: (v) => setState(() => _q = v.trim()),
        ),
        OmniGroupSection(
          dividerIndent: 50,
          children: [
            if (shown.isEmpty)
              const OmniGroupRow(
                title: 'Không có giá trị nào khớp.',
                chevron: false,
              ),
            for (final (v, n) in shown)
              OmniGroupRow(
                key: ValueKey('ep-col-v-$v'),
                leading: OmniCheckMark(checked: !hidden.contains(v)),
                title: v,
                value: '$n',
                chevron: false,
                onTap: () => setState(() {
                  final next = {...hidden};
                  if (!next.remove(v)) next.add(v);
                  _view = _view.withHide(_col, next);
                }),
              ),
          ],
        ),
        OmniGroupHeader(
          title: 'Hiện trên dòng',
          trailing: OmniSheetTextAction(
            key: const ValueKey('ep-show-reset'),
            label: 'Mặc định',
            onPressed: () => setState(() => _show = EpRowShow.standard),
          ),
        ),
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupRow(
              title: 'Lô',
              chevron: false,
              trailing: Switch.adaptive(
                key: const ValueKey('ep-show-lot'),
                value: _show.lot,
                onChanged: (v) =>
                    setState(() => _show = _show.copyWith(lot: v)),
              ),
            ),
            OmniGroupRow(
              title: 'Thợ đánh dấu',
              chevron: false,
              trailing: Switch.adaptive(
                key: const ValueKey('ep-show-markby'),
                value: _show.markBy,
                onChanged: (v) =>
                    setState(() => _show = _show.copyWith(markBy: v)),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Tìm trong danh sách giá trị: bỏ dấu, không phân biệt hoa thường.
bool omniMatchesValue(String value, String q) =>
    omniFold(value).toLowerCase().contains(omniFold(q).toLowerCase());

// ── Duyệt (một / nhiều cây) ───────────────────────────────────────────────

/// Duyệt [rows] (web `approveOnce`): cây Chờ duyệt chưa ảnh không gửi; một
/// câu báo gộp kết quả (đã duyệt · đã xác nhận · không tính KPI · bỏ qua).
/// Lỗi → lời của API. Trả true khi lượt gửi có trả lời.
Future<bool> epApprove(
  WidgetRef ref,
  ScaffoldMessengerState? messenger,
  List<EpRow> rows,
) async {
  final split = splitApprovable(rows);
  var noPhoto = split.noPhoto;
  final parts = <String>[];
  if (split.ids.isNotEmpty) {
    final EpConfirmResult res;
    try {
      res = await ref.read(epRefurbActionsProvider).confirm(split.ids);
    } on Object catch (e) {
      showOmniToast(null, epFailText(e), messenger: messenger);
      return false;
    }
    if (res.confirmed > 0) {
      parts.add('Đã duyệt ${res.confirmed} ${Vocab.unit}.');
    }
    if (res.flagConfirmed > 0) {
      parts.add('Đã xác nhận tình trạng ${res.flagConfirmed} ${Vocab.unit}.');
    }
    noPhoto += res.skippedReasons.where((r) => r == 'no_photo').length;
    final others = res.skippedReasons.where((r) => r != 'no_photo').toList();
    if (others.isNotEmpty) {
      parts.add(
        '${others.length} ${Vocab.unit} chưa duyệt được: '
        '${others.map(epSkipReason).toSet().join(', ')}.',
      );
    }
  }
  if (noPhoto > 0) {
    parts.add(
      '$noPhoto ${Vocab.unit} bỏ qua vì chưa có ảnh (cần ít nhất 1 ảnh).',
    );
  }
  if (parts.isNotEmpty) {
    showOmniToast(null, parts.join(' '), messenger: messenger);
  }
  return true;
}
