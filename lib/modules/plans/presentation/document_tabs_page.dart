import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/work_documents_providers.dart';
import '../domain/work_documents.dart';
import 'widgets/work_pickers.dart' show WorkErrorLine;

/// "Tab tài liệu" (artifact viec-tl-tab; web Cài đặt bán hàng › Danh mục CRM
/// › Tài liệu (tab), `crm-catalog-settings-panel.tsx`): mọi tab kể cả đã ẩn.
/// Chạm để sửa · vuốt trái: Xoá (tab riêng) / Ẩn (tab hệ thống) · Hiện lại tab
/// hệ thống đã ẩn · khay "Thêm tab". Xem cần `system_options.read`, ghi
/// `system_options.write` (quyền của route API).
class DocumentTabsPage extends ConsumerWidget {
  const DocumentTabsPage({super.key});

  Future<void> _remove(
    BuildContext context,
    WidgetRef ref,
    DocCategory t,
  ) async {
    if (!t.isSystem) {
      final ok = await showOmniConfirm(
        context: context,
        title: 'Xoá tab “${t.label}”?',
        message: 'Tab riêng bị xoá khỏi danh mục.',
        confirmLabel: 'Xoá',
        destructive: true,
      );
      if (!ok || !context.mounted) return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await ref.read(docActionsProvider).removeTab(t);
      showOmniToast(
        null,
        t.isSystem ? 'Đã ẩn giá trị hệ thống' : 'Đã xoá',
        messenger: messenger,
      );
    } on Object catch (e) {
      showOmniToast(null, humanError(e), messenger: messenger);
    }
  }

  Future<void> _unhide(
    BuildContext context,
    WidgetRef ref,
    DocCategory t,
  ) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await ref.read(docActionsProvider).unhideTab(t);
      showOmniToast(null, 'Đã hiện lại giá trị hệ thống', messenger: messenger);
    } on Object catch (e) {
      showOmniToast(null, humanError(e), messenger: messenger);
    }
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    DocCategory? t,
  ) async {
    final removed = await showOmniSheet<bool>(
      context: context,
      builder: (_) => _TabSheet(tab: t),
    );
    if (removed == true && t != null && context.mounted) {
      await _remove(context, ref, t);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(docPermsProvider);
    if (!perms.tabsRead) {
      return const Scaffold(
        appBar: OmniAppBar(title: 'Tab tài liệu'),
        body: OmniEmptyState(
          key: ValueKey('doc-tabs-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền xem Cấu hình',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    final write = perms.tabsWrite;
    final async = ref.watch(docTabsManageProvider);
    final tabs = async.valueOrNull;
    final bottom = write
        ? OmniDockLayer.listBottom(context)
        : OmniFabLayer.listBottom(context, hasFab: false);

    Widget row(DocCategory t) {
      final tile = OmniGroupRow(
        key: ValueKey('doc-tab-${t.code}'),
        title: t.label,
        subtitle: t.detail,
        chevron: false,
        semanticsLabel: [
          t.label,
          t.isSystem ? 'Hệ thống' : 'Riêng',
          t.detail,
        ].join(', '),
        trailing: t.hidden
            ? (write
                  ? TextButton(
                      key: ValueKey('doc-tab-unhide-${t.code}'),
                      onPressed: () => _unhide(context, ref, t),
                      child: const Text('Hiện lại', maxLines: 1),
                    )
                  : null)
            : OmniStatusLabel(
                label: t.isSystem ? 'Hệ thống' : 'Riêng',
                tone: t.isSystem ? OmniTone.neutral : OmniTone.info,
              ),
        onTap: write && !t.hidden ? () => _edit(context, ref, t) : null,
      );
      final dimmed = t.hidden ? Opacity(opacity: .6, child: tile) : tile;
      if (!write || t.hidden) return dimmed;
      return OmniSwipeActions(
        key: ValueKey('doc-tab-swipe-${t.code}'),
        actions: [
          OmniSwipeAction(
            label: t.isSystem ? 'Ẩn' : 'Xoá',
            icon: t.isSystem ? LucideIcons.eyeOff : LucideIcons.trash2,
            color: OmniColors.dangerTextOf(context),
            onTap: () => _remove(context, ref, t),
          ),
        ],
        child: dimmed,
      );
    }

    final body = RefreshIndicator.adaptive(
      onRefresh: () => ref.refresh(docTabsManageProvider.future),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          ...switch (async) {
            AsyncError(:final error) when tabs == null => [
              SliverFillRemaining(
                hasScrollBody: false,
                child: OmniErrorView(
                  error: error,
                  onRetry: () => ref.invalidate(docTabsManageProvider),
                ),
              ),
            ],
            _ when tabs == null => [
              const SliverPadding(
                padding: EdgeInsets.all(OmniSpacing.lg),
                sliver: SliverToBoxAdapter(
                  child: OmniSkeletonList(inline: true, height: 56),
                ),
              ),
            ],
            _ when tabs.isEmpty => [
              SliverFillRemaining(
                hasScrollBody: false,
                child: OmniEmptyState(
                  key: const ValueKey('doc-tabs-empty'),
                  icon: LucideIcons.fileText,
                  title: 'Chưa có tab tài liệu nào',
                  actionLabel: write ? 'Thêm tab' : null,
                  onAction: write ? () => _edit(context, ref, null) : null,
                ),
              ),
            ],
            _ => [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  OmniSpacing.lg,
                  OmniSpacing.md,
                  OmniSpacing.lg,
                  0,
                ),
                sliver: SliverToBoxAdapter(
                  child: OmniGroupSection(
                    dividerIndent: 14,
                    footer: write
                        ? 'Chạm để sửa · vuốt trái: Xoá (tab hệ thống: ẩn)'
                        : null,
                    children: [for (final t in tabs) row(t)],
                  ),
                ),
              ),
            ],
          },
          SliverPadding(padding: EdgeInsets.only(bottom: bottom)),
        ],
      ),
    );

    return Scaffold(
      appBar: const OmniAppBar(title: 'Tab tài liệu'),
      body: OmniDockLayer(
        body: body,
        dock: write
            ? OmniBottomDock(
                key: const ValueKey('doc-tabs-dock'),
                action: FilledButton(
                  key: const ValueKey('doc-tabs-add'),
                  onPressed: () => _edit(context, ref, null),
                  child: const Text('Thêm tab', maxLines: 1),
                ),
              )
            : null,
      ),
    );
  }
}

