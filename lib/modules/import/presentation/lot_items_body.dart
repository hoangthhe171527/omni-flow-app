part of 'lot_items_page.dart';

extension _LotItemsBody on _NkLotItemsPageState {
  Widget _body(
    BuildContext context,
    NkKinds kinds,
    NkPerms perms,
    bool readonly,
  ) {
    final items = _d.items;
    final dups = nkDuplicateSerialRows(items, _taken);
    var shown = nkFilterRows(items, _q);
    if (_dupOnly) {
      shown = [
        for (final n in shown)
          if (dups.contains(n)) n,
      ];
    }
    final kindName = {
      for (final k in [...kinds.unit, ...kinds.qty]) k.id: k.label,
    };
    final cost = perms.cost;
    final meta = ref.watch(nkKhoMetaProvider).valueOrNull ?? const KhoMeta();
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final dock = readonly
        ? null
        : OmniBottomDock(
            key: const ValueKey('nk-items-dock'),
            extra: [
              Row(
                children: [
                  // 3 : 2 — "Thêm từ Excel" dài hơn, chia đều thì xuống 2 dòng.
                  Expanded(
                    flex: 3,
                    child: OutlinedButton.icon(
                      key: const ValueKey('nk-items-excel'),
                      style: _dockButton,
                      onPressed: _busy ? null : () => _source(kinds),
                      icon: const Icon(LucideIcons.fileSpreadsheet),
                      label: const Text(
                        'Thêm từ Excel',
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                  ),
                  const SizedBox(width: OmniSpacing.sm),
                  Expanded(
                    flex: 2,
                    child: OutlinedButton.icon(
                      key: const ValueKey('nk-items-add'),
                      style: _dockButton,
                      onPressed: _busy ? null : () => _addRow(kinds, cost),
                      icon: const Icon(LucideIcons.plus),
                      label: const Text(
                        'Thêm dòng',
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            action: FilledButton(
              key: const ValueKey('nk-items-save'),
              onPressed: _busy || (!_isDraft && !_dirty)
                  ? null
                  : () => _save(kinds),
              child: Text(
                _busy
                    ? 'Đang lưu…'
                    : _isDraft
                    ? 'Xong'
                    : 'Lưu lô hàng',
              ),
            ),
          );
    return OmniDockLayer(
      dock: dock,
      body: ListView(
        key: const ValueKey('nk-items-list'),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          dock == null
              ? OmniFabLayer.listBottom(context, hasFab: false)
              : OmniDockLayer.listBottom(context, rows: 2),
        ),
        children: [
          if (_formError case final e?) ...[
            OmniBanner(
              key: const ValueKey('nk-items-error'),
              tone: OmniBannerTone.danger,
              title: 'Chưa lưu được',
              message: e,
            ),
            const SizedBox(height: OmniSpacing.md),
          ],
          if (readonly) ...[
            OmniBanner(
              key: const ValueKey('nk-items-readonly'),
              tone: OmniBannerTone.info,
              icon: LucideIcons.lock,
              message: (_lot?.arrived ?? false)
                  ? 'Lô đã về kho: không sửa danh sách hàng được nữa.'
                  : 'Cần quyền “Lập phiếu nhập kho” và “Xem giá Yên, giá vốn” '
                        'để sửa danh sách hàng.',
            ),
            const SizedBox(height: OmniSpacing.md),
          ],
          if (dups.isNotEmpty) ...[
            OmniBanner(
              key: const ValueKey('nk-items-dups'),
              tone: OmniBannerTone.danger,
              icon: LucideIcons.triangleAlert,
              message: '${dups.length} dòng serial trùng',
              actionLabel: _dupOnly ? 'Hiện tất cả' : 'Xem',
              onAction: () => _setState(() => _dupOnly = !_dupOnly),
            ),
            const SizedBox(height: OmniSpacing.md),
          ],
          OmniGroupSection(
            key: const ValueKey('nk-items-units'),
            title: 'Hàng cũ · theo từng ${Vocab.unit}',
            dividerIndent: 16,
            trailingTitle: Text(
              '${_d.keptItems.length} ${Vocab.unit}',
              style: OmniType.caption.copyWith(
                color: muted,
                fontFeatures: OmniType.tabular,
              ),
            ),
            children: [
              for (final n in shown)
                _ItemRowTile(
                  key: ValueKey('nk-item-$n'),
                  row: items[n],
                  dupOf: dups.contains(n) ? nkDuplicateOf(items, n) : null,
                  dup: dups.contains(n),
                  cost: cost,
                  specs: meta.attrLine(
                    items[n].kindId,
                    KhoAttrOn.unit,
                    KhoAttrPlace.table,
                    items[n].attr,
                  ),
                  currency: _d.fxCurrency,
                  onTap: readonly || _busy
                      ? null
                      : () => _editItem(n, kinds, cost),
                ),
              if (shown.isEmpty)
                OmniGroupRow(
                  title: items.isEmpty
                      ? 'Lô chưa có danh sách ${Vocab.unit}'
                      : 'Không có ${Vocab.unit} khớp',
                  subtitle: items.isEmpty && !readonly
                      ? 'Thêm từ Excel hoặc Thêm dòng.'
                      : null,
                  chevron: false,
                ),
            ],
          ),
          if (_q.trim().isNotEmpty || _dupOnly)
            Padding(
              padding: const EdgeInsets.only(top: OmniSpacing.xs),
              child: Text(
                'Đang hiện ${shown.length} trên ${items.length} ${Vocab.unit} · các ${Vocab.unit} '
                'đang ẩn vẫn được lưu',
                style: OmniType.caption.copyWith(color: muted),
              ),
            ),
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupSection(
            key: const ValueKey('nk-items-news'),
            title: 'Hàng mới đi chung lô',
            dividerIndent: 16,
            trailingTitle: Text(
              '${_d.keptNews.length} model',
              style: OmniType.caption.copyWith(
                color: muted,
                fontFeatures: OmniType.tabular,
              ),
            ),
            children: [
              for (var n = 0; n < _d.news.length; n++)
                OmniMoneyRow(
                  key: ValueKey('nk-news-$n'),
                  title: _d.news[n].name.isEmpty
                      ? '(Chưa có model)'
                      : _d.news[n].name,
                  amount: '× ${NkFormat.number(_d.news[n].qty)}',
                  subtitle: Text(
                    [
                      kindName[_d.news[n].kindId] ?? '',
                      if (cost && _d.news[n].yen != null)
                        '${NkFormat.fx(_d.news[n].yen!, _d.fxCurrency)} / chiếc',
                      if (_d.news[n].rt != null)
                        'lẻ ${NkFormat.vnd(_d.news[n].rt!)}',
                    ].where((s) => s.isNotEmpty).join(' · '),
                    maxLines: 2,
                  ),
                  subtitleMaxLines: 2,
                  onTap: readonly || _busy
                      ? null
                      : () => _editNews(n, kinds, cost),
                ),
              if (_d.news.isEmpty)
                const OmniGroupRow(title: 'Chưa có hàng mới', chevron: false),
            ],
          ),
        ],
      ),
    );
  }
}
