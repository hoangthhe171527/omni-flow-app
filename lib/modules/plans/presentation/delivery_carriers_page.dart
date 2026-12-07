import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/work_services_providers.dart';
import '../domain/work_deliveries.dart';
import 'widgets/work_pickers.dart';

/// "Nhà xe thuê ngoài" (artifact viec-giao-xe; web `CarriersDialog`, mỗi dòng
/// một nhà xe): danh sách KHÔNG có thứ tự — nút trừ đỏ bỏ dòng, chạm tên để
/// sửa, "Thêm nhà xe"; không tay nắm kéo (kiem-dinh B9). Lưu cả danh sách một
/// lượt (`PUT /kho/delivery-carriers`, `work.deliveries.manage`): bỏ dòng
/// trống, trùng, tối đa 200.
class DeliveryCarriersPage extends ConsumerStatefulWidget {
  const DeliveryCarriersPage({super.key});

  @override
  ConsumerState<DeliveryCarriersPage> createState() =>
      _DeliveryCarriersPageState();
}

class _DeliveryCarriersPageState extends ConsumerState<DeliveryCarriersPage> {
  List<String>? _list;
  bool _busy = false;
  bool _dirty = false;
  String? _general;

  Future<void> _edit(int? index) async {
    final list = _list!;
    final typed = await showOmniPrompt(
      context: context,
      title: index == null ? 'Thêm nhà xe' : 'Sửa tên nhà xe',
      confirmLabel: index == null ? 'Thêm' : 'Xong',
      initialValue: index == null ? '' : list[index],
      hintText: 'Tên nhà xe',
      maxLength: 120,
      fieldKey: const ValueKey('carrier-name-input'),
    );
    if (typed == null || !mounted) return;
    final name = typed.trim();
    if (name.isEmpty) return;
    setState(() {
      final next = [...list];
      if (index == null) {
        next.add(name);
      } else {
        next[index] = name;
      }
      _list = next;
      _dirty = true;
    });
  }

  Future<void> _save() async {
    final list = _list;
    if (list == null || _busy) return;
    setState(() {
      _busy = true;
      _general = null;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    try {
      await ref
          .read(workServicesActionsProvider)
          .saveCarriers(cleanCarriers(list));
      showOmniToast(null, 'Đã lưu danh sách nhà xe.', messenger: messenger);
      navigator.pop();
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _general = humanError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final page = ref.watch(
      deliveryPageProvider((tab: DeliveryTab.pending, page: 1)),
    );
    final loaded = page.valueOrNull;
    if (_list == null && loaded != null) _list = [...loaded.carriers];
    final list = _list;
    final danger = OmniColors.dangerTextOf(context);
    final ok = OmniColors.successTextOf(context);

    final Widget body;
    if (list == null) {
      body = switch (page) {
        AsyncError(:final error) => OmniErrorView(
          error: error,
          onRetry: () => ref.invalidate(deliveryPageProvider),
        ),
        _ => const Padding(
          padding: EdgeInsets.all(OmniSpacing.lg),
          child: OmniSkeletonList(inline: true, height: 52),
        ),
      };
    } else {
      final full = list.length >= kCarriersMax;
      body = ListView(
        key: const ValueKey('carriers-list'),
        padding: EdgeInsets.fromLTRB(
          OmniSpacing.lg,
          OmniSpacing.md,
          OmniSpacing.lg,
          OmniDockLayer.listBottom(context),
        ),
        children: [
          OmniGroupSection(
            dividerIndent: 54,
            children: [
              for (var i = 0; i < list.length; i++)
                OmniGroupRow(
                  key: ValueKey('carrier-$i'),
                  leading: IconButton(
                    key: ValueKey('carrier-remove-$i'),
                    tooltip: 'Bỏ ${list[i]}',
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                            _list = [...list]..removeAt(i);
                            _dirty = true;
                          }),
                    icon: Icon(LucideIcons.circleMinus, color: danger),
                  ),
                  title: list[i],
                  chevron: false,
                  onTap: _busy ? null : () => _edit(i),
                ),
              OmniGroupRow(
                key: const ValueKey('carrier-add'),
                leading: Padding(
                  padding: const EdgeInsets.all(OmniSpacing.md),
                  child: Icon(LucideIcons.circlePlus, color: full ? null : ok),
                ),
                title: full ? 'Đã đủ $kCarriersMax nhà xe' : 'Thêm nhà xe',
                accent: !full,
                chevron: false,
                onTap: _busy || full ? null : () => _edit(null),
              ),
            ],
          ),
          const WorkNoteLine(
            text: 'Chạm tên để sửa, nút trừ để bỏ. Tối đa 200 nhà xe.',
          ),
          if (_general != null) WorkErrorLine(text: _general!),
        ],
      );
    }

    return Scaffold(
      appBar: const OmniAppBar(title: 'Nhà xe thuê ngoài', showAccount: false),
      body: OmniDockLayer(
        body: body,
        dock: list == null
            ? null
            : OmniBottomDock(
                key: const ValueKey('carriers-dock'),
                action: FilledButton(
                  key: const ValueKey('carriers-save'),
                  onPressed: _busy || !_dirty ? null : _save,
                  child: const Text('Lưu danh sách', maxLines: 1),
                ),
              ),
      ),
    );
  }
}