/// "Thêm tab" / "Sửa tab" (artifact viec-tl-tab-sua; web
/// `CatalogTab` hộp tạo / sửa): Mã (chỉ khi thêm; `^[a-z0-9_]+$`), Tên hiển
/// thị, Thứ tự. Lưu mờ tới khi hợp lệ; 422 dưới đúng ô. Sửa: thêm dòng Xoá /
/// Ẩn (lối thay cho vuốt). Trả `true` khi người dùng chọn Xoá / Ẩn.
class _TabSheet extends ConsumerStatefulWidget {
  const _TabSheet({this.tab});

  final DocCategory? tab;

  @override
  ConsumerState<_TabSheet> createState() => _TabSheetState();
}

class _TabSheetState extends ConsumerState<_TabSheet> {
  late final _code = TextEditingController(text: widget.tab?.code ?? '');
  late final _label = TextEditingController(text: widget.tab?.label ?? '');
  late final _order = TextEditingController(
    text: widget.tab?.sortOrder?.toString() ?? '',
  );
  Map<String, String> _errors = const {};
  String? _general;
  bool _busy = false;

  bool get _create => widget.tab == null;

  @override
  void dispose() {
    _code.dispose();
    _label.dispose();
    _order.dispose();
    super.dispose();
  }

  String? get _codeError =>
      _create && _code.text.isNotEmpty ? docTabCodeError(_code.text) : null;

  bool get _valid =>
      _label.text.trim().isNotEmpty &&
      (!_create || docTabCodeError(_code.text) == null);

  Future<void> _save() async {
    if (_busy || !_valid) return;
    setState(() {
      _busy = true;
      _errors = const {};
      _general = null;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    final order = int.tryParse(_order.text.trim());
    final act = ref.read(docActionsProvider);
    try {
      if (widget.tab case final t?) {
        await act.updateTab(
          t.id,
          docTabUpdateBody(label: _label.text, order: order),
        );
        showOmniToast(null, 'Đã cập nhật', messenger: messenger);
      } else {
        await act.createTab(
          docTabCreateBody(code: _code.text, label: _label.text, order: order),
        );
        showOmniToast(null, 'Đã thêm giá trị', messenger: messenger);
      }
      navigator.pop(false);
    } on ValidationException catch (e) {
      if (!mounted) return;
      final byField = {
        for (final f in e.errors.keys) f: e.errors[f]!.firstOrNull ?? '',
      };
      setState(() {
        _busy = false;
        _errors = byField;
        _general =
            byField.keys.any(const {'code', 'label', 'sort_order'}.contains)
            ? null
            : humanError(e);
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _general = humanError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tab;
    Widget field(
      TextEditingController c, {
      required String key,
      int maxLength = 255,
      bool digits = false,
      bool enabled = true,
      String? hint,
    }) => TextField(
      key: ValueKey('doc-tab-$key'),
      controller: c,
      enabled: enabled && !_busy,
      maxLength: maxLength,
      onChanged: (_) => setState(() {}),
      keyboardType: digits ? TextInputType.number : TextInputType.text,
      inputFormatters: digits
          ? [FilteringTextInputFormatter.digitsOnly]
          : const <TextInputFormatter>[],
      style: digits ? OmniType.money : OmniType.body,
      decoration: omniBareDecoration(
        InputDecoration(counterText: '', hintText: hint),
      ),
    );

    return OmniSheetBody(
      key: const ValueKey('doc-tab-sheet'),
      header: OmniSheetHeader(title: t == null ? 'Thêm tab' : 'Sửa tab'),
      footer: FilledButton(
        key: const ValueKey('doc-tab-save'),
        onPressed: _busy || !_valid ? null : _save,
        child: const Text('Lưu', maxLines: 1),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupField(
              key: const ValueKey('doc-tab-code-field'),
              label: 'Mã',
              required: _create,
              error: _errors['code'] ?? _codeError,
              hint: _create ? 'Chữ thường, số, gạch dưới' : null,
              child: field(
                _code,
                key: 'code',
                maxLength: docTabCodeMax,
                enabled: _create,
                hint: 'vd: ho_so',
              ),
            ),
            OmniGroupField(
              key: const ValueKey('doc-tab-label-field'),
              label: 'Tên hiển thị',
              required: true,
              error: _errors['label'],
              child: field(_label, key: 'label'),
            ),
            OmniGroupField(
              key: const ValueKey('doc-tab-order-field'),
              label: 'Thứ tự',
              error: _errors['sort_order'],
              child: field(_order, key: 'order', maxLength: 6, digits: true),
            ),
          ],
        ),
        if (_general != null) WorkErrorLine(text: _general!),
        if (t != null)
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('doc-tab-remove'),
                icon: t.isSystem ? LucideIcons.eyeOff : LucideIcons.trash2,
                title: t.isSystem ? 'Ẩn tab hệ thống' : 'Xoá tab',
                destructive: true,
                onTap: _busy ? null : () => Navigator.of(context).pop(true),
              ),
            ],
          ),
      ],
    );
  }
}
