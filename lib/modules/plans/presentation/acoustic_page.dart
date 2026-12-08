import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../application/plans_providers.dart';
import 'plan_board_page.dart';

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
    final id = ref.watch(acousticPlanIdProvider);
    final planId = id.valueOrNull;
    if (planId != null && planId.isNotEmpty) {
      return PlanBoardPage(planId: planId, root: true);
    }
    if (id.error case NotFoundException(routeMissing: false)) {
      return const Scaffold(
        appBar: OmniAppBar(title: 'Đàn cơ'),
        body: OmniEmptyState(
          key: ValueKey('acoustic-no-workflow'),
          title: 'Gói ngành không có quy trình này',
          message: 'Gói ngành của công ty không dùng bảng việc này.',
        ),
      );
    }
    return Scaffold(
      appBar: const OmniAppBar(title: 'Đàn cơ'),
      body: OmniAsyncView(
        value: id,
        onRetry: () => ref.invalidate(acousticPlanIdProvider),
        data: (_) => const OmniEmptyState(
          title: 'Chưa mở được bảng Đàn cơ',
          message: 'Kéo xuống hoặc thử lại sau.',
        ),
      ),
    );
  }
}
