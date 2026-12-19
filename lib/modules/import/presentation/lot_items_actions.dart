part of 'lot_items_page.dart';

extension _LotItemsActions on _NkLotItemsPageState {
  // ---------------- sửa một dòng ----------------

  Future<void> _editItem(int n, NkKinds kinds, bool cost) async {
    // Cây khách đã đặt trước (lô đã lưu): thẻ có dòng "Đặt trước" mở hộp Sửa
    // đặt trước (artifact nk-pre-edit) — giá bán, ghi chú, bỏ đặt trước.
    final row = _d.items[n];
    final perms = ref.read(nkPermsProvider);
    final pre = !_isDraft && row.hasPre && row.iid != null
        ? _lot?.items.where((i) => i.iid == row.iid && i.hasPre).firstOrNull
        : null;
    var wantPre = false;
    final res = await showOmniSheet<_RowEdit<NkItemRow>>(
      context: context,
      expand: true,
      builder: (_) => _ItemSheet(
        row: row,
        index: n,
        count: _d.items.length,
        currency: _d.fxCurrency,
        dupOf: nkDuplicateOf(_d.items, n),
        taken: _taken.contains(nkSerialKey(row.serial)),
        kinds: kinds,
        cost: cost,
        onPre: pre != null && (perms.preEdit || perms.lotWrite)
            ? () => wantPre = true
            : null,
      ),
    );
    if (wantPre && pre != null && mounted) {
      await _editPre(pre);
      return;
    }
    if (res == null || !mounted) return;
    final items = [..._d.items];
    if (res.delete) {
      if (items[n].hasPre) {
        showOmniToast(
          context,
          '${Vocab.unitCap} này khách đã đặt trước: bỏ đặt trước ở trang lô rồi mới xoá.',
        );
        return;
      }
      items.removeAt(n);
      _setItems(items);
      return;
    }
    items[n] = res.row;
    final to = res.moveTo;
    _setItems(to == null ? items : nkMoveRowTo(items, n, to));
  }

  /// Hộp Sửa đặt trước; bỏ đặt trước xong thì dòng hết nhãn "Đặt trước" (cả
  /// bản gốc — không tính là sửa chưa lưu).
  Future<void> _editPre(KhoLotItem item) async {
    final lot = _lot;
    if (lot == null) return;
    final released = await showNkPreEditSheet(context, lot: lot, item: item);
    if (released != true || !mounted) return;
    NkItemRow clear(NkItemRow r) =>
        r.iid == item.iid ? r.copyWith(hasPre: false) : r;
    _setState(() {
      _d = _d.copyWith(items: [for (final r in _d.items) clear(r)]);
      _origItems = [for (final r in _origItems) clear(r)];
    });
  }

  Future<void> _editNews(int n, NkKinds kinds, bool cost) async {
    final res = await showOmniSheet<_RowEdit<NkNewsRow>>(
      context: context,
      expand: true,
      builder: (_) => _NewsSheet(
        row: _d.news[n],
        isNew: false,
        kinds: kinds,
        cost: cost,
        currency: _d.fxCurrency,
      ),
    );
    if (res == null || !mounted) return;
    final news = [..._d.news];
    if (res.delete) {
      news.removeAt(n);
    } else {
      news[n] = res.row;
    }
    _setNews(news);
  }

  Future<void> _addRow(NkKinds kinds, bool cost) async {
    final kind = await showInvOptions<String>(
      context: context,
      title: 'Thêm dòng',
      options: [
        ('unit', 'Hàng cũ · theo từng ${Vocab.unit}'),
        ('qty', 'Hàng mới · theo số lượng'),
      ],
    );
    if (kind == null || !mounted) return;
    if (kind.value == 'unit') {
      final res = await showOmniSheet<_RowEdit<NkItemRow>>(
        context: context,
        expand: true,
        builder: (_) => _ItemSheet(
          row: nkBlankItem(kinds.unitDefault),
          index: _d.items.length,
          count: _d.items.length + 1,
          currency: _d.fxCurrency,
          kinds: kinds,
          cost: cost,
          isNew: true,
        ),
      );
      if (res == null || res.delete || !mounted) return;
      if (res.row.model.trim().isEmpty && !res.row.filled) return;
      _setItems([..._d.items, res.row]);
    } else {
      final res = await showOmniSheet<_RowEdit<NkNewsRow>>(
        context: context,
        expand: true,
        builder: (_) => _NewsSheet(
          row: NkNewsRow(kindId: kinds.qtyDefault),
          isNew: true,
          kinds: kinds,
          cost: cost,
          currency: _d.fxCurrency,
        ),
      );
      if (res == null || res.delete || !mounted) return;
      if (res.row.model.trim().isEmpty) return;
      _setNews([..._d.news, res.row]);
    }
  }

  // ---------------- Excel ----------------

