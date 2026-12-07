import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../application/platform_providers.dart';
import '../domain/platform_models.dart';
import '../platform_module.dart';
import 'platform_sheets.dart';

/// Chi tiết tài khoản (artifact app 07/12/2026): công ty + chức danh ở mọi
/// công ty; nhóm Bảo mật (mật khẩu tạm, đăng xuất mọi phiên, khoá) nói rõ hệ
/// quả dưới nhóm. Chính mình và quản trị tổng khác không có nhóm này.
class AccountDetailPage extends ConsumerWidget {
  const AccountDetailPage({super.key, required this.userId});

  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(platformUserProvider(userId));
    final u = value.valueOrNull;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: OmniAppBar(
        title: u?.fullName ?? 'Tài khoản',
        subtitle: u?.status.label,
        showAccount: false,
        fallbackBack: () => context.goNamed(
          PlatformModule.home,
          queryParameters: const {'tab': 'accounts'},
        ),
      ),
      body: OmniAsyncView<PlatformUser>(
        value: value,
        onRetry: () => ref.invalidate(platformUserProvider(userId)),
        loading: const OmniSkeletonList(count: 6, height: 52),
        data: (u) => _Body(user: u),
      ),
    );
  }
}

class _Body extends ConsumerStatefulWidget {
  const _Body({required this.user});

  final PlatformUser user;

  @override
  ConsumerState<_Body> createState() => _BodyState();
}

class _BodyState extends ConsumerState<_Body> {
  bool _busy = false;

