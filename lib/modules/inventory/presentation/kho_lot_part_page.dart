part of 'kho_lot_page.dart';

/// Trang con của mục lục lô — cùng đọc `/kho/lots/{id}`.
class KhoLotPartPage extends ConsumerWidget {
  const KhoLotPartPage({super.key, required this.lotId, required this.part});

  final String lotId;
  final KhoLotPart part;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final res = ref.watch(khoLotProvider(lotId));
    final lot = res.valueOrNull;
    final perms = ref.watch(khoPermsProvider);
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final List<Widget> body = switch (res) {
      AsyncValue(:final error?) when lot == null => [
        OmniErrorView(
          error: error,
          onRetry: () => ref.invalidate(khoLotProvider(lotId)),
        ),
      ],
      _ when lot == null => [const InvSkeleton(count: 5, height: 56)],
      _ => switch (part) {
        KhoLotPart.info => _info(lot),
        KhoLotPart.units => _units(context, meta, lot, lot.items),
        KhoLotPart.news => _news(meta, lot),
        KhoLotPart.costs => _costs(lot, perms),
        KhoLotPart.presale => _units(context, meta, lot, lot.presaleItems),
      },
    };
    return Scaffold(
      appBar: OmniAppBar(
        title: part.title,
        subtitle: lot?.code,
        fallbackBack: () => GoRouter.maybeOf(
          context,
        )?.goNamed(InventoryRoutes.khoLot, pathParameters: {'lotId': lotId}),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(khoLotProvider(lotId).future),
        child: ListView(
          key: ValueKey('kho-lot-${part.wire}'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            8,
            16,
            ShellBarInset.coveredBottom(context) + 24,
          ),
          children: [
            for (var i = 0; i < body.length; i++) ...[
              if (i > 0) const SizedBox(height: OmniGroupSection.gap),
              body[i],
            ],
          ],
        ),
      ),
    );
  }

  static OmniGroupRow _kv(String title, String? value) => OmniGroupRow(
    title: title,
    value: value == null || value.isEmpty ? '—' : value,
    chevron: false,
  );

  static String? _days(List<String?> ds) {
    final v = [
      for (final d in ds)
        if (d != null) InventoryFormat.dmy(d),
    ];
    return v.isEmpty ? null : v.join(' · ');
  }

  List<Widget> _info(KhoLot l) => [
    OmniGroupSection(
      dividerIndent: 14,
      children: [
        _kv('Nhà cung cấp', l.supplierName),
        _kv('Invoice', l.invoice),
        _kv(
          'Ngày đặt',
          l.orderedAt == null ? null : InventoryFormat.dmy(l.orderedAt),
        ),
        _kv(
          'Điều kiện giao',
          [l.inco, l.incoPlace].whereType<String>().join(' '),
        ),
        _kv('ETD · ETA', _days([l.etd, l.eta])),
        _kv('ATA · Về kho', _days([l.ata, l.receivedAt])),
        _kv(
          'Container · Seal',
          [l.container, l.seal].whereType<String>().join(' · '),
        ),
        // Bản Chính đợt 5: VAT nhập khẩu luôn vào giá vốn; chỉ lô cũ đã ghim
        // "khấu trừ" mới nêu.
        if (l.vatIntoCost == false) _kv('VAT NK', 'Khấu trừ'),
        if (l.closeOverride case final r?) _kv('Chốt khi còn nợ', r),
      ],
    ),
  ];

  List<Widget> _units(
    BuildContext context,
    KhoMeta meta,
    KhoLot l,
    List<KhoLotItem> items,
  ) {
    if (items.isEmpty) {
      return [
        OmniEmptyState(
          compact: true,
          icon: LucideIcons.package,
          title: 'Không có ${Vocab.unit}',
        ),
      ];
    }
    final router = GoRouter.maybeOf(context);
    return [
      OmniGroupSection(
        dividerIndent: 16,
        children: [
          for (final i in items)
            OmniMoneyRow(
              key: ValueKey('kho-lot-item-${i.iid}'),
              title: i.name,
              amount: i.yen == null ? null : KhoUi.fx(i.yen, l.fxCurrency),
              subtitle: Text(
                [
                  if (i.serial.isEmpty) 'Chưa có serial' else i.serial,
                  if (meta.attrLine(
                        i.kindId,
                        KhoAttrOn.unit,
                        KhoAttrPlace.table,
                        i.attr,
                      )
                      case final s when s.isNotEmpty)
                    s,
                  if (i.hasPre) 'đặt trước',
                  if (i.extra) 'thừa',
                ].join(' · '),
              ),
              status: OmniStatusLabel(
                label: i.status.label,
                tone: switch (i.status) {
                  KhoLotItemStatus.received => OmniTone.success,
                  KhoLotItemStatus.missing => OmniTone.danger,
                  KhoLotItemStatus.pending => OmniTone.neutral,
                },
              ),
              // Cây đã vào kho: mở chi tiết cây (Thêm vào đơn ở đó).
              onTap: i.unitId == null || router == null
                  ? null
                  : () => router.pushNamed(
                      InventoryRoutes.khoUnit,
                      pathParameters: {'unitId': i.unitId!},
                    ),
            ),
        ],
      ),
    ];
  }

  List<Widget> _news(KhoMeta meta, KhoLot l) => [
    OmniGroupSection(
      dividerIndent: 16,
      children: [
        for (final n in l.news)
          OmniMoneyRow(
            key: ValueKey('kho-lot-news-${n.nid}'),
            title: n.name,
            amount: '${InventoryFormat.number(n.qty)} chiếc',
            subtitle: Text(
              [
                if (n.brand.isNotEmpty) n.brand,
                if (meta.attrLine(
                      n.kindId,
                      KhoAttrOn.item,
                      KhoAttrPlace.table,
                      n.attr,
                    )
                    case final s when s.isNotEmpty)
                  s,
                'đã nhận ${n.receivedQty}',
                if (n.yen != null) '${KhoUi.fx(n.yen, l.fxCurrency)}/chiếc',
              ].join(' · '),
            ),
          ),
      ],
    ),
  ];

  List<Widget> _costs(KhoLot l, KhoPerms perms) {
    final costs = l.costs;
    if (!perms.cost || costs == null) {
      return [
        const OmniEmptyState(
          compact: true,
          icon: LucideIcons.lock,
          title: 'Chưa có quyền xem chi phí',
        ),
      ];
    }
    if (costs.isEmpty) {
      return [
        const OmniEmptyState(
          compact: true,
          icon: LucideIcons.receipt,
          title: 'Chưa có khoản chi',
          message: 'Thêm khoản chi trên web.',
        ),
      ];
    }
    return [
      OmniGroupSection(
        dividerIndent: 16,
        children: [
          for (final c in costs)
            OmniMoneyRow(
              key: ValueKey('kho-lot-cost-${c.cid}'),
              title: c.refund ? '${c.name} (hoàn)' : c.name,
              amount: KhoUi.vnd(c.refund ? -c.vnd : c.vnd),
              subtitle: Text(
                [
                  if (c.jpy > 0) KhoUi.fx(c.jpy, l.fxCurrency),
                  if (c.status == KhoCostStatus.paid && c.date != null)
                    InventoryFormat.dmy(c.date)
                  else if (c.dueDate != null)
                    'hạn ${InventoryFormat.dmy(c.dueDate)}',
                  if (c.perUnit) 'chia đều theo ${Vocab.unit}',
                ].join(' · '),
              ),
              status: OmniStatusLabel(
                label: c.status.label,
                tone: c.open ? OmniTone.warning : OmniTone.neutral,
              ),
            ),
        ],
      ),
    ];
  }
}
