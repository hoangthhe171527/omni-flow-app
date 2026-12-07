import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/kho_moi_providers.dart';
import '../domain/kho_moi_models.dart';
import '../routes.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_moi_ui.dart';

/// Quét serial (artifact kho-scan): ô nhận serial từ máy quét cầm tay (gõ như
/// bàn phím, Enter là tìm) hoặc gõ tay → cây khớp (serial trùng khớp lên
/// đầu, mọi phân đoạn — `GET /kho/units?tab=all&q=`), nút đáy "Mở cây".
/// App chưa có gói đọc mã vạch bằng máy ảnh nên chưa có khung máy ảnh.
class KhoStockScanPage extends ConsumerStatefulWidget {
  const KhoStockScanPage({super.key});

  @override
  ConsumerState<KhoStockScanPage> createState() => _KhoStockScanPageState();
}

class _KhoStockScanPageState extends ConsumerState<KhoStockScanPage> {
  final _field = TextEditingController();
  final _focus = FocusNode();
  List<KhoUnit>? _found;
  String _serial = '';
  String? _pick;
  bool _loading = false;
  Object? _error;

  @override
  void dispose() {
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _search(String raw) async {
    final s = raw.trim();
    if (s.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
      _serial = s;
    });
    try {
      final r = await ref.read(khoStockActionsProvider).findSerial(s);
      if (!mounted) return;
      setState(() {
        _found = r;
        _pick = r.firstOrNull?.id;
        _loading = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
    // Máy quét gõ tiếp serial sau: chọn sẵn chữ cũ để đè.
    _field.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _field.text.length,
    );
    _focus.requestFocus();
  }

  void _open(String id) => GoRouter.maybeOf(
    context,
  )?.pushNamed(InventoryRoutes.khoUnit, pathParameters: {'unitId': id});

  @override
  Widget build(BuildContext context) {
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final scheme = Theme.of(context).colorScheme;
    final found = _found;
    final pick = _pick;
    return Scaffold(
      appBar: const OmniAppBar(title: 'Quét serial', close: true),
      body: OmniDockLayer(
        dock: pick == null
            ? null
            : OmniBottomDock(
                action: FilledButton(
                  key: const ValueKey('kho-scan-open'),
                  onPressed: () => _open(pick),
                  child: const Text('Mở cây', maxLines: 1),
                ),
              ),
        body: ListView(
          padding: EdgeInsets.fromLTRB(
            OmniSpacing.lg,
            OmniSpacing.md,
            OmniSpacing.lg,
            OmniDockLayer.listBottom(context),
          ),
          children: [
            OmniGroupSection(
              children: [
                OmniGroupField(
                  label: 'Serial hoặc mã vạch',
                  hint: 'Máy quét cầm tay gõ serial rồi Enter; hoặc gõ tay.',
                  child: TextField(
                    key: const ValueKey('kho-scan-field'),
                    controller: _field,
                    focusNode: _focus,
                    autofocus: true,
                    textInputAction: TextInputAction.search,
                    style: OmniType.body.copyWith(
                      fontFeatures: OmniType.tabular,
                    ),
                    decoration: omniBareDecoration(),
                    onSubmitted: _search,
                  ),
                ),
              ],
            ),
            const SizedBox(height: OmniGroupSection.gap),
            if (_loading)
              const InvSkeleton(count: 1, height: 72)
            else if (_error case final e?)
              OmniErrorView(error: e, onRetry: () => _search(_serial))
            else if (found != null && found.isEmpty)
              OmniEmptyState(
                key: const ValueKey('kho-scan-none'),
                compact: true,
                icon: LucideIcons.searchX,
                tone: OmniEmptyTone.neutral,
                title: 'Không có cây mang serial $_serial',
              )
            else if (found != null)
              OmniGroupSection(
                dividerIndent: 54,
                children: [
                  for (final u in found)
                    OmniMoneyRow(
                      key: ValueKey('kho-scan-unit-${u.id}'),
                      leading: OmniCheckMark(checked: u.id == pick),
                      title: u.name,
                      amount: u.rt == null
                          ? '—'
                          : Formatters.vnd(u.rt!.round()),
                      subtitle: Text(
                        [
                          if (u.serial.isEmpty) 'Chưa có serial' else u.serial,
                          ?meta.warehouseName(u.warehouseId),
                          u.sale.label,
                        ].join(' · '),
                      ),
                      status: OmniStatusLabel(
                        label: u.work.label,
                        tone: KhoUi.workTone(u.work),
                      ),
                      onTap: () => setState(() => _pick = u.id),
                    ),
                ],
              )
            else
              Text(
                'Đưa serial hoặc mã vạch vào ô trên.',
                textAlign: TextAlign.center,
                style: OmniType.caption.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
