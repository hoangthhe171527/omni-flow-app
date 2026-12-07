import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/nk_providers.dart';
import '../domain/nk_format.dart';
import '../domain/nk_history.dart';

/// Lịch sử lô (artifact nk-history, duyệt 07/12/2026): mới nhất trước, tối đa
/// 12 thao tác. Mốc của lô (đặt hàng, đổi chặng, nhập kho) ai cũng thấy; thao
/// tác sửa lô từ `/audit/logs?target_type=kho_lot` chỉ khi có quyền xem nhật
/// ký — như web `LotHistoryCard` (`lot-nk-panels.tsx`). API nhật ký không gửi
/// tên người làm, nên dòng không ghi người (web cũng vậy).
class NkHistoryPage extends ConsumerWidget {
  const NkHistoryPage({super.key, required this.lotId});

  final String lotId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lot = ref.watch(nkLotProvider(lotId)).valueOrNull;
    final rows = ref.watch(nkLotHistoryProvider(lotId));
    final n = rows.valueOrNull?.length;
    return Scaffold(
      appBar: OmniAppBar(
        title: 'Lịch sử',
        subtitle: lot == null
            ? null
            : [
                'Lô ${lot.code}',
                if (n != null && n > 0) '$n thao tác gần nhất',
              ].join(' · '),
      ),
      body: OmniAsyncView<List<NkHistoryRow>>(
        value: rows,
        onRetry: () => ref.invalidate(nkLotHistoryProvider(lotId)),
        loading: const OmniSkeletonList(count: 6, height: 56),
        data: (list) => list.isEmpty
            ? const OmniEmptyState(
                icon: LucideIcons.history,
                title: 'Chưa có thao tác nào.',
              )
            : ListView(
                padding: EdgeInsets.fromLTRB(
                  16,
                  4,
                  16,
                  OmniFabLayer.listBottom(context, hasFab: false),
                ),
                children: [
                  OmniGroupSection(
                    key: const ValueKey('nk-history'),
                    dividerIndent: 14,
                    children: [
                      for (final r in list)
                        OmniGroupRow(
                          key: ValueKey('nk-history-${r.key}'),
                          title: r.text,
                          chevron: false,
                          trailing: Text(
                            _when(r),
                            style: OmniType.caption.copyWith(
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                              fontFeatures: OmniType.tabular,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }

  /// Nhật ký: `06/12 14:20` giờ VN; mốc của lô: `06/12/2026`.
  static String _when(NkHistoryRow r) {
    if (!r.hasTime) return NkFormat.date(r.at);
    final d = DateTime.tryParse(r.at);
    if (d == null) return r.at;
    final v = VnTime.of(d);
    String two(int x) => x.toString().padLeft(2, '0');
    return '${two(v.day)}/${two(v.month)} ${two(v.hour)}:${two(v.minute)}';
  }
}
