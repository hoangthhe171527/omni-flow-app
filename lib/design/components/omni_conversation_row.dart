import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../platform/omni_motion_scope.dart';
import '../tokens/tokens.dart';
import 'omni_pills.dart';
import 'omni_top_bar.dart';

/// Một dòng hội thoại dùng chung cho Hộp thư và Nhắn tin (duyệt 26/11/2026,
/// rà soát mục 9; Nhắn tin CN-0 30/11/2026):
///
///   ● [avatar] Tên ..................... 📌 🔕 giờ
///              [nhãn] tin cuối ............. [phụ]
///
/// Chưa đọc = MỘT chấm đỏ đầu dòng + tên và dòng xem trước đậm (không số).
/// Màn tự dựng [leading] (avatar, có chấm trực tuyến của [OmniAvatar]) và các
/// ô phụ ([previewLeading], [previewTrailing]); dòng chỉ lo bố cục, chấm chưa
/// đọc, giờ, và các tiền tố "Nháp:" / "Đang soạn…".
///
/// Bấm giữ: [onPeek] (giữ 450ms, dòng co nhẹ để báo "sắp mở"). Việc của vuốt
/// (Ghim, Tắt TB) đưa vào [semanticActions] để có lối một chạm cho trình đọc
/// màn hình.
class OmniConversationRow extends StatefulWidget {
  const OmniConversationRow({
    super.key,
    required this.title,
    required this.preview,
    required this.stamp,
    required this.leading,
    required this.onTap,
    this.unread = false,
    this.muted = false,
    this.pinned = false,
    this.attention = false,
    this.stampTooltip,
    this.previewLeading,
    this.previewTrailing,
    this.draft = false,
    this.typing = false,
    this.mentioned = false,
    this.onPeek,
    this.selected = false,
    this.selectionMode = false,
    this.semanticActions = const {},
  });

  /// Thời gian giữ để mở xem trước.
  static const peekDelay = Duration(milliseconds: 450);

  final String title;

  /// Tin cuối (đã kèm "Bạn: " / "Lan: " nếu màn muốn).
  final String preview;
  final String stamp;
  final Widget leading;
  final VoidCallback onTap;
  final bool unread;
  final bool muted;

  /// Ghim: biểu tượng ghim cạnh giờ (Nhắn tin). Hộp thư gom ghim thành nhóm
  /// riêng nên không bật.
  final bool pinned;

  /// Khẩn / quá hạn: giờ đỏ "cần chú ý".
  final bool attention;
  final String? stampTooltip;
  final Widget? previewLeading;
  final Widget? previewTrailing;

  /// [preview] là nháp của tôi: tiền tố "Nháp:" đỏ.
  final bool draft;

  /// Có người đang soạn: thay dòng xem trước bằng "Đang soạn…" nghiêng.
  final bool typing;

  /// Tin cuối nhắc tôi: tiền tố "@Bạn" đỏ đậm.
  final bool mentioned;
  final VoidCallback? onPeek;
  final bool selected;
  final bool selectionMode;
  final Map<CustomSemanticsAction, VoidCallback> semanticActions;

  @override
  State<OmniConversationRow> createState() => _OmniConversationRowState();
}

class _OmniConversationRowState extends State<OmniConversationRow> {
  bool _holding = false;
  Timer? _pressTimer;

  @override
  void dispose() {
    _pressTimer?.cancel();
    super.dispose();
  }

