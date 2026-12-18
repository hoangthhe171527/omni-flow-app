part of 'kho_counts_page.dart';

/// Một phiếu kiểm kê (artifact kho-counts · kho-count-serial · kho-count-done).
///
/// Đang kiểm: gõ / quét serial (máy quét cầm tay gõ rồi Enter; nút camera),
/// phân đoạn Chưa kiểm · Có · Sai serial · Không thấy, mỗi cây "Không thấy" /
/// "Có" một chạm; chạm cây → "Ghi sai serial" (API `kho.dot3a`); hàng mới
/// đếm bằng − / +, "Lưu số đếm" một lượt. Khay: "Đánh dấu tất cả là Có" ·
/// "Lưu số đếm" · "Hoàn tất" (sheet xem lại, Bản Chính A4-5; còn số đếm chưa
/// lưu thì chưa hoàn tất được, như web). ⋯ "Bỏ phiếu" hỏi lại.
///
/// Đã xong: Có / theo sổ, Sai serial, Không thấy, hàng mới lệch; phiếu điều
/// chỉnh chờ duyệt sinh khi hoàn tất (chạm để mở); serial lạ đã quét.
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
          onPressed: _busy || dirty
              ? null
              : () => _complete(c, meta.warehouseName(c.warehouseId)),
          child: Text(
            pending == 0
                ? 'Hoàn tất'
                : 'Hoàn tất · ${KhoUi.units(pending)} chưa kiểm',
            maxLines: 1,
          ),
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
                icon: const OmniMoreIcon(),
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
    final wrong = c.count(KhoCountMark.wrong);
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
      KhoCountMark.wrong,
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
          OmniPillFilterItem('Sai serial', tally: wrong + c.strangers.length),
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
                subtitle: l.mark == KhoCountMark.wrong
                    ? 'Trên ${Vocab.goods} ${l.serialFound ?? ''} · sổ ghi '
                          '${l.serial.isEmpty ? 'không serial' : l.serial}'
                    : [
                        l.serial.isEmpty ? 'không serial' : l.serial,
                        if ((l.lotText ?? '').isNotEmpty) l.lotText!,
                        if (l.serialWas case final w?)
                          'sổ cũ ghi ${w.isEmpty ? 'không serial' : w}',
                      ].join(' · '),
                chevron: false,
                semanticsLabel: canSerial ? '${l.name}, ghi sai serial' : null,
                onTap: canSerial && !_busy ? () => _fixSerial(c, l) : null,
                trailing: live ? markButtons(l) : null,
              ),
            if (lines.isEmpty) InvMutedRow('Không có ${Vocab.unit}'),
          ],
        ),
      if (_seg == KhoCountMark.wrong && c.strangers.isNotEmpty) _strangers(c),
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

  /// "Serial lạ": quét được mà không thuộc phiếu (`meta.strangers`).
  Widget _strangers(KhoCount c) => OmniGroupSection(
    key: const ValueKey('kho-count-strangers'),
    title: 'Serial lạ',
    dividerIndent: 16,
    children: [
      for (final s in c.strangers)
        OmniGroupRow(
          title: s.serial,
          subtitle: [
            ?s.model,
            s.elsewhere
                ? 'Thuộc kho khác hoặc đã rời kho'
                : 'Không có trong sổ',
          ].join(' · '),
          chevron: false,
        ),
    ],
  );

  List<Widget> _done(KhoCount c) {
    final seen = c.count(KhoCountMark.seen);
    final wrong = [
      for (final l in c.lines)
        if (l.mark == KhoCountMark.wrong) l,
    ];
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
          if (wrong.isNotEmpty)
            OmniTotalStat(value: '${wrong.length}', label: 'Sai serial'),
          OmniTotalStat(value: '${diffs.length} model', label: 'Hàng mới lệch'),
          OmniTotalStat(value: '$pending', label: 'Chưa kiểm'),
        ],
      ),
      if (c.adjustCode case final dc?)
        OmniGroupSection(
          key: const ValueKey('kho-count-adjust'),
          dividerIndent: 16,
          children: [
            OmniGroupRow(
              title: 'Phiếu điều chỉnh',
              value: dc,
              onTap: c.adjustId == null ? null : () => _openAdjust(c.adjustId!),
            ),
          ],
        ),
      if (wrong.isNotEmpty)
        OmniGroupSection(
          key: const ValueKey('kho-count-wrong'),
          title: 'Sai serial',
          dividerIndent: 16,
          children: [
            for (final l in wrong)
              OmniGroupRow(
                key: ValueKey('kho-count-line-${l.unitId}'),
                title: l.name.isEmpty ? Vocab.unitNounCap : l.name,
                subtitle:
                    'Trên ${Vocab.goods} ${l.serialFound ?? ''} · sổ ghi '
                    '${l.serial.isEmpty ? 'không serial' : l.serial}',
                chevron: false,
              ),
          ],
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
          title: 'Hàng mới · đã đếm',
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
      if (c.strangers.isNotEmpty) _strangers(c),
    ];
  }

  /// Cho extension ở file part gọi setState (thành viên @protected của State).
  void _setState(VoidCallback fn) => setState(fn);
}
