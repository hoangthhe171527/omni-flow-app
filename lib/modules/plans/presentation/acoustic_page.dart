import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../design/components/components.dart';
import '../application/plans_providers.dart';
import 'plan_board_page.dart';
import 'widgets/no_workflow_page.dart';

/// Mục menu "Đàn cơ" (`ap_refurb`, web `/work/acoustic` `SystemBoardPage`):
/// lấy id kế hoạch hệ thống (`GET /tasks/ap/project`) rồi mở nguyên bảng việc
/// của kế hoạch đó — đủ ba phân đoạn, bộ lọc, nhóm việc, thùng rác.
///
/// Đợt 3b (`04-QUY-TRINH.md` §3): gói ngành không khai bộ máy bảng việc thì
/// API trả 404 (RFC 9457) — màn báo "gói ngành không có quy trình này" thay
/// vì lỗi chung. 404 không mang envelope (API cũ thiếu route) vẫn là lỗi.
class AcousticBoardPage extends ConsumerWidget {
  const AcousticBoardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = Vocab.boardName;
    final noWorkflow = NoWorkflowPage(
      title: title,
      stateKey: const ValueKey('acoustic-no-workflow'),
      message: 'Gói ngành của công ty không dùng bảng việc này.',
    );
    // Gói khai `workflows` mà không có bảng việc: không gọi API.
    if (!Vocab.catalogs.hasFlow(IndustryFlow.board)) return noWorkflow;
    final id = ref.watch(acousticPlanIdProvider);
    final planId = id.valueOrNull;
    if (planId != null && planId.isNotEmpty) {
      return PlanBoardPage(planId: planId, root: true);
    }
    if (isNoWorkflowError(id.error)) return noWorkflow;
    return Scaffold(
      appBar: OmniAppBar(title: title),
      body: OmniAsyncView(
        value: id,
        onRetry: () => ref.invalidate(acousticPlanIdProvider),
        data: (_) => OmniEmptyState(
          title: 'Chưa mở được bảng $title',
          message: 'Kéo xuống hoặc thử lại sau.',
        ),
      ),
    );
  }
}
