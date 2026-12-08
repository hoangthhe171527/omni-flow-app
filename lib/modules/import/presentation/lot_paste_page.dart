import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../domain/nk_format.dart';
import '../domain/nk_lot_grid.dart';

/// Mở màn xem trước; `true` = người dùng bấm "Thêm vào lô".
Future<bool> showNkPastePreview(
  BuildContext context, {
  required String source,
  required List<NkItemRow> before,
  required NkMerge merge,
  int noSerial = 0,
  Set<String> taken = const {},
  String currency = 'JPY',
}) async =>
    await Navigator.of(context).push<bool>(
      omniPageRoute(
        context: context,
        fullscreenDialog: true,
        builder: (_) => NkLotPastePage(
          source: source,
          before: before,
          merge: merge,
          noSerial: noSerial,
          taken: taken,
          currency: currency,
        ),
      ),
    ) ??
    false;

/// Đọc từ Excel — xem trước rồi mới gộp vào lưới (artifact nk-lot-paste;
/// web `rowsFromSheet` + `mergeImported`): số dòng đọc được, Cây mới · Cập
/// nhật · Hàng mới; cây chưa có serial; "Cần xem" = serial trùng + cây cập
/// nhật (giá ¥ cũ → mới); danh sách cây mới. Gộp xong vẫn phải "Lưu lô hàng".
class NkLotPastePage extends StatefulWidget {
  const NkLotPastePage({
    super.key,
    required this.source,
    required this.before,
    required this.merge,
    this.noSerial = 0,
    this.taken = const {},
    this.currency = 'JPY',
  });

  /// Tên tệp, hoặc "Dán từ bảng tính".
  final String source;
  final List<NkItemRow> before;
  final NkMerge merge;
  final int noSerial;
  final Set<String> taken;

  /// Ngoại tệ của lô (đa ngành Đợt 4; JPY như cũ).
  final String currency;

  @override
  State<NkLotPastePage> createState() => _NkLotPastePageState();
}

class _NkLotPastePageState extends State<NkLotPastePage> {
  static const _firstShown = 20;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final m = widget.merge;
    final items = m.items;
    final before = {
      for (final i in widget.before)
        if (nkSerialKey(i.serial).isNotEmpty) nkSerialKey(i.serial): i,
    };
    final dups = nkDuplicateSerialRows(items, widget.taken);
    // Dòng mới thêm nằm cuối lưới đã gộp.
    final firstNew = items.length - m.added;
    final added = [for (var n = firstNew; n < items.length; n++) n];
    final updated = [
      for (var n = 0; n < firstNew; n++)
        if (before.containsKey(nkSerialKey(items[n].serial)) &&
            before[nkSerialKey(items[n].serial)] != items[n])
          n,
    ];
    final review = <int>{
      for (final n in dups)
        if (n >= firstNew) n,
      ...updated,
    }.toList()..sort();
    final newsTouched = m.newsAdded + m.newsUpdated;
    final total = m.added + m.updated + newsTouched;
    final shown = _all ? added : added.take(_firstShown).toList();
    final scheme = Theme.of(context).colorScheme;

    Widget itemRow(int n, {bool showUpdate = false}) {
      final it = items[n];
      final dupOf = nkDuplicateOf(items, n);
      final isDup = dups.contains(n);
      final old = before[nkSerialKey(it.serial)];
      final sub = isDup
          ? [
              it.serial ?? '',
              dupOf == null ? 'đã có trong tồn kho' : 'trùng dòng ${dupOf + 1}',
            ].join(' · ')
          : showUpdate && old != null && old.yen != it.yen
          ? '${it.serial} · ${old.yen == null ? '—' : NkFormat.fx(old.yen!, widget.currency)} thành '
                '${it.yen == null ? '—' : NkFormat.fx(it.yen!, widget.currency)}'
          : [it.serial ?? 'Chưa có serial', ?it.color].join(' · ');
      return OmniMoneyRow(
        key: ValueKey('nk-paste-row-$n'),
        title: it.name.isEmpty ? '(Chưa có model)' : it.name,
        amount: showUpdate || it.yen == null
            ? null
            : NkFormat.fx(it.yen!, widget.currency),
        subtitle: Text(
          sub,
          maxLines: 2,
          style: isDup
              ? TextStyle(color: OmniColors.dangerTextOf(context))
              : null,
        ),
        subtitleMaxLines: 2,
        status: isDup
            ? const OmniStatusLabel(
                label: 'Trùng serial',
                tone: OmniTone.danger,
              )
            : showUpdate
            ? const OmniStatusLabel(label: 'Cập nhật', tone: OmniTone.info)
            : null,
      );
    }

