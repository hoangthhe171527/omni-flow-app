import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/kho_catalog_providers.dart';
import '../application/kho_report_providers.dart';
import '../domain/kho_models.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_catalog_ui.dart';

const _qcModes = <({String value, String label})>[
  (value: 'off', label: 'Tắt'),
  (value: 'warn', label: 'Cảnh báo'),
  (value: 'block', label: 'Chặn xuất'),
];

const _lockModes = <({String value, String label})>[
  (value: 'standard', label: 'Tiêu chuẩn'),
  (value: 'strict_all_stock', label: 'Khoá chặt toàn bộ tồn'),
];

/// Cài đặt Kho (web `/kho/settings`, quyền `kho.settings`).
class KhoSettingsPage extends ConsumerStatefulWidget {
  const KhoSettingsPage({super.key});

  @override
  ConsumerState<KhoSettingsPage> createState() => _KhoSettingsPageState();
}

class _KhoSettingsPageState extends ConsumerState<KhoSettingsPage> {
  bool _loaded = false;
  bool _saving = false;
  bool _transferConfirm = false;
  bool _vatDeductibleImport = false;
  String _qcGateBeforeShip = 'off';
  String _periodLockMode = 'standard';
  final _holdDays = TextEditingController(text: '0');
  Map<String, String> _errors = const {};

  @override
  void dispose() {
    _holdDays.dispose();
    super.dispose();
  }

  void _hydrate(KhoSettings s) {
    if (_loaded) return;
    _loaded = true;
    _transferConfirm = s.transferConfirm;
    _vatDeductibleImport = s.vatDeductibleImport;
    _qcGateBeforeShip = s.qcGateBeforeShip;
    _periodLockMode = s.periodLockMode;
    _holdDays.text = '${s.holdExpiryDays}';
  }

  String _labelOf(List<({String value, String label})> items, String v) =>
      items.where((e) => e.value == v).firstOrNull?.label ?? v;

