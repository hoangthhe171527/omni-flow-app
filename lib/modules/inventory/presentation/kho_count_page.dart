part of 'kho_counts_page.dart';

/// Một phiếu kiểm kê (artifact kho-counts · kho-count-serial · kho-count-done).
///
/// Đang kiểm: gõ / quét serial (máy quét cầm tay gõ rồi Enter; nút camera),
/// phân đoạn Chưa kiểm · Có · Không thấy, mỗi cây "Không thấy" / "Có" một
/// chạm; chạm cây → "Sửa serial theo thực tế" (API `kho.dot3a`); hàng mới
/// đếm bằng − / +, "Lưu số đếm" một lượt. Khay: "Đánh dấu tất cả là Có" ·
/// "Lưu số đếm" · "Hoàn tất · N cây chưa kiểm" (hỏi lại; còn số đếm chưa lưu
/// thì chưa hoàn tất được, như web). ⋯ "Bỏ phiếu" hỏi lại.
///
/// Đã xong: Có / theo sổ, Không thấy (vẫn còn trong tồn), hàng mới đã chỉnh
/// số; khay "Lập phiếu điều chỉnh" mở form với các cây không thấy.
class KhoCountPage extends ConsumerStatefulWidget {
  const KhoCountPage({super.key, required this.countId});
  final String countId;

  @override
  ConsumerState<KhoCountPage> createState() => _KhoCountPageState();
}

class _KhoCountPageState extends ConsumerState<KhoCountPage> {
  KhoCountMark _seg = KhoCountMark.pending;

  /// Bản phiếu server trả sau lượt ghi gần nhất — hiện ngay, không chờ đọc lại.
  KhoCount? _doc;

  /// Số đếm hàng mới chưa lưu (mã → số).
  final _draft = <String, int>{};
  int _field = 0;
  bool _busy = false;

  KhoCountActions get _api => ref.read(khoCountActionsProvider);