    return Scaffold(
      appBar: OmniAppBar(
        title: 'Đọc từ Excel',
        subtitle: widget.source,
        close: true,
      ),
      body: OmniDockLayer(
        dock: OmniBottomDock(
          action: FilledButton(
            key: const ValueKey('nk-paste-apply'),
            onPressed: total == 0
                ? null
                : () => Navigator.of(context).pop(true),
            child: Text('Thêm vào lô · $total dòng'),
          ),
        ),
        body: ListView(
          key: const ValueKey('nk-paste-list'),
          padding: EdgeInsets.fromLTRB(
            16,
            4,
            16,
            OmniDockLayer.listBottom(context),
          ),
          children: [
            OmniTotalCard(
              key: const ValueKey('nk-paste-total'),
              label: 'Sẽ thêm vào lô',
              trailingLabel: '$total dòng đọc được',
              amount: '$total dòng',
              stats: [
                OmniTotalStat(
                  key: const ValueKey('nk-paste-added'),
                  value: '${m.added} ${Vocab.unit}',
                  label: '${Vocab.unitCap} mới',
                ),
                OmniTotalStat(
                  key: const ValueKey('nk-paste-updated'),
                  value: '${m.updated} ${Vocab.unit}',
                  label: 'Cập nhật',
                ),
                OmniTotalStat(
                  key: const ValueKey('nk-paste-news'),
                  value: '$newsTouched model',
                  label: 'Hàng mới',
                ),
              ],
            ),
            if (widget.noSerial > 0) ...[
              const SizedBox(height: OmniSpacing.md),
              OmniBanner(
                key: const ValueKey('nk-paste-noserial'),
                tone: OmniBannerTone.warning,
                icon: LucideIcons.triangleAlert,
                message: '${widget.noSerial} ${Vocab.unit} chưa có serial',
              ),
            ],
            if (review.isNotEmpty) ...[
              const SizedBox(height: OmniGroupSection.gap),
              OmniGroupSection(
                key: const ValueKey('nk-paste-review'),
                title: 'Cần xem',
                dividerIndent: 16,
                children: [
                  for (final n in review)
                    itemRow(n, showUpdate: updated.contains(n)),
                ],
              ),
            ],
            if (added.isNotEmpty) ...[
              const SizedBox(height: OmniGroupSection.gap),
              OmniGroupSection(
                key: const ValueKey('nk-paste-new'),
                title: '${Vocab.unitCap} mới · ${added.length}',
                dividerIndent: 16,
                trailingTitle: added.length > shown.length
                    ? TextButton(
                        key: const ValueKey('nk-paste-more'),
                        onPressed: () => setState(() => _all = true),
                        child: Text('Hiện thêm ${added.length - shown.length}'),
                      )
                    : null,
                children: [for (final n in shown) itemRow(n)],
              ),
            ],
            if (newsTouched > 0) ...[
              const SizedBox(height: OmniGroupSection.gap),
              OmniGroupSection(
                title: 'Hàng mới · $newsTouched',
                dividerIndent: 16,
                children: [
                  for (final n in m.news.skip(
                    m.news.length - m.newsAdded < 0
                        ? 0
                        : m.news.length - m.newsAdded,
                  ))
                    OmniMoneyRow(
                      title: n.name,
                      amount: '× ${NkFormat.number(n.qty)}',
                      subtitle: n.yen == null
                          ? null
                          : Text(
                              '${NkFormat.fx(n.yen!, widget.currency)} / chiếc',
                            ),
                    ),
                  if (m.newsUpdated > 0)
                    OmniGroupRow(
                      title: '${m.newsUpdated} model cập nhật số lượng, giá',
                      chevron: false,
                    ),
                ],
              ),
            ],
            if (total == 0) ...[
              const SizedBox(height: OmniGroupSection.gap),
              Text(
                'Không có dòng nào có Model.',
                style: OmniType.body.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
