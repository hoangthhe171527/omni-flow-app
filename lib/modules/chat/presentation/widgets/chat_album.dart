import 'dart:io';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/tokens/tokens.dart';
import '../../domain/chat_models.dart';

/// Ô của album theo bố cục (duyệt 02/12/2026, `nhieu-anh.html` mục 1). Toạ độ
/// tính theo bề rộng album [width]; khe giữa ô 2.
class ChatAlbumCell {
  const ChatAlbumCell(this.rect, this.index);

  final Rect rect;

  /// Chỉ số trong danh sách ảnh / video của tin.
  final int index;
}

/// Bố cục album [count] ô trên bề rộng [width]:
/// 1 = một ô 4:3 · 2 = 2 cột · 3 = 1 lớn trái + 2 nhỏ · 4 = 2×2 ·
/// 5 = 2 trên + 3 dưới · 6 = 3×2 · 7–10 = 6 ô, ô cuối phủ "+N".
({List<ChatAlbumCell> cells, Size size}) chatAlbumLayout(
  int count, {
  double width = ChatAlbum.width,
}) {
  const gap = ChatAlbum.gap;
  final half = (width - gap) / 2;
  final third = (width - gap * 2) / 3;
  Rect r(double l, double t, double w, double h) => Rect.fromLTWH(l, t, w, h);
  final cells = <Rect>[];
  switch (count) {
    case <= 0:
      break;
    case 1:
      cells.add(r(0, 0, width, width * 3 / 4));
    case 2:
      cells.addAll([r(0, 0, half, half), r(half + gap, 0, half, half)]);
    case 3:
      cells.addAll([
        r(0, 0, half, half * 2 + gap),
        r(half + gap, 0, half, half),
        r(half + gap, half + gap, half, half),
      ]);
    case 4:
      for (var i = 0; i < 4; i++) {
        cells.add(
          r((i % 2) * (half + gap), (i ~/ 2) * (half + gap), half, half),
        );
      }
    case 5:
      cells.addAll([r(0, 0, half, half), r(half + gap, 0, half, half)]);
      for (var i = 0; i < 3; i++) {
        cells.add(r(i * (third + gap), half + gap, third, third));
      }
    default:
      for (var i = 0; i < 6; i++) {
        cells.add(
          r((i % 3) * (third + gap), (i ~/ 3) * (third + gap), third, third),
        );
      }
  }
  final height = cells.isEmpty
      ? 0.0
      : cells.map((c) => c.bottom).reduce((a, b) => a > b ? a : b);
  return (
    cells: [for (var i = 0; i < cells.length; i++) ChatAlbumCell(cells[i], i)],
    size: Size(width, height),
  );
}

/// Nhiều ảnh / video trong MỘT tin → một album lưới bo chung 18, ô cách 2,
/// rộng 260. Video có huy hiệu ▶ (+ thời lượng nếu biết). Trạng thái từng ô:
/// đang tải (thanh tiến độ), chờ, lỗi ("Thử lại" — chỉ tải lại tệp đó, cùng
/// `client_message_id`), hết hạn (mờ + mây gạch, vẫn hiện ảnh nhỏ).
class ChatAlbum extends StatelessWidget {
  const ChatAlbum({
    super.key,
    required this.media,
    required this.outbound,
    this.tail = false,
    this.onOpen,
    this.onRetry,
  });

  static const double width = 260;
  static const double gap = 2;
  static const double radius = 18;

  final List<ChatAttachment> media;
  final bool outbound;

  /// Album là phần cuối của bong bóng cuối cụm: góc đuôi bo 6.
  final bool tail;
  final void Function(int index)? onOpen;
  final void Function(ChatAttachment attachment)? onRetry;

