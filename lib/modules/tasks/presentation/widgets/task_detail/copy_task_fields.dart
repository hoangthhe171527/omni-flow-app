part of 'copy_task_sheet.dart';

extension _CopyTaskFields on _CopyTaskSheetState {
  /// Chọn một giá trị trong sheet con (dòng chọn ✓), như "Chuyển sang kế
  /// hoạch". Trả khoá đã chọn; null khi đóng.
  Future<String?> _choose({
    required String title,
    required List<(String, String)> options,
    required String? current,
  }) => showOmniViecSheet<String>(
    context: context,
    builder: (sheet) => OmniSheetBody(
      semanticsLabel: title,
      header: OmniSheetHeader(
        title: title,
        closeButton: OmniSheetCloseButton(
          onPressed: () => Navigator.of(sheet).maybePop(),
        ),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            for (final (key, label) in options)
              OmniGroupRow(
                title: label,
                selected: key == current,
                chevron: false,
                onTap: () => Navigator.of(sheet).pop(key),
              ),
          ],
        ),
      ],
    ),
  );

  /// Ba dòng Team / Kế hoạch / Nhóm việc mở sheet con; đang tải thì vòng
  /// xoay, lỗi thì "Thử lại" (như `move_task_sheet.dart`).
  List<Widget> _placeFields(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final plans = _all;
    if (_loadFailed) {
      return [
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Chưa tải được danh sách kế hoạch.',
              style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
            ),
            TextButton(
              onPressed: _load,
              style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
              child: const Text('Thử lại'),
            ),
          ],
        ),
      ];
    }
    if (plans == null) {
      return const [
        Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator.adaptive()),
        ),
      ];
    }
    final plan = _personal ? null : _plan;
    // "Không thuộc kế hoạch" thì chưa có team để lọc: liệt kê mọi kế hoạch.
    final teamPlans = [
      for (final p in plans)
        if (_personal || _CopyTaskSheetState._teamOf(p) == _team) p,
    ];
    final teams = _teams(plans);
    final sections = plan?.sections ?? const <TaskSection>[];
    final section = sections.where((s) => s.id == _sectionId).firstOrNull;

    return [
      OmniGroupSection(
        dividerIndent: 14,
        children: [
          if (!_personal)
            OmniGroupRow(
              key: const ValueKey('copy-team'),
              title: 'Team',
              value: [
                for (final (id, name) in teams)
                  if (id == _team) name,
              ].firstOrNull,
              onTap: () async {
                final id = await _choose(
                  title: 'Team',
                  options: teams,
                  current: _team,
                );
                _pickTeam(id);
              },
            ),
          OmniGroupRow(
            key: const ValueKey('copy-plan'),
            title: 'Kế hoạch',
            value: _personal ? 'Không thuộc kế hoạch' : plan?.name,
            onTap: () async {
              final id = await _choose(
                title: 'Kế hoạch',
                options: [
                  if (_personalSource) (_noPlan, 'Không thuộc kế hoạch'),
                  for (final p in teamPlans) (p.id, p.name),
                ],
                current: _personal ? _noPlan : plan?.id,
              );
              _pickPlan(id);
            },
          ),
          if (!_personal)
            OmniGroupRow(
              key: const ValueKey('copy-section'),
              title: 'Nhóm việc',
              value: section?.name ?? 'Chưa xếp nhóm',
              onTap: sections.isEmpty
                  ? null
                  : () async {
                      final id = await _choose(
                        title: 'Nhóm việc',
                        options: [for (final s in sections) (s.id, s.name)],
                        current: _sectionId,
                      );
                      if (id != null && mounted) {
                        _setState(() => _sectionId = id);
                      }
                    },
            ),
        ],
      ),
    ];
  }

  List<Widget> _dates(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    Widget dateRow({
      required Key key,
      required String title,
      required DateTime? value,
      required String clearTooltip,
      required bool start,
    }) => OmniGroupRow(
      key: key,
      title: title,
      value: value == null ? 'Chưa đặt' : Formatters.date(value),
      trailing: value == null
          ? null
          : IconButton(
              tooltip: clearTooltip,
              onPressed: () =>
                  _setState(() => start ? _start = null : _due = null),
              style: IconButton.styleFrom(
                minimumSize: const Size(44, 44),
                padding: EdgeInsets.zero,
              ),
              icon: Icon(
                LucideIcons.x,
                size: 18,
                color: scheme.onSurfaceVariant,
              ),
            ),
      onTap: () => _pickDate(start: start),
    );

    return [
      OmniGroupSection(
        dividerIndent: 14,
        children: [
          dateRow(
            key: const ValueKey('copy-start'),
            title: 'Từ ngày',
            value: _start,
            clearTooltip: 'Xoá ngày bắt đầu',
            start: true,
          ),
          dateRow(
            key: const ValueKey('copy-due'),
            title: 'Đến ngày',
            value: _due,
            clearTooltip: 'Xoá ngày kết thúc',
            start: false,
          ),
        ],
      ),
      if (_datesInvalid)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(
            'Ngày kết thúc phải từ ngày bắt đầu trở đi.',
            style: OmniType.caption.copyWith(
              color: OmniColors.dangerTextOf(context),
            ),
          ),
        ),
    ];
  }

  String _keepNote(Map<String, TeamMember> byId) {
    final ids = widget.task.assigneeIds;
    if (ids.isEmpty) return 'Việc gốc chưa giao cho ai.';
    return 'Như việc gốc: ${ids.map((id) => _nameOf(id, byId)).join(', ')}.';
  }

  Widget _assignees(
    BuildContext context,
    Map<String, TeamMember> byId,
    List<String> people,
    Set<String>? allowed,
  ) {
    return _Field(
      label: 'Người thực hiện',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          OmniSegmented(
            labels: const ['Giữ nguyên', 'Chọn người khác'],
            index: _pickOthers ? 1 : 0,
            onChanged: (i) => _setState(() => _pickOthers = i == 1),
          ),
          if (!_pickOthers)
            _Note(_keepNote(byId))
          else
            Wrap(
              spacing: 6,
              children: [
                for (final id in people)
                  _PersonChip(
                    name: _nameOf(id, byId),
                    avatar: byId[id]?.avatarUrl,
                    onRemove: () => _setState(() => _people.remove(id)),
                  ),
                _AddPersonChip(onTap: () => _addPeople(allowed, people)),
              ],
            ),
        ],
      ),
    );
  }

  Widget _customFields(BuildContext context, TaskProject? target) {
    final plan = _plan;
    final projectId = widget.task.projectId;
    final source = projectId == null
        ? null
        : ref.watch(planCustomFieldsProvider(projectId)).valueOrNull;
    final cross = plan != null && plan.id != projectId;
    String? note;
    if (cross && _copyFields && source != null && target != null) {
      final names = _matchedFields(source, target.customFields);
      note = names.isEmpty
          ? 'Kế hoạch đích không có trường cùng tên — sẽ không chép trường '
                'nào.'
          : 'Khác kế hoạch: chỉ chép trường có cùng tên ở kế hoạch đích '
                '(${names.join(', ')}).';
    }

    return _Field(
      label: 'Trường tuỳ chỉnh',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          OmniSegmented(
            labels: const ['Không chép', 'Chép tất cả'],
            index: _copyFields ? 1 : 0,
            onChanged: (i) => _setState(() => _copyFields = i == 1),
          ),
          if (note != null) _Note(note),
        ],
      ),
    );
  }
}