  @override
  Widget build(BuildContext context) {
    final res = ref.watch(khoCountProvider(widget.countId));
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final perms = ref.watch(khoPermsProvider);
    final c = _doc ?? res.valueOrNull;
    final live = c != null && c.counting && perms.adjust;
    final pending = c?.count(KhoCountMark.pending) ?? 0;
    final dirty = _draft.isNotEmpty;

    final OmniBottomDock? dock;
    if (live) {
      dock = OmniBottomDock(
        key: const ValueKey('kho-count-dock'),
        extra: [
          Row(
            children: [
              Expanded(
                child: TextButton(
                  key: const ValueKey('kho-count-mark-all'),
                  onPressed: _busy || pending == 0 ? null : () => _markAll(c),
                  child: const Text('Đánh dấu tất cả là Có', maxLines: 1),
                ),
              ),
              if (c.qtyLines.isNotEmpty)
                TextButton(
                  key: const ValueKey('kho-count-save-qty'),
                  onPressed: _busy || !dirty ? null : _saveCounted,
                  child: const Text('Lưu số đếm', maxLines: 1),
                ),
            ],
          ),
        ],
        action: FilledButton(
          key: const ValueKey('kho-count-complete'),
          onPressed: _busy || dirty ? null : () => _complete(c),
          child: Text(
            pending == 0
                ? 'Hoàn tất'
                : 'Hoàn tất · ${KhoUi.units(pending)} chưa kiểm',
            maxLines: 1,
          ),
        ),
      );
    } else if (c != null &&
        c.done &&
        perms.adjust &&
        c.count(KhoCountMark.missing) > 0) {
      dock = OmniBottomDock(
        key: const ValueKey('kho-count-done-dock'),
        action: FilledButton(
          key: const ValueKey('kho-count-to-adjust'),
          onPressed: () => _toAdjust(c),
          child: const Text('Lập phiếu điều chỉnh', maxLines: 1),
        ),
      );
    } else {
      dock = null;
    }

    final List<Widget> body = switch (res) {
      AsyncValue(:final error?) when c == null => [
        OmniErrorView(
          error: error,
          onRetry: () => ref.invalidate(khoCountProvider(widget.countId)),
        ),
      ],
      _ when c == null => [const InvSkeleton(count: 4, height: 64)],
      _ when c.counting => _counting(c, live),
      _ => _done(c),
    };

    final where = c == null ? null : meta.warehouseName(c.warehouseId);
    return Scaffold(
      appBar: OmniAppBar(
        title: c?.code ?? 'Kiểm kê',
        subtitle: c == null
            ? null
            : [
                ?where,
                c.counting ? 'Đang kiểm' : 'Đã xong',
                if (!c.counting && (c.byName ?? '').isNotEmpty) c.byName!,
              ].join(' · '),
        showAccount: false,
        fallbackBack: _back,
        actions: [
          if (live)
            Builder(
              builder: (btn) => IconButton(
                key: const ValueKey('kho-count-more'),
                tooltip: 'Thêm: Bỏ phiếu',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 44,
                  height: 44,
                ),
                onPressed: _busy ? null : () => _more(btn, c),
                icon: const Icon(LucideIcons.ellipsis, size: OmniIconSize.md),
              ),
            ),
        ],
        bottom: live
            ? OmniSearchBottom(
                key: ValueKey('kho-count-scan-$_field'),
                fieldKey: const ValueKey('kho-count-scan'),
                hint: 'Quét hoặc gõ serial',
                // Gửi khi Enter (máy quét cầm tay gõ serial rồi Enter).
                debounce: const Duration(days: 1),
                onChanged: (_) {},
                onSubmitted: (v) => _scan(v, meta),
                trailing: IconButton(
                  key: const ValueKey('kho-count-camera'),
                  tooltip: 'Quét serial',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 44,
                    height: 44,
                  ),
                  onPressed: () => _camera(meta),
                  icon: const Icon(
                    LucideIcons.scanBarcode,
                    size: OmniIconSize.md,
                  ),
                ),
              )
            : null,
      ),
      body: OmniDockLayer(
        dock: dock,
        body: OmniTopBarOverlap.wrap(
          child: Builder(
            builder: (context) {
              final top = OmniTopBarOverlap.of(context);
              return RefreshIndicator(
                edgeOffset: top,
                onRefresh: () {
                  setState(() => _doc = null);
                  return ref.refresh(khoCountProvider(widget.countId).future);
                },
                child: ListView(
                  key: const ValueKey('kho-count-list'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(
                    16,
                    top + 4,
                    16,
                    dock == null
                        ? ShellBarInset.coveredBottom(context) + 24
                        : OmniDockLayer.listBottom(context),
                  ),
                  children: [
                    for (var i = 0; i < body.length; i++) ...[
                      if (i > 0) const SizedBox(height: OmniGroupSection.gap),
                      body[i],
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  List<Widget> _counting(KhoCount c, bool live) {
    final seen = c.count(KhoCountMark.seen);
    final pending = c.count(KhoCountMark.pending);
    final missing = c.count(KhoCountMark.missing);
    final lines = [
      for (final l in c.lines)
        if (l.mark == _seg) l,
    ];
    final canSerial =
        live &&
        ref.watch(
          sessionProvider.select((s) => s.apiSupports(khoDot3aCapability)),
        );
    const segs = [
      KhoCountMark.pending,
      KhoCountMark.seen,
      KhoCountMark.missing,
    ];
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final diffs = [
      for (final q in c.qtyLines)
        if (((_draft[q.itemId] ?? q.counted) ?? q.book) != q.book) q,
    ];

    Widget markButtons(KhoCountLine l) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (l.mark != KhoCountMark.missing)
          _MiniButton(
            key: ValueKey('kho-count-miss-${l.unitId}'),
            label: 'Không thấy',
            semantics: 'Không thấy ${l.name}',
            onPressed: _busy ? null : () => _mark(l, KhoCountMark.missing),
          ),
        if (l.mark == KhoCountMark.pending) const SizedBox(width: 6),
        if (l.mark != KhoCountMark.seen)
          _MiniButton(
            key: ValueKey('kho-count-ok-${l.unitId}'),
            label: 'Có',
            semantics: 'Có ${l.name}',
            onPressed: _busy ? null : () => _mark(l, KhoCountMark.seen),
          ),
      ],
    );

    return [
      OmniPillFilter(
        key: const ValueKey('kho-count-tabs'),
        padding: EdgeInsets.zero,
        items: [
          OmniPillFilterItem('Chưa kiểm', count: pending),
          OmniPillFilterItem('Có', tally: seen),
          OmniPillFilterItem('Không thấy', tally: missing),
        ],
        index: segs.indexOf(_seg),
        onChanged: (i) => setState(() => _seg = segs[i]),
      ),
      if (c.lines.isEmpty)
        OmniGroupSection(
          children: [
            InvMutedRow('Kho này không có ${Vocab.unitNoun} nào theo sổ.'),
          ],
        )
      else
        OmniGroupSection(
          key: const ValueKey('kho-count-units'),
          dividerIndent: 16,
          children: [
            for (final l in lines)
              OmniGroupRow(
                key: ValueKey('kho-count-line-${l.unitId}'),
                title: l.name.isEmpty ? Vocab.unitNounCap : l.name,
                subtitle: [
                  l.serial.isEmpty ? 'không serial' : l.serial,
                  if ((l.lotText ?? '').isNotEmpty) l.lotText!,
                  if (l.serialWas case final w?)
                    'sổ cũ ghi ${w.isEmpty ? 'không serial' : w}',
                ].join(' · '),
                chevron: false,
                semanticsLabel: canSerial ? '${l.name}, sửa serial' : null,
                onTap: canSerial && !_busy ? () => _fixSerial(c, l) : null,
                trailing: live ? markButtons(l) : null,
              ),
            if (lines.isEmpty) InvMutedRow('Không có ${Vocab.unit}'),
          ],
        ),
      if (c.qtyLines.isNotEmpty)
        OmniGroupSection(
          key: const ValueKey('kho-count-items'),
          title: 'Hàng mới · đếm số',
          trailingTitle: diffs.isEmpty
              ? null
              : Text(
                  'lệch ${diffs.length}',
                  style: OmniType.caption.copyWith(
                    color: OmniColors.dangerTextOf(context),
                  ),
                ),
          dividerIndent: 16,
          footer: _draft.isNotEmpty ? 'Lưu số đếm trước khi hoàn tất.' : null,
          children: [
            for (final q in c.qtyLines)
              () {
                final n = _draft[q.itemId] ?? q.counted;
                final d = n == null ? null : n - q.book;
                return OmniGroupRow(
                  key: ValueKey('kho-count-qty-${q.itemId}'),
                  title: q.name,
                  subtitle: [
                    'sổ ${InventoryFormat.number(q.book)}',
                    if (d case final x? when x != 0)
                      x < 0 ? 'thiếu ${-x}' : 'thừa $x',
                  ].join(' · '),
                  chevron: false,
                  trailing: !live
                      ? Text(
                          n == null ? 'Chưa đếm' : InventoryFormat.number(n),
                          style: OmniType.body.copyWith(color: muted),
                        )
                      : n == null
                      ? _MiniButton(
                          key: ValueKey('kho-count-start-${q.itemId}'),
                          label: 'Đếm',
                          semantics: 'Đếm ${q.name}',
                          onPressed: _busy
                              ? null
                              : () => setState(() => _draft[q.itemId] = q.book),
                        )
                      : InvStepper(
                          value: n,
                          min: 0,
                          max: 1000000,
                          onChanged: _busy
                              ? (_) {}
                              : (v) => setState(() => _draft[q.itemId] = v),
                        ),
                );
              }(),
          ],
        ),
    ];
  }

  List<Widget> _done(KhoCount c) {
    final seen = c.count(KhoCountMark.seen);
    final missing = [
      for (final l in c.lines)
        if (l.mark == KhoCountMark.missing) l,
    ];
    final pending = c.count(KhoCountMark.pending);
    final diffs = c.qtyDiffs;
    return [
      OmniTotalCard(
        key: const ValueKey('kho-count-hero'),
        label: 'Có',
        trailingLabel: InventoryFormat.dmy(c.doneDate ?? c.date),
        amount: '$seen / ${KhoUi.units(c.lines.length)}',
        stats: [
          OmniTotalStat(
            value: KhoUi.units(missing.length),
            label: 'Không thấy',
            warning: missing.isNotEmpty,
          ),
          OmniTotalStat(value: '${diffs.length} model', label: 'Hàng mới lệch'),
          OmniTotalStat(value: '$pending', label: 'Chưa kiểm'),
        ],
      ),
      if (missing.isNotEmpty)
        OmniBanner(
          key: const ValueKey('kho-count-missing-hint'),
          tone: OmniBannerTone.warning,
          message:
              '${KhoUi.units(missing.length)} không thấy vẫn còn trong tồn.',
        ),
      if (missing.isNotEmpty)
        OmniGroupSection(
          key: const ValueKey('kho-count-missing'),
          title: 'Không thấy',
          dividerIndent: 16,
          children: [
            for (final l in missing)
              OmniGroupRow(
                key: ValueKey('kho-count-line-${l.unitId}'),
                title: l.name.isEmpty ? Vocab.unitNounCap : l.name,
                subtitle: [
                  l.serial.isEmpty ? 'không serial' : l.serial,
                  if ((l.lotText ?? '').isNotEmpty) l.lotText!,
                ].join(' · '),
                chevron: false,
                trailing: const OmniStatusLabel(
                  label: 'Không thấy',
                  tone: OmniTone.danger,
                ),
              ),
          ],
        ),
      if (c.qtyLines.isNotEmpty)
        OmniGroupSection(
          key: const ValueKey('kho-count-adjusted'),
          title: 'Hàng mới · đã chỉnh số',
          dividerIndent: 16,
          children: [
            for (final q in c.qtyLines)
              OmniMoneyRow(
                key: ValueKey('kho-count-qty-${q.itemId}'),
                title: q.name,
                amount: switch (q.diff) {
                  null => 'Không đếm',
                  0 => '0',
                  final d when d < 0 => '−${-d}',
                  final d => '+$d',
                },
                amountColor: (q.diff ?? 0) < 0
                    ? OmniColors.dangerTextOf(context)
                    : null,
                subtitle: Text(
                  q.counted == null
                      ? 'sổ ${InventoryFormat.number(q.book)}'
                      : 'sổ ${InventoryFormat.number(q.book)} · đếm được '
                            '${InventoryFormat.number(q.counted!)}',
                ),
              ),
          ],
        ),
      Text(
        'Hoàn tất chỉ chỉnh số hàng mới.',
        style: OmniType.caption.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    ];
  }

  /// Cho extension ở file part gọi setState (thành viên @protected của State).
  void _setState(VoidCallback fn) => setState(fn);
}
