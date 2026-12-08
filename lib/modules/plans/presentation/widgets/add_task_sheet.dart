import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/domain/industry_vocabulary.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../../security/session/session_controller.dart';
import '../../application/board_actions.dart';
import '../../domain/board_unit.dart';

/// Lựa chọn ở tấm "Thêm vào {nhóm}": các cây đã chọn, hoặc tạo việc theo tên.
sealed class AddTaskChoice {
  const AddTaskChoice();
}

/// Mỗi cây một việc (`POST /tasks/from-units`).
class AddUnitTasks extends AddTaskChoice {
  const AddUnitTasks(this.unitIds);
  final List<String> unitIds;
}

/// Không có cây: mở "Thêm việc mới" với tên đã gõ.
class AddByTitle extends AddTaskChoice {
  const AddByTitle(this.title);
  final String title;
}

/// Có xem được Kho để chọn cây không: capability `kho` + `kho.read` (Kho mới;
/// Kho cũ gỡ 03/12/2026).
final canPickUnitsProvider = Provider<bool>((ref) {
  final s = ref.watch(sessionProvider);
  return s.apiSupports('kho') && s.policy.can('kho.read');
});

/// "Thêm vào {nhóm}" (artifact viec-them-cay; web ô thêm việc cuối cột
/// `inline-task-adder`): một ô gõ hoặc quét serial, tick nhiều cây; cây đang
/// ở xưởng mờ ("Đang ở xưởng") và server bỏ qua; không có cây thì "Tạo việc
/// tên …". Chỉ mở khi xem được Kho ([canPickUnitsProvider]).
Future<AddTaskChoice?> showAddTaskSheet(
  BuildContext context, {
  required String sectionName,
}) => showOmniSheet<AddTaskChoice>(
  context: context,
  builder: (_) => _AddTaskSheet(sectionName: sectionName),
);

class _AddTaskSheet extends ConsumerStatefulWidget {
  const _AddTaskSheet({required this.sectionName});
  final String sectionName;

  @override
  ConsumerState<_AddTaskSheet> createState() => _AddTaskSheetState();
}

class _AddTaskSheetState extends ConsumerState<_AddTaskSheet> {
  final _picked = <String, BoardUnit>{};
  String _q = '';
  List<BoardUnit> _found = const [];
  bool _loading = false;
  Object? _error;
  int _seq = 0;

  Future<void> _search(String q) async {
    final needle = q.trim();
    setState(() => _q = needle);
    if (needle.length < 2) {
      setState(() => _found = const []);
      return;
    }
    final seq = ++_seq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await ref.read(boardActionsProvider).searchUnits(needle);
      if (!mounted || seq != _seq) return;
      setState(() => _found = rows);
    } catch (e) {
      if (mounted && seq == _seq) setState(() => _error = e);
    } finally {
      if (mounted && seq == _seq) setState(() => _loading = false);
    }
  }

  Future<void> _scan() async {
    final code = await showOmniBarcodeScanner(
      context,
      title: 'Quét serial',
      manualHint: 'Serial',
    );
    if (code == null || code.trim().isEmpty || !mounted) return;
    await _search(code);
    // Quét trúng đúng một cây còn thêm được: tick luôn.
    final free = _found.where((u) => !u.busy).toList();
    if (free.length == 1 && mounted) {
      setState(() => _picked[free.single.id] = free.single);
    }
  }

  void _toggle(BoardUnit u) => setState(() {
    if (_picked.remove(u.id) == null) _picked[u.id] = u;
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Cây đã chọn luôn hiện đầu danh sách, kể cả khi đổi từ khoá.
    final rows = [
      ..._picked.values,
      for (final u in _found)
        if (!_picked.containsKey(u.id)) u,
    ];
    final n = _picked.length;

    return OmniSheetBody(
      semanticsLabel: 'Thêm vào ${widget.sectionName}',
      header: OmniSheetHeader(title: 'Thêm vào ${widget.sectionName}'),
      footer: FilledButton(
        key: const Key('add-task-submit'),
        onPressed: n == 0
            ? null
            : () => Navigator.of(
                context,
              ).pop(AddUnitTasks(_picked.keys.toList())),
        child: Text(
          n == 0 ? 'Thêm ${Vocab.unit}' : 'Thêm $n ${Vocab.unit}',
          style: const TextStyle(fontFeatures: OmniType.tabular),
        ),
      ),
      children: [
        OmniSearchField(
          key: const Key('add-task-unit-search'),
          fieldKey: const Key('add-task-unit-input'),
          hint: 'Gõ serial hoặc model',
          value: _q,
          autofocus: true,
          onChanged: _search,
          trailing: IconButton(
            key: const Key('add-task-scan'),
            tooltip: 'Quét serial',
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            padding: EdgeInsets.zero,
            onPressed: _scan,
            icon: const Icon(LucideIcons.camera, size: OmniIconSize.md),
          ),
        ),
        if (rows.isNotEmpty)
          OmniGroupSection(
            children: [
              for (final u in rows)
                OmniGroupRow(
                  key: ValueKey('add-task-unit-${u.id}'),
                  leading: OmniCheckMark(checked: _picked.containsKey(u.id)),
                  title: [u.label, ?u.serial].join(' · '),
                  subtitle: u.busy
                      ? 'Đang ở ${u.busySection ?? 'xưởng'}'
                      : [?u.customerName, ?u.lotCode].join(' · '),
                  chevron: false,
                  onTap: u.busy ? null : () => _toggle(u),
                ),
            ],
          )
        else if (_loading)
          const OmniGroupSection(
            children: [OmniGroupRow(title: 'Đang tìm…', chevron: false)],
          )
        else if (_error != null)
          OmniGroupSection(
            children: [
              OmniGroupRow(
                title: 'Không tìm được ${Vocab.unit}. Thử lại sau.',
                chevron: false,
              ),
            ],
          )
        else if (_q.length < 2)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              'Gõ ít nhất 2 ký tự để tìm ${Vocab.unit} đang trong kho.',
              style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
            ),
          )
        else
          OmniGroupSection(
            children: [
              OmniGroupRow(
                title: 'Không có ${Vocab.unit} khớp trong kho.',
                chevron: false,
              ),
            ],
          ),
        if (_q.isNotEmpty)
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const Key('add-task-by-title'),
                title: 'Không có ${Vocab.unit}? Tạo việc tên “$_q”',
                chevron: false,
                trailing: Text(
                  'Tạo',
                  style: OmniType.body.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: () => Navigator.of(context).pop(AddByTitle(_q)),
              ),
            ],
          ),
      ],
    );
  }
}
