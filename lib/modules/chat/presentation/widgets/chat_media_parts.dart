import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/utils/web_url.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../domain/chat_media.dart';

/// Nền huy hiệu trên ảnh (như ô album): đen 60%, chữ / icon trắng.
const _badge = Color(0x99000000);

/// Ô ảnh / video vuông: ảnh nhỏ máy chủ dựng (`thumb_url`, không có thì bản
/// gốc); video có huy hiệu ▶ + thời lượng (nếu biết); hết hạn trên máy chủ thì
/// ảnh mờ + huy hiệu mây gạch ở góc dưới trái.
class ChatMediaTile extends StatelessWidget {
  const ChatMediaTile({
    super.key,
    required this.item,
    this.radius = 0,
    this.onTap,
    this.onLongPress,
  });

  final ChatMediaItem item;
  final double radius;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final f = item.file;
    final video = f?.isVideo ?? false;
    final expired = f?.expired ?? false;
    final src = f == null
        ? ''
        : (f.thumbUrl.isNotEmpty ? f.thumbUrl : (video ? '' : f.url));

    Widget placeholder(IconData icon) => ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Center(
        child: Icon(
          icon,
          size: OmniIconSize.md,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );

    Widget picture = src.isEmpty
        ? placeholder(video ? LucideIcons.video : LucideIcons.image)
        : Image.network(
            src,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => placeholder(LucideIcons.imageOff),
          );
    if (expired) picture = Opacity(opacity: .4, child: picture);

    final kind = video ? 'Video' : 'Ảnh';
    final when = ChatMediaFormat.day(item.createdAt);
    final label = [
      '$kind của ${item.sender}',
      if (when.isNotEmpty) when,
      if (expired) 'đã hết hạn trên máy chủ',
    ].join(', ');

    return Semantics(
      button: onTap != null,
      image: true,
      label: label,
      excludeSemantics: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Material(
          color: scheme.surfaceContainerHighest,
          child: InkWell(
            key: ValueKey('chat-media-tile-${item.id}'),
            onTap: onTap,
            onLongPress: onLongPress,
            child: Stack(
              fit: StackFit.expand,
              children: [
                picture,
                if (video)
                  Positioned(
                    right: OmniSpacing.xs,
                    bottom: OmniSpacing.xs,
                    child: Container(
                      key: const Key('chat-media-video'),
                      height: 18,
                      padding: const EdgeInsets.fromLTRB(4, 0, 6, 0),
                      decoration: BoxDecoration(
                        color: _badge,
                        borderRadius: BorderRadius.circular(OmniRadius.pill),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            LucideIcons.play,
                            size: 10,
                            color: Colors.white,
                          ),
                          if (f?.durationS case final d?) ...[
                            const SizedBox(width: 3),
                            Text(
                              ChatMediaFormat.duration(d),
                              style: OmniChatType.meta.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                                fontFeatures: OmniType.tabular,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                if (expired)
                  Positioned(
                    left: OmniSpacing.xs,
                    bottom: OmniSpacing.xs,
                    child: Container(
                      key: const Key('chat-media-expired'),
                      width: 22,
                      height: 22,
                      decoration: const BoxDecoration(
                        color: _badge,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        LucideIcons.cloudOff,
                        size: 13,
                        color: Colors.white,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Ô loại 40 bo 10 nền xám: chữ đuôi tệp ("PDF") hoặc icon liên kết.
class ChatMediaTypeBox extends StatelessWidget {
  const ChatMediaTypeBox({super.key, this.ext, this.icon});

  final String? ext;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(OmniRadius.md),
        ),
        child: icon != null
            ? Icon(icon, size: 18, color: scheme.onSurfaceVariant)
            : Text(
                (ext ?? '').isEmpty ? 'TỆP' : ext!,
                maxLines: 1,
                style: OmniChatType.meta.copyWith(
                  fontWeight: FontWeight.w700,
                  letterSpacing: .3,
                  color: scheme.onSurfaceVariant,
                ),
              ),
      ),
    );
  }
}

/// Dòng tệp / liên kết: ô loại 40 + tên (xuống dòng, KHÔNG cắt) + dòng phụ;
/// [onMore] có thì nút "⋯" 44 ở cuối.
class ChatMediaRow extends StatelessWidget {
  const ChatMediaRow({
    super.key,
    required this.leading,
    required this.title,
    required this.subtitle,
    this.subtitleIcon,
    this.dim = false,
    this.onTap,
    this.onMore,
    this.moreLabel,
  });

  final Widget leading;
  final String title;
  final String subtitle;

  /// Icon nhỏ trước dòng phụ (mây gạch: hết hạn; điện thoại: trên máy này).
  final IconData? subtitleIcon;

  /// Tên mờ (tệp đã hết hạn, không mở được).
  final bool dim;
  final VoidCallback? onTap;
  final VoidCallback? onMore;
  final String? moreLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurfaceVariant;
    final body = Semantics(
      button: onTap != null,
      label: '$title, $subtitle',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              OmniSpacing.lg,
              OmniSpacing.sm,
              onMore == null ? OmniSpacing.lg : 0,
              OmniSpacing.sm,
            ),
            child: Row(
              children: [
                leading,
                const SizedBox(width: OmniSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: OmniType.body.copyWith(
                          fontWeight: FontWeight.w500,
                          color: dim ? muted : scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: OmniSpacing.xxs),
                      Text.rich(
                        TextSpan(
                          children: [
                            if (subtitleIcon != null) ...[
                              WidgetSpan(
                                alignment: PlaceholderAlignment.middle,
                                child: Padding(
                                  padding: const EdgeInsets.only(right: 4),
                                  child: Icon(
                                    subtitleIcon,
                                    size: 13,
                                    color: muted,
                                  ),
                                ),
                              ),
                            ],
                            TextSpan(text: subtitle),
                          ],
                        ),
                        style: OmniType.caption.copyWith(color: muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (onMore == null) return body;
    return Row(
      children: [
        Expanded(child: body),
        Padding(
          padding: const EdgeInsets.only(right: OmniSpacing.xs),
          child: IconButton(
            tooltip: moreLabel ?? 'Tuỳ chọn',
            onPressed: onMore,
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            icon: Icon(
              LucideIcons.ellipsis,
              size: OmniIconSize.md,
              color: muted,
            ),
          ),
        ),
      ],
    );
  }
}

/// Dòng phụ của một tệp: "2,4 MB · Ngọc Hân · 02/12/2026"; hết hạn trên máy
/// chủ → "Đã hết hạn trên máy chủ · 02/12/2026" (+ icon mây gạch).
/// [compact] (lối vào ở Thông tin) bỏ người gửi.
(String, IconData?) chatFileSubtitle(
  ChatMediaItem item, {
  bool compact = false,
}) {
  final f = item.file!;
  final day = ChatMediaFormat.day(item.createdAt);
  if (f.expired) {
    return (
      ['Đã hết hạn trên máy chủ', day].where((s) => s.isNotEmpty).join(' · '),
      LucideIcons.cloudOff,
    );
  }
  return (
    [
      ChatMediaFormat.size(f.size),
      if (!compact) item.sender,
      day,
    ].where((s) => s.isNotEmpty).join(' · '),
    null,
  );
}

/// Dòng phụ của một liên kết: có tiêu đề thì "host/đường dẫn · người gửi ·
/// ngày", không thì "người gửi · ngày" (dòng đậm đã là địa chỉ).
String chatLinkSubtitle(ChatMediaItem item, {bool compact = false}) {
  final l = item.link!;
  final day = ChatMediaFormat.day(item.createdAt);
  final hasTitle = (l.title ?? '').isNotEmpty;
  return [
    if (hasTitle) compact ? l.host : l.address,
    if (!compact) item.sender,
    day,
  ].where((s) => s.isNotEmpty).join(' · ');
}

/// Mở bản gốc của tệp (trình xem / trình duyệt ngoài lo tải về). Hết hạn →
/// báo, không mở.
Future<void> openChatMediaFile(BuildContext context, ChatMediaItem item) async {
  final f = item.file;
  if (f == null) return;
  if (!f.openable) {
    showOmniToast(
      context,
      f.expired ? 'Tệp đã hết hạn trên máy chủ' : 'Chưa mở được tệp này',
    );
    return;
  }
  await _launch(context, f.url);
}

/// Mở liên kết bằng trình duyệt ngoài.
Future<void> openChatMediaLink(BuildContext context, ChatMediaItem item) async {
  final l = item.link;
  if (l == null) return;
  await _launch(context, l.url);
}

Future<void> _launch(BuildContext context, String raw) async {
  final uri = webUriOrNull(raw);
  var opened = false;
  if (uri != null) {
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on PlatformException {
      opened = false;
    }
  }
  if (!opened && context.mounted) {
    showOmniToast(context, 'Không mở được. Vui lòng thử lại.');
  }
}

/// Chép địa chỉ vào bộ nhớ tạm.
Future<void> copyChatMediaLink(BuildContext context, String url) async {
  await Clipboard.setData(ClipboardData(text: url));
  if (context.mounted) showOmniToast(context, 'Đã chép liên kết');
}

/// Một thao tác trong sheet "⋯" của một phần tử.
enum ChatMediaAction { goTo, open, save, copy }

/// Sheet "⋯": Đi tới tin nhắn + thao tác hợp loại (tệp: Lưu về máy khi còn
/// bản gốc; liên kết: Mở, Chép liên kết; ảnh: Lưu ảnh).
Future<ChatMediaAction?> showChatMediaActions(
  BuildContext context,
  ChatMediaItem item,
) {
  final f = item.file;
  final title = item.link?.label ?? f?.name ?? '';
  return showOmniSheet<ChatMediaAction>(
    context: context,
    builder: (sheet) => OmniSheetBody(
      header: OmniSheetHeader(title: title),
      children: [
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const Key('chat-media-goto'),
              icon: LucideIcons.messageSquare,
              title: 'Đi tới tin nhắn',
              onTap: () => Navigator.of(sheet).pop(ChatMediaAction.goTo),
            ),
            if (item.link != null) ...[
              OmniGroupRow(
                key: const Key('chat-media-open'),
                icon: LucideIcons.externalLink,
                title: 'Mở trong trình duyệt',
                onTap: () => Navigator.of(sheet).pop(ChatMediaAction.open),
              ),
              OmniGroupRow(
                key: const Key('chat-media-copy'),
                icon: LucideIcons.copy,
                title: 'Chép liên kết',
                onTap: () => Navigator.of(sheet).pop(ChatMediaAction.copy),
              ),
            ],
            if (f != null && f.openable)
              OmniGroupRow(
                key: const Key('chat-media-save'),
                icon: LucideIcons.download,
                title: f.mime.startsWith('image/') ? 'Lưu ảnh' : 'Lưu về máy',
                onTap: () => Navigator.of(sheet).pop(ChatMediaAction.save),
              ),
          ],
        ),
      ],
    ),
  );
}