  Future<void> _pickQc() async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Kiểm tra QC trước khi giao',
      options: [for (final e in _qcModes) (e.value, e.label)],
      selected: _qcGateBeforeShip,
    );
    if (r?.value case final v? when mounted) {
      setState(() => _qcGateBeforeShip = v);
    }
  }

  Future<void> _pickLock() async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Khoá sổ kỳ kho',
      options: [for (final e in _lockModes) (e.value, e.label)],
      selected: _periodLockMode,
    );
    if (r?.value case final v? when mounted) {
      setState(() => _periodLockMode = v);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final days = int.tryParse(_holdDays.text.trim());
    if (days == null || days < 0 || days > 90) {
      setState(
        () => _errors = const {'hold_expiry_days': 'Nhập từ 0 đến 90 ngày'},
      );
      return;
    }
    setState(() {
      _saving = true;
      _errors = const {};
    });
    try {
      await ref.read(khoWarehouseActionsProvider).saveSettings({
        'transfer_confirm': _transferConfirm,
        'period_lock_mode': _periodLockMode,
        'qc_gate_before_ship': _qcGateBeforeShip,
        'vat_deductible_import': _vatDeductibleImport,
        'hold_expiry_days': days,
      });
      if (!mounted) return;
      InvUi.toast(context, 'Đã lưu cài đặt kho.');
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() => _errors = khoFieldErrors(e));
      InvUi.toast(context, e.message);
    } on Object catch (e) {
      if (!mounted) return;
      InvUi.toast(context, InvUi.error(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = ref.watch(khoSettingsPermProvider);
    if (!canEdit) {
      return const Scaffold(
        appBar: OmniAppBar(title: 'Cài đặt kho'),
        body: OmniEmptyState(
          key: ValueKey('kho-settings-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền cài đặt Kho',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    final res = ref.watch(khoSettingsProvider);
    final settings = res.valueOrNull;
    if (settings != null) _hydrate(settings);

    final dock = settings == null
        ? null
        : OmniBottomDock(
            key: const ValueKey('kho-settings-dock'),
            action: FilledButton(
              key: const ValueKey('kho-settings-save'),
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Đang lưu…' : 'Lưu cài đặt', maxLines: 1),
            ),
          );

    return Scaffold(
      appBar: const OmniAppBar(title: 'Cài đặt kho'),
      body: OmniDockLayer(
        dock: dock,
        body: switch (res) {
          AsyncValue(:final error?) when settings == null => OmniErrorView(
            error: error,
            onRetry: () => ref.invalidate(khoSettingsProvider),
          ),
          _ when settings == null => const Padding(
            padding: EdgeInsets.all(OmniSpacing.lg),
            child: InvSkeleton(count: 3, height: 64),
          ),
          _ => RefreshIndicator(
            onRefresh: () async {
              _loaded = false;
              ref.invalidate(khoSettingsProvider);
              await ref.read(khoSettingsProvider.future);
            },
            child: ListView(
              key: const ValueKey('kho-settings-scroll'),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                OmniSpacing.lg,
                OmniSpacing.sm,
                OmniSpacing.lg,
                OmniDockLayer.listBottom(context),
              ),
              children: [
                OmniGroupSection(
                  title: 'VẬN HÀNH',
                  dividerIndent: 16,
                  children: [
                    OmniGroupRow(
                      key: const ValueKey('kho-settings-transfer-confirm'),
                      title: 'Chuyển kho cần kho đến xác nhận',
                      subtitle:
                          'Hàng chỉ sang kho mới khi kho đến bấm Nhận hàng.',
                      chevron: false,
                      trailing: Switch.adaptive(
                        key: const ValueKey(
                          'kho-settings-transfer-confirm-switch',
                        ),
                        value: _transferConfirm,
                        onChanged: _saving
                            ? null
                            : (v) => setState(() => _transferConfirm = v),
                      ),
                    ),
                    OmniGroupRow(
                      key: const ValueKey('kho-settings-qc-gate'),
                      title: 'Kiểm tra QC trước khi giao',
                      value: _labelOf(_qcModes, _qcGateBeforeShip),
                      onTap: _saving ? null : _pickQc,
                    ),
                    OmniGroupRow(
                      key: const ValueKey('kho-settings-lock-mode'),
                      title: 'Khoá sổ kỳ kho',
                      value: _labelOf(_lockModes, _periodLockMode),
                      onTap: _saving ? null : _pickLock,
                    ),
                  ],
                ),
                const SizedBox(height: OmniGroupSection.gap),
                OmniGroupSection(
                  title: 'GIỮ HÀNG & THUẾ',
                  dividerIndent: 16,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: OmniSpacing.lg,
                        vertical: OmniSpacing.md,
                      ),
                      child: TextField(
                        key: const ValueKey('kho-settings-hold-days'),
                        controller: _holdDays,
                        enabled: !_saving,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(2),
                        ],
                        decoration: InputDecoration(
                          labelText: 'Số ngày tự nhả hàng giữ (0–90)',
                          helperText: 'Nhập 0 để không tự nhả.',
                          errorText: _errors['hold_expiry_days'],
                          border: InputBorder.none,
                          isDense: true,
                        ),
                        style: OmniType.body.copyWith(
                          fontFeatures: OmniType.tabular,
                        ),
                      ),
                    ),
                    OmniGroupRow(
                      key: const ValueKey('kho-settings-vat-deductible'),
                      title: 'Khấu trừ VAT nhập khẩu',
                      subtitle:
                          'Mặc định VAT nhập khẩu tính tách khỏi giá vốn.',
                      chevron: false,
                      trailing: Switch.adaptive(
                        key: const ValueKey(
                          'kho-settings-vat-deductible-switch',
                        ),
                        value: _vatDeductibleImport,
                        onChanged: _saving
                            ? null
                            : (v) => setState(() => _vatDeductibleImport = v),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: OmniGroupSection.gap),
                const OmniGlossaryLinkRow(
                  key: ValueKey('kho-settings-glossary'),
                  label: 'Giải thích thuật ngữ cài đặt kho',
                  subtitle: 'QC, Khoá sổ, Giữ hàng, VAT NK…',
                  category: 'van_hanh',
                ),
              ],
            ),
          ),
        },
      ),
    );
  }
}
