part of 'kho_stock_import_page.dart';

/// Bước 2 (Kiểm tra) và bước 3 (Xong) của Nhập tồn.
mixin _KhoImportResultSteps on _KhoImportFlow {
  // ---------------- bước 2 · kiểm tra

  Widget _checkStep(KhoMeta meta) {
    final p = _preview;
    final current = p != null && !_previewing && _previewError == null;
    final choices = p == null ? null : _choices(p);
    final tally = p == null ? null : khoImportTally(p, choices!);
    final locked = p?.periodLocked;
    final canImport =
        current && locked == null && (tally?.ready ?? 0) > 0 && !_committing;
    final scheme = Theme.of(context).colorScheme;
    final out = khoImportOutRows(p, choices);
    final dock = OmniBottomDock(
      key: const ValueKey('kho-import-check-dock'),
      action: FilledButton(
        key: const ValueKey('kho-import-commit'),
        onPressed: canImport ? () => _commit(p) : null,
        child: Text(
          _committing
              ? 'Đang nhập…'
              : 'Nhập ${InventoryFormat.number(tally?.ready ?? 0)} dòng',
          maxLines: 1,
        ),
      ),
    );
    return _list(key: const ValueKey('kho-import-check'), dock: dock, [
      OmniGroupSection(
        children: [
          OmniGroupRow(
            key: const ValueKey('kho-import-back-rows'),
            title: _fileName ?? 'Dán từ Excel',
            value: '${InventoryFormat.number(_submitted.length)} dòng',
            onTap: _committing
                ? null
                : () => setState(() => _step = _Step.rows),
          ),
          _dateRow(
            locked == null ? null : 'Chọn ngày phiếu trong tháng đang mở.',
          ),
        ],
      ),
      if (locked != null)
        OmniBanner(
          key: const ValueKey('kho-import-locked'),
          tone: OmniBannerTone.warning,
          icon: LucideIcons.lock,
          title: 'Tháng của ngày phiếu đã khoá sổ',
          message: locked,
        ),
      if (_previewError case final e?)
        OmniBanner(
          key: const ValueKey('kho-import-preview-error'),
          tone: OmniBannerTone.danger,
          message: 'Không kiểm được — $e',
          actionLabel: 'Thử lại',
          onAction: _runPreview,
        ),
      if (_commitError case final e?)
        OmniBanner(
          key: const ValueKey('kho-import-commit-error'),
          tone: OmniBannerTone.danger,
          title: 'Chưa nhập dòng nào',
          message: e,
        ),
      if (p == null && _previewing)
        OmniBanner(
          key: const ValueKey('kho-import-previewing'),
          message:
              'Đang kiểm ${InventoryFormat.number(_submitted.length)} dòng…',
        ),
      if (tally != null) ...[
        OmniTotalCard(
          key: const ValueKey('kho-import-tally'),
          label: 'Sẵn sàng nhập',
          trailingLabel: '${tally.docs} phiếu Tồn đầu kỳ',
          amount: '${InventoryFormat.number(tally.ready)} dòng',
          stats: [
            OmniTotalStat(
              value: KhoUi.units(tally.units),
              label: '${Vocab.unitCap} mới',
            ),
            OmniTotalStat(
              value: KhoUi.pieces(tally.itemQty),
              label: 'Số lượng',
            ),
            OmniTotalStat(
              key: const ValueKey('kho-import-out'),
              value: '${InventoryFormat.number(tally.notImported)} dòng',
              label: 'Không nhập',
              warning: tally.notImported > 0,
            ),
          ],
        ),
        if (tally.cost case final c?)
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('kho-import-cost'),
                title: 'Giá vốn',
                value: KhoUi.vnd(c),
                chevron: false,
              ),
            ],
          ),
      ],
      if (p != null && (p.newKinds.isNotEmpty || p.newWarehouses.isNotEmpty))
        OmniGroupSection(
          key: const ValueKey('kho-import-new'),
          title: 'Mục mới trong tệp',
          footer: p.canSettings
              ? 'Chọn để tạo khi nhập'
              : 'Cần quyền Cài đặt kho để tạo mới. Các dòng dùng mục này sẽ '
                    'không nhập.',
          dividerIndent: 16,
          children: [
            for (final k in p.newKinds)
              OmniGroupRow(
                key: ValueKey('kho-import-kind-${k.name}'),
                leading: OmniCheckMark(
                  checked: choices!.kinds[k.name]?.create ?? false,
                  enabled: p.canSettings,
                ),
                title: k.name,
                subtitle: 'Loại hàng · ${k.rows} dòng',
                chevron: false,
                trailing: SizedBox(
                  width: 120,
                  child: OmniSegmented(
                    key: ValueKey('kho-import-track-${k.name}'),
                    compact: true,
                    labels: [Vocab.unitCap, 'SL'],
                    index: choices.kinds[k.name]?.tracking == 'qty' ? 1 : 0,
                    onChanged: !p.canSettings || _committing
                        ? (_) {}
                        : (i) => _setKind(
                            k.name,
                            tracking: i == 1 ? 'qty' : 'unit',
                          ),
                  ),
                ),
                onTap: !p.canSettings || _committing
                    ? null
                    : () => _setKind(
                        k.name,
                        create: !(choices.kinds[k.name]?.create ?? false),
                      ),
              ),
            for (final w in p.newWarehouses)
              OmniGroupRow(
                key: ValueKey('kho-import-wh-${w.name}'),
                leading: OmniCheckMark(
                  checked: choices!.warehouses[w.name] ?? false,
                  enabled: p.canSettings,
                ),
                title: w.name,
                subtitle: 'Kho · ${w.rows} dòng',
                chevron: false,
                onTap: !p.canSettings || _committing
                    ? null
                    : () => setState(() {
                        _userWarehouses = {
                          ..._userWarehouses,
                          w.name: !(choices.warehouses[w.name] ?? false),
                        };
                        _batchId = null;
                      }),
              ),
          ],
        ),
      if (out.isNotEmpty)
        OmniGroupSection(
          key: const ValueKey('kho-import-out-list'),
          title: 'Không nhập · ${InventoryFormat.number(out.length)}',
          trailingTitle: TextButton(
            key: const ValueKey('kho-import-out-share'),
            onPressed: () => _shareNotImported([
              for (final r in out)
                (
                  line: r.line,
                  model: r.model,
                  serial: r.serial,
                  message: khoPreviewRowReason(r, choices!).text,
                ),
            ]),
            child: const Text('Chia sẻ Excel'),
          ),
          dividerIndent: 16,
          children: [
            for (final r in _moreOut ? out : out.take(_shownRows))
              _outRow(r, choices!, scheme),
            if (!_moreOut && out.length > _shownRows)
              OmniGroupRow.add(
                title: 'Hiện thêm ${out.length - _shownRows} dòng',
                icon: LucideIcons.chevronDown,
                onTap: () => setState(() => _moreOut = true),
              ),
          ],
        ),
    ]);
  }

  Widget _outRow(
    KhoImportPreviewRow r,
    KhoCreateChoices choices,
    ColorScheme scheme,
  ) {
    final why = khoPreviewRowReason(r, choices);
    return OmniMoneyRow(
      key: ValueKey('kho-import-out-${r.line}'),
      title: r.name.isEmpty ? 'Dòng ${r.line}' : r.name,
      status: OmniStatusLabel(
        label: why.pill,
        tone: why.error ? OmniTone.danger : OmniTone.neutral,
      ),
      subtitle: Text(
        'Dòng ${r.line} · ${why.text}',
        maxLines: 2,
        style: why.error
            ? TextStyle(color: OmniColors.dangerTextOf(context))
            : null,
      ),
      subtitleMaxLines: 2,
    );
  }

  // ---------------- bước 3 · xong

  Widget _doneStep() {
    final r = _result!;
    final imp = r.import;
    final s = imp.summary;
    final ready = s?.ready ?? imp.units;
    final scheme = Theme.of(context).colorScheme;
    final router = GoRouter.maybeOf(context);
    final dock = OmniBottomDock(
      key: const ValueKey('kho-import-done-dock'),
      action: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              key: const ValueKey('kho-import-another'),
              onPressed: _reset,
              child: const Text('Nhập tệp khác', maxLines: 1),
            ),
          ),
          const SizedBox(width: OmniSpacing.sm),
          Expanded(
            child: FilledButton(
              key: const ValueKey('kho-import-open-stock'),
              onPressed: () {
                final nav = Navigator.of(context);
                if (nav.canPop()) {
                  nav.pop();
                } else {
                  router?.goNamed(InventoryRoutes.khoStock);
                }
              },
              child: const Text('Mở Tồn kho', maxLines: 1),
            ),
          ),
        ],
      ),
    );
    final created = [
      if (imp.kindsCreated > 0) '${imp.kindsCreated} loại',
      if (imp.warehousesCreated > 0) '${imp.warehousesCreated} kho',
    ];
    return _list(key: const ValueKey('kho-import-done'), dock: dock, [
      Column(
        children: [
          const SizedBox(height: OmniSpacing.lg),
          Icon(
            LucideIcons.circleCheck,
            size: OmniIconSize.hero,
            color: OmniColors.successTextOf(context),
          ),
          const SizedBox(height: OmniSpacing.sm),
          Text(
            'Đã nhập ${InventoryFormat.number(ready)} dòng',
            key: const ValueKey('kho-import-done-title'),
            textAlign: TextAlign.center,
            style: OmniType.title.copyWith(color: scheme.onSurface),
          ),
          const SizedBox(height: OmniSpacing.xs),
          Text(
            [
              KhoUi.units(imp.units),
              KhoUi.pieces(imp.itemQty),
              'giá vốn ${s?.costTotal == null ? '—' : KhoUi.vnd(s!.costTotal)}',
            ].join(' · '),
            textAlign: TextAlign.center,
            style: OmniType.bodySm.copyWith(
              color: scheme.onSurfaceVariant,
              fontFeatures: OmniType.tabular,
            ),
          ),
          if (r.replayed) ...[
            const SizedBox(height: OmniSpacing.xs),
            Text(
              'Lượt này đã nhập trước đó — đây là kết quả lần đó.',
              textAlign: TextAlign.center,
              style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
      OmniGroupSection(
        children: [
          if (created.isNotEmpty)
            OmniGroupRow(
              title: 'Tạo mới',
              value: created.join(', '),
              chevron: false,
            ),
          OmniGroupRow(
            key: const ValueKey('kho-import-docs'),
            title: 'Phiếu Tồn đầu kỳ',
            value: '${imp.docCodes.length} phiếu',
            subtitle: imp.docCodes.join(' · '),
            chevron: false,
          ),
          OmniGroupRow(
            key: const ValueKey('kho-import-to-history'),
            title: 'Lịch sử nhập',
            value: 'Hoàn tác được',
            onTap: _reset,
          ),
        ],
      ),
      if (r.notImported.isNotEmpty)
        OmniGroupSection(
          key: const ValueKey('kho-import-done-out'),
          title:
              '${InventoryFormat.number(r.notImported.length)} dòng không nhập',
          trailingTitle: TextButton(
            key: const ValueKey('kho-import-done-share'),
            onPressed: () => _shareNotImported([
              for (final n in r.notImported)
                (
                  line: n.line,
                  model: n.model,
                  serial: n.serial,
                  message: n.message ?? '',
                ),
            ]),
            child: const Text('Chia sẻ Excel'),
          ),
          dividerIndent: 16,
          children: [
            for (final n in r.notImported.take(_shownRows))
              OmniMoneyRow(
                title: n.model.isEmpty ? 'Dòng ${n.line}' : n.model,
                status: OmniStatusLabel(
                  label: n.status == 'error' ? 'Lỗi' : 'Bỏ qua',
                  tone: n.status == 'error'
                      ? OmniTone.danger
                      : OmniTone.neutral,
                ),
                subtitle: Text(
                  [
                    'Dòng ${n.line}',
                    if (n.serial.isNotEmpty) n.serial,
                    ?n.message,
                  ].join(' · '),
                  maxLines: 2,
                ),
                subtitleMaxLines: 2,
              ),
          ],
        ),
    ]);
  }
}
