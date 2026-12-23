part of 'lot_items_page.dart';

/// Một cây trong danh sách: tên, ¥, "serial · màu · lẻ …"; serial trùng đỏ
/// "trùng dòng N"; nhãn Trùng serial / Đặt trước / Bán lẻ / Thiếu Model.
class _ItemRowTile extends StatelessWidget {
  const _ItemRowTile({
    super.key,
    required this.row,
    required this.dup,
    required this.cost,
    required this.specs,
    this.dupOf,
    this.onTap,
    this.currency = 'JPY',
  });

  final NkItemRow row;
  final bool dup;
  final int? dupOf;
  final bool cost;
  final VoidCallback? onTap;

  /// Thuộc tính hiện ở Danh sách của loại hàng: "Đen · 121 cm".
  final String specs;

  /// Ngoại tệ của lô (đa ngành Đợt 4; JPY như cũ).
  final String currency;

  @override
  Widget build(BuildContext context) {
    final noModel = row.model.trim().isEmpty;
    final sub = dup
        ? [
            row.serial ?? '',
            dupOf == null ? 'đã có trong tồn kho' : 'trùng dòng ${dupOf! + 1}',
          ].join(' · ')
        : [
            row.serial ?? 'Chưa có serial',
            if (specs.isNotEmpty) specs,
            if (row.rt != null) 'lẻ ${NkFormat.vnd(row.rt!)}',
          ].join(' · ');
    return OmniMoneyRow(
      title: noModel ? '(Chưa có model)' : row.name,
      amount: cost && row.yen != null ? NkFormat.fx(row.yen!, currency) : null,
      subtitle: Text(
        sub,
        maxLines: 2,
        style: dup ? TextStyle(color: OmniColors.dangerTextOf(context)) : null,
      ),
      subtitleMaxLines: 2,
      status: dup
          ? const OmniStatusLabel(label: 'Trùng serial', tone: OmniTone.danger)
          : noModel
          ? const OmniStatusLabel(label: 'Thiếu Model', tone: OmniTone.danger)
          : row.hasPre
          ? const OmniStatusLabel(label: 'Đặt trước', tone: OmniTone.info)
          : row.retailOnly
          ? const OmniStatusLabel(label: 'Bán lẻ')
          : null,
      onTap: onTap,
    );
  }
}

/// Kết quả thẻ sửa một dòng: dòng mới, xoá, hoặc vị trí mới.
typedef _RowEdit<T> = ({T row, bool delete, int? moveTo});

/// Sửa một cây tại chỗ (artifact nk-lot-item-edit): 6 ô chính (Loại hàng,
/// Model, Serial, Màu sắc, Giá Yên thực tế, Giá lẻ) + dòng gập "Hãng, size,
/// pedal, invoice, sỉ, bán lẻ"; Vị trí ↑ ↓; Xoá dòng · Xong.
class _ItemSheet extends StatefulWidget {
  const _ItemSheet({
    required this.row,
    required this.index,
    required this.count,
    required this.kinds,
    required this.cost,
    this.dupOf,
    this.taken = false,
    this.isNew = false,
    this.onPre,
    this.currency = 'JPY',
  });

  final NkItemRow row;
  final int index;
  final int count;
  final int? dupOf;
  final bool taken;
  final NkKinds kinds;
  final bool cost;
  final bool isNew;

  /// Cây đặt trước: dòng "Đặt trước · Sửa" đóng thẻ rồi mở hộp Sửa đặt trước.
  final VoidCallback? onPre;

  /// Ngoại tệ của lô (đa ngành Đợt 4; JPY như cũ).
  final String currency;

  @override
  State<_ItemSheet> createState() => _ItemSheetState();
}

class _ItemSheetState extends State<_ItemSheet> {
  late NkItemRow _r = widget.row;
  late int _pos = widget.index;
  bool _more = false;

  Future<String?> _text(String title, String? value, int max) async {
    final v = await showOmniPrompt(
      context: context,
      title: title,
      confirmLabel: 'Xong',
      initialValue: value ?? '',
      maxLength: max,
      optional: true,
      fieldKey: ValueKey('nk-item-input-$title'),
    );
    return v?.trim();
  }

