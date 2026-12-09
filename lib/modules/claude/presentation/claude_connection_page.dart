import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/config/web_links.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/mcp_providers.dart';
import '../domain/mcp_models.dart';
import 'mcp_proposal_sheet.dart';

/// Màn "Kết nối Claude" mở từ dòng ở Tài khoản (artifact § 7 › "App · Tài
/// khoản", bản "Kết nối Claude"): trạng thái, khoá của tôi, danh sách chờ
/// duyệt. Chỉ đọc — mọi cấu hình ở web ("Mở trên web").
///
/// [openProposalId]: mở sẵn sheet duyệt (thông báo mở khi không có màn để
/// đặt sheet lên).
class ClaudeConnectionPage extends ConsumerStatefulWidget {
  const ClaudeConnectionPage({super.key, this.openProposalId});

  final String? openProposalId;

  @override
  ConsumerState<ClaudeConnectionPage> createState() =>
      _ClaudeConnectionPageState();
}

class _ClaudeConnectionPageState extends ConsumerState<ClaudeConnectionPage> {
  @override
  void initState() {
    super.initState();
    final id = widget.openProposalId?.trim() ?? '';
    if (id.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showMcpProposalSheet(context, id);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(mcpStatusProvider);
    final now = ref.watch(mcpClockProvider)();

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: const OmniAppBar(
        title: 'Kết nối Claude',
        centerTitle: true,
        showAccount: false,
      ),
      body: RefreshIndicator.adaptive(
        onRefresh: () async {
          ref.invalidate(mcpStatusProvider);
          await ref
              .read(mcpStatusProvider.future)
              .then((_) {}, onError: (_) {});
        },
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              key: const ValueKey('claude-connection'),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                OmniSpacing.lg,
                14,
                OmniSpacing.lg,
                OmniSpacing.bottomSafe,
              ),
              children: [
                ...async.when(
                  loading: () => const [
                    OmniSkeletonBox(height: 104, radius: 18),
                    SizedBox(height: OmniGroupSection.gap),
                    OmniSkeletonBox(height: 180, radius: 18),
                  ],
                  error: (e, _) => [
                    OmniErrorView(
                      error: e,
                      onRetry: () => ref.invalidate(mcpStatusProvider),
                    ),
                  ],
                  data: (s) => s == null
                      ? const [
                          OmniEmptyState(
                            compact: true,
                            icon: LucideIcons.sparkles,
                            title: 'Máy chủ chưa có Kết nối Claude',
                          ),
                        ]
                      : _sections(s, now),
                ),
                const SizedBox(height: OmniGroupSection.gap),
                OmniGroupSection(
                  key: const ValueKey('claude-web'),
                  children: [
                    OmniGroupRow(
                      key: const ValueKey('claude-open-web'),
                      icon: LucideIcons.externalLink,
                      title: 'Mở trên web',
                      subtitle: 'Khoá kết nối, giới hạn cho AI, nhật ký',
                      onTap: _openWeb,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _sections(McpStatus s, DateTime now) {
    final forMe = s.forMe;
    final others = s.others;
    final last = s.lastKeyUse;
    return [
      OmniGroupSection(
        key: const ValueKey('claude-status'),
        children: [
          OmniGroupRow(
            key: const ValueKey('claude-status-row'),
            icon: LucideIcons.sparkles,
            title: 'Kết nối Claude',
            subtitle: s.info.enabled
                ? null
                : s.info.stoppedAt != null
                ? 'Tắt khẩn cấp ${Formatters.time(s.info.stoppedAt)} '
                      '${Formatters.dayMonth(s.info.stoppedAt!)}'
                : 'Quản trị bật ở web',
            trailing: OmniStatusLabel(
              label: s.info.enabled ? 'Đang bật' : 'Đang tắt',
              tone: s.info.enabled ? OmniTone.success : OmniTone.neutral,
            ),
          ),
          if (s.info.mayUse || s.info.mayManage)
            OmniGroupRow(
              key: const ValueKey('claude-keys-row'),
              icon: LucideIcons.keyRound,
              title: 'Khoá kết nối của tôi',
              subtitle: last == null
                  ? null
                  : 'Dùng lần cuối ${Formatters.relative(last)}',
              value: s.keys.isEmpty ? 'Chưa có' : '${s.keys.length} khoá',
            ),
        ],
      ),
      const SizedBox(height: OmniGroupSection.gap),
      if (forMe.isEmpty && others.isEmpty)
        const OmniEmptyState(
          key: ValueKey('claude-pending-empty'),
          compact: true,
          icon: LucideIcons.clipboardCheck,
          title: 'Không có đề xuất chờ duyệt',
        )
      else ...[
        if (forMe.isNotEmpty)
          OmniGroupSection(
            key: const ValueKey('claude-pending'),
            title: 'Chờ bạn duyệt · ${forMe.length}',
            children: [for (final p in forMe) _row(p, now)],
          ),
        if (forMe.isNotEmpty && others.isNotEmpty)
          const SizedBox(height: OmniGroupSection.gap),
        if (others.isNotEmpty)
          OmniGroupSection(
            key: const ValueKey('claude-pending-others'),
            title: 'Chờ người khác duyệt · ${others.length}',
            children: [for (final p in others) _row(p, now)],
          ),
      ],
    ];
  }

  Widget _row(McpProposal p, DateTime now) => OmniGroupRow(
    key: ValueKey('claude-proposal-${p.id}'),
    icon: LucideIcons.sparkles,
    title: p.description.isEmpty ? p.operationId : p.description,
    subtitle: [
      p.domainLabel,
      p.remainingAt(now) ?? McpProposalStatus.labelOf(p.statusAt(now)),
    ].where((x) => x.isNotEmpty).join(' · '),
    value: p.amount == null ? null : Formatters.vnd(p.amount),
    onTap: () => showMcpProposalSheet(context, p.id),
  );

  Future<void> _openWeb() async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.parse(WebLinks.claude()),
        mode: LaunchMode.externalApplication,
      );
    } on Object {
      opened = false;
    }
    if (opened) return;
    showOmniToast(
      null,
      'Không mở được liên kết. Vui lòng thử lại.',
      messenger: messenger,
    );
  }
}
