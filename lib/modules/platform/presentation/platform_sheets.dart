import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/platform_providers.dart';
import '../domain/platform_models.dart';

// ─── Chọn công ty để sao lưu ────────────────────────────────────────────────

/// "Tạo sao lưu": tìm + chọn một công ty. Trả về công ty đã chọn.
Future<PlatformTenant?> showPickTenantSheet(BuildContext context) =>
    showOmniSheet<PlatformTenant>(
      context: context,
      builder: (_) => const _PickTenantSheet(),
    );

class _PickTenantSheet extends ConsumerStatefulWidget {
  const _PickTenantSheet();

  @override
  ConsumerState<_PickTenantSheet> createState() => _PickTenantSheetState();
}

class _PickTenantSheetState extends ConsumerState<_PickTenantSheet> {
  String _q = '';
  late Future<PlatformList<PlatformTenant>> _page = _load();

  Future<PlatformList<PlatformTenant>> _load() =>
      ref.read(platformActionsProvider).searchTenants(_q);

  @override
  Widget build(BuildContext context) {
    return OmniSheetBody(
      header: const OmniSheetHeader(
        title: 'Tạo sao lưu',
        subtitle: 'Chạy nền, thường xong trong vài phút',
      ),
      children: [
        OmniSearchField(
          key: const ValueKey('platform-pick-search'),
          hint: 'Tìm công ty',
          flat: true,
          onChanged: (v) => setState(() {
            _q = v.trim();
            _page = _load();
          }),
        ),
        const SizedBox(height: OmniGroupSection.sheetGap),
        FutureBuilder<PlatformList<PlatformTenant>>(
          future: _page,
          builder: (context, snap) {
            if (snap.hasError) {
              return OmniEmptyState(
                compact: true,
                icon: LucideIcons.circleAlert,
                tone: OmniEmptyTone.neutral,
                title: 'Không tải được danh sách công ty',
                actionLabel: 'Thử lại',
                onAction: () => setState(() => _page = _load()),
              );
            }
            final rows = snap.data?.items;
            if (rows == null) {
              return const OmniSkeletonList(count: 4, height: 52);
            }
            if (rows.isEmpty) {
              return const OmniEmptyState(
                compact: true,
                tone: OmniEmptyTone.neutral,
                title: 'Không có công ty khớp',
              );
            }
            return OmniGroupSection(
              dividerIndent: 14,
              children: [
                for (final t in rows)
                  OmniGroupRow(
                    key: ValueKey('platform-pick-${t.id}'),
                    title: t.name,
                    subtitle: t.code,
                    onTap: () => Navigator.of(context).pop(t),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

// ─── Xoá công ty (gõ để xác nhận) ───────────────────────────────────────────

/// Mức hệ quả cao: gõ đúng tên công ty mới bấm được. Trả về true khi máy chủ
/// đã nhận (sao lưu rồi xoá chạy nền).
Future<bool?> showDeleteTenantSheet(
  BuildContext context, {
  required PlatformTenant tenant,
}) => showOmniSheet<bool>(
  context: context,
  guardInput: true,
  builder: (_) => _DeleteTenantSheet(tenant: tenant),
);

class _DeleteTenantSheet extends ConsumerStatefulWidget {
  const _DeleteTenantSheet({required this.tenant});

  final PlatformTenant tenant;

  @override
  ConsumerState<_DeleteTenantSheet> createState() => _DeleteTenantSheetState();
}

class _DeleteTenantSheetState extends ConsumerState<_DeleteTenantSheet> {
  final _name = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _matches => _name.text.trim() == widget.tenant.name.trim();

  Future<void> _delete() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(platformActionsProvider)
          .deleteTenant(widget.tenant.id, _name.text.trim());
      HapticFeedback.mediumImpact();
      if (mounted) Navigator.of(context).pop(true);
    } on AppException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tenant;
    final scheme = Theme.of(context).colorScheme;
    final size = t.lastBackup?.sizeBytes;
    final point = OmniType.body.copyWith(color: scheme.onSurface, height: 1.45);
    Widget bullet(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('•  ', style: point),
          Expanded(child: Text(text, style: point)),
        ],
      ),
    );
    return OmniSheetBody(
      header: OmniSheetHeader(title: 'Xoá công ty?', subtitle: t.name),
      footer: FilledButton(
        key: const ValueKey('platform-delete-confirm'),
        // Phá huỷ không là nút chính: đỏ nhạt, không xanh đặc.
        style: FilledButton.styleFrom(
          backgroundColor: OmniColors.dangerSoftOf(context),
          foregroundColor: OmniColors.dangerTextOf(context),
        ),
        onPressed: _matches && !_busy ? _delete : null,
        child: Text(_busy ? 'Đang gửi…' : 'Sao lưu rồi xoá'),
      ),
      children: [
        bullet(
          'Sao lưu toàn bộ trước'
          '${size != null ? ' (≈ ${PlatformFormat.mb(size)})' : ''}, '
          'giữ 90 ngày, rồi mới xoá.',
        ),
        bullet(
          '${PlatformFormat.number(t.memberCount)} thành viên rời công ty; '
          'mọi đơn, kho, hội thoại bị xoá.',
        ),
        bullet('Tài khoản của thành viên vẫn còn.'),
        const SizedBox(height: OmniGroupSection.sheetGap),
        OmniField(
          label: 'Gõ ${t.name} để xác nhận',
          error: _error,
          child: TextField(
            key: const ValueKey('platform-delete-name'),
            controller: _name,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(hintText: t.name),
          ),
        ),
      ],
    );
  }
}

// ─── Mật khẩu tạm (hiện một lần) ────────────────────────────────────────────

/// Mật khẩu tạm hiện MỘT lần: không ✕, chạm nền / vuốt xuống không đóng
/// (PopScope chặn `maybePop`); "Tôi đã lưu" là lối đóng duy nhất.
Future<void> showTemporaryPasswordSheet(
  BuildContext context, {
  required String name,
  required String password,
}) => showOmniSheet<void>(
  context: context,
  guardInput: true,
  builder: (_) => _TemporaryPasswordSheet(name: name, password: password),
);

class _TemporaryPasswordSheet extends StatefulWidget {
  const _TemporaryPasswordSheet({required this.name, required this.password});

  final String name;
  final String password;

  @override
  State<_TemporaryPasswordSheet> createState() =>
      _TemporaryPasswordSheetState();
}

class _TemporaryPasswordSheetState extends State<_TemporaryPasswordSheet> {
  bool _copied = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: false,
      child: OmniSheetBody(
        header: OmniSheetHeader(
          title: 'Mật khẩu tạm',
          subtitle: widget.name,
          close: false,
        ),
        footer: FilledButton(
          key: const ValueKey('platform-temp-saved'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Tôi đã lưu'),
        ),
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
              child: Row(
                children: [
                  Expanded(
                    child: SelectableText(
                      widget.password,
                      key: const ValueKey('platform-temp-password'),
                      style: OmniType.section.copyWith(
                        // Font app + số cùng độ rộng (iOS không có họ 'monospace').
                        fontFeatures: OmniType.tabular,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    key: const ValueKey('platform-temp-copy'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(44, 44),
                    ),
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: widget.password),
                      );
                      HapticFeedback.selectionClick();
                      if (mounted) setState(() => _copied = true);
                    },
                    icon: Icon(
                      _copied ? LucideIcons.check : LucideIcons.copy,
                      size: OmniIconSize.sm,
                    ),
                    label: Text(_copied ? 'Đã chép' : 'Sao chép'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: OmniGroupSection.sheetGap),
          const OmniBanner(
            tone: OmniBannerTone.warning,
            message: 'Lưu ngay — đóng là không xem lại được.',
          ),
          const SizedBox(height: OmniSpacing.sm),
          Text(
            'Mọi phiên cũ đã đăng xuất; người dùng đổi mật khẩu ở lần đăng '
            'nhập tới.',
            style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
