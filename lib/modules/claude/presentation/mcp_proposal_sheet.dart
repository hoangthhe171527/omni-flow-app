import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../security/session/session_controller.dart';
import '../application/mcp_providers.dart';
import '../domain/mcp_models.dart';

/// Mở sheet duyệt một đề xuất của Claude (artifact "Kết nối Claude" § 7 ›
/// "App · Thông báo › Duyệt đề xuất", duyệt 09/12/2026). Mở từ chuông, đẩy,
/// hoặc danh sách chờ duyệt. Trả đề xuất sau lượt duyệt / từ chối; null khi
/// đóng mà không làm gì.
Future<McpProposal?> showMcpProposalSheet(BuildContext context, String id) =>
    showOmniSheet<McpProposal>(
      context: context,
      builder: (_) => McpProposalSheet(id: id),
    );

class McpProposalSheet extends ConsumerStatefulWidget {
  const McpProposalSheet({super.key, required this.id});

  final String id;

  @override
  ConsumerState<McpProposalSheet> createState() => _McpProposalSheetState();
}

class _McpProposalSheetState extends ConsumerState<McpProposalSheet> {
  bool _busy = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // Đếm ngược "còn n giờ / phút" và tự khoá nút khi quá hạn lúc đang mở.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(mcpProposalProvider(widget.id));
    final now = ref.watch(mcpClockProvider)();
    final me = ref.watch(sessionProvider.select((s) => s.user?.id));

