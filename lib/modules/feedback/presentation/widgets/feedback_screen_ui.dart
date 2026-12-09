import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/nav/screen_menu.dart';
import '../../../../core/search/omni_fold.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../domain/feedback_screen.dart';

/// Ô màu của ứng dụng (cùng ô của ngăn chức năng, do tầng app cắm vào
/// [ScreenMenu.appIcon]); không có thì ô icon xám.
class FeedbackAppTile extends StatelessWidget {
  const FeedbackAppTile({
    super.key,
    required this.menu,
    required this.appKey,
    this.size = 28,
  });

  final ScreenMenu menu;
  final String appKey;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child:
        menu.appIcon?.call(appKey, size) ??
        OmniIconTile(LucideIcons.layoutGrid),
  );
}

/// Một dòng "Nhãn · giá trị ✕" của sheet Gửi góp ý (artifact: dòng Màn hình
/// hiện đường menu, ✕ để bỏ; dòng Bản ghi khi báo từ màn đang mở). Giá trị
/// canh phải, tối đa 2 dòng; ✕ vùng chạm 44. [error] (422) nằm ngay dưới dòng.
class FeedbackValueRow extends StatelessWidget {
  const FeedbackValueRow({
    super.key,
    required this.title,
    required this.text,
    this.lead,
    this.onTap,
    this.onClear,
    this.clearLabel,
    this.clearKey,
    this.error,
  });

  final String title;
  final String text;
  final Widget? lead;
  final VoidCallback? onTap;
  final VoidCallback? onClear;
  final String? clearLabel;
  final Key? clearKey;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final danger = OmniColors.dangerTextOf(context);
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, 4, onClear == null ? 14 : 2, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Text(
                  title,
                  style: OmniType.body.copyWith(
                    fontWeight: FontWeight.w500,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(width: OmniSpacing.md),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: OmniSpacing.sm,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (lead case final l?) ...[
                          l,
                          const SizedBox(width: OmniSpacing.sm),
                        ],
                        Flexible(
                          child: Text(
                            text,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.right,
                            style: OmniType.rowBody.copyWith(
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (onClear case final clear?)
                  Semantics(
                    button: true,
                    label: clearLabel ?? 'Bỏ $title',
                    excludeSemantics: true,
                    child: GestureDetector(
                      key: clearKey,
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        clear();
                      },
                      child: SizedBox.square(
                        dimension: 44,
                        child: Icon(
                          LucideIcons.x,
                          size: 18,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            if (error case final err? when err.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  err,
                  style: OmniType.caption.copyWith(color: danger),
                ),
              ),
          ],
        ),
      ),
    );
    if (onTap == null) {
      return Semantics(label: '$title: $text', child: row);
    }
    return Semantics(
      button: true,
      label: '$title: $text',
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap!();
        },
        child: row,
      ),
    );
  }
}

/// "Chọn màn" trong cùng khay Gửi góp ý (artifact § App › Chọn màn, duyệt
/// 09/12/2026) — MỘT cột, đẩy vào trong khay:
///
/// - Gốc: ô tìm; Gần đây (màn vừa mở ở ngăn chức năng); Ứng dụng (số màn,
///   chạm để vào); "Khác / không rõ màn".
/// - Trong một ứng dụng: "Cả <ứng dụng>" rồi các nhóm của menu.
/// - Gõ tìm: màn khớp mọi ứng dụng, dòng phụ "Ứng dụng › Nhóm".
///
/// Chọn là xong (về trang chính), không có nút Xong.
class FeedbackScreenPicker extends StatelessWidget {
  const FeedbackScreenPicker({
    super.key,
    required this.menu,
    required this.pick,
    required this.app,
    required this.query,
    required this.backLabel,
    required this.onQuery,
    required this.onOpenApp,
    required this.onPick,
    required this.onBack,
  });

  final ScreenMenu menu;
  final FeedbackScreenPick? pick;

  /// Ứng dụng đang mở trong bộ chọn; null = trang gốc.
  final String? app;
  final String query;

