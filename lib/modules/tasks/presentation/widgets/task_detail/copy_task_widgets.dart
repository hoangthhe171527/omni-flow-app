part of 'copy_task_sheet.dart';

/// Nhãn phụ ngoài thẻ (như nhãn nhóm) + nội dung, cách 6.
class _Field extends StatelessWidget {
  const _Field({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    spacing: 6,
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Text(
          label,
          style: OmniType.caption.copyWith(
            fontWeight: FontWeight.w600,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      child,
    ],
  );
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Text(
      text,
      style: OmniType.caption.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        height: 1.45,
      ),
    ),
  );
}

/// Chip người: avatar 24, tên, nút × vẽ 32 trong vùng chạm 44. Nền chip cao
/// 36 vẽ giữa hàng 44.
class _PersonChip extends StatelessWidget {
  const _PersonChip({
    required this.name,
    required this.avatar,
    required this.onRemove,
  });

  final String name;
  final String? avatar;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;

    return SizedBox(
      height: 44,
      child: Stack(
        children: [
          Positioned.fill(
            top: 4,
            bottom: 4,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.onSurface.withValues(alpha: dark ? .08 : .05),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(width: 6),
              OmniAvatar(name: name, imageUrl: avatar, size: 24),
              const SizedBox(width: 6),
              Text(
                name,
                style: OmniType.bodySm.copyWith(color: scheme.onSurface),
              ),
              Tooltip(
                message: 'Bỏ $name',
                child: Semantics(
                  button: true,
                  label: 'Bỏ $name',
                  excludeSemantics: true,
                  child: InkResponse(
                    onTap: onRemove,
                    radius: 16,
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: Center(
                        child: Icon(
                          LucideIcons.x,
                          size: 14,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Chip kính "+ Thêm người" (vẽ 36, vùng chạm 44).
class _AddPersonChip extends StatelessWidget {
  const _AddPersonChip({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    key: const ValueKey('copy-add-person'),
    height: 44,
    child: Center(
      widthFactor: 1,
      child: OmniChoicePill(
        label: '+ Thêm người',
        selected: false,
        onTap: onTap,
      ),
    ),
  );
}

/// Dòng có công tắc trong nhóm: tiêu đề, ghi chú, `Switch.adaptive`.
class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.label,
    required this.note,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final String note;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => OmniGroupRow(
    // Cả dòng chạm được (bật/tắt), không chỉ con công tắc.
    title: label,
    subtitle: note,
    chevron: false,
    onTap: () => onChanged(!value),
    trailing: Semantics(
      label: label,
      child: Switch.adaptive(
        value: value,
        onChanged: (v) {
          HapticFeedback.selectionClick();
          onChanged(v);
        },
      ),
    ),
  );
}
