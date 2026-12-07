import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../application/kho_catalog_providers.dart';
import '../../application/kho_moi_providers.dart';
import '../../domain/inventory_format.dart';
import '../../domain/kho_moi_models.dart';
import 'kho_files_ui.dart';

/// Mẩu dùng chung của Hàng mới + Danh mục hàng (KHO-3).

/// Loại hàng để vẽ: bản đủ trường (`/kho/kinds`), chưa tải thì của `/kho/meta`.
List<KhoKind> khoKindsOf(WidgetRef ref) {
  final full = ref.watch(khoKindsProvider).valueOrNull;
  if (full != null && full.isNotEmpty) return full;
  return (ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta()).kinds;
}

/// Mở màn con theo ĐƯỜNG DẪN TƯƠNG ĐỐI với màn đang đứng: Hàng mới / Danh
/// mục nằm cả ở `/kho/…` lẫn bản sao tab `/a/kho/…` — đẩy theo đường tương
/// đối thì thanh tab giữ đúng mục (như `nkPushSub` của Nhập khẩu).
///
/// [context] phải là context của MÀN (không phải của khay / menu).
Future<T?> khoPushSub<T extends Object?>(BuildContext context, String sub) {
  final router = GoRouter.maybeOf(context);
  if (router == null) return Future.value();
  final base = GoRouterState.of(context).matchedLocation;
  final path = base.endsWith('/') ? '$base$sub' : '$base/$sub';
  return router.push<T>(path);
}

/// `38500000` → `38.500.000` khi gõ.
class KhoThousandsFormatter extends TextInputFormatter {
  const KhoThousandsFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = InventoryFormat.digits(newValue.text);
    if (digits.isEmpty) return const TextEditingValue();
    final text = InventoryFormat.number(int.parse(digits));
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// Số trong ô (bỏ dấu chấm); trống → null.
int? khoParseInt(String s) {
  final d = InventoryFormat.digits(s);
  return d.isEmpty ? null : int.parse(d);
}

/// Số đầy đủ cho ô tiền (`12.500.000`), trống khi null.
String khoMoneyText(num? v) => v == null ? '' : InventoryFormat.number(v);

/// Lỗi 422 theo ô (`errors.<field>` → câu đầu).
Map<String, String> khoFieldErrors(ValidationException e) => {
  for (final MapEntry(:key, :value) in e.errors.entries)
    if (value.isNotEmpty) key: value.first,
};

/// Một ô chữ của form trong nhóm iOS (nhãn trên, giá trị dưới, lỗi đỏ dưới
/// ô). [money]: bàn phím số + dấu chấm nghìn; [digits]: chỉ số.
class KhoTextField extends StatelessWidget {
  const KhoTextField({
    super.key,
    required this.label,
    required this.controller,
    this.fieldKey,
    this.error,
    this.hint,
    this.placeholder,
    this.money = false,
    this.digits = false,
    this.decimal = false,
    this.enabled = true,
    this.maxLength,
    this.maxLines = 1,
    this.suffix,
    this.onChanged,
    this.required = false,
    this.trailing,
  });

  /// Nút nhỏ cuối ô (vd chọn từ danh sách).
  final Widget? trailing;

  final String label;
  final TextEditingController controller;
  final Key? fieldKey;
  final String? error;
  final String? hint;
  final String? placeholder;
  final bool money;
  final bool digits;

  /// Số thập phân (tỉ giá, thuế suất) — đọc bằng `parseDecimalInput`.
  final bool decimal;
  final bool enabled;
  final int? maxLength;
  final int maxLines;
  final String? suffix;
  final ValueChanged<String>? onChanged;
  final bool required;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final number = money || digits || decimal;
    return OmniGroupField(
      label: label,
      error: error,
      hint: hint,
      required: required,
      child: TextField(
        key: fieldKey,
        controller: controller,
        enabled: enabled,
        maxLength: maxLength,
        maxLines: maxLines,
        minLines: 1,
        keyboardType: decimal
            ? const TextInputType.numberWithOptions(decimal: true)
            : number
            ? TextInputType.number
            : null,
        inputFormatters: money
            ? const [KhoThousandsFormatter()]
            : digits
            ? [FilteringTextInputFormatter.digitsOnly]
            : null,
        textInputAction: maxLines > 1
            ? TextInputAction.newline
            : TextInputAction.next,
        onChanged: onChanged,
        style: OmniType.body.copyWith(
          color: enabled ? null : muted,
          fontFeatures: number ? OmniType.tabular : null,
        ),
        decoration: omniBareDecoration(
          InputDecoration(
            hintText: placeholder,
            counterText: '',
            suffixText: suffix,
            suffixStyle: OmniType.body.copyWith(color: muted),
            suffixIcon: trailing,
            suffixIconConstraints: const BoxConstraints(
              minWidth: 44,
              minHeight: 32,
            ),
          ),
        ),
      ),
    );
  }
}

/// Một mục của menu ⋯.
typedef KhoMenuEntry = ({
  String key,
  IconData icon,
  String label,
  bool enabled,
  bool divider,
  bool destructive,
  String? note,
});

KhoMenuEntry khoMenuEntry(
  String key,
  IconData icon,
  String label, {
  bool enabled = true,
  bool divider = false,
  bool destructive = false,
  String? note,
}) => (
  key: key,
  icon: icon,
  label: label,
  enabled: enabled,
  divider: divider,
  destructive: destructive,
  note: note,
);