  /// Tên trang chính (nút ‹ của trang gốc): "Gửi góp ý" / "Sửa góp ý".
  final String backLabel;
  final ValueChanged<String> onQuery;
  final ValueChanged<String?> onOpenApp;
  final ValueChanged<FeedbackScreenPick> onPick;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final open = menu.app(app);
    if (open != null) return _appPage(context, open);
    final q = query.trim();
    return OmniSheetBody(
      fill: true,
      header: OmniSheetHeader(
        title: 'Chọn màn',
        closeButton: OmniSheetBackButton(
          key: const ValueKey('feedback-screen-back'),
          label: backLabel,
          onPressed: onBack,
        ),
      ),
      children: [
        OmniSearchField(
          key: const ValueKey('feedback-screen-search'),
          fieldKey: const ValueKey('feedback-screen-search-field'),
          hint: 'Tìm màn: lô hàng, sổ quỹ…',
          initialValue: query,
          debounce: Duration.zero,
          onChanged: onQuery,
        ),
        if (q.isEmpty) ..._browse(context) else ..._results(context, q),
      ],
    );
  }

  Widget _otherRow() => OmniGroupRow(
    key: const ValueKey('feedback-screen-other'),
    icon: LucideIcons.info,
    title: feedbackOtherScreenLabel,
    trailing: FeedbackCheck(on: pick is PickScreenOther),
    onTap: () => onPick(const PickScreenOther()),
  );

  String _where(ScreenMenuApp a, ScreenMenuItem i) =>
      [a.name, ?i.section].join(feedbackScreenSeparator);

  Widget _itemRow(ScreenMenuApp a, ScreenMenuItem i, {required String key}) =>
      OmniGroupRow(
        key: ValueKey(key),
        leading: FeedbackAppTile(menu: menu, appKey: a.key),
        title: i.label,
        subtitle: _where(a, i),
        trailing: FeedbackCheck(on: pick == PickScreenItem(a.key, i.key)),
        onTap: () => onPick(PickScreenItem(a.key, i.key)),
      );

  List<Widget> _browse(BuildContext context) {
    final recent = [
      for (final r in menu.recent)
        if ((menu.app(r.app), menu.item(r.app, r.item)) case (
          final a?,
          final i?,
        ))
          _itemRow(a, i, key: 'feedback-screen-recent-${a.key}-${i.key}'),
    ];
    final loading =
        menu.status == ScreenMenuStatus.loading && menu.apps.isEmpty;
    return [
      if (menu.status == ScreenMenuStatus.error)
        OmniBanner(
          key: const ValueKey('feedback-screen-load-error'),
          tone: OmniBannerTone.warning,
          message: 'Không tải được danh sách màn.',
          actionLabel: menu.retry == null ? null : 'Thử lại',
          onAction: menu.retry,
        ),
      if (recent.isNotEmpty)
        OmniGroupSection(
          key: const ValueKey('feedback-screen-recent'),
          title: 'Gần đây',
          children: recent,
        ),
      if (loading)
        const OmniSkeletonList(count: 5, height: 48, inline: true)
      else
        OmniGroupSection(
          key: const ValueKey('feedback-screen-apps'),
          title: 'Ứng dụng',
          footer: menu.apps.isEmpty && menu.status == ScreenMenuStatus.ready
              ? 'Menu của bạn chưa có màn nào.'
              : null,
          children: [
            for (final a in menu.apps)
              OmniGroupRow(
                key: ValueKey('feedback-screen-app-${a.key}'),
                leading: FeedbackAppTile(menu: menu, appKey: a.key),
                title: a.name,
                value: '${a.items.length}',
                semanticsLabel: '${a.name}, ${a.items.length} màn',
                onTap: () => onOpenApp(a.key),
              ),
            _otherRow(),
          ],
        ),
    ];
  }

  List<Widget> _results(BuildContext context, String q) {
    final rows = [
      for (final a in menu.apps)
        for (final i in a.items)
          if (omniMatchesAny([i.label, i.section], q))
            _itemRow(a, i, key: 'feedback-screen-hit-${a.key}-${i.key}'),
    ];
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return [
      if (rows.isEmpty)
        Padding(
          key: const ValueKey('feedback-screen-no-match'),
          padding: const EdgeInsets.symmetric(vertical: OmniSpacing.lg),
          child: Text(
            'Không thấy màn nào.',
            textAlign: TextAlign.center,
            style: OmniType.rowBody.copyWith(color: muted),
          ),
        )
      else
        OmniGroupSection(
          key: const ValueKey('feedback-screen-hits'),
          title: '${rows.length} màn khớp',
          footer: 'Chỉ hiện màn bạn được xem.',
          children: rows,
        ),
      OmniGroupSection(children: [_otherRow()]),
    ];
  }

  Widget _appPage(BuildContext context, ScreenMenuApp a) => OmniSheetBody(
    fill: true,
    header: OmniSheetHeader(
      title: a.name,
      closeButton: OmniSheetBackButton(
        key: const ValueKey('feedback-screen-back'),
        label: 'Chọn màn',
        onPressed: () => onOpenApp(null),
      ),
    ),
    children: [
      OmniGroupSection(
        dividerIndent: 14,
        children: [
          OmniGroupRow(
            key: ValueKey('feedback-screen-whole-${a.key}'),
            title: 'Cả ${a.name}',
            subtitle: 'Không rõ màn nào',
            trailing: FeedbackCheck(on: pick == PickScreenApp(a.key)),
            onTap: () => onPick(PickScreenApp(a.key)),
          ),
        ],
      ),
      for (final s in a.sections)
        OmniGroupSection(
          key: ValueKey('feedback-screen-section-${a.key}-${s.key}'),
          title: s.label,
          dividerIndent: 14,
          children: [
            for (final i in s.items)
              OmniGroupRow(
                key: ValueKey('feedback-screen-item-${a.key}-${i.key}'),
                title: i.label,
                trailing: FeedbackCheck(
                  on: pick == PickScreenItem(a.key, i.key),
                ),
                onTap: () => onPick(PickScreenItem(a.key, i.key)),
              ),
          ],
        ),
    ],
  );
}

/// Dấu ✓ của dòng đang chọn trong bộ chọn màn — MỰC (D12: mực = đang chọn,
/// xanh = hành động); chọn là xong, không mũi tên.
class FeedbackCheck extends StatelessWidget {
  const FeedbackCheck({super.key, required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: on,
    child: SizedBox.square(
      dimension: 20,
      child: on
          ? Icon(
              LucideIcons.check,
              size: 20,
              color: Theme.of(context).colorScheme.onSurface,
            )
          : null,
    ),
  );
}
