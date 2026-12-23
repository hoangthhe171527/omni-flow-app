import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/domain/industry_vocabulary.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../domain/kho_models.dart';
import 'inventory_ui.dart';
import 'kho_catalog_ui.dart';

/// Cài đặt mới của loại hàng (Gói ngành Đợt 2a + 3c, artifact da-nganh-ui A,
/// duyệt 08/12/2026): màu nhãn, chọn sẵn khi nhập lô, bộ thuộc tính — mở
/// trong CÙNG khay Sửa loại hàng (không chồng khay).

/// Nhãn loại hàng: nền đặc màu [tone] (1..6), chữ trắng — như web `KindPill`.
class KhoKindPill extends StatelessWidget {
  const KhoKindPill({super.key, required this.name, required this.tone});

  final String name;
  final int tone;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: OmniKindTones.of(tone),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: OmniType.caption.copyWith(
        fontWeight: FontWeight.w500,
        color: OmniKindTones.foreground,
      ),
    ),
  );
}

/// Hàng ô màu: "Tự" (tự xếp, `tone: null`) + 6 màu cố định. Ô đang chọn có
/// vòng mực; vùng chạm 44.
class KhoKindToneRow extends StatelessWidget {
  const KhoKindToneRow({
    super.key,
    required this.tone,
    required this.onChanged,
  });

  /// null = Tự xếp.
  final int? tone;
  final ValueChanged<int?>? onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget swatch(int? t) {
      final on = t == tone;
      final inner = t == null
          ? Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: OmniColors.controlBorderOf(context),
                  width: 1.5,
                ),
              ),
              child: Text(
                'Tự',
                style: OmniType.micro.copyWith(
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            )
          : Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: OmniKindTones.of(t),
                // Viền mảnh để ranh giới ô đạt ≥ 3:1 (WCAG 1.4.11) cả khi màu
                // nhãn tối gần nền thẻ (vd #475569 trên thẻ tối chỉ ~2,2:1).
                border: Border.all(
                  color: scheme.onSurface.withValues(alpha: 0.5),
                ),
              ),
              child: on
                  ? const Icon(
                      LucideIcons.check,
                      size: 16,
                      color: OmniKindTones.foreground,
                    )
                  : null,
            );
      return Semantics(
        button: true,
        selected: on,
        label: t == null ? 'Màu tự xếp' : 'Màu $t',
        excludeSemantics: true,
        child: GestureDetector(
          key: ValueKey('kho-kind-tone-${t ?? 0}'),
          behavior: HitTestBehavior.opaque,
          onTap: onChanged == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onChanged!(t);
                },
          child: SizedBox.square(
            dimension: 44,
            child: Center(
              child: Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: on ? scheme.onSurface : Colors.transparent,
                    width: 2,
                  ),
                ),
                child: inner,
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 8, 8),
      child: Wrap(
        children: [
          swatch(null),
          for (var t = 1; t <= OmniKindTones.count; t++) swatch(t),
        ],
      ),
    );
  }
}

/// Nút ‹ của trang con trong khay (như Sửa nhãn của Công việc, D18).
class _SheetBack extends StatelessWidget {
  const _SheetBack({required this.onPressed, required this.label});

  final VoidCallback onPressed;
  final String label;

  @override
  Widget build(BuildContext context) => OmniGlassCircle(
    child: IconButton(
      key: const ValueKey('kho-kind-back'),
      tooltip: label,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      onPressed: onPressed,
      icon: Icon(
        LucideIcons.chevronLeft,
        color: Theme.of(context).colorScheme.onSurface,
        size: 24,
      ),
    ),
  );
}

/// Trang "Thuộc tính" trong khay loại hàng. [own] = loại khai riêng (sửa
/// được); không thì hiện bộ kế thừa chỉ đọc + "Khai riêng".
class KhoKindAttrsPane extends StatelessWidget {
  const KhoKindAttrsPane({
    super.key,
    required this.kindName,
    required this.attrs,
    required this.own,
    required this.inheritText,
    required this.onBack,
    this.onOwn,
    this.onOpen,
    this.onAdd,
    this.error,
  });

  final String kindName;
  final List<KhoAttrDef> attrs;
  final bool own;