/// Menu ⋯ neo ở nút [anchor]; trả khoá mục đã chọn.
Future<String?> showKhoMenu(
  BuildContext anchor,
  List<KhoMenuEntry> items, {
  required Key menuKey,
  required String label,
}) {
  final box = anchor.findRenderObject() as RenderBox?;
  if (box == null || !box.hasSize) return Future.value();
  return showKhoMenuAt(
    anchor,
    box.localToGlobal(Offset.zero) & box.size,
    items,
    menuKey: menuKey,
    label: label,
  );
}

/// Như [showKhoMenu] nhưng neo ở vùng [rect] (nút + `OmniLiquidFab` trả
/// vùng của nút, không phải context).
Future<String?> showKhoMenuAt(
  BuildContext context,
  Rect rect,
  List<KhoMenuEntry> items, {
  required Key menuKey,
  required String label,
}) {
  return showOmniAnchoredMenu<String>(
    context: context,
    anchor: rect,
    width: 260,
    menuKey: menuKey,
    semanticsLabel: label,
    builder: (menu) {
      final muted = Theme.of(menu).colorScheme.onSurfaceVariant;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final i in items)
            OmniAnchoredMenuItem(
              key: ValueKey('kho-menu-${i.key}'),
              icon: i.icon,
              label: i.label,
              divider: i.divider,
              destructive: i.destructive,
              trailing: i.note == null
                  ? null
                  : Text(
                      i.note!,
                      style: OmniType.caption.copyWith(color: muted),
                    ),
              onTap: i.enabled ? () => Navigator.of(menu).pop(i.key) : null,
            ),
        ],
      );
    },
  );
}

/// Nút ⋯ trên thanh trên; [onOpen] nhận context của nút làm neo.
class KhoMoreButton extends StatelessWidget {
  const KhoMoreButton({super.key, required this.onOpen});

  final void Function(BuildContext anchor) onOpen;

  @override
  Widget build(BuildContext context) => Builder(
    builder: (anchor) => IconButton(
      tooltip: 'Thêm',
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      onPressed: () => onOpen(anchor),
      icon: Icon(
        LucideIcons.ellipsis,
        size: OmniIconSize.md,
        color: Theme.of(context).colorScheme.onSurface,
      ),
    ),
  );
}

/// Dòng ảnh của form (ảnh mã hàng / ảnh model): ô ảnh nhỏ + "Thêm ảnh" /
/// "Đổi ảnh", "Gỡ ảnh". Ảnh tải ngay bằng `POST /kho/files`, lưu cùng lượt
/// Lưu của form (trường `photo`, như web `PhotoField`).
class KhoPhotoRow extends ConsumerStatefulWidget {
  const KhoPhotoRow({
    super.key,
    required this.label,
    required this.url,
    required this.onChanged,
    this.enabled = true,
    this.error,
  });

  final String label;
  final String? url;
  final ValueChanged<String?> onChanged;
  final bool enabled;
  final String? error;

  @override
  ConsumerState<KhoPhotoRow> createState() => _KhoPhotoRowState();
}

class _KhoPhotoRowState extends ConsumerState<KhoPhotoRow> {
  bool _busy = false;

  Future<void> _pick() async {
    final has = (widget.url ?? '').isNotEmpty;
    final pick = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: OmniSheetHeader(title: widget.label),
        children: [
          OmniGroupSection(
            children: [
              OmniGroupRow(
                icon: LucideIcons.camera,
                title: 'Chụp ảnh',
                onTap: () => Navigator.of(sheet).pop('camera'),
              ),
              OmniGroupRow(
                icon: LucideIcons.image,
                title: 'Chọn ảnh',
                onTap: () => Navigator.of(sheet).pop('gallery'),
              ),
              if (has)
                OmniGroupRow(
                  key: const ValueKey('kho-photo-remove'),
                  title: 'Gỡ ảnh',
                  destructive: true,
                  onTap: () => Navigator.of(sheet).pop('remove'),
                ),
            ],
          ),
        ],
      ),
    );
    if (pick == null || !mounted) return;
    if (pick == 'remove') {
      widget.onChanged(null);
      return;
    }
    setState(() => _busy = true);
    final f = await pickAndUploadKhoFile(
      context,
      ref,
      pick == 'camera' ? KhoPickSource.camera : KhoPickSource.gallery,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (f != null) widget.onChanged(f.url);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final url = widget.url ?? '';
    final thumb = ClipRRect(
      borderRadius: OmniRadius.smAll,
      child: SizedBox(
        width: 40,
        height: 40,
        child: ColoredBox(
          color: scheme.surfaceContainerHighest,
          child: url.isEmpty
              ? Icon(
                  LucideIcons.image,
                  size: OmniIconSize.sm,
                  color: scheme.onSurfaceVariant,
                )
              : Image.network(
                  KhoFile(id: '', name: '', url: url).resolvedUrl,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Icon(
                    LucideIcons.image,
                    size: OmniIconSize.sm,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
        ),
      ),
    );
    return OmniGroupRow(
      key: const ValueKey('kho-photo-row'),
      title: widget.label,
      error: widget.error,
      value: _busy
          ? 'Đang tải…'
          : url.isEmpty
          ? 'Thêm ảnh'
          : 'Đổi ảnh',
      trailing: thumb,
      onTap: widget.enabled && !_busy ? _pick : null,
    );
  }
}