  @override
  Widget build(BuildContext context) {
    final layout = chatAlbumLayout(media.length);
    final n = media.length;
    const round = Radius.circular(radius);
    final tailR = Radius.circular(tail ? 6 : radius);
    final scaler = MediaQuery.textScalerOf(context);
    return Semantics(
      container: true,
      label: 'Album $n ${media.every((m) => m.isVideo) ? 'video' : 'ảnh'}',
      child: ClipRRect(
        key: const Key('chat-album'),
        borderRadius: BorderRadius.only(
          topLeft: round,
          topRight: round,
          bottomLeft: outbound ? round : tailR,
          bottomRight: outbound ? tailR : round,
        ),
        child: SizedBox.fromSize(
          size: layout.size,
          child: MediaQuery(
            // Chữ trên ô (+N, Thử lại) không phóng theo cỡ chữ hệ thống quá
            // ô: ô cố định theo bề rộng album.
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: scaler.clamp(maxScaleFactor: 1.15)),
            child: Stack(
              children: [
                for (final cell in layout.cells)
                  Positioned.fromRect(
                    rect: cell.rect,
                    child: _AlbumTile(
                      key: ValueKey('chat-album-tile-${cell.index}'),
                      attachment: media[cell.index],
                      index: cell.index,
                      total: n,
                      cellWidth: cell.rect.width,
                      more: n > 6 && cell.index == 5 ? n - 5 : 0,
                      onOpen: onOpen == null ? null : () => onOpen!(cell.index),
                      onRetry: onRetry == null
                          ? null
                          : () => onRetry!(media[cell.index]),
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

class _AlbumTile extends StatelessWidget {
  const _AlbumTile({
    super.key,
    required this.attachment,
    required this.index,
    required this.total,
    required this.more,
    required this.cellWidth,
    this.onOpen,
    this.onRetry,
  });

  final ChatAttachment attachment;
  final int index;
  final int total;
  final int more;
  final double cellWidth;
  final VoidCallback? onOpen;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final a = attachment;
    final phase = a.phase;
    final failed = phase == ChatUploadPhase.failed;
    final busy =
        phase == ChatUploadPhase.uploading || phase == ChatUploadPhase.waiting;
    final expired = a.expired;
    final narrow = cellWidth < 110;

    Widget placeholder(IconData icon) => ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Center(child: Icon(icon, color: scheme.onSurfaceVariant)),
    );

    Widget picture;
    final local = a.localPath;
    final remote = a.isVideo || expired
        ? a.thumbUrl
        : (a.url.isNotEmpty ? a.url : a.thumbUrl);
    if (remote.isNotEmpty) {
      picture = Image.network(
        remote,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => placeholder(LucideIcons.imageOff),
      );
    } else if (local != null && local.isNotEmpty && !a.isVideo) {
      picture = Image.file(
        File(local),
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => placeholder(LucideIcons.image),
      );
    } else {
      picture = a.isVideo
          ? const ColoredBox(color: Color(0xFF1C1C1E))
          : placeholder(LucideIcons.image);
    }
    if (expired) {
      picture = Opacity(opacity: .45, child: picture);
    } else if (failed) {
      picture = Opacity(opacity: .3, child: picture);
    } else if (busy) {
      picture = Opacity(opacity: .5, child: picture);
    }

    const badge = Color(0x99000000);
    final overlays = <Widget>[
      if (a.isVideo && more == 0)
        Positioned(
          right: 6,
          bottom: 6,
          child: Container(
            key: const Key('chat-album-video'),
            height: 20,
            padding: const EdgeInsets.fromLTRB(5, 0, 7, 0),
            decoration: BoxDecoration(
              color: badge,
              borderRadius: BorderRadius.circular(999),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(LucideIcons.play, size: 10, color: Colors.white),
                SizedBox(width: 3),
                Text(
                  'Video',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      if (phase == ChatUploadPhase.uploading)
        Positioned(
          left: 10,
          right: 10,
          bottom: 10,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              key: const Key('chat-album-progress'),
              value: a.progress,
              minHeight: 4,
              color: Colors.white,
              backgroundColor: Colors.white.withValues(alpha: .45),
            ),
          ),
        ),
      if (failed)
        Center(
          child: Material(
            color: badge,
            shape: const StadiumBorder(),
            child: InkWell(
              key: const Key('chat-album-retry'),
              customBorder: const StadiumBorder(),
              onTap: onRetry,
              // Ô nhỏ (3 cột, 85px) không đủ chỗ chữ: chỉ còn icon trong
              // vòng 44; trình đọc màn hình vẫn đọc "Thử lại".
              child: Semantics(
                button: true,
                label: 'Thử lại',
                excludeSemantics: true,
                child: SizedBox(
                  height: 44,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: narrow ? 15 : 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          LucideIcons.rotateCw,
                          size: 14,
                          color: Colors.white,
                        ),
                        if (!narrow) ...[
                          const SizedBox(width: 5),
                          const Flexible(
                            child: Text(
                              'Thử lại',
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.fade,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      if (expired)
        Center(
          child: Container(
            key: const Key('chat-album-expired'),
            width: 32,
            height: 32,
            decoration: const BoxDecoration(
              color: badge,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              LucideIcons.cloudOff,
              size: 16,
              color: Colors.white,
            ),
          ),
        ),
      if (more > 0)
        Positioned.fill(
          child: ColoredBox(
            color: const Color(0x80000000),
            child: Center(
              child: Text(
                '+$more',
                key: const Key('chat-album-more'),
                style: OmniType.title.copyWith(
                  fontSize: 24,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ),
    ];

    final kind = a.isVideo ? 'Video' : 'Ảnh';
    final state = expired
        ? ', đã hết hạn'
        : failed
        ? ', tải lỗi'
        : busy
        ? ', đang tải'
        : '';
    final canOpen = !busy && !failed && !expired && onOpen != null;
    return Semantics(
      button: canOpen,
      image: true,
      label: more > 0
          ? '$kind ${index + 1} trên $total, còn $more'
          : '$kind ${index + 1} trên $total$state',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: canOpen ? onOpen : null,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(
              color: failed
                  ? OmniColors.dangerSoftOf(context)
                  : scheme.surfaceContainerHighest,
            ),
            picture,
            ...overlays,
          ],
        ),
      ),
    );
  }
}
