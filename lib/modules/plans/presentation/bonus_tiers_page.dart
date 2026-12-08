import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/work_reports_providers.dart';
import '../domain/work_reports.dart';

/// Sửa "Mốc thưởng" (artifact viec-moc-thuong, duyệt 07/12/2026; web
/// `bonus-tiers-section.tsx`): bao nhiêu việc xong trong tháng thì thưởng bao
/// nhiêu, tiền ĐỒNG đủ số (D3). Chạm số để sửa (bàn phím số); bỏ mốc bằng ⊖
/// (không tay nắm kéo — kiem-dinh B9). Lưu `PATCH /tenant/settings
/// {settings: {workshop: {bonus_tiers_vnd}}}`; sửa cần `tenant.tenants.update`
/// + `system_options.write`. Công ty bật KPI đội thì mục này ẩn như web.
class BonusTiersPage extends ConsumerStatefulWidget {
  const BonusTiersPage({super.key});

  @override
  ConsumerState<BonusTiersPage> createState() => _BonusTiersPageState();
}

class _BonusTiersPageState extends ConsumerState<BonusTiersPage> {
  /// Bản nháp; null = chưa nạp (không bao giờ nạp thành bảng rỗng khi chưa có
  /// dữ liệu — bấm Lưu lúc đó sẽ xoá sạch mốc, như web).
  List<BonusTierDraft>? _rows;
  bool _sending = false;
  String? _error;
  final _rowErrors = <int, String>{};

  Future<int?> _number(String title, {int? initial, String unit = 'đ'}) =>
      showOmniMoneyKeypad(
        context: context,
        title: title,
        initial: initial,
        unit: unit,
      );

  Future<void> _editCount(int i) async {
    final v = await _number(
      'Số việc xong',
      initial: _rows![i].count,
      unit: 'việc',
    );
    if (v == null || !mounted) return;
    setState(() {
      _rows![i] = _rows![i].copyWith(count: v);
      _rowErrors.remove(i);
    });
  }

  Future<void> _editBonus(int i) async {
    final v = await _number('Thưởng', initial: _rows![i].bonus);
    if (v == null || !mounted) return;
    setState(() {
      _rows![i] = _rows![i].copyWith(bonus: v);
      _rowErrors.remove(i);
    });
  }

  Future<void> _add() async {
    final count = await _number('Số việc xong', unit: 'việc');
    if (count == null || !mounted) return;
    final bonus = await _number('Thưởng');
    if (!mounted) return;
    setState(() => _rows!.add(BonusTierDraft(count: count, bonus: bonus)));
  }

  Future<void> _save() async {
    final rows = _rows;
    if (rows == null || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
      _rowErrors.clear();
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(workReportsActionsProvider)
          .saveBonusTiers(bonusTiersBody(rows));
      showOmniToast(null, 'Đã lưu bảng mốc thưởng', messenger: messenger);
      if (mounted) {
        setState(() {
          _sending = false;
          _rows = null;
        });
      }
    } on ValidationException catch (e) {
      if (!mounted) return;
      const prefix = 'settings.workshop.bonus_tiers_vnd.';
      setState(() {
        _sending = false;
        for (final entry in e.errors.entries) {
          if (!entry.key.startsWith(prefix) || entry.value.isEmpty) continue;
          final count = int.tryParse(entry.key.substring(prefix.length));
          final i = rows.indexWhere((r) => r.count == count);
          if (i >= 0) _rowErrors[i] = entry.value.first;
        }
        if (_rowErrors.isEmpty) _error = e.message;
      });
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      showOmniToast(null, e.message, messenger: messenger);
    }
  }