  Future<T?> _guard<T>(Future<T> Function(PlatformActions api) action) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _busy = true);
    try {
      final result = await action(ref.read(platformActionsProvider));
      return result;
    } on AppException catch (e) {
      showOmniToast(null, e.message, messenger: messenger, persist: true);
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _sessions =>
      '${PlatformFormat.number(widget.user.activeSessions)} phiên';

  Future<void> _temporaryPassword() async {
    final u = widget.user;
    final ok = await showOmniConfirm(
      context: context,
      title: 'Đặt mật khẩu tạm cho ${u.fullName}?',
      message:
          'Đăng xuất $_sessions đang mở; người dùng phải đổi mật khẩu ở lần '
          'đăng nhập tới.',
      confirmLabel: 'Tạo mật khẩu tạm',
    );
    if (!ok || !mounted) return;
    final password = await _guard((api) => api.temporaryPassword(u.id));
    if (password == null || password.isEmpty || !mounted) return;
    await showTemporaryPasswordSheet(
      context,
      name: u.fullName,
      password: password,
    );
  }

  Future<void> _logoutAll() async {
    final u = widget.user;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final ok = await showOmniConfirm(
      context: context,
      title: 'Đăng xuất mọi phiên của ${u.fullName}?',
      message:
          '$_sessions đang mở bị đăng xuất ngay; người dùng đăng nhập '
          'lại được.',
      confirmLabel: 'Đăng xuất mọi phiên',
    );
    if (!ok || !mounted) return;
    final n = await _guard((api) => api.logoutAll(u.id));
    if (n != null) {
      showOmniToast(
        null,
        'Đã đăng xuất ${PlatformFormat.number(n)} phiên',
        messenger: messenger,
      );
    }
  }

  Future<void> _lock() async {
    final u = widget.user;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final ok = await showOmniConfirm(
      context: context,
      title: 'Khoá tài khoản ${u.fullName}?',
      message:
          'Đăng xuất $_sessions ngay, không đăng nhập được ở mọi công '
          'ty tới khi mở khoá.',
      confirmLabel: 'Khoá tài khoản',
      destructive: true,
    );
    if (!ok || !mounted) return;
    if (await _guard((api) => api.lockUser(u.id).then((_) => true)) == true) {
      showOmniToast(null, 'Đã khoá ${u.fullName}', messenger: messenger);
    }
  }

  Future<void> _unlock() async {
    final u = widget.user;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (await _guard((api) => api.unlockUser(u.id).then((_) => true)) == true) {
      showOmniToast(null, 'Đã mở khoá ${u.fullName}', messenger: messenger);
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.user;
    final me = ref.watch(sessionProvider.select((s) => s.user?.id));
    final self = u.id == me;
    final protected = self || u.isPlatformAdmin;
    final locked = u.status == UserStatus.suspended;
    final scheme = Theme.of(context).colorScheme;

    return ListView(
      key: const ValueKey('platform-account-detail'),
      padding: const EdgeInsets.fromLTRB(
        OmniSpacing.lg,
        OmniSpacing.sm,
        OmniSpacing.lg,
        OmniSpacing.bottomSafe,
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 16,
          children: [
            OmniGroupRow(title: 'Email', value: u.email, chevron: false),
            if (u.phone != null)
              OmniGroupRow(title: 'Điện thoại', value: u.phone, chevron: false),
            OmniGroupRow(
              title: 'Đăng nhập bằng',
              value: u.signInLabel,
              chevron: false,
            ),
            OmniGroupRow(
              title: 'Đăng nhập cuối',
              value: '${PlatformFormat.ago(u.lastUsedAt)} · $_sessions',
              chevron: false,
            ),
            OmniGroupRow(
              title: 'Tạo lúc',
              value: Formatters.date(u.createdAt),
              chevron: false,
            ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.gap),
        OmniGroupSection(
          title: 'Công ty',
          trailingTitle: Text(
            PlatformFormat.number(u.companies.length),
            style: OmniType.caption.copyWith(
              color: scheme.onSurfaceVariant,
              fontFeatures: OmniType.tabular,
            ),
          ),
          dividerIndent: 16,
          children: [
            if (u.companies.isEmpty)
              const OmniGroupRow(
                title: 'Không thuộc công ty nào',
                chevron: false,
              ),
            for (final c in u.companies)
              OmniGroupRow(title: c.name, value: c.jobTitle, chevron: false),
          ],
        ),
        const SizedBox(height: OmniGroupSection.gap),
        if (protected)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: OmniSpacing.lg),
            child: Text(
              self
                  ? 'Đây là tài khoản của bạn.'
                  : 'Quản trị tổng không khoá được ở đây — đổi danh sách '
                        'quản trị tổng trên máy chủ.',
              key: const ValueKey('platform-account-protected'),
              style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
            ),
          )
        else
          OmniGroupSection(
            title: 'Bảo mật',
            dividerIndent: 16,
            footer: locked
                ? 'Mở khoá: người dùng đăng nhập lại được.'
                : 'Khoá: đăng xuất $_sessions ngay, không đăng nhập được ở '
                      'mọi công ty.',
            children: [
              OmniGroupRow(
                key: const ValueKey('platform-account-temp'),
                icon: LucideIcons.keyRound,
                title: 'Đặt mật khẩu tạm',
                accent: true,
                chevron: false,
                onTap: _busy ? null : _temporaryPassword,
              ),
              OmniGroupRow(
                key: const ValueKey('platform-account-logout'),
                icon: LucideIcons.logOut,
                title: 'Đăng xuất mọi phiên',
                accent: true,
                chevron: false,
                onTap: _busy ? null : _logoutAll,
              ),
              if (locked)
                OmniGroupRow(
                  key: const ValueKey('platform-account-unlock'),
                  icon: LucideIcons.lockOpen,
                  title: 'Mở khoá',
                  accent: true,
                  chevron: false,
                  onTap: _busy ? null : _unlock,
                )
              else
                OmniGroupRow(
                  key: const ValueKey('platform-account-lock'),
                  icon: LucideIcons.ban,
                  title: 'Khoá tài khoản',
                  destructive: true,
                  chevron: false,
                  onTap: _busy ? null : _lock,
                ),
            ],
          ),
      ],
    );
  }
}
