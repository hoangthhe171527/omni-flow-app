import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/utils/avatar_url.dart';
import '../../core/utils/formatters.dart';
import '../platform/omni_motion_scope.dart';
import '../tokens/tokens.dart';

/// Circular avatar with a NEUTRAL initials fallback: grey surface, secondary
/// text — the same for everyone (`SPrinciples.dc.html` §7). Colour per name
/// was decoration; colour in this app speaks only of state and primary action.
///
/// Fallback is the norm, not the exception: most Zalo/Facebook contacts reach us
/// without a usable avatar URL, so initials must look intentional rather than
/// broken.
class OmniAvatar extends StatelessWidget {
  const OmniAvatar({
    super.key,
    required this.name,
    this.imageUrl,
    this.size = 44,
    this.online = false,
    this.badge,
    this.borderRadius,
  });

  final String name;
  final String? imageUrl;
  final double size;
  final bool online;

  /// Small overlay at the bottom-right — the channel dot on inbox rows.
  final Widget? badge;

  /// Bo góc vuông thay cho hình tròn (dòng hội thoại GĐ3: 38px bo 6).
  final double? borderRadius;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final surface = dark
        ? OmniColors.darkAvatarSurface
        : OmniColors.avatarSurface;
    final ink = dark
        ? OmniColors.darkAvatarForeground
        : OmniColors.avatarForeground;
    final resolvedImageUrl = resolveAvatarUrl(imageUrl);
    final fallback = Text(
      Formatters.initials(name),
      style: OmniType.micro.copyWith(
        color: ink,
        fontSize: size * 0.34,
        fontWeight: FontWeight.w600,
      ),
    );
    final motion = OmniMotion.of(context);
    final avatar = Container(
      width: size,
      height: size,
      decoration: borderRadius == null
          ? BoxDecoration(shape: BoxShape.circle, color: surface)
          : BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(borderRadius!),
            ),
      alignment: Alignment.center,
      child: resolvedImageUrl != null
          ? ClipRRect(
              borderRadius: BorderRadius.circular(borderRadius ?? size),
              // Bộ nhớ đệm ĐĨA, không chỉ bộ nhớ: cùng một khuôn mặt hiện ở
              // mười chỗ, và `Image.network` tải lại nó mỗi lần bị đẩy khỏi
              // bộ nhớ đệm — ngoài xưởng sóng yếu là những vòng tròn trống.
              child: CachedNetworkImage(
                imageUrl: resolvedImageUrl,
                width: size,
                height: size,
                fit: BoxFit.cover,
                // Giải mã ở ĐÚNG cỡ vẽ. Avatar Zalo là 640×640 và thẻ việc vẽ
                // nó ở 24dp: giải mã cỡ gốc là 1,6 MB bitmap cho một vòng
                // tròn 72 điểm ảnh, nhân với hai người trên mỗi thẻ của một
                // danh sách 30 việc. Chỉ khoá chiều rộng — đặt cả hai chiều
                // là bóp một ảnh không vuông thành hình vuông trước khi cắt.
                memCacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                    .round(),
                fadeInDuration: motion.fast,
                fadeOutDuration: motion.fast,
                // Chữ tắt đứng chỗ trong lúc tải: cùng màu, cùng cỡ, nên ảnh
                // tới thì chỉ có khuôn mặt thay vào — không nhảy, không trống.
                placeholderFadeInDuration: Duration.zero,
                placeholder: (_, _) => fallback,
                // Android can reject an expired platform URL or an unavailable
                // mirror. Never leave a blank circle when that happens.
                errorWidget: (_, _, _) => fallback,
              ),
            )
          : fallback,
    );

    if (!online && badge == null) return avatar;

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          avatar,
          if (online)
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                width: size * 0.26,
                height: size * 0.26,
                decoration: BoxDecoration(
                  color: OmniColors.successMarkOf(context),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Theme.of(context).colorScheme.surface,
                    width: 2,
                  ),
                ),
              ),
            ),
          if (badge != null) Positioned(right: -2, bottom: -2, child: badge!),
        ],
      ),
    );
  }
}

/// Two overlapping avatars — how a group thread reads at a glance in the list.
class OmniGroupAvatar extends StatelessWidget {
  const OmniGroupAvatar({super.key, required this.names, this.size = 44});

  final List<String> names;
  final double size;

  @override
  Widget build(BuildContext context) {
    final visible = names.take(2).toList();
    if (visible.isEmpty) {
      return OmniAvatar(name: 'Nhóm', size: size);
    }
    final small = size * 0.66;

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            child: OmniAvatar(name: visible.first, size: small),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Theme.of(context).colorScheme.surface,
                  width: 2,
                ),
              ),
              child: OmniAvatar(
                name: visible.length > 1 ? visible[1] : 'Nhóm',
                size: small,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Avatar nhóm hai vòng chữ cái chồng nhau (Nhắn tin, CN-0): mỗi vòng một
/// chữ đầu tên gọi, chữ ≥ 11 từ cỡ 36 — đọc được hơn [OmniGroupAvatar] (hai
/// chữ tắt trong vòng 0.66).
class OmniLetterPairAvatar extends StatelessWidget {
  const OmniLetterPairAvatar({
    super.key,
    required this.letters,
    required this.size,
    required this.label,
  });

  final List<String> letters;
  final double size;
  final String label;

  @override
  Widget build(BuildContext context) {
    final small = size * .68;
    final surface = OmniColors.byBrightness(
      context,
      OmniColors.avatarSurface,
      OmniColors.darkAvatarSurface,
    );
    final ink = OmniColors.byBrightness(
      context,
      OmniColors.avatarForeground,
      OmniColors.darkForeground,
    );
    Widget dot(String letter) => Container(
      width: small,
      height: small,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: surface,
        shape: BoxShape.circle,
        border: Border.all(
          color: Theme.of(context).colorScheme.surface,
          width: 2,
        ),
      ),
      child: Text(
        letter,
        textScaler: TextScaler.noScaling,
        style: OmniType.micro.copyWith(
          fontSize: (small * .46).clamp(11, 20),
          fontWeight: FontWeight.w600,
          color: ink,
          height: 1,
        ),
      ),
    );
    return Semantics(
      label: 'Nhóm $label',
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          children: [
            Positioned(left: 0, top: 0, child: dot(letters[0])),
            Positioned(right: 0, bottom: 0, child: dot(letters[1])),
          ],
        ),
      ),
    );
  }
}