  @override
  Widget build(BuildContext context) {
    const title = 'Mốc thưởng';
    final perms = ref.watch(workReportPermsProvider);
    if (!perms.settingsRead || perms.teamKpi) {
      return Scaffold(
        appBar: const OmniAppBar(title: title),
        body: OmniEmptyState(
          key: const ValueKey('bonus-hidden'),
          icon: perms.teamKpi ? LucideIcons.info : LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: perms.teamKpi
              ? 'Công ty đã bật KPI đội'
              : 'Chưa có quyền xem mốc thưởng',
          message: perms.teamKpi
              ? 'Thưởng đội đặt ở KPI đội, không dùng bảng mốc này.'
              : 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    final async = ref.watch(tenantSettingsProvider);
    final settings = async.valueOrNull;
    if (settings != null && _rows == null) {
      _rows = [...bonusTiersFromSettings(settings)];
    }
    final rows = _rows;
    final canWrite = perms.bonusWrite;
    final scheme = Theme.of(context).colorScheme;

    final Widget body;
    if (rows == null) {
      body = async is AsyncError
          ? OmniErrorView(
              error: async.error!,
              onRetry: () => ref.invalidate(tenantSettingsProvider),
            )
          : const Padding(
              padding: EdgeInsets.all(OmniSpacing.lg),
              child: OmniSkeletonList(inline: true, height: 52, count: 3),
            );
    } else {
      final edit = canWrite && !_sending;
      body = ListView(
        padding: EdgeInsets.fromLTRB(
          OmniSpacing.lg,
          OmniSpacing.md,
          OmniSpacing.lg,
          canWrite
              ? OmniDockLayer.listBottom(context)
              : OmniFabLayer.listBottom(context, hasFab: false),
        ),
        children: [
          OmniGroupSection(
            dividerIndent: canWrite ? 54 : 16,
            children: [
              if (rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(OmniSpacing.lg),
                  child: Text(
                    'Chưa có mốc nào.',
                    key: const ValueKey('bonus-empty'),
                    textAlign: TextAlign.center,
                    style: OmniType.body.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              for (var i = 0; i < rows.length; i++)
                _row(context, i, rows[i], edit),
              if (canWrite)
                OmniGroupRow.add(
                  key: const ValueKey('bonus-add'),
                  title: 'Thêm mốc',
                  onTap: edit ? _add : null,
                ),
            ],
          ),
          if (_error case final e?)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OmniSpacing.lg,
                OmniSpacing.sm,
                OmniSpacing.lg,
                0,
              ),
              child: Text(
                e,
                key: const ValueKey('bonus-error'),
                style: OmniType.caption.copyWith(
                  color: OmniColors.dangerTextOf(context),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              OmniSpacing.lg,
              OmniSpacing.sm,
              OmniSpacing.lg,
              0,
            ),
            child: Text(
              canWrite
                  ? 'Chỉ đếm việc vào nhóm “Tính KPI” · chạm số để sửa'
                  : 'Chỉ đếm việc vào nhóm “Tính KPI”',
              style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      );
    }

    return Scaffold(
      appBar: const OmniAppBar(title: title),
      body: OmniDockLayer(
        body: body,
        dock: canWrite && rows != null
            ? OmniBottomDock(
                key: const ValueKey('bonus-dock'),
                action: FilledButton(
                  key: const ValueKey('bonus-save'),
                  onPressed: _sending ? null : _save,
                  child: const Text('Lưu bảng mốc', maxLines: 1),
                ),
              )
            : null,
      ),
    );
  }

  Widget _row(BuildContext context, int i, BonusTierDraft r, bool edit) {
    final scheme = Theme.of(context).colorScheme;
    final countText = r.count == null ? 'Số việc xong' : '${r.count} việc xong';
    final bonusText = r.bonus == null ? 'Thưởng' : Formatters.vnd(r.bonus);
    return OmniGroupRow(
      key: ValueKey('bonus-row-$i'),
      leading: edit
          ? IconButton(
              key: ValueKey('bonus-remove-$i'),
              tooltip: 'Xoá mốc',
              visualDensity: VisualDensity.compact,
              onPressed: () => setState(() {
                _rows!.removeAt(i);
                _rowErrors.clear();
              }),
              icon: Icon(
                LucideIcons.circleMinus,
                size: OmniIconSize.lg,
                color: OmniColors.dangerTextOf(context),
              ),
            )
          : null,
      title: countText,
      error: _rowErrors[i],
      chevron: false,
      onTap: edit ? () => _editCount(i) : null,
      semanticsLabel: '$countText, thưởng $bonusText',
      trailing: InkWell(
        key: ValueKey('bonus-amount-$i'),
        onTap: edit ? () => _editBonus(i) : null,
        borderRadius: OmniRadius.mdAll,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: OmniSpacing.xs,
            vertical: OmniSpacing.sm,
          ),
          child: Text(
            bonusText,
            style: OmniType.money.copyWith(
              color: r.bonus == null
                  ? scheme.onSurfaceVariant
                  : scheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}
