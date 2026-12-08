import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/error/app_exception.dart';
import '../../../core/files/file_io.dart';
import '../../../core/net/idempotency.dart';
import '../../../core/sheet/sheet_file.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/kho_inbound_providers.dart';
import '../application/kho_moi_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_moi_models.dart';
import '../domain/kho_stock_import_view.dart';
import '../routes.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_catalog_ui.dart';
import 'widgets/kho_moi_ui.dart';

// State chia thành mixin theo bước trong part file (luồng + khung chung, bước
// 1, bước 2–3); các khay ở `kho_stock_import_sheets.dart`; phép thuần ở
// `domain/kho_stock_import_view.dart`.
part 'kho_stock_import_flow.dart';
part 'kho_stock_import_entry_steps.dart';
part 'kho_stock_import_result_steps.dart';
part 'kho_stock_import_sheets.dart';

/// Bước của luồng Nhập tồn.
enum _Step { source, rows, check, done }

/// Lọc dòng của bước 1.
enum _RowsFilter { all, skipped, valid }

/// Số dòng vẽ mỗi nhóm trước khi bấm "Hiện thêm" (tệp tới 5.000 dòng).
const _shownRows = 200;

/// Nhập tồn từ Excel (KHO-4, artifact kho-import · kho-import-rows ·
/// kho-import-cols · kho-import-edit · kho-import-check · kho-import-done ·
/// kho-import-undo; web `stock-import-page.tsx` + `stock-import/*`; API
/// `KhoImportController`, quyền `kho.adjust` + capability `kho.nhap-ton`).
///
/// 1. Nguồn: cột như tệp mẫu + Tải tệp mẫu, Ngày phiếu, Lịch sử nhập (chạm
///    lượt hoàn tác được → Hoàn tác); khay Chọn tệp · Dán từ Excel.
/// 2. Dòng: dòng bỏ qua (thiếu cột bắt buộc, serial trùng trong tệp, serial
///    đã có trong kho — máy chủ kiểm sau mỗi lần sửa) lên đầu, chạm để sửa;
///    Dán thêm · Thêm dòng; "Kiểm tra N dòng".
/// 3. Kiểm tra: xem trước của máy chủ (Loại / Kho mới chọn tạo, kiểu theo
///    dõi), tháng khoá sổ chặn; "Nhập N dòng" (`client_batch_id` + Idempotency).
/// 4. Xong: số đã nhập, phiếu Tồn đầu kỳ, dòng không nhập + Chia sẻ Excel.
class KhoStockImportPage extends ConsumerStatefulWidget {
  const KhoStockImportPage({super.key});

  @override
  ConsumerState<KhoStockImportPage> createState() => _KhoStockImportPageState();
}

class _KhoStockImportPageState extends ConsumerState<KhoStockImportPage>
    with _KhoImportFlow, _KhoImportEntrySteps, _KhoImportResultSteps {
  @override
  void initState() {
    super.initState();
    final t = DateTime.tryParse(ref.read(khoTodayProvider)) ?? DateTime.now();
    _today = DateTime(t.year, t.month, t.day);
    _date = _today;
  }

  @override
  void dispose() {
    _verifyTimer?.cancel();
    super.dispose();
  }

  // ============================================================ dựng

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoInboundPermsProvider);
    if (!perms.import) {
      return Scaffold(
        appBar: const OmniAppBar(
          title: 'Nhập tồn từ Excel',
          close: true,
          showAccount: false,
        ),
        body: OmniEmptyState(
          key: const ValueKey('kho-import-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Bạn chưa có quyền nhập tồn kho',
          message:
              'Cần quyền Điều chỉnh kho. Quản trị viên cấp ở Cài đặt › Vai '
              'trò.',
          actionLabel: 'Về Tồn kho',
          onAction: () => Navigator.of(context).maybePop(),
        ),
      );
    }
    final template = ref.watch(khoImportTemplateProvider);
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final subtitle = switch (_step) {
      _Step.source => 'Bước 1/3',
      _Step.rows => 'Bước 1/3 · ${InventoryFormat.number(_rows.length)} dòng',
      _Step.check => 'Bước 2/3 · Kiểm tra',
      _Step.done => 'Bước 3/3',
    };
    return PopScope(
      canPop: _step == _Step.source || _step == _Step.done,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: OmniAppBar(
          title: 'Nhập tồn từ Excel',
          subtitle: subtitle,
          close: _step == _Step.source || _step == _Step.done,
          showAccount: false,
          actions: [
            if (_step == _Step.rows)
              Builder(
                builder: (anchor) => IconButton(
                  key: const ValueKey('kho-import-rows-more'),
                  tooltip: 'Thêm',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 44,
                    height: 44,
                  ),
                  onPressed: () => _rowsMore(anchor),
                  icon: Icon(
                    LucideIcons.ellipsis,
                    size: OmniIconSize.md,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
          ],
        ),
        body: template.when(
          loading: () => const OmniSkeletonList(count: 5, height: 64),
          error: (e, _) => OmniEmptyState(
            key: const ValueKey('kho-import-template-error'),
            icon: LucideIcons.circleAlert,
            tone: OmniEmptyTone.neutral,
            title: 'Không tải được định nghĩa cột của tệp mẫu',
            message: InvUi.error(e),
            actionLabel: 'Thử lại',
            onAction: () => ref.invalidate(khoImportTemplateProvider),
          ),
          data: (t) => switch (_step) {
            _Step.source => _sourceStep(t, meta),
            _Step.rows => _rowsStep(t),
            _Step.check => _checkStep(meta),
            _Step.done => _doneStep(),
          },
        ),
      ),
    );
  }
}
