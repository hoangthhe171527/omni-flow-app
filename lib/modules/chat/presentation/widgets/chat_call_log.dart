import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/utils/formatters.dart';
import '../../../../design/tokens/tokens.dart';
import '../../domain/call_log.dart';
import '../../domain/chat_models.dart';

/// Dòng nhật ký cuộc gọi trong luồng (tin `kind=call`, thiết kế "Gọi thoại"
/// mục 3): thẻ nhỏ phía người gọi — icon chiều gọi + "Cuộc gọi thoại · 3:42" /
/// "Cuộc gọi nhỡ" (đỏ) / "Không trả lời"… + giờ, dưới là "Gọi lại". Chạm cả
/// thẻ = gọi lại. [onCallBack] null (cờ gọi tắt, đang trong cuộc gọi khác) →
/// chỉ còn dòng chữ.
class ChatCallLogLine extends StatelessWidget {
  const ChatCallLogLine({
    super.key,
    required this.message,
    required this.myId,
    this.onCallBack,
  });

  final ChatMessage message;
  final String? myId;
  final VoidCallback? onCallBack;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final v = callLogView(message.call, myId);
    final red = OmniColors.dangerTextOf(context);
    final ink = v.danger ? red : scheme.onSurface;
    final sub = v.durationS != null
        ? formatCallDuration(v.durationS!)
        : Formatters.time(message.createdAt);
    final icon = v.danger
        ? LucideIcons.phoneMissed
        : v.outbound
        ? LucideIcons.phoneOutgoing
        : LucideIcons.phoneIncoming;
    final fill = OmniColors.byBrightness(
      context,
      OmniColors.muted,
      OmniColors.darkMuted,
    );

    final card = Material(
      color: fill,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onCallBack,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: v.danger
                          ? OmniColors.dangerSoftOf(context)
                          : scheme.surface,
                    ),
                    child: Icon(icon, size: 18, color: v.danger ? red : ink),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          v.label,
                          key: const Key('chat-call-log-label'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: OmniType.bodySm.copyWith(
                            fontWeight: FontWeight.w600,
                            color: ink,
                            height: 1.25,
                          ),
                        ),
                        if (sub.isNotEmpty)
                          Text(
                            sub,
                            style: OmniChatType.meta.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (onCallBack != null) ...[
              Divider(height: .5, thickness: .5, color: scheme.outlineVariant),
              SizedBox(
                height: 40,
                child: Center(
                  child: Text(
                    'Gọi lại',
                    style: OmniType.bodySm.copyWith(
                      fontWeight: FontWeight.w600,
                      color: OmniColors.byBrightness(
                        context,
                        scheme.primary,
                        const Color(0xFF5E9BFF),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Align(
        alignment: v.outbound ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 200, maxWidth: 260),
          child: Semantics(
            button: onCallBack != null,
            label: onCallBack != null ? '${v.preview}. Gọi lại' : v.preview,
            excludeSemantics: true,
            child: card,
          ),
        ),
      ),
    );
  }
}
