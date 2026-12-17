import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../inventory/inventory.dart';
import '../../application/order_notes_providers.dart';
import '../../domain/order_note.dart';

/// API `StoreOrderNoteRequest`: độ dài tối đa của một ghi chú.
const _maxLength = 2000;

/// "Ghi chú nội bộ" của đơn (artifact đợt 4, duyệt 17/12/2026): cũ trên mới
/// dưới, ô viết ngay dưới ghi chú mới nhất.
class OrderNotesSection extends ConsumerWidget {
  const OrderNotesSection({
    super.key,
    required this.orderId,
    required this.canWrite,
  });

  final String orderId;

  /// Đơn đã gộp chỉ còn đọc.
  final bool canWrite;

  Future<void> _older(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(orderNotesProvider(orderId).notifier).loadOlder();
    } catch (e) {
      if (context.mounted) InvUi.toast(context, InvUi.error(e));
    }
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, OrderNote n) async {
    final ok = await showOmniConfirm(
      context: context,
      title: 'Xoá ghi chú?',
      message: n.body,
      confirmLabel: 'Xoá',
      cancelLabel: 'Giữ lại',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    try {
      await ref.read(orderNotesProvider(orderId).notifier).remove(n.id);
    } catch (e) {
      if (context.mounted) InvUi.toast(context, InvUi.error(e));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = orderNotesProvider(orderId);
    final res = ref.watch(provider);
    final notes = res.valueOrNull;
    if (notes == null) {
      return res.hasError
          ? OmniErrorView(
              error: InvUi.error(res.error!),
              onRetry: () => ref.invalidate(provider),
            )
          : const InvSkeleton(count: 1);
    }
    if (notes.rows.isEmpty && !canWrite) return const SizedBox.shrink();
    return OmniGroupSection(
      key: const ValueKey('order-notes'),
      title: 'Ghi chú nội bộ',
      dividerIndent: 14,
      children: [
        if (notes.next != null)
          OmniGroupRow.add(
            key: const ValueKey('order-notes-older'),
            icon: LucideIcons.chevronUp,
            title: 'Xem ghi chú cũ hơn',
            onTap: () => _older(context, ref),
          ),
        for (final n in notes.rows.reversed)
          _NoteRow(
            key: ValueKey('order-note-${n.id}'),
            note: n,
            onRemove: n.mine && !n.deleted
                ? () => _remove(context, ref, n)
                : null,
          ),
        if (canWrite) _Composer(orderId: orderId),
      ],
    );
  }
}

class _NoteRow extends StatelessWidget {
  const _NoteRow({super.key, required this.note, this.onRemove});

  final OrderNote note;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final n = note;
    final scheme = Theme.of(context).colorScheme;
    final muted = OmniType.caption.copyWith(color: scheme.onSurfaceVariant);
    return Padding(
      padding: EdgeInsets.fromLTRB(14, 10, onRemove == null ? 14 : 2, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      n.author,
                      style: OmniType.bodyStrong.copyWith(
                        color: scheme.onSurface,
                      ),
                    ),
                    Text(
                      [
                        if (n.at case final at?)
                          '${Formatters.dayMonth(at)} ${Formatters.time(at)}',
                        if (n.fromOrderCode case final code?) 'Từ $code',
                      ].join(' · '),
                      style: muted,
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                if (n.deleted)
                  Text('Đã xoá', style: muted)
                else
                  Text.rich(
                    TextSpan(
                      children: [
                        for (final m in n.mentions)
                          TextSpan(
                            text: '@${m.name} ',
                            style: TextStyle(
                              color: scheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        TextSpan(text: n.body),
                      ],
                    ),
                    style: OmniType.body.copyWith(color: scheme.onSurface),
                  ),
              ],
            ),
          ),
          if (onRemove != null)
            IconButton(
              key: ValueKey('order-note-remove-${n.id}'),
              tooltip: 'Xoá ghi chú',
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              icon: Icon(
                LucideIcons.trash2,
                size: OmniIconSize.sm,
                color: scheme.onSurfaceVariant,
              ),
              onPressed: onRemove,
            ),
        ],
      ),
    );
  }
}

class _Composer extends ConsumerStatefulWidget {
  const _Composer({required this.orderId});

  final String orderId;

  @override
  ConsumerState<_Composer> createState() => _ComposerState();
}

class _ComposerState extends ConsumerState<_Composer> {
  final _text = TextEditingController();
  final _mentions = <String>{};
  bool _sending = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final skipped = await ref
          .read(orderNotesProvider(widget.orderId).notifier)
          .add(body, _mentions.toList());
      if (!mounted) return;
      _text.clear();
      _mentions.clear();
      if (skipped.isNotEmpty) {
        InvUi.toast(
          context,
          'Không báo được cho ${skipped.map((p) => p.name).join(', ')}: '
          'không xem được đơn này.',
        );
      }
    } catch (e) {
      // Giữ chữ và người đã chọn để gửi lại.
      if (mounted) InvUi.toast(context, InvUi.error(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final people =
        ref.watch(orderNotePeopleProvider(widget.orderId)).valueOrNull ??
        const <NotePerson>[];
    return Column(
      children: [
        if (people.isNotEmpty)
          SizedBox(
            height: 56,
            child: ListView.separated(
              key: const ValueKey('order-note-people'),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
              itemCount: people.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final p = people[i];
                final on = _mentions.contains(p.id);
                return OmniChoicePill(
                  key: ValueKey('order-note-mention-${p.id}'),
                  label: '@${p.name}',
                  selected: on,
                  onTap: () => setState(
                    () => on ? _mentions.remove(p.id) : _mentions.add(p.id),
                  ),
                );
              },
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 2, 0),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('order-note-text'),
                  controller: _text,
                  minLines: 1,
                  maxLines: 5,
                  maxLength: _maxLength,
                  buildCounter:
                      (
                        _, {
                        required currentLength,
                        required isFocused,
                        maxLength,
                      }) => null,
                  textCapitalization: TextCapitalization.sentences,
                  style: OmniType.body.copyWith(color: scheme.onSurface),
                  decoration: omniBareDecoration(
                    const InputDecoration(hintText: 'Viết ghi chú'),
                  ),
                ),
              ),
              ListenableBuilder(
                listenable: _text,
                builder: (context, _) => IconButton(
                  key: const ValueKey('order-note-send'),
                  tooltip: 'Gửi ghi chú',
                  constraints: const BoxConstraints.tightFor(
                    width: 48,
                    height: 48,
                  ),
                  color: scheme.primary,
                  icon: const Icon(
                    LucideIcons.sendHorizontal,
                    size: OmniIconSize.md,
                  ),
                  onPressed: _sending || _text.text.trim().isEmpty
                      ? null
                      : _send,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
