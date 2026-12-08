import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../team/application/team_providers.dart';
import '../application/work_documents_providers.dart';
import '../domain/work_documents.dart';

/// "Lịch sử tài liệu" (artifact viec-tl-lich-su; web `documents-page.tsx`
/// `EntityHistoryPanel target_type=business_document`) — mọi tài liệu, hoặc
/// "Lịch sử file" của một tệp ([docId]). Nhóm theo ngày, mới nhất trước:
/// người làm · việc ("Tải lên …", "Thay file …", "Xoá …") · giờ · tab / nhóm.
/// Cần quyền xem nhật ký (`authorization.permissions.read` hoặc
/// `analytics.executive.read`).
class DocumentHistoryPage extends ConsumerWidget {
  const DocumentHistoryPage({super.key, this.docId, this.docName});

  final String? docId;
  final String? docName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(docPermsProvider);
    final title = docId == null ? 'Lịch sử tài liệu' : 'Lịch sử file';
    if (!perms.history) {
      return Scaffold(
        appBar: OmniAppBar(title: title),
        body: const OmniEmptyState(
          key: ValueKey('doc-history-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Bạn không có quyền xem lịch sử.',
        ),
      );
    }
    final async = ref.watch(docHistoryProvider(docId));
    final rows = async.valueOrNull;
    final tabs = ref.watch(docTabsProvider).valueOrNull ?? const [];
    String? tabLabel(String code) =>
        tabs.where((t) => t.code == code).firstOrNull?.label;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: OmniAppBar(title: title, subtitle: docName),
      body: RefreshIndicator.adaptive(
        onRefresh: () => ref.refresh(docHistoryProvider(docId).future),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            ...switch (async) {
              AsyncError(:final error) when rows == null => [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: OmniErrorView(
                    error: error,
                    onRetry: () => ref.invalidate(docHistoryProvider(docId)),
                  ),
                ),
              ],
              _ when rows == null => [
                const SliverPadding(
                  padding: EdgeInsets.all(OmniSpacing.lg),
                  sliver: SliverToBoxAdapter(
                    child: OmniSkeletonList(inline: true, height: 56),
                  ),
                ),
              ],
              _ when rows.isEmpty => [
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: OmniEmptyState(
                    key: ValueKey('doc-history-empty'),
                    icon: LucideIcons.history,
                    tone: OmniEmptyTone.neutral,
                    title: 'Chưa có thay đổi nào.',
                  ),
                ),
              ],
              _ => [
                for (final g in groupDocAudit(rows)) ...[
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      OmniSpacing.lg,
                      OmniSpacing.lg,
                      OmniSpacing.lg,
                      0,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: OmniGroupHeader(title: g.title),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: OmniSpacing.lg,
                    ),
                    sliver: OmniSliverGroup(
                      dividerIndent: 62,
                      itemCount: g.rows.length,
                      itemBuilder: (context, i) {
                        final e = g.rows[i];
                        return _Row(
                          entry: e,
                          detail: docAuditDetail(e, tabLabel),
                          timeStyle: OmniType.caption.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
            },
            SliverPadding(
              padding: EdgeInsets.only(
                bottom: OmniFabLayer.listBottom(context, hasFab: false),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Row extends ConsumerWidget {
  const _Row({
    required this.entry,
    required this.detail,
    required this.timeStyle,
  });

  final DocAuditEntry entry;
  final String detail;
  final TextStyle timeStyle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = entry.actorId;
    final name = id == null
        ? 'Hệ thống'
        : (ref.watch(teamUserNameProvider(id)).valueOrNull ??
              'Người dùng khác');
    final time = entry.at == null ? '' : Formatters.time(entry.at);
    return OmniGroupRow(
      key: ValueKey('doc-history-${entry.id}'),
      leading: OmniAvatar(name: name, size: 36),
      title: entry.text,
      subtitle: [name, if (detail.isNotEmpty) detail].join(' · '),
      chevron: false,
      semanticsLabel: [name, entry.text, time, detail].join(', '),
      trailing: Text(time, style: timeStyle),
    );
  }
}
