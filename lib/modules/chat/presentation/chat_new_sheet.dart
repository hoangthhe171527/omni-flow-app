import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/chat_providers.dart';
import '../application/chat_rooms_controller.dart';
import '../domain/chat_format.dart';
import '../domain/chat_models.dart';

/// Số người phải chọn (ngoài mình) để tạo nhóm — dưới mức này nút khoá.
const chatMinGroupPicks = 2;

/// Sheet "Nhắn tin mới": chạm một người → mở 1-1 ngay; dòng đầu "Nhóm mới"
/// đổi nội dung sheet thành chọn nhiều (tên nhóm, chip người đã chọn, nút
/// "Tạo nhóm · N người" ghim đáy). Trả phòng vừa mở / vừa tạo.
Future<ChatRoom?> showChatNewSheet(
  BuildContext context, {
  bool group = false,
}) => showOmniSheet<ChatRoom>(
  context: context,
  expand: true,
  showDragHandle: true,
  builder: (_) => _ChatPickerSheet(mode: group ? _Mode.group : _Mode.direct),
);

/// Sheet "Thêm người" của nhóm: trả id những người đã chọn.
Future<List<String>?> showChatAddMembersSheet(
  BuildContext context, {
  required Set<String> exclude,
}) => showOmniSheet<List<String>>(
  context: context,
  expand: true,
  showDragHandle: true,
  builder: (_) => _ChatPickerSheet(mode: _Mode.add, exclude: exclude),
);

enum _Mode { direct, group, add }

class _ChatPickerSheet extends ConsumerStatefulWidget {
  const _ChatPickerSheet({required this.mode, this.exclude = const {}});

  final _Mode mode;
  final Set<String> exclude;

  @override
  ConsumerState<_ChatPickerSheet> createState() => _ChatPickerSheetState();
}

class _ChatPickerSheetState extends ConsumerState<_ChatPickerSheet> {
  late _Mode _mode = widget.mode;
  String _query = '';
  final _picked = <String, ChatPerson>{};
  final _name = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _togglePick(ChatPerson p) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_picked.remove(p.id) == null) _picked[p.id] = p;
    });
  }

  Future<void> _openDirect(ChatPerson p) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final room = await ref.read(chatRoomActionsProvider).openDirect(p.id);
      if (mounted) Navigator.of(context).pop(room);
    } on AppException catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showOmniToast(context, humanError(e));
      }
    }
  }

  Future<void> _createGroup() async {
    if (_busy || _picked.length < chatMinGroupPicks) return;
    setState(() => _busy = true);
    final typed = _name.text.trim();
    // Tên nhóm tuỳ chọn: bỏ trống thì ghép tên gọi của người đã chọn.
    final name = typed.isNotEmpty
        ? typed
        : _picked.values.map((p) => ChatFormat.shortName(p.name)).join(', ');
    try {
      final room = await ref
          .read(chatRoomActionsProvider)
          .createGroup(name, _picked.keys.toList());
      if (mounted) Navigator.of(context).pop(room);
    } on AppException catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showOmniToast(context, humanError(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final people = ref.watch(chatPeopleProvider(_query));
    final multi = _mode != _Mode.direct;
    final count = _picked.length;
    final title = switch (_mode) {
      _Mode.direct => 'Nhắn tin mới',
      _Mode.group => 'Nhóm mới',
      _Mode.add => 'Thêm người',
    };
    final enough = _mode == _Mode.add ? count > 0 : count >= chatMinGroupPicks;
    final buttonLabel = _mode == _Mode.add
        ? (count == 0 ? 'Thêm' : 'Thêm · $count người')
        // Nhóm gồm cả mình.
        : 'Tạo nhóm · ${count + 1} người';

    return OmniSheetBody(
      header: OmniSheetHeader(
        title: title,
        subtitle: multi && count > 0 ? 'Đã chọn $count' : null,
      ),
      footer: multi
          ? FilledButton(
              key: const Key('chat-picker-submit'),
              onPressed: enough && !_busy
                  ? () {
                      if (_mode == _Mode.add) {
                        Navigator.of(context).pop(_picked.keys.toList());
                      } else {
                        _createGroup();
                      }
                    }
                  : null,
              child: Text(buttonLabel),
            )
          : null,
      children: [
        if (_mode == _Mode.group)
          OmniGroupSection(
            children: [
              OmniGroupField(
                label: 'Tên nhóm',
                child: TextField(
                  key: const Key('chat-group-name'),
                  controller: _name,
                  maxLength: 80,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    hintText: 'Bỏ trống: ghép tên người đã chọn',
                    counterText: '',
                  ),
                ),
              ),
            ],
          ),
        OmniSearchField(
          key: const Key('chat-people-search'),
          hint: multi ? 'Tìm theo tên' : 'Tìm người',
          flat: true,
          dense: true,
          onChanged: (v) => setState(() => _query = v),
        ),
        if (multi && _picked.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final p in _picked.values)
                _PickedChip(person: p, onRemove: () => _togglePick(p)),
            ],
          ),
        if (_mode == _Mode.direct)
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const Key('chat-new-group'),
                icon: LucideIcons.users,
                title: 'Nhóm mới',
                accent: true,
                onTap: () => setState(() => _mode = _Mode.group),
              ),
            ],
          ),
        people.when(
          loading: () => const OmniSkeletonBox(height: 220, radius: 16),
          error: (e, _) => OmniErrorView(
            error: e,
            onRetry: () => ref.invalidate(chatPeopleProvider(_query)),
          ),
          data: (list) {
            final shown = list
                .where((p) => !widget.exclude.contains(p.id))
                .toList();
            if (shown.isEmpty) {
              return const OmniEmptyState(
                compact: true,
                icon: LucideIcons.userX,
                title: 'Không tìm thấy ai',
              );
            }
            return OmniGroupSection(
              title: _query.isEmpty ? 'Mọi người' : null,
              dividerIndent: 60,
              children: [
                for (final p in shown)
                  OmniGroupRow(
                    key: ValueKey('chat-person-${p.id}'),
                    leading: OmniAvatar(
                      name: p.name,
                      size: 36,
                      borderRadius: 999,
                    ),
                    title: p.name,
                    subtitle: p.email,
                    chevron: false,
                    selected: multi && _picked.containsKey(p.id),
                    onTap: multi ? () => _togglePick(p) : () => _openDirect(p),
                  ),
              ],
            );
          },
        ),
        if (_busy && !multi)
          const Center(child: CircularProgressIndicator.adaptive()),
        SizedBox(height: OmniSpacing.sm),
      ],
    );
  }
}

/// Chip người đã chọn: avatar 28 + tên gọi + ✕; chạm cả chip để bỏ (vùng
/// chạm cao 36, rộng theo chữ).
class _PickedChip extends StatelessWidget {
  const _PickedChip({required this.person, required this.onRemove});

  final ChatPerson person;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: 'Bỏ ${person.name}',
      excludeSemantics: true,
      child: Material(
        key: ValueKey('chat-chip-${person.id}'),
        color: scheme.surfaceContainerHighest,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onRemove,
          child: SizedBox(
            height: 36,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 8, 0),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OmniAvatar(name: person.name, size: 28, borderRadius: 999),
                  const SizedBox(width: 6),
                  Text(
                    ChatFormat.shortName(person.name),
                    style: OmniType.bodySm.copyWith(
                      color: scheme.onSurface,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(LucideIcons.x, size: 16, color: scheme.onSurfaceVariant),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
