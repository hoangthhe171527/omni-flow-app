import '../../../core/utils/json.dart';

/// Một bước trong mẫu việc con (`omni_checklist_templates.items[]`).
class ChecklistTemplateItem {
  const ChecklistTemplateItem({
    required this.id,
    required this.title,
    this.assigneeId,
    this.description,
    this.order = 0,
  });

  final String id;
  final String title;
  final String? assigneeId;
  final String? description;
  final int order;

  factory ChecklistTemplateItem.fromJson(Map<String, dynamic> json) {
    return ChecklistTemplateItem(
      id: json.str('id') ?? '',
      title: json.str('title') ?? '',
      assigneeId: json.str('assignee_id'),
      description: json.str('description'),
      order: (json['order'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Mẫu việc con cấu hình theo bảng (`project`) hoặc toàn công ty (`tenant`).
class ChecklistTemplate {
  const ChecklistTemplate({
    required this.id,
    required this.name,
    this.description,
    required this.scope,
    this.projectId,
    this.isDefault = false,
    this.items = const [],
  });

  final String id;
  final String name;
  final String? description;
  final String scope;
  final String? projectId;
  final bool isDefault;
  final List<ChecklistTemplateItem> items;

  bool get isProjectScope => scope == 'project';

  factory ChecklistTemplate.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    final items = <ChecklistTemplateItem>[];
    if (rawItems is List) {
      for (final entry in rawItems) {
        if (entry is Map) {
          final item = ChecklistTemplateItem.fromJson(
            Map<String, dynamic>.from(entry),
          );
          if (item.title.isNotEmpty) items.add(item);
        }
      }
    }
    return ChecklistTemplate(
      id: json.str('id') ?? '',
      name: json.str('name') ?? '',
      description: json.str('description'),
      scope: json.str('scope') ?? 'tenant',
      projectId: json.str('project_id'),
      isDefault: json['is_default'] == true,
      items: items,
    );
  }
}