  Future<int?> _money(
    String title,
    int? value,
    String unit, [
    int decimals = 0,
  ]) async {
    final v = await showMoneyKeypad(
      context: context,
      title: title,
      initial: value,
      unit: unit,
      decimals: decimals,
    );
    return v;
  }

  String get _cur => widget.currency;

  void _put(NkItemRow r) => setState(() => _r = r);

  @override
  Widget build(BuildContext context) {
    final kindName = {for (final k in widget.kinds.unit) k.id: k.label};
    final danger = OmniColors.dangerTextOf(context);
    final dupNote = widget.dupOf != null
        ? 'trùng serial dòng ${widget.dupOf! + 1}'
        : widget.taken
        ? 'serial đã có trong tồn kho'
        : null;
    final moreFilled = [
      (_r.brand ?? '').isNotEmpty,
      (_r.size ?? '').isNotEmpty,
      (_r.pedal ?? '').isNotEmpty,
      _r.invoiceYen != null,
      _r.ws != null,
      _r.retailOnly,
    ].where((x) => x).length;
    Widget? add(bool empty) => empty ? const NkAddText() : null;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: widget.isNew
            ? '${Vocab.unitCap} mới'
            : (_r.name.isEmpty ? '(Chưa có model)' : _r.name),
        subtitle: ['Dòng ${widget.index + 1}', ?dupNote].join(' · '),
      ),
      footer: Row(
        children: [
          if (!widget.isNew) ...[
            Expanded(
              child: OutlinedButton(
                key: const ValueKey('nk-item-delete'),
                style: OutlinedButton.styleFrom(foregroundColor: danger),
                onPressed: () => Navigator.of(context).pop<_RowEdit<NkItemRow>>(
                  (row: _r, delete: true, moveTo: null),
                ),
                child: const Text('Xoá dòng'),
              ),
            ),
            const SizedBox(width: OmniSpacing.sm),
          ],
          Expanded(
            child: FilledButton(
              key: const ValueKey('nk-item-done'),
              onPressed: () => Navigator.of(context).pop<_RowEdit<NkItemRow>>((
                row: _r,
                delete: false,
                moveTo: _pos == widget.index ? null : _pos,
              )),
              child: const Text('Xong'),
            ),
          ),
        ],
      ),
      children: [
        if (widget.onPre case final onPre?) ...[
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('nk-item-pre'),
                title: 'Đặt trước',
                subtitle: 'Giá bán, ghi chú, bỏ đặt trước',
                trailing: const OmniStatusLabel(
                  label: 'Đặt trước',
                  tone: OmniTone.info,
                ),
                onTap: () {
                  onPre();
                  Navigator.of(context).pop();
                },
              ),
            ],
          ),
          const SizedBox(height: OmniGroupSection.sheetGap),
        ],
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('nk-item-kind'),
              title: 'Loại hàng',
              value: kindName[_r.kindId] ?? 'Chưa chọn',
              onTap: () async {
                final v = await showInvOptions<String>(
                  context: context,
                  title: 'Loại hàng',
                  options: [for (final k in widget.kinds.unit) (k.id, k.label)],
                  selected: _r.kindId,
                );
                if (v?.value != null) _put(_r.copyWith(kindId: v!.value));
              },
            ),
            OmniGroupRow(
              key: const ValueKey('nk-item-model'),
              title: 'Model',
              value: _r.model.isEmpty ? null : _r.model,
              trailing: add(_r.model.isEmpty),
              error: _r.model.trim().isEmpty && _r.filled
                  ? 'Mỗi ${Vocab.unit} cần có Model'
                  : null,
              onTap: () async {
                final v = await _text('Model', _r.model, 120);
                if (v != null) _put(_r.copyWith(model: v));
              },
            ),
            OmniGroupRow(
              key: const ValueKey('nk-item-serial'),
              title: 'Serial',
              value: _r.serial,
              trailing: add((_r.serial ?? '').isEmpty),
              error: dupNote == null || _r.serial != widget.row.serial
                  ? null
                  : 'Trùng serial',
              onTap: () async {
                final v = await _text('Serial', _r.serial, 60);
                if (v != null) {
                  _put(_r.copyWith(serial: () => v.isEmpty ? null : v));
                }
              },
            ),
            OmniGroupRow(
              key: const ValueKey('nk-item-color'),
              title: 'Màu sắc',
              value: _r.color,
              trailing: add((_r.color ?? '').isEmpty),
              onTap: () async {
                final v = await _text('Màu sắc', _r.color, 60);
                if (v != null) {
                  _put(_r.copyWith(color: () => v.isEmpty ? null : v));
                }
              },
            ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.sheetGap),
        OmniGroupSection(
          children: [
            if (widget.cost)
              OmniGroupRow(
                key: const ValueKey('nk-item-yen'),
                title: NkGridCol.yen.labelFor(_cur),
                value: _r.yen == null ? null : NkFormat.fx(_r.yen!, _cur),
                trailing: add(_r.yen == null),
                onTap: () async {
                  final v = await _money(
                    NkGridCol.yen.labelFor(_cur),
                    _r.yen,
                    NkFormat.fxUnit(_cur),
                    FxMoney.exponent(_cur),
                  );
                  if (v != null) _put(_r.copyWith(yen: () => v > 0 ? v : null));
                },
              ),
            OmniGroupRow(
              key: const ValueKey('nk-item-rt'),
              title: 'Giá lẻ',
              value: _r.rt == null ? null : NkFormat.vnd(_r.rt!),
              trailing: add(_r.rt == null),
              onTap: () async {
                final v = await _money('Giá lẻ (đ)', _r.rt, 'đ');
                if (v != null) _put(_r.copyWith(rt: () => v > 0 ? v : null));
              },
            ),
            if (!_more)
              OmniGroupRow(
                key: const ValueKey('nk-item-more'),
                title: 'Hãng, size, pedal, invoice, sỉ, bán lẻ',
                value: '$moreFilled/6',
                onTap: () => setState(() => _more = true),
              )
            else ...[
              for (final (key, title, value, max) in [
                ('brand', 'Hãng', _r.brand, 60),
                ('size', 'Size', _r.size, 20),
                ('pedal', 'Pedal', _r.pedal, 10),
              ])
                OmniGroupRow(
                  key: ValueKey('nk-item-$key'),
                  title: title,
                  value: value,
                  trailing: add((value ?? '').isEmpty),
                  onTap: () async {
                    final v = await _text(title, value, max);
                    if (v == null) return;
                    String? f() => v.isEmpty ? null : v;
                    _put(switch (key) {
                      'brand' => _r.copyWith(brand: f),
                      'size' => _r.copyWith(size: f),
                      _ => _r.copyWith(pedal: f),
                    });
                  },
                ),
              if (widget.cost)
                OmniGroupRow(
                  key: const ValueKey('nk-item-invoice'),
                  title: NkGridCol.invoiceYen.labelFor(_cur),
                  value: _r.invoiceYen == null
                      ? null
                      : NkFormat.fx(_r.invoiceYen!, _cur),
                  trailing: add(_r.invoiceYen == null),
                  onTap: () async {
                    final v = await _money(
                      NkGridCol.invoiceYen.labelFor(_cur),
                      _r.invoiceYen,
                      NkFormat.fxUnit(_cur),
                      FxMoney.exponent(_cur),
                    );
                    if (v != null) {
                      _put(_r.copyWith(invoiceYen: () => v > 0 ? v : null));
                    }
                  },
                ),
              OmniGroupRow(
                key: const ValueKey('nk-item-ws'),
                title: 'Giá sỉ',
                value: _r.ws == null ? null : NkFormat.vnd(_r.ws!),
                trailing: add(_r.ws == null),
                onTap: () async {
                  final v = await _money('Giá sỉ (đ)', _r.ws, 'đ');
                  if (v != null) _put(_r.copyWith(ws: () => v > 0 ? v : null));
                },
              ),
              OmniGroupRow(
                key: const ValueKey('nk-item-retail'),
                title: 'Dành bán lẻ',
                chevron: false,
                trailing: Switch.adaptive(
                  value: _r.retailOnly,
                  onChanged: (v) => _put(_r.copyWith(retailOnly: v)),
                ),
              ),
            ],
          ],
        ),
        if (!widget.isNew && widget.count > 1) ...[
          const SizedBox(height: OmniGroupSection.sheetGap),
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('nk-item-pos'),
                title: 'Vị trí trong lô',
                value: '${_pos + 1}/${widget.count}',
                chevron: false,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      key: const ValueKey('nk-item-up'),
                      tooltip: 'Đưa dòng ${_pos + 1} lên',
                      onPressed: _pos <= 0
                          ? null
                          : () => setState(() => _pos--),
                      icon: const Icon(LucideIcons.arrowUp),
                    ),
                    IconButton(
                      key: const ValueKey('nk-item-down'),
                      tooltip: 'Đưa dòng ${_pos + 1} xuống',
                      onPressed: _pos >= widget.count - 1
                          ? null
                          : () => setState(() => _pos++),
                      icon: const Icon(LucideIcons.arrowDown),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Sửa một dòng hàng mới: loại (theo số lượng), hãng, model, màu, số lượng,
/// giá ¥ / chiếc, giá sỉ, giá lẻ.
class _NewsSheet extends StatefulWidget {
  const _NewsSheet({
    required this.row,
    required this.isNew,
    required this.kinds,
    required this.cost,
    this.currency = 'JPY',
  });

  final NkNewsRow row;
  final bool isNew;
  final NkKinds kinds;
  final bool cost;

  /// Ngoại tệ của lô (đa ngành Đợt 4; JPY như cũ).
  final String currency;

  @override
  State<_NewsSheet> createState() => _NewsSheetState();
}

class _NewsSheetState extends State<_NewsSheet> {
  late NkNewsRow _r = widget.row;

  void _put(NkNewsRow r) => setState(() => _r = r);

  Future<String?> _text(String title, String? value, int max) async {
    final v = await showOmniPrompt(
      context: context,
      title: title,
      confirmLabel: 'Xong',
      initialValue: value ?? '',
      maxLength: max,
      optional: true,
      fieldKey: ValueKey('nk-news-input-$title'),
    );
    return v?.trim();
  }

  @override
  Widget build(BuildContext context) {
    final kindName = {for (final k in widget.kinds.qty) k.id: k.label};
    Widget? add(bool empty) => empty ? const NkAddText() : null;
    Future<int?> money(String t, int? v, String unit, [int decimals = 0]) =>
        showMoneyKeypad(
          context: context,
          title: t,
          initial: v,
          unit: unit,
          decimals: decimals,
        );
    final cur = widget.currency;
    final yenTitle = FxMoney.isLegacy(cur)
        ? 'Giá Yên / chiếc'
        : 'Giá $cur / chiếc';
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: widget.isNew
            ? 'Hàng mới'
            : (_r.name.isEmpty ? '(Chưa có model)' : _r.name),
        subtitle: 'Hàng mới đi chung lô · theo số lượng',
      ),
      footer: Row(
        children: [
          if (!widget.isNew) ...[
            Expanded(
              child: OutlinedButton(
                key: const ValueKey('nk-news-delete'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: OmniColors.dangerTextOf(context),
                ),
                onPressed: () => Navigator.of(context).pop<_RowEdit<NkNewsRow>>(
                  (row: _r, delete: true, moveTo: null),
                ),
                child: const Text('Xoá dòng'),
              ),
            ),
            const SizedBox(width: OmniSpacing.sm),
          ],
          Expanded(
            child: FilledButton(
              key: const ValueKey('nk-news-done'),
              onPressed: () => Navigator.of(context).pop<_RowEdit<NkNewsRow>>((
                row: _r,
                delete: false,
                moveTo: null,
              )),
              child: const Text('Xong'),
            ),
          ),
        ],
      ),
      children: [
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('nk-news-kind'),
              title: 'Loại hàng',
              value: kindName[_r.kindId] ?? 'Chưa chọn',
              onTap: () async {
                final v = await showInvOptions<String>(
                  context: context,
                  title: 'Loại hàng',
                  options: [for (final k in widget.kinds.qty) (k.id, k.label)],
                  selected: _r.kindId,
                );
                if (v?.value != null) _put(_r.copyWith(kindId: v!.value));
              },
            ),
            for (final (key, title, value, max) in [
              ('brand', 'Hãng', _r.brand, 60),
              ('model', 'Model / tên hàng', _r.model, 120),
              ('color', 'Màu sắc', _r.color, 60),
            ])
              OmniGroupRow(
                key: ValueKey('nk-news-$key'),
                title: title,
                value: (value ?? '').isEmpty ? null : value,
                trailing: add((value ?? '').isEmpty),
                onTap: () async {
                  final v = await _text(title, value, max);
                  if (v == null) return;
                  String? f() => v.isEmpty ? null : v;
                  _put(switch (key) {
                    'brand' => _r.copyWith(brand: f),
                    'model' => _r.copyWith(model: v),
                    _ => _r.copyWith(color: f),
                  });
                },
              ),
            OmniGroupRow(
              key: const ValueKey('nk-news-cond'),
              title: 'Tình trạng',
              value: _r.cond == 'cu'
                  ? 'Hàng cũ'
                  : _r.cond == 'moi'
                  ? 'Hàng mới'
                  : null,
              trailing: add(_r.cond == null),
              onTap: () async {
                final v = await showInvOptions<String>(
                  context: context,
                  title: 'Tình trạng',
                  options: const [('moi', 'Hàng mới'), ('cu', 'Hàng cũ')],
                  selected: _r.cond,
                );
                if (v != null) _put(_r.copyWith(cond: () => v.value));
              },
            ),
            OmniGroupRow(
              key: const ValueKey('nk-news-qty'),
              title: 'Số lượng',
              value: '${NkFormat.number(_r.qty)} chiếc',
              error: _r.qty < 1 ? 'Số lượng ít nhất 1' : null,
              onTap: () async {
                final v = await money('Số lượng', _r.qty, ' chiếc');
                if (v != null) _put(_r.copyWith(qty: v));
              },
            ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.sheetGap),
        OmniGroupSection(
          children: [
            if (widget.cost) ...[
              OmniGroupRow(
                key: const ValueKey('nk-news-yen'),
                title: yenTitle,
                value: _r.yen == null ? null : NkFormat.fx(_r.yen!, cur),
                trailing: add(_r.yen == null),
                onTap: () async {
                  final v = await money(
                    yenTitle,
                    _r.yen,
                    NkFormat.fxUnit(cur),
                    FxMoney.exponent(cur),
                  );
                  if (v != null) _put(_r.copyWith(yen: () => v > 0 ? v : null));
                },
              ),
              OmniGroupRow(
                key: const ValueKey('nk-news-invoice-yen'),
                title: 'Giá invoice / chiếc (${NkFormat.fxSymbol(cur)})',
                value: _r.invoiceYen == null
                    ? null
                    : NkFormat.fx(_r.invoiceYen!, cur),
                trailing: add(_r.invoiceYen == null),
                onTap: () async {
                  final v = await money(
                    'Giá invoice / chiếc',
                    _r.invoiceYen,
                    NkFormat.fxUnit(cur),
                    FxMoney.exponent(cur),
                  );
                  if (v != null) {
                    _put(_r.copyWith(invoiceYen: () => v > 0 ? v : null));
                  }
                },
              ),
            ],
            OmniGroupRow(
              key: const ValueKey('nk-news-ws'),
              title: 'Giá sỉ',
              value: _r.ws == null ? null : NkFormat.vnd(_r.ws!),
              trailing: add(_r.ws == null),
              onTap: () async {
                final v = await money('Giá sỉ (đ)', _r.ws, 'đ');
                if (v != null) _put(_r.copyWith(ws: () => v > 0 ? v : null));
              },
            ),
            OmniGroupRow(
              key: const ValueKey('nk-news-rt'),
              title: 'Giá lẻ',
              value: _r.rt == null ? null : NkFormat.vnd(_r.rt!),
              trailing: add(_r.rt == null),
              onTap: () async {
                final v = await money('Giá lẻ (đ)', _r.rt, 'đ');
                if (v != null) _put(_r.copyWith(rt: () => v > 0 ? v : null));
              },
            ),
          ],
        ),
      ],
    );
  }
}
