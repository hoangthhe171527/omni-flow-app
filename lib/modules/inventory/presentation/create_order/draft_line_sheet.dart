import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/domain/industry_vocabulary.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../application/kho_providers.dart';
import '../../application/order_draft_sync.dart';
import '../widgets/inventory_ui.dart';
import '../widgets/kho_ui.dart';
import '../widgets/money_keypad_sheet.dart';
import 'draft_ui.dart';

/// Sheet một món của đơn đang soạn (artifact app `a1-mon`): sửa xong ghi ngay
/// vào giỏ. Trả true khi người bán chọn đổi sang cây khác.
Future<bool> showDraftLineSheet(BuildContext context, String key) async =>
    await showOmniSheet<bool>(
      context: context,
      builder: (_) => _DraftLineSheet(key),
    ) ??
    false;

class _DraftLineSheet extends ConsumerWidget {
  const _DraftLineSheet(this.lineKey);

  final String lineKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final row = ref.watch(
      orderDraftProvider.select(
        (s) => s.rows.where((r) => r.key == lineKey).firstOrNull,
      ),
    );
    // Máy khác vừa bỏ món này.
    if (row == null) {
      return OmniSheetBody(
        header: const OmniSheetHeader(title: 'Món'),
        children: [Text('Món này đã được bỏ.', style: invMuted(context))],
      );
    }
    final draft = ref.read(orderDraftProvider.notifier);
    void patch(DraftLine Function(DraftLine l) change) =>
        draft.apply(DraftOps.patch(lineKey, change));
    final l = row.line;
    final i = row.info;
    final bad = DraftUi.state(i);
    final suggested = row.suggested;
    final canIntact =
        row.ok &&
        i.kind == DraftKind.unit &&
        i.refurbTpl != 'none' &&
        ref.watch(khoPermsProvider).write;
    final requests = asksWorkRequest(l, i)
        ? Vocab.catalogs.checklistRequests
        : const <String>[];

    Future<void> price() async {
      final v = await showMoneyKeypad(
        context: context,
        title: 'Đơn giá',
        subtitle: row.label,
        initial: row.price > 0 ? row.price : null,
        requirePositive: true,
      );
      if (v != null) patch((l) => l.copyWith(unitPrice: () => v));
    }

    return OmniSheetBody(
      header: OmniSheetHeader(title: row.label, subtitle: i.serial),
      footer: FilledButton(
        key: const ValueKey('draft-line-done'),
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Xong'),
      ),
      children: [
        if (bad != null)
          OmniBanner(
            tone: OmniBannerTone.danger,
            message: '$bad.',
            actionLabel: l.unitId == null ? null : 'Chọn cây khác',
            onAction: l.unitId == null
                ? null
                : () => Navigator.of(context).pop(true),
          ),
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupRow(
              key: const ValueKey('draft-line-price'),
              title: 'Đơn giá',
              error: row.ok && i.belowFloor
                  ? [
                      'Dưới giá sàn',
                      if (i.floorPrice != null) KhoUi.vnd(i.floorPrice),
                    ].join(' ')
                  : null,
              value: row.price > 0 ? KhoUi.vnd(row.price) : 'Nhập',
              onTap: price,
            ),
            if (l.unitPrice != null &&
                suggested != null &&
                suggested != l.unitPrice)
              OmniGroupRow(
                key: const ValueKey('draft-line-suggested'),
                title: 'Dùng giá gợi ý ${KhoUi.vnd(suggested)}',
                accent: true,
                chevron: false,
                onTap: () => patch((l) => l.copyWith(unitPrice: () => null)),
              ),
            if (l.hasQty)
              OmniGroupRow(
                key: const ValueKey('draft-line-qty'),
                title: 'Số lượng',
                chevron: false,
                trailing: InvStepper(
                  value: l.count,
                  min: 1,
                  max: switch (i.available) {
                    null => 100000,
                    final n => n < 1 ? 1 : n,
                  },
                  onChanged: (n) => patch((l) => l.copyWith(qty: n)),
                ),
              ),
            if (i.wholesale != null)
              OmniGroupRow(title: 'Giá sỉ', value: KhoUi.vnd(i.wholesale)),
            if (i.retail != null)
              OmniGroupRow(title: 'Giá lẻ', value: KhoUi.vnd(i.retail)),
            if (i.cost != null)
              OmniGroupRow(title: 'Giá vốn', value: KhoUi.vnd(i.cost)),
          ],
        ),
        if (requests.isNotEmpty)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Yêu cầu xưởng', style: invMuted(context)),
              const SizedBox(height: OmniSpacing.sm),
              Wrap(
                spacing: OmniSpacing.sm,
                runSpacing: OmniSpacing.sm,
                children: [
                  OmniChoicePill(
                    label: 'Chưa có',
                    selected: l.request == null,
                    onTap: () => patch((l) => l.copyWith(request: () => null)),
                  ),
                  for (final r in requests)
                    OmniChoicePill(
                      label: DraftUi.request(r),
                      selected: l.request == r,
                      onTap: () => patch((l) => l.copyWith(request: () => r)),
                    ),
                ],
              ),
            ],
          ),
        if (canIntact)
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('draft-line-intact'),
                title: 'Bán nguyên kiện',
                subtitle: 'Không qua xưởng tân trang',
                chevron: false,
                trailing: Switch.adaptive(
                  value: l.intact,
                  onChanged: (v) => patch((l) => l.copyWith(intact: v)),
                ),
                onTap: () => patch((l) => l.copyWith(intact: !l.intact)),
              ),
            ],
          ),
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('draft-line-remove'),
              title: 'Bỏ khỏi đơn',
              destructive: true,
              chevron: false,
              onTap: () {
                draft.apply(DraftOps.remove({lineKey}));
                Navigator.of(context).pop();
              },
            ),
          ],
        ),
      ],
    );
  }
}