  Future<void> _source(NkKinds kinds) async {
    final pick = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: OmniSheetHeader(
          title: 'Thêm từ Excel',
          subtitle: 'Hàng của lô ${widget.code ?? _lot?.code ?? ''}',
        ),
        children: [
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('nk-src-paste'),
                icon: LucideIcons.clipboardPaste,
                title: 'Dán từ Excel',
                subtitle: 'Từ bảng tính',
                onTap: () => Navigator.of(sheet).pop('paste'),
              ),
              OmniGroupRow(
                key: const ValueKey('nk-src-file'),
                icon: LucideIcons.fileSpreadsheet,
                title: 'Chọn tệp',
                subtitle: '.xlsx · .xls · .csv',
                onTap: () => Navigator.of(sheet).pop('file'),
              ),
            ],
          ),
          const SizedBox(height: OmniGroupSection.sheetGap),
          OmniGroupSection(
            footer:
                'Cột Model bắt buộc. Có dòng tiêu đề thì đọc theo cột; dán '
                'không tiêu đề thì chọn cột đầu.',
            children: [
              OmniGroupRow(
                title: 'Cột đọc được',
                subtitle: [
                  for (final c in nkLotImportColumns)
                    c.required
                        ? '${c.label} *'
                        : nkFxColLabel(c.key, c.label, _d.fxCurrency),
                ].join(' · '),
                chevron: false,
              ),
              OmniGroupRow(
                key: const ValueKey('nk-src-template'),
                title: 'Tệp mẫu',
                trailing: Text(
                  'Tải về',
                  style: OmniType.body.copyWith(
                    color: Theme.of(sheet).colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                chevron: false,
                onTap: () => Navigator.of(sheet).pop('template'),
              ),
            ],
          ),
        ],
      ),
    );
    if (!mounted) return;
    switch (pick) {
      case 'paste':
        await _paste(kinds);
      case 'file':
        await _pickFile(kinds);
      case 'template':
        await _template(kinds);
    }
  }

  Future<void> _paste(NkKinds kinds) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = data?.text ?? '';
    if (!mounted) return;
    if (raw.trim().isEmpty || !nkLooksTabular(raw)) {
      showOmniToast(
        context,
        'Chưa có bảng trong bộ nhớ tạm. Chép các ô trong Excel rồi bấm Dán.',
      );
      return;
    }
    final table = nkParseClipboard(raw);
    if (nkTableHasHeader(table)) {
      final imp = nkRowsFromSheet(
        table,
        kinds.unit,
        kinds.qty,
        kinds.unitDefault,
        fxExponent: _d.fxExponent,
      );
      if (imp == null) {
        showOmniToast(
          context,
          'Dữ liệu dán cần có dòng tiêu đề với cột Model (và Serial hoặc '
          'Số lượng).',
        );
        return;
      }
      await _preview('Dán từ bảng tính', imp);
      return;
    }
    // Không tiêu đề: dán theo ô từ cột người dùng chọn, thêm cuối lưới.
    final col = await showInvOptions<NkGridCol>(
      context: context,
      title: 'Cột đầu tiên của vùng dán',
      options: [
        for (final c in NkGridCol.values) (c, c.labelFor(_d.fxCurrency)),
      ],
      selected: NkGridCol.kind,
    );
    if (col?.value == null || !mounted) return;
    final base = [
      for (final i in _d.items)
        if (i.model.trim().isNotEmpty || i.iid != null) i,
    ];
    final r = nkPasteCells(
      base,
      table,
      base.length,
      col!.value!.index,
      kinds.unit,
      kinds.unitDefault,
      fxExponent: _d.fxExponent,
    );
    final merge = (
      items: r.items,
      news: _d.news,
      added: r.added,
      updated: 0,
      newsAdded: 0,
      newsUpdated: 0,
    );
    final ok = await showNkPastePreview(
      context,
      source: 'Dán từ bảng tính',
      before: _d.items,
      merge: merge,
      currency: _d.fxCurrency,
      noSerial: r.items
          .skip(base.length)
          .where((i) => (i.serial ?? '').isEmpty)
          .length,
      taken: _taken,
    );
    if (ok && mounted) {
      _setItems(r.items);
      showOmniToast(
        context,
        'Đã dán ${r.pasted} dòng, thêm ${r.added} dòng mới.',
      );
    }
  }

  Future<void> _preview(String source, NkImported imp) async {
    final m = nkMergeImported(_d.items, _d.news, imp);
    final ok = await showNkPastePreview(
      context,
      source: source,
      before: _d.items,
      merge: m,
      noSerial: imp.noSerial,
      taken: _taken,
      currency: _d.fxCurrency,
    );
    if (!ok || !mounted) return;
    _setState(() => _d = _d.copyWith(items: m.items, news: m.news));
    final news = m.newsAdded + m.newsUpdated > 0
        ? ' · hàng mới ${m.newsAdded} model thêm, ${m.newsUpdated} cập nhật'
        : '';
    final noSerial = imp.noSerial > 0
        ? ' · trong đó ${imp.noSerial} ${Vocab.unit} không có serial, ô serial để trống'
        : '';
    showOmniToast(
      context,
      'Đã đọc: ${m.added} ${Vocab.unit} mới, ${m.updated} ${Vocab.unit} cập nhật$news$noSerial. '
      'Bấm “Lưu lô hàng” để ghi nhận.',
    );
  }

  Future<void> _pickFile(NkKinds kinds) async {
    try {
      final f = await ref.read(bytesFilePickerProvider)(
        extensions: sheetFileExtensions,
      );
      if (f == null || !mounted) return;
      final imp = nkRowsFromFile(
        f.name,
        f.bytes,
        kinds.unit,
        kinds.qty,
        kinds.unitDefault,
        fxExponent: _d.fxExponent,
      );
      if (imp == null) {
        showOmniToast(
          context,
          'Không tìm thấy dòng tiêu đề có cột Model trong file.',
        );
        return;
      }
      await _preview(f.name, imp);
    } on SheetLegacyXlsException {
      if (!mounted) return;
      await showNkNotice(
        context,
        title: 'Lưu lại dạng .xlsx',
        message:
            'Tệp .xls đời cũ chưa đọc được trên điện thoại. Mở tệp bằng Excel, '
            'lưu lại dạng .xlsx (Excel Workbook) rồi chọn lại.',
      );
    } on FileAccessError catch (e) {
      if (mounted) showOmniToast(context, e.message);
    } on Object {
      if (mounted) {
        showOmniToast(
          context,
          'Không đọc được tệp này. Dùng .xlsx, .xls, .csv hoặc .txt.',
        );
      }
    }
  }

  Future<void> _template([NkKinds? kinds]) async {
    try {
      final ok = await ref.read(bytesFileSaverProvider)(
        fileName: nkLotTemplateFile,
        bytes: buildXlsxTable(
          nkLotTemplateSheet,
          nkTemplateTable(
            currency: _d.fxCurrency,
            unitKindName: kinds?.unit.firstOrNull?.label,
            qtyKindName: kinds?.qty.firstOrNull?.label,
          ),
        ),
      );
      if (ok && mounted) showOmniToast(context, 'Đã lưu $nkLotTemplateFile');
    } on FileAccessError catch (e) {
      if (mounted) showOmniToast(context, e.message);
    }
  }

  // ---------------- ⋯ ----------------

  Future<void> _more(NkKinds kinds) async {
    final dups = nkDuplicateSerialRows(_d.items, _taken).length;
    final pick = await showInvOptions<String>(
      context: context,
      title: 'Hàng của lô',
      options: [
        ('catalog', 'Điền theo danh mục'),
        ('dups', dups > 0 ? 'Tìm serial trùng ($dups)' : 'Tìm serial trùng'),
        ('sort', 'Sắp xếp'),
        ('excel', 'Thêm từ Excel'),
        ('template', 'Tải tệp mẫu'),
      ],
    );
    if (!mounted) return;
    switch (pick?.value) {
      case 'catalog':
        await _fillCatalog(kinds);
      case 'dups':
        _setState(() => _dupOnly = dups > 0 && !_dupOnly);
        if (dups == 0) showOmniToast(context, 'Không có serial trùng.');
      case 'sort':
        await _sort(kinds);
      case 'excel':
        await _source(kinds);
      case 'template':
        await _template(kinds);
    }
  }

  Future<void> _fillCatalog(NkKinds kinds) async {
    try {
      final catalog = await ref.read(nkActionsProvider).catalog();
      if (!mounted) return;
      final r = nkFillFromCatalog(_d.items, catalog, kinds.unit);
      if (r.filled > 0) {
        _setItems(r.items);
        showOmniToast(context, 'Đã điền ${r.filled} dòng theo danh mục.');
      } else {
        showOmniToast(
          context,
          r.matched > 0
              ? 'Các dòng khớp danh mục đã đủ thông tin.'
              : 'Không dòng nào khớp danh mục (hãng + model).',
        );
      }
    } on Object {
      if (mounted) showOmniToast(context, 'Không đọc được danh mục hàng.');
    }
  }

  Future<void> _sort(NkKinds kinds) async {
    final col = await showInvOptions<NkGridCol>(
      context: context,
      title: 'Sắp xếp theo cột',
      options: [
        for (final c in NkGridCol.values) (c, c.labelFor(_d.fxCurrency)),
      ],
    );
    if (col?.value == null || !mounted) return;
    final c = col!.value!;
    final dir = await showInvOptions<int>(
      context: context,
      title: c.labelFor(_d.fxCurrency),
      options: c.numeric
          ? const [
              (1, 'Sắp xếp A–Z (nhỏ đến lớn)'),
              (-1, 'Sắp xếp Z–A (lớn đến nhỏ)'),
            ]
          : const [(1, 'Sắp xếp A–Z'), (-1, 'Sắp xếp Z–A')],
    );
    if (dir?.value == null || !mounted) return;
    final label = {
      for (final k in [...kinds.unit]) k.id: k.label,
    };
    _setItems(nkSortItemsBy(_d.items, c, dir!.value!, (id) => label[id] ?? ''));
    showOmniToast(context, 'Đã sắp xếp. Thứ tự này được giữ khi lưu lô.');
  }
}
