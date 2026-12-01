import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../platform/omni_motion_scope.dart';
import '../tokens/tokens.dart';
import 'omni_glass.dart';

/// Một mục trong menu bấm giữ tin.
class MessageActionItem {
  const MessageActionItem({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
}

/// Mép trên của bong bóng nổi theo bản mẫu (`Thread.dc.html`), thu lại khi màn
/// thấp để menu vẫn nằm gọn.
const _bubbleTop = 260.0;
const _menuWidth = 220.0;
const _rowHeight = 44.0;

Color _ink(BuildContext context) => OmniColors.byBrightness(
  context,
  OmniColors.ink,
  Theme.of(context).colorScheme.onSurface,
);

/// Sáu cảm xúc nội bộ trên thanh của menu bấm giữ (`Thread.dc.html`). Đều
/// ngoài ASCII — đúng luật `emoji` của `POST …/team-reactions`.
const kTeamReactionChoices = ['👍', '❤️', '😂', '😮', '🙏', '✅'];

/// Bấm giữ một tin → lớp mờ + (thanh cảm xúc) + bong bóng nổi lên + menu kính
/// bên dưới.
///
/// Thanh cảm xúc chỉ hiện khi có [onReact]: đó là cảm xúc NỘI BỘ của đội
/// (`team_reactions`), không gửi cho khách. Chọn một emoji thì đóng hộp rồi
/// gọi [onReact]; [myReaction] (emoji tôi đang thả) có nền nhấn — chọn lại nó
/// là bỏ.
///
/// [onMore] (Nhắn tin — cảm xúc tự do): thêm nút "+" cuối thanh; chạm thì
/// đóng hộp rồi gọi [onMore] (mở bảng emoji đầy đủ).
Future<void> showMessageActions({
  required BuildContext context,
  required Widget bubble,
  required bool outbound,
  required List<MessageActionItem> items,
  String? myReaction,
  ValueChanged<String>? onReact,
  VoidCallback? onMore,
  List<String> reactionChoices = kTeamReactionChoices,
}) {
  final motion = OmniMotion.enabled(context);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Đóng menu tin nhắn',
    barrierColor: OmniColors.ink.withValues(alpha: .35),
    transitionDuration: motion
        ? const Duration(milliseconds: 400)
        : Duration.zero,
    pageBuilder: (dialogContext, _, _) => _MessageActionsOverlay(
      bubble: bubble,
      outbound: outbound,
      items: items,
      onSelected: (item) {
        Navigator.pop(dialogContext);
        item.onTap();
      },
      myReaction: myReaction,
      reactionChoices: reactionChoices,
      onReact: onReact == null
          ? null
          : (emoji) {
              Navigator.pop(dialogContext);
              onReact(emoji);
            },
      onMore: onMore == null
          ? null
          : () {
              Navigator.pop(dialogContext);
              onMore();
            },
    ),
    transitionBuilder: (context, animation, _, child) {
      if (!motion) return child;
      // Độ mờ đi đường thẳng (phải nằm trong 0..1); chỉ độ co dùng đường cong
      // "nảy" cubic-bezier(.2,1.1,.3,1).
      return FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: .88, end: 1).animate(
            CurvedAnimation(
              parent: animation,
              curve: const Cubic(.2, 1.1, .3, 1),
            ),
          ),
          alignment: Alignment(outbound ? .6 : -.6, -.3),
          child: child,
        ),
      );
    },
  );
}

class _MessageActionsOverlay extends StatelessWidget {
  const _MessageActionsOverlay({
    required this.bubble,
    required this.outbound,
    required this.items,
    required this.onSelected,
    this.myReaction,
    this.onReact,
    this.onMore,
    this.reactionChoices = kTeamReactionChoices,
  });

