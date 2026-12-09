part of 'copy_task_sheet.dart';

extension _CopyTaskActions on _CopyTaskSheetState {
  /// Teams theo thứ tự xuất hiện; "Chưa thuộc team" luôn cuối (R10).
  List<(String, String)> _teams(List<MovablePlan> plans) {
    final out = <String, String>{};
    var hasNone = false;
    for (final p in plans) {
      final key = _CopyTaskSheetState._teamOf(p);
      if (key == _noTeam) {
        hasNone = true;
      } else {
        out.putIfAbsent(key, () {
          final name = p.teamName?.trim() ?? '';
          return name.isEmpty ? 'Team' : name;
        });
      }
    }

    return [
      for (final e in out.entries) (e.key, e.value),
      if (hasNone) (_noTeam, 'Chưa thuộc team'),
    ];
  }

  void _pickTeam(String? key) {
    final plans = _all;
    if (key == null || plans == null || key == _team) return;
    final first = plans
        .where((p) => _CopyTaskSheetState._teamOf(p) == key)
        .firstOrNull;
    _setState(() {
      _team = key;
      if (first != null) _selectPlan(first);
    });
  }

  void _pickPlan(String? id) {
    if (id == _noPlan) {
      _setState(() {
        _personal = true;
        _plan = null;
        _team = null;
        _sectionId = null;
      });
      return;
    }
    final plan = _all?.where((p) => p.id == id).firstOrNull;
    if (plan == null || (!_personal && plan.id == _plan?.id)) return;
    _setState(() {
      _personal = false;
      _team = _CopyTaskSheetState._teamOf(plan);
      _selectPlan(plan);
    });
  }

  /// Đổi kế hoạch: nhóm đầu tiên; bỏ người không thuộc kế hoạch mới (R13).
  void _selectPlan(MovablePlan plan) {
    _plan = plan;
    _sectionId = plan.sections.firstOrNull?.id;
    final allowed = _CopyTaskSheetState._allowedOf(
      ref.read(taskProjectProvider(plan.id)).valueOrNull,
    );
    if (allowed != null) _people.retainWhere(allowed.contains);
  }

  bool get _datesInvalid {
    final start = _start;
    final due = _due;
    return start != null && due != null && due.isBefore(start);
  }

  Future<void> _pickDate({required bool start}) async {
    final current = start ? _start : _due;
    final now = DateTime.now();
    final initial = current ?? (start ? _due : _start) ?? now;
    var first = DateTime(now.year - 1);
    var last = DateTime(now.year + 3, 12, 31);
    if (initial.isBefore(first)) first = DateTime(initial.year - 1);
    if (initial.isAfter(last)) last = DateTime(initial.year + 1, 12, 31);
    final picked = await pickOmniDate(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
    );
    if (picked == null || !mounted) return;
    final day = DateUtils.dateOnly(picked);
    _setState(() => start ? _start = day : _due = day);
  }

  Future<void> _addPeople(Set<String>? allowed, List<String> current) async {
    final picked = await showAssignTaskSheet(
      context: context,
      currentIds: current,
      allowedIds: allowed,
      title: 'Người thực hiện bản sao',
      confirmLabel: (n) => 'Chọn $n người',
    );
    if (picked == null || !mounted) return;
    _setState(
      () => _people
        ..clear()
        ..addAll(picked),
    );
  }

  String _nameOf(String id, Map<String, TeamMember> byId) {
    final name = byId[id]?.name.trim() ?? '';
    if (name.isNotEmpty) return name;
    final i = widget.task.assigneeIds.indexOf(id);
    if (i >= 0 && i < widget.task.assigneeNames.length) {
      final fallback = widget.task.assigneeNames[i].trim();
      if (fallback.isNotEmpty) return fallback;
    }
    return 'Người dùng';
  }

  /// Tên các trường gốc (có giá trị) sẽ được chép sang kế hoạch đích — ghép
  /// như `CopyTask::customFieldsFor`: tên trim + không phân biệt hoa thường,
  /// CÙNG kiểu, `select` thì giá trị phải có trong lựa chọn đích.
  List<String> _matchedFields(
    List<CustomFieldDef> source,
    List<CustomFieldDef> target,
  ) {
    String key(CustomFieldDef d) => d.name.trim().toLowerCase();
    final byName = <String, CustomFieldDef>{};
    for (final d in target) {
      if (key(d).isNotEmpty) byName.putIfAbsent(key(d), () => d);
    }
    final used = <String>{};
    final out = <String>[];
    for (final d in source) {
      final value = widget.task.customFields[d.id];
      if (value == null || value == '') continue;
      final to = byName[key(d)];
      if (to == null || to.type != d.type || used.contains(to.id)) continue;
      if (to.type == CustomFieldType.select &&
          !(value is String && to.options.contains(value))) {
        continue;
      }
      used.add(to.id);
      out.add(d.name.trim());
    }

    return out;
  }

  void _submit({required bool extended, required List<String> people}) {
    final plan = _personal ? null : _plan;
    if (plan == null && !_personal) return;
    final task = widget.task;
    final samePlan = plan?.id == task.projectId;
    final section = plan?.sections.where((s) => s.id == _sectionId).firstOrNull;
    final request = TaskCopyRequest(
      title: _title.text,
      // Không thuộc kế hoạch (chỉ có với việc cá nhân): không gửi khoá nào —
      // server giữ "không kế hoạch" của việc gốc.
      projectId: plan?.id,
      // Cùng kế hoạch + cùng nhóm: không gửi, để server tự lùi về cột không
      // có cổng QC (R12). Kế hoạch không có nhóm: không gửi.
      sectionId:
          plan == null ||
              plan.sections.isEmpty ||
              (samePlan && _sectionId == task.sectionId)
          ? null
          : _sectionId,
      keepAssignees: extended ? true : _keepAssignees,
      keepChecklist: _keepChecklist,
      startDate: extended && !sameCopyDay(_start, _origStart)
          ? (date: _start)
          : null,
      dueDate: extended && !sameCopyDay(_due, _origDue) ? (date: _due) : null,
      assigneeIds: extended && _pickOthers ? [...people] : null,
      keepCustomFields: extended && task.customFields.isNotEmpty
          ? _copyFields
          : null,
    );
    Navigator.of(context).pop<TaskCopyResult>((
      request: request,
      placeName: section?.name ?? plan?.name,
    ));
  }
}