  void _setHolding(bool value) {
    _pressTimer?.cancel();
    _pressTimer = null;
    if (value) {
      // Chỉ co sau kPressTimeout: chạm lướt qua (cuộn) không làm dòng giật.
      _pressTimer = Timer(kPressTimeout, () {
        if (mounted) setState(() => _holding = true);
      });
    } else if (_holding && mounted) {
      setState(() => _holding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final unread = widget.unread;
    final motion = OmniMotion.enabled(context);

    Widget row = Material(
      // Chọn nhiều: dòng đã chọn không tô nền — avatar đổi thành dấu ✓ kính.
      color: scheme.surface,
      child: RawGestureDetector(
        gestures: {
          if (widget.onPeek != null && !widget.selectionMode)
            LongPressGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<
                  LongPressGestureRecognizer
                >(
                  () => LongPressGestureRecognizer(
                    duration: OmniConversationRow.peekDelay,
                  ),
                  (r) => r
                    ..onLongPressDown = ((_) => _setHolding(true))
                    ..onLongPressCancel = (() => _setHolding(false))
                    ..onLongPress = () {
                      _setHolding(false);
                      HapticFeedback.selectionClick();
                      widget.onPeek!();
                    },
                ),
        },
        child: AnimatedScale(
          scale: motion && _holding ? .965 : 1,
          duration: motion
              ? (_holding
                    ? OmniConversationRow.peekDelay
                    : const Duration(milliseconds: 200))
              : Duration.zero,
          curve: OmniCurves.standard,
          child: InkWell(
            onTap: widget.onTap,
            child: Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 11, 14, 11),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      if (widget.selectionMode && !widget.selected) ...[
                        Icon(LucideIcons.circle, color: scheme.outline),
                        const SizedBox(width: OmniSpacing.md),
                      ] else if (widget.selectionMode) ...[
                        // Giữ lề của dòng chưa chọn để avatar không nhảy.
                        const SizedBox(width: 24 + OmniSpacing.md),
                      ],
                      if (widget.selectionMode && widget.selected)
                        Semantics(
                          label: 'Đã chọn',
                          child: OmniGlassCircle(
                            child: Icon(
                              LucideIcons.check,
                              color: scheme.primary,
                            ),
                          ),
                        )
                      else
                        widget.leading,
                      const SizedBox(width: 12),
                      Expanded(child: _body(context, unread)),
                    ],
                  ),
                ),
                // Chưa đọc: một chấm đỏ ở mép trái, ngang giữa dòng.
                if (unread && !widget.selectionMode)
                  const Positioned(
                    left: 6,
                    top: 0,
                    bottom: 0,
                    child: Center(child: OmniUnreadDot(size: 8, ring: false)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (widget.semanticActions.isNotEmpty) {
      row = Semantics(
        customSemanticsActions: widget.semanticActions,
        child: row,
      );
    }
    return row;
  }

  Widget _body(BuildContext context, bool unread) {
    final scheme = Theme.of(context).colorScheme;
    final ink = OmniColors.byBrightness(
      context,
      OmniColors.ink,
      scheme.onSurface,
    );
    final muted = OmniColors.byBrightness(
      context,
      OmniColors.mutedForeground,
      scheme.onSurfaceVariant,
    );
    final attention = widget.attention;
    final stampColor = attention ? OmniColors.attentionOf(context) : muted;
    final stamp = Text(
      widget.stamp,
      style: OmniType.micro.copyWith(
        color: stampColor,
        fontWeight: attention ? FontWeight.w600 : FontWeight.w500,
        fontFeatures: OmniType.tabular,
      ),
    );
    final red = OmniColors.dangerTextOf(context);
    final previewStyle = OmniType.chip.copyWith(
      color: unread ? ink : muted,
      fontWeight: unread ? FontWeight.w600 : FontWeight.w400,
    );

    Widget marker(IconData icon, String label) => Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Semantics(
        label: label,
        // Nút riêng: InkWell của dòng không nuốt vào nhãn gộp.
        container: true,
        excludeSemantics: true,
        child: Icon(icon, size: 14, color: muted),
      ),
    );

    final Widget previewText;
    if (widget.typing) {
      previewText = Text(
        'Đang soạn…',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: OmniType.chip.copyWith(
          color: muted,
          fontStyle: FontStyle.italic,
        ),
      );
    } else {
      final text = widget.preview.isEmpty ? 'Chưa có tin nhắn' : widget.preview;
      previewText = Text.rich(
        TextSpan(
          children: [
            if (widget.draft)
              TextSpan(
                text: 'Nháp: ',
                style: previewStyle.copyWith(
                  color: red,
                  fontWeight: FontWeight.w600,
                ),
              )
            else if (widget.mentioned)
              TextSpan(
                text: '@Bạn ',
                style: previewStyle.copyWith(
                  color: red,
                  fontWeight: FontWeight.w700,
                ),
              ),
            TextSpan(text: text),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: previewStyle,
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: OmniType.listTitle.copyWith(
                  color: ink,
                  fontWeight: unread ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 6),
            if (widget.pinned) marker(LucideIcons.pin, 'Đã ghim'),
            if (widget.muted) marker(LucideIcons.bellOff, 'Đã tắt thông báo'),
            if (widget.stampTooltip != null)
              Tooltip(message: widget.stampTooltip!, child: stamp)
            else
              stamp,
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            if (widget.previewLeading != null) ...[
              widget.previewLeading!,
              const SizedBox(width: 6),
            ],
            Expanded(child: previewText),
            if (widget.previewTrailing != null) ...[
              const SizedBox(width: 8),
              widget.previewTrailing!,
            ],
          ],
        ),
      ],
    );
  }
}
