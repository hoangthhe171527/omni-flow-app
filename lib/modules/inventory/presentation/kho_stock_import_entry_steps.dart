part of 'kho_stock_import_page.dart';

/// Bước 1 của Nhập tồn: Nguồn (tệp mẫu, ngày phiếu, lịch sử) và Dòng.
mixin _KhoImportEntrySteps on _KhoImportFlow {
  // ---------------- bước 1 · nguồn

  Widget _sourceStep(KhoImportTemplate t, KhoMeta meta) {
    final history = ref.watch(khoImportHistoryProvider);
    final required = [
      for (final c in t.columns)
        if (c.required) c.label,
    ];
    final others = [
      for (final c in t.columns)
        if (!c.required) c.label,
    ];
    final locked = khoMonthLocked(_ymd, meta.lockedThrough)
        ? khoPeriodLockedText(meta.lockedThrough!)
        : null;
    final dock = OmniBottomDock(
      key: const ValueKey('kho-import-source-dock'),
      action: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              key: const ValueKey('kho-import-file'),
              onPressed: _reading ? null : _pickFile,
              child: Text(_reading ? 'Đang đọc…' : 'Chọn tệp', maxLines: 1),
            ),
          ),
          const SizedBox(width: OmniSpacing.sm),
          Expanded(
            child: FilledButton(
              key: const ValueKey('kho-import-paste'),
              onPressed: _reading ? null : _paste,
              child: const Text('Dán từ Excel', maxLines: 1),
            ),
          ),
        ],
      ),
    );
    return _list(key: const ValueKey('kho-import-source'), dock: dock, [
      if (_rows.isNotEmpty)
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('kho-import-resume'),
              icon: LucideIcons.fileSpreadsheet,
              title: _fileName ?? 'Dán từ Excel',
              value: '${InventoryFormat.number(_rows.length)} dòng',
              onTap: () => setState(() => _step = _Step.rows),
            ),
          ],
        ),
      OmniGroupSection(
        key: const ValueKey('kho-import-cols'),
        title: 'Cột như tệp mẫu',
        trailingTitle: TextButton(
          key: const ValueKey('kho-import-template'),
          onPressed: _saveTemplate,
          child: const Text('Tải tệp mẫu'),
        ),
        footer:
            'Dùng để đưa hàng đang có sẵn trong kho vào hệ thống một lần. ${Vocab.unitCap} '
            'không có serial thì để trống, vẫn nhập được. Serial đã có trong '
            'kho thì bỏ qua. Tối đa ${InventoryFormat.number(t.maxRows)} dòng '
            'mỗi lượt.',
        children: [
          OmniGroupRow(
            title: 'Bắt buộc',
            value: required.join(', '),
            chevron: false,
          ),
          OmniGroupRow(
            title: 'Cột khác · ${others.length}',
            subtitle: others.join(', '),
            chevron: false,
          ),
        ],
      ),
      OmniGroupSection(children: [_dateRow(locked)]),
      OmniGroupSection(
        key: const ValueKey('kho-import-history'),
        title: 'Lịch sử nhập',
        dividerIndent: 16,
        children: history.when(
          loading: () => const [
            OmniGroupRow(title: 'Đang tải…', chevron: false),
          ],
          error: (e, _) => [
            OmniGroupRow(
              key: const ValueKey('kho-import-history-error'),
              title: 'Không tải được lịch sử nhập',
              subtitle: InvUi.error(e),
              value: 'Thử lại',
              onTap: () => ref.invalidate(khoImportHistoryProvider),
            ),
          ],
          data: (list) => list.isEmpty
              ? const [
                  OmniGroupRow(
                    key: ValueKey('kho-import-history-empty'),
                    title: 'Chưa có lượt nhập nào.',
                    chevron: false,
                  ),
                ]
              : [
                  for (final imp in list)
                    _HistoryRow(
                      key: ValueKey('kho-import-run-${imp.id}'),
                      run: imp,
                      onTap: () => _openRun(imp),
                    ),
                ],
        ),
      ),
    ]);
  }

  Future<void> _openRun(KhoImport imp) async {
    final r = await showOmniSheet<String>(
      context: context,
      builder: (_) => _UndoSheet(run: imp),
    );
    if (!mounted) return;
    if (r == 'undone') InvUi.toast(context, 'Đã hoàn tác lượt nhập');
    if (r == 'download') {
      try {
        final res = await ref.read(khoInboundActionsProvider).importOf(imp.id);
        await _shareNotImported([
          for (final n in res.notImported)
            (
              line: n.line,
              model: n.model,
              serial: n.serial,
              message: n.message ?? '',
            ),
        ]);
      } on Object catch (e) {
        if (mounted) InvUi.toast(context, InvUi.error(e));
      }
    }
  }

  // ---------------- bước 1 · dòng

  Widget _rowsStep(KhoImportTemplate t) {
    final check = khoCheckGrid(_rows, t.columns, _verdicts);
    final nonBlank = _rows.where((r) => !khoBlankRow(r)).length;
    final tooMany = _rows.length > t.maxRows;
    final keys = khoImportFilledKeys(_rows);
    final skipped = khoImportSkippedRows(_rows, check);
    final valid = khoImportValidRows(_rows, check);
    final showSkipped = _filter != _RowsFilter.valid;
    final showValid = _filter != _RowsFilter.skipped;
    final ready = !tooMany && check.valid.isNotEmpty && !_reading;

    final dock = OmniBottomDock(
      key: const ValueKey('kho-import-rows-dock'),
      extra: [
        Row(
          children: [
            Expanded(
              child: TextButton.icon(
                key: const ValueKey('kho-import-paste-more'),
                onPressed: _paste,
                icon: const Icon(LucideIcons.clipboardPaste),
                label: const Text('Dán thêm', maxLines: 1),
              ),
            ),
            Expanded(
              child: TextButton.icon(
                key: const ValueKey('kho-import-add-row'),
                onPressed: _addRow,
                icon: const Icon(LucideIcons.plus),
                label: const Text('Thêm dòng', maxLines: 1),
              ),
            ),
          ],
        ),
      ],
      action: FilledButton(
        key: const ValueKey('kho-import-to-check'),
        onPressed: ready ? () => _toCheck(check.valid) : null,
        child: Text(
          'Kiểm tra ${InventoryFormat.number(check.valid.length)} dòng',
          maxLines: 1,
        ),
      ),
    );

    Widget row((int, KhoImportRow) x, KhoRowIssue? issue) {
      final (n, r) = x;
      final name = [
        r['brand'],
        r['model'],
      ].where((v) => v != null && '$v'.trim().isNotEmpty).join(' ');
      final cost = khoCellMoney(r['cost']);
      final rt = khoCellMoney(r['rt']);
      return OmniMoneyRow(
        key: ValueKey('kho-import-row-${r['line']}'),
        title: name.isEmpty ? '(Chưa có model)' : name,
        amount: issue == null && rt != null ? KhoUi.vnd(rt) : null,
        status: issue == null
            ? null
            : OmniStatusLabel(
                label: khoRowIssueText(issue, _indexOf),
                tone: issue is KhoRowMissing || issue is KhoRowServer
                    ? OmniTone.danger
                    : OmniTone.neutral,
              ),
        subtitle: Text(
          [
            'Dòng $n',
            if ((r['serial'] ?? '').toString().trim().isNotEmpty)
              '${r['serial']}',
            if (issue != null && r['kind'] != null) '${r['kind']}',
            if (issue == null && cost != null) 'vốn ${KhoUi.vnd(cost)}',
          ].join(' · '),
          maxLines: 2,
        ),
        subtitleMaxLines: 2,
        onTap: () => _editRow(r, issue, n),
      );
    }

    final shownSkipped = _moreSkipped ? skipped : skipped.take(_shownRows);
    final shownValid = _moreValid ? valid : valid.take(_shownRows);
    return _list(key: const ValueKey('kho-import-rows'), dock: dock, [
      OmniBanner(
        key: const ValueKey('kho-import-read'),
        icon: LucideIcons.check,
        message:
            '${_fileName ?? 'Dán từ Excel'} · '
            '${InventoryFormat.number(nonBlank)} dòng · '
            '${keys.length}/${t.columns.length} cột',
      ),
      if (_problem case final p?)
        OmniBanner(
          key: const ValueKey('kho-import-problem'),
          tone: OmniBannerTone.warning,
          icon: LucideIcons.triangleAlert,
          message: p,
        ),
      if (tooMany)
        OmniBanner(
          key: const ValueKey('kho-import-too-many'),
          tone: OmniBannerTone.danger,
          message:
              'Có ${InventoryFormat.number(_rows.length)} dòng — mỗi lượt '
              'tối đa ${InventoryFormat.number(t.maxRows)} dòng. Chia tệp ra '
              'rồi nhập từng phần.',
        ),
      if (_verifyError case final e?)
        OmniBanner(
          key: const ValueKey('kho-import-verify-error'),
          tone: OmniBannerTone.warning,
          message: 'Chưa kiểm được serial trong kho · $e',
          actionLabel: 'Thử lại',
          onAction: _verify,
        )
      else if (_verifying)
        const OmniBanner(
          key: ValueKey('kho-import-verifying'),
          message: 'Đang kiểm serial trong kho…',
        ),
      // Header sạch (duyệt 09/12/2026): ⋮ cuối hàng lọc dòng.
      OmniRowActions.trail(
        OmniSegmented(
          key: const ValueKey('kho-import-filter'),
          labels: const ['Tất cả', 'Bỏ qua', 'Hợp lệ'],
          counts: [nonBlank, skipped.length, valid.length],
          index: _filter.index,
          onChanged: (i) => setState(() => _filter = _RowsFilter.values[i]),
        ),
        [
          Builder(
            builder: (anchor) => IconButton(
              key: const ValueKey('kho-import-rows-more'),
              tooltip: 'Thêm',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              onPressed: () => _rowsMore(anchor),
              icon: OmniMoreIcon(
                vertical: true,
                size: OmniIconSize.md,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
      if (showSkipped && skipped.isNotEmpty)
        OmniGroupSection(
          key: const ValueKey('kho-import-skipped'),
          title: 'Bỏ qua · ${InventoryFormat.number(skipped.length)}',
          trailingTitle: Text(
            'chạm để sửa',
            style: OmniType.caption.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          dividerIndent: 16,
          children: [
            for (final (n, r, issue) in shownSkipped) row((n, r), issue),
            if (!_moreSkipped && skipped.length > _shownRows)
              OmniGroupRow.add(
                title: 'Hiện thêm ${skipped.length - _shownRows} dòng',
                icon: LucideIcons.chevronDown,
                onTap: () => setState(() => _moreSkipped = true),
              ),
          ],
        ),
      if (showValid && valid.isNotEmpty)
        OmniGroupSection(
          key: const ValueKey('kho-import-valid'),
          title: 'Hợp lệ · ${InventoryFormat.number(valid.length)}',
          dividerIndent: 16,
          children: [
            for (final x in shownValid) row(x, null),
            if (!_moreValid && valid.length > _shownRows)
              OmniGroupRow.add(
                title: 'Hiện thêm ${valid.length - _shownRows} dòng',
                icon: LucideIcons.chevronDown,
                onTap: () => setState(() => _moreValid = true),
              ),
          ],
        ),
      if (nonBlank == 0)
        const OmniEmptyState(
          compact: true,
          icon: LucideIcons.fileSpreadsheet,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có dòng nào',
          message: 'Dán từ Excel hoặc thêm dòng.',
        ),
    ]);
  }
}