  /// "Theo gói ngành piano." · "Theo loại cha Piano cơ."
  final String inheritText;
  final VoidCallback onBack;
  final VoidCallback? onOwn;
  final ValueChanged<int>? onOpen;
  final VoidCallback? onAdd;

  /// Lỗi 422 `errors.attrs*` của lần lưu trước.
  final String? error;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return OmniSheetBody(
      fill: true,
      header: OmniSheetHeader(
        title: 'Thuộc tính',
        subtitle: kindName,
        closeButton: _SheetBack(onPressed: onBack, label: 'Sửa loại hàng'),
      ),
      footer: FilledButton(
        key: const ValueKey('kho-kind-attrs-done'),
        onPressed: onBack,
        child: const Text('Xong'),
      ),
      children: [
        if (!own)
          OmniBanner(
            key: const ValueKey('kho-kind-attrs-inherit'),
            message: inheritText,
            actionLabel: onOwn == null ? null : 'Khai riêng',
            onAction: onOwn,
          ),
        OmniGroupSection(
          key: const ValueKey('kho-kind-attrs-list'),
          dividerIndent: 14,
          footer: [
            ?error,
            if (attrs.any((d) => d.identity))
              'Khoá hàng: hai mã trùng hãng, model mà khác giá trị này là '
                  'hai mã hàng mới.',
          ].join('\n').nullIfEmpty,
          children: [
            for (final (i, d) in attrs.indexed)
              OmniGroupRow(
                key: ValueKey('kho-kind-attr-${d.key}'),
                title: d.label,
                subtitle: khoAttrSummary(d, unitWord: Vocab.unit),
                trailing: own
                    ? null
                    : Icon(
                        LucideIcons.lock,
                        size: 14,
                        color: scheme.onSurfaceVariant,
                        semanticLabel: 'Theo gói',
                      ),
                onTap: own && onOpen != null ? () => onOpen!(i) : null,
              ),
            if (own && onAdd != null && attrs.length < khoKindAttrsMax)
              OmniGroupRow.add(
                key: const ValueKey('kho-kind-attr-add'),
                title: 'Thêm thuộc tính',
                onTap: onAdd,
              ),
          ],
        ),
      ],
    );
  }
}

/// Trần số thuộc tính một loại (§1, 422 khi quá).
const khoKindAttrsMax = 30;

extension on String {
  String? get nullIfEmpty => isEmpty ? null : this;
}

/// Trang "Một thuộc tính" (khai riêng): tên, đơn vị, kiểu (+ lựa chọn), dùng
/// cho, cho lọc / sắp, khoá hàng. [identityLocked]: loại đã có hàng theo số
/// lượng → không đổi được Khoá hàng (API 422 khi đổi bộ identity).
class KhoKindAttrPane extends StatefulWidget {
  const KhoKindAttrPane({
    super.key,
    required this.kindName,
    required this.def,
    required this.takenKeys,
    required this.identityLocked,
    required this.onBack,
    required this.onDone,
    this.onDelete,
  });

  final String kindName;

  /// null = thuộc tính mới.
  final KhoAttrDef? def;
  final Iterable<String> takenKeys;
  final bool identityLocked;
  final VoidCallback onBack;
  final ValueChanged<KhoAttrDef> onDone;
  final VoidCallback? onDelete;

  @override
  State<KhoKindAttrPane> createState() => _KhoKindAttrPaneState();
}

class _KhoKindAttrPaneState extends State<KhoKindAttrPane> {
  KhoAttrDef? get _d => widget.def;
  late final _label = TextEditingController(text: _d?.label ?? '');
  late final _unit = TextEditingController(text: _d?.unit ?? '');
  late KhoAttrType _type = _d?.type ?? KhoAttrType.text;
  late List<String> _options = [...?_d?.options];
  late Set<String> _on = {
    ...(_d?.on ?? const {KhoAttrOn.unit, KhoAttrOn.catalog, KhoAttrOn.item}),
  };

  /// null = chưa chọn: giữ mặc định của API, không tự ghi thêm `show`.
  late Set<KhoAttrPlace>? _show = _d?.show;
  late bool _filter = _d?.filterable ?? true;
  late bool _sort = _d?.sortable ?? false;
  late bool _identity = _d?.identity ?? false;