    return async.when(
      loading: () => const OmniSheetBody(
        key: ValueKey('mcp-proposal-sheet'),
        header: OmniSheetHeader(title: 'Duyệt đề xuất'),
        children: [OmniSkeletonBox(height: 96), OmniSkeletonBox(height: 180)],
      ),
      error: (e, _) => OmniSheetBody(
        key: const ValueKey('mcp-proposal-sheet'),
        header: const OmniSheetHeader(title: 'Duyệt đề xuất'),
        children: [
          OmniErrorView(
            error: e,
            onRetry: () => ref.invalidate(mcpProposalProvider(widget.id)),
          ),
        ],
      ),
      data: (p) => _body(p, now, me),
    );
  }

  Widget _body(McpProposal p, DateTime now, String? me) {
    final status = p.statusAt(now);
    final remaining = p.remainingAt(now);
    final canApprove = p.canApproveAt(now);
    final canReject = p.canRejectAt(now, me);
    final own = p.proposedBy(me);
    final banner = _banner(p, status, own);

    return OmniSheetBody(
      key: const ValueKey('mcp-proposal-sheet'),
      semanticsLabel: 'Duyệt đề xuất của Claude',
      header: OmniSheetHeader(
        title: 'Duyệt đề xuất',
        subtitle: [
          p.domainLabel,
          remaining ?? McpProposalStatus.labelOf(status).toLowerCase(),
        ].where((s) => s.isNotEmpty).join(' · '),
      ),
      footer: canReject ? _actions(p, canApprove, own) : null,
      children: [
        ?banner,
        if (p.amount != null)
          OmniTotalCard(
            key: const ValueKey('mcp-proposal-amount'),
            label: p.description,
            amount: Formatters.vnd(p.amount),
          )
        else
          OmniGroupSection(
            dividerIndent: 14,
            children: [
              OmniGroupRow(
                key: const ValueKey('mcp-proposal-title'),
                icon: LucideIcons.sparkles,
                title: p.description.isEmpty ? p.operationId : p.description,
                maxTitleLines: 3,
              ),
            ],
          ),
        if (p.params.isNotEmpty)
          OmniGroupSection(
            key: const ValueKey('mcp-proposal-params'),
            dividerIndent: 14,
            children: [
              for (final param in p.params)
                OmniGroupRow(
                  key: ValueKey('mcp-param-${param.key}'),
                  title: param.label,
                  value: param.value,
                ),
            ],
          ),
        if (p.reason case final why?)
          OmniGroupSection(
            title: 'Claude ghi',
            dividerIndent: 14,
            children: [OmniGroupRow(title: why, maxTitleLines: 8)],
          ),
        OmniGroupSection(
          key: const ValueKey('mcp-proposal-requester'),
          dividerIndent: 14,
          footer: canApprove ? 'Duyệt là chạy bằng quyền của bạn.' : null,
          children: [
            OmniGroupRow(
              icon: p.viaKey ? LucideIcons.keyRound : LucideIcons.messageCircle,
              title: p.proposer?.name ?? 'Người dùng',
              subtitle: [
                p.viaKey ? 'Khoá kết nối' : 'Trong chat với Claude',
                if (p.createdAt != null)
                  '${Formatters.time(p.createdAt)} '
                      '${Formatters.dayMonth(p.createdAt!)}',
              ].join(' · '),
            ),
          ],
        ),
      ],
    );
  }

  /// Một banner theo trạng thái (lõi: tối đa một banner mỗi màn).
  Widget? _banner(McpProposal p, String status, bool own) {
    const key = ValueKey('mcp-proposal-banner');
    final who = p.approver?.name;
    final at = p.decidedAt == null
        ? null
        : '${Formatters.time(p.decidedAt)} ${Formatters.dayMonth(p.decidedAt!)}';
    final by = [?who, ?at].join(' · ');
    return switch (status) {
      McpProposalStatus.daDoi => const OmniBanner(
        key: key,
        tone: OmniBannerTone.warning,
        title: 'Bản ghi đã đổi',
        message:
            'Bản ghi bị sửa sau khi Claude đề xuất nên không chạy được. '
            'Claude cần đề xuất lại.',
      ),
      McpProposalStatus.hetHan => const OmniBanner(
        key: key,
        tone: OmniBannerTone.warning,
        icon: LucideIcons.clock,
        title: 'Đã hết hạn',
        message: 'Claude cần đề xuất lại.',
      ),
      McpProposalStatus.huy => const OmniBanner(
        key: key,
        tone: OmniBannerTone.warning,
        title: 'Đã huỷ',
        message: 'Kết nối Claude đã tắt khẩn cấp.',
      ),
      McpProposalStatus.daDuyet => OmniBanner(
        key: key,
        icon: LucideIcons.circleCheck,
        title: 'Đã duyệt và chạy',
        message: by.isEmpty ? 'Việc đã được làm.' : by,
      ),
      McpProposalStatus.dangChay => const OmniBanner(
        key: key,
        icon: LucideIcons.loader,
        title: 'Đang chạy',
        message: 'Đã duyệt, đang làm việc này.',
      ),
      McpProposalStatus.tuChoi => OmniBanner(
        key: key,
        icon: LucideIcons.circleX,
        title: 'Đã từ chối',
        message: [
          if (by.isNotEmpty) by,
          if (p.rejectReason case final r?) '“$r”',
        ].join('\n').ifEmpty('Đề xuất không chạy.'),
      ),
      McpProposalStatus.loi => OmniBanner(
        key: key,
        tone: OmniBannerTone.danger,
        title: 'Đã duyệt nhưng chạy lỗi',
        message: [
          p.result?.message ?? 'Việc chưa được làm.',
          if ((p.result?.fieldErrors ?? '').isNotEmpty) p.result!.fieldErrors,
        ].join('\n'),
      ),
      McpProposalStatus.cho when !p.canApprove => OmniBanner(
        key: key,
        icon: LucideIcons.lock,
        message: own
            ? 'Đề xuất ở ${p.domainLabel} cần người khác duyệt.'
            : 'Bạn chưa có quyền làm việc này nên không duyệt được.',
      ),
      _ => null,
    };
  }

  /// Hai nút ngang hàng cùng cỡ (lõi: Duyệt / Từ chối): Từ chối viền, Duyệt
  /// đặc. Người đề xuất không tự duyệt được → chỉ "Rút đề xuất".
  Widget _actions(McpProposal p, bool canApprove, bool own) {
    final rejectLabel = !p.canApprove && own ? 'Rút đề xuất' : 'Từ chối';
    final reject = OutlinedButton(
      key: const ValueKey('mcp-reject'),
      onPressed: _busy ? null : () => _reject(p, rejectLabel),
      child: Text(rejectLabel),
    );
    if (!p.canApprove) return reject;
    return Row(
      children: [
        Expanded(child: reject),
        const SizedBox(width: 10),
        Expanded(
          child: FilledButton(
            key: const ValueKey('mcp-approve'),
            onPressed: _busy || !canApprove ? null : () => _approve(p),
            child: const Text('Duyệt'),
          ),
        ),
      ],
    );
  }

  Future<void> _approve(McpProposal p) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final nav = Navigator.of(context);
    setState(() => _busy = true);
    try {
      final done = await ref
          .read(mcpProposalActionsProvider)
          .approve(widget.id);
      if (!mounted) return;
      if (done.status == McpProposalStatus.daDuyet) {
        nav.pop(done);
        showOmniToast(null, 'Đã duyệt · ${_short(done)}', messenger: messenger);
      }
      // `loi`: giữ sheet, lượt đọc lại hiện banner lỗi của API.
    } on AppException catch (e) {
      // 409 (đã xử lý / hết hạn / bản ghi đã đổi) hay 403: đọc lại để sheet
      // hiện đúng trạng thái mới; câu của API vào toast.
      showOmniToast(null, humanError(e), messenger: messenger);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reject(McpProposal p, String label) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final nav = Navigator.of(context);
    final reason = await showOmniPrompt(
      context: context,
      title: label == 'Từ chối' ? 'Từ chối đề xuất' : 'Rút đề xuất',
      hintText: 'Lý do (không bắt buộc)',
      confirmLabel: label,
      maxLength: 500,
      optional: true,
      fieldKey: const ValueKey('mcp-reject-reason'),
    );
    if (reason == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final done = await ref
          .read(mcpProposalActionsProvider)
          .reject(widget.id, reason: reason);
      if (!mounted) return;
      nav.pop(done);
      showOmniToast(
        null,
        '${label == 'Từ chối' ? 'Đã từ chối' : 'Đã rút'} · ${_short(done)}',
        messenger: messenger,
      );
    } on AppException catch (e) {
      showOmniToast(null, humanError(e), messenger: messenger);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _short(McpProposal p) {
    final what = p.description.isEmpty ? p.operationId : p.description;
    return p.amount == null ? what : '$what ${Formatters.vnd(p.amount)}';
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