  final List<String> reactionChoices;
  final Widget bubble;
  final bool outbound;
  final List<MessageActionItem> items;
  final ValueChanged<MessageActionItem> onSelected;
  final String? myReaction;
  final ValueChanged<String>? onReact;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    final top = math.min(_bubbleTop, height * .22);
    final dark = Theme.of(context).brightness == Brightness.dark;

    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          Positioned.fill(
            // Bọc NGOÀI vùng cuộn: vùng cuộn phủ cả màn nên nuốt chạm trước cả
            // rào chắn của route; bấm vào khoảng trống phải tự đóng.
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(context).maybePop(),
              child: SafeArea(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(8, top, 8, 16),
                  child: Column(
                    crossAxisAlignment: outbound
                        ? CrossAxisAlignment.end
                        : CrossAxisAlignment.start,
                    children: [
                      if (onReact != null) ...[
                        _ReactionBar(
                          choices: reactionChoices,
                          selected: myReaction,
                          onPick: onReact!,
                          onMore: onMore,
                        ),
                        const SizedBox(height: 8),
                      ],
                      // Bong bóng chỉ để nhìn: chạm vào nó không mở ảnh hay liên
                      // kết phía sau lớp mờ.
                      ExcludeSemantics(
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: [
                                BoxShadow(
                                  color: OmniColors.ink.withValues(
                                    alpha: dark ? .45 : .24,
                                  ),
                                  offset: const Offset(0, 14),
                                  blurRadius: 34,
                                ),
                              ],
                            ),
                            child: bubble,
                          ),
                        ),
                      ),
                      if (items.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: _GlassMenu(
                            items: items,
                            onSelected: onSelected,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Thanh 6 cảm xúc trên bong bóng nổi: khung bo 24, nền trắng .92 (tối:
/// `surfaceContainerHigh` .92), mỗi nút 44×44 (bản mẫu 36 — guard vùng chạm
/// thắng). Các nút "nảy" vào lệch nhau 30ms (`pop .35s`), tắt khi giảm chuyển
/// động.
class _ReactionBar extends StatefulWidget {
  const _ReactionBar({
    required this.choices,
    required this.selected,
    required this.onPick,
    this.onMore,
  });

  final List<String> choices;

  final String? selected;
  final ValueChanged<String> onPick;
  final VoidCallback? onMore;

  @override
  State<_ReactionBar> createState() => _ReactionBarState();
}

class _ReactionBarState extends State<_ReactionBar>
    with SingleTickerProviderStateMixin {
  static const _pop = Duration(milliseconds: 350);
  static const _stagger = Duration(milliseconds: 30);
  static const _curve = Cubic(.2, .8, .2, 1);

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _pop + _stagger * (widget.choices.length - 1),
  );
  bool _started = false;

  // Dựng một lần: CurvedAnimation tự gắn listener vào controller.
  late final _scales = [
    for (var i = 0; i < widget.choices.length; i++) _scaleAt(i),
  ];
  late final _opacities = [
    for (var i = 0; i < widget.choices.length; i++) _opacityAt(i),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (OmniMotion.enabled(context)) {
      _controller.forward();
    } else {
      _controller.value = 1;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// `pop`: 0% ×.4 mờ → 70% ×1.1 → 100% ×1.
  Animation<double> _scaleAt(int index) {
    final total = _controller.duration!.inMilliseconds;
    final start = (_stagger * index).inMilliseconds / total;
    final end = (_stagger * index + _pop).inMilliseconds / total;
    return TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: .4, end: 1.1), weight: 70),
      TweenSequenceItem(tween: Tween(begin: 1.1, end: 1.0), weight: 30),
    ]).animate(
      CurvedAnimation(
        parent: _controller,
        curve: Interval(start, end, curve: _curve),
      ),
    );
  }

  Animation<double> _opacityAt(int index) {
    final total = _controller.duration!.inMilliseconds;
    final start = (_stagger * index).inMilliseconds / total;
    final end = (_stagger * index + _pop * .7).inMilliseconds / total;
    return CurvedAnimation(
      parent: _controller,
      curve: Interval(start, end, curve: Curves.easeOut),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selectedBg = OmniGlass.selectionOf(context);
    return OmniGlass(
      opaque: true,
      radius: 999,
      padding: const EdgeInsets.all(4),
      child: Material(
        type: MaterialType.transparency,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < widget.choices.length; i++) ...[
              if (i > 0) const SizedBox(width: 2),
              FadeTransition(
                opacity: _opacities[i],
                child: ScaleTransition(
                  scale: _scales[i],
                  child: _ReactionButton(
                    emoji: widget.choices[i],
                    selected: widget.choices[i] == widget.selected,
                    selectedColor: selectedBg,
                    onTap: () => widget.onPick(widget.choices[i]),
                  ),
                ),
              ),
            ],
            if (widget.onMore != null) ...[
              const SizedBox(width: 2),
              _MoreReactionsButton(onTap: widget.onMore!),
            ],
          ],
        ),
      ),
    );
  }
}

class _ReactionButton extends StatelessWidget {
  const _ReactionButton({
    required this.emoji,
    required this.selected,
    required this.selectedColor,
    required this.onTap,
  });

  final String emoji;
  final bool selected;
  final Color selectedColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: selected ? 'Bỏ cảm xúc $emoji' : 'Thả cảm xúc $emoji',
      // excludeSemantics bỏ cả hành động chạm của con: khai lại ở đây.
      onTap: onTap,
      excludeSemantics: true,
      child: InkResponse(
        key: ValueKey('reaction-choice-$emoji'),
        onTap: onTap,
        radius: 22,
        child: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? selectedColor : null,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Text(emoji, style: OmniChatType.reaction),
        ),
      ),
    );
  }
}

/// Nút "+" cuối thanh cảm xúc: ô tròn 40 nền xám nhạt (vùng chạm 44).
class _MoreReactionsButton extends StatelessWidget {
  const _MoreReactionsButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: 'Thêm cảm xúc khác',
      onTap: onTap,
      excludeSemantics: true,
      child: InkResponse(
        key: const ValueKey('reaction-more'),
        onTap: onTap,
        radius: 22,
        child: SizedBox.square(
          dimension: 44,
          child: Center(
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                shape: BoxShape.circle,
              ),
              child: Icon(
                LucideIcons.plus,
                size: 22,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassMenu extends StatelessWidget {
  const _GlassMenu({required this.items, required this.onSelected});

  final List<MessageActionItem> items;
  final ValueChanged<MessageActionItem> onSelected;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: _menuWidth,
      // Menu đang mở: nền đặc, bo 16 (bớt kính mờ 26/11/2026).
      child: OmniGlass(
        opaque: true,
        radius: 16,
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0)
                  Padding(
                    padding: const EdgeInsets.only(left: 16),
                    child: ColoredBox(
                      color: OmniColors.byBrightness(
                        context,
                        OmniColors.border,
                        OmniColors.darkBorder,
                      ),
                      child: const SizedBox(
                        height: 0.5,
                        width: double.infinity,
                      ),
                    ),
                  ),
                InkWell(
                  onTap: () => onSelected(items[i]),
                  child: SizedBox(
                    height: _rowHeight,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              items[i].label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: OmniType.body.copyWith(
                                color: _ink(context),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          Icon(items[i].icon, size: 18, color: _ink(context)),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