  List<KhoAttrType> get _types => _d?.allowedTypes ?? KhoAttrType.values;

  @override
  void initState() {
    super.initState();
    _label.addListener(_changed);
  }

  @override
  void dispose() {
    _label.dispose();
    _unit.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  bool get _valid =>
      _label.text.trim().isNotEmpty &&
      _on.isNotEmpty &&
      (_type != KhoAttrType.select || _options.isNotEmpty);

  void _done() {
    final label = _label.text.trim();
    final unit = _unit.text.trim();
    final same = _d?.type == _type;
    widget.onDone(
      KhoAttrDef(
        key: _d?.key ?? khoAttrNewKey(label, widget.takenKeys),
        label: label,
        type: _type,
        options: _type == KhoAttrType.select ? _options : const [],
        unit: unit.isEmpty ? null : unit,
        filterable: _filter,
        sortable: _sort,
        identity: _identity && _on.contains(KhoAttrOn.item),
        on: _on,
        show: _show,
        // Đổi kiểu thì bỏ giá trị mặc định (API 422 khi `default` sai kiểu).
        defaultValue: same ? _d?.defaultValue : null,
      ),
    );
  }

  Future<String?> _ask(String title, String value) async {
    final v = await showOmniPrompt(
      context: context,
      title: title,
      confirmLabel: 'Xong',
      initialValue: value,
      maxLength: 60,
      fieldKey: const ValueKey('kho-attr-option-input'),
    );
    return v?.trim();
  }

  Future<void> _addOption() async {
    final v = await _ask('Thêm lựa chọn', '');
    if (v == null || v.isEmpty || !mounted) return;
    if (_options.contains(v)) return;
    setState(() => _options = [..._options, v]);
  }

  Future<void> _openOption(int i) async {
    final o = _options[i];
    final pick = await showInvOptions<String>(
      context: context,
      title: o,
      options: [
        if (i > 0) ('up', 'Đưa lên trên'),
        ('rename', 'Đổi tên'),
        ('delete', 'Xoá lựa chọn'),
      ],
    );
    if (!mounted || pick?.value == null) return;
    switch (pick!.value!) {
      case 'up':
        setState(() {
          final l = [..._options]..removeAt(i);
          _options = l..insert(i - 1, o);
        });
      case 'delete':
        setState(() => _options = [..._options]..removeAt(i));
      default:
        final v = await _ask('Đổi tên lựa chọn', o);
        if (v == null || v.isEmpty || !mounted) return;
        if (v != o && _options.contains(v)) return;
        setState(() => _options = [..._options]..[i] = v);
    }
  }

  Widget _optionList(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return OmniGroupSection(
      key: const ValueKey('kho-attr-options'),
      dividerIndent: 14,
      children: [
        if (_options.isNotEmpty)
          ReorderableListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            onReorderItem: (from, to) => setState(() {
              final l = [..._options];
              final o = l.removeAt(from);
              l.insert(to, o);
              _options = l;
            }),
            children: [
              for (final (i, o) in _options.indexed)
                Material(
                  key: ValueKey('kho-attr-option-$o'),
                  color: scheme.surface,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (i > 0)
                        Divider(
                          height: 1,
                          thickness: 1,
                          indent: 14,
                          color: scheme.outlineVariant.withValues(alpha: .7),
                        ),
                      OmniGroupRow(
                        title: o,
                        chevron: false,
                        onTap: () => _openOption(i),
                        trailing: ReorderableDragStartListener(
                          index: i,
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(
                              LucideIcons.gripVertical,
                              size: 18,
                              color: scheme.onSurfaceVariant,
                              semanticLabel: 'Kéo để đổi thứ tự',
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        OmniGroupRow.add(
          key: const ValueKey('kho-attr-option-add'),
          title: 'Thêm lựa chọn',
          onTap: _addOption,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final onLabels = {
      KhoAttrOn.unit: Vocab.unitCap,
      KhoAttrOn.catalog: 'Mã hàng',
      KhoAttrOn.item: 'Hàng mới',
    };
    final places = _show ?? KhoAttrPlace.fallback(_d?.key ?? '');
    final identityOn = !widget.identityLocked && _on.contains(KhoAttrOn.item);
    return OmniSheetBody(
      fill: true,
      header: OmniSheetHeader(
        title: _label.text.trim().isEmpty
            ? (_d?.label ?? 'Thuộc tính mới')
            : _label.text.trim(),
        subtitle: '${widget.kindName} · khai riêng',
        closeButton: _SheetBack(onPressed: widget.onBack, label: 'Thuộc tính'),
      ),
      footer: FilledButton(
        key: const ValueKey('kho-attr-done'),
        onPressed: _valid ? _done : null,
        child: const Text('Xong'),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            KhoTextField(
              label: 'Tên',
              controller: _label,
              fieldKey: const ValueKey('kho-attr-label'),
              maxLength: 60,
              required: true,
            ),
            KhoTextField(
              label: 'Đơn vị',
              controller: _unit,
              fieldKey: const ValueKey('kho-attr-unit'),
              placeholder: 'Không có',
              maxLength: 20,
            ),
          ],
        ),
        if (_types.length > 1)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const OmniGroupHeader(title: 'Kiểu'),
              OmniSegmented(
                key: const ValueKey('kho-attr-type'),
                labels: [for (final t in _types) khoAttrTypeLabel(t)],
                index: _types.indexOf(_type).clamp(0, _types.length - 1),
                onChanged: (i) => setState(() => _type = _types[i]),
              ),
            ],
          ),
        if (_type == KhoAttrType.select) _optionList(context),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const OmniGroupHeader(title: 'Dùng cho'),
            Wrap(
              spacing: 8,
              children: [
                for (final MapEntry(:key, :value) in onLabels.entries)
                  OmniPill(
                    key: ValueKey('kho-attr-on-$key'),
                    label: value,
                    selected: _on.contains(key),
                    leading: _on.contains(key)
                        ? const Icon(LucideIcons.check, size: 14)
                        : null,
                    onTap: () => setState(() {
                      _on = _on.contains(key)
                          ? ({..._on}..remove(key))
                          : {..._on, key};
                    }),
                  ),
              ],
            ),
          ],
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const OmniGroupHeader(title: 'Hiện ở'),
            Wrap(
              spacing: 8,
              children: [
                for (final p in KhoAttrPlace.values)
                  OmniPill(
                    key: ValueKey('kho-attr-show-${p.name}'),
                    label: p.label,
                    selected: places.contains(p),
                    leading: places.contains(p)
                        ? const Icon(LucideIcons.check, size: 14)
                        : null,
                    onTap: () => setState(() {
                      _show = places.contains(p)
                          ? ({...places}..remove(p))
                          : {...places, p};
                    }),
                  ),
              ],
            ),
          ],
        ),
        OmniGroupSection(
          dividerIndent: 14,
          footer: widget.identityLocked
              ? 'Loại đã có hàng theo số lượng: không đổi được Khoá hàng.'
              : null,
          children: [
            OmniGroupRow(
              title: 'Cho lọc',
              chevron: false,
              trailing: Switch.adaptive(
                key: const ValueKey('kho-attr-filter'),
                value: _filter,
                onChanged: (v) => setState(() => _filter = v),
              ),
            ),
            OmniGroupRow(
              title: 'Cho sắp xếp',
              chevron: false,
              trailing: Switch.adaptive(
                key: const ValueKey('kho-attr-sort'),
                value: _sort,
                onChanged: (v) => setState(() => _sort = v),
              ),
            ),
            OmniGroupRow(
              title: 'Khoá hàng',
              chevron: false,
              trailing: Switch.adaptive(
                key: const ValueKey('kho-attr-identity'),
                value: _identity && _on.contains(KhoAttrOn.item),
                onChanged: identityOn
                    ? (v) => setState(() => _identity = v)
                    : null,
              ),
            ),
          ],
        ),
        if (widget.onDelete case final del?)
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('kho-attr-delete'),
                title: 'Xoá thuộc tính',
                destructive: true,
                chevron: false,
                onTap: del,
              ),
            ],
          ),
      ],
    );
  }
}
