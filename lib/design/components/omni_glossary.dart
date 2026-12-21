import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../tokens/tokens.dart';
import 'omni_glossary_data.dart';
import 'omni_group.dart';
import 'omni_inputs.dart';
import 'omni_search.dart';

/// Biểu tượng `?` nhỏ gọn đặt cạnh mã phiếu / nhãn khó. Chạm mở bottom sheet
/// giải thích ngắn kèm lối sang Từ điển thuật ngữ đầy đủ.
class OmniTermTip extends StatelessWidget {
  const OmniTermTip({super.key, required this.code});

  final String code;

  @override
  Widget build(BuildContext context) {
    final term = omniGlossaryByCode(code);
    if (term == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: 'Giải thích ${term.code}',
      excludeSemantics: true,
      onTap: () => showOmniTermSheet(context, term.id),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => showOmniTermSheet(context, term.id),
        child: SizedBox.square(
          dimension: 36,
          child: Center(
            child: Container(
              width: 20,
              height: 20,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                shape: BoxShape.circle,
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Text(
                '?',
                style: OmniType.micro.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurfaceVariant,
                  height: 1,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Dòng mở nhanh Từ điển thuật ngữ đặt trong thân màn (giữ sạch `OmniAppBar`).
class OmniGlossaryLinkRow extends StatelessWidget {
  const OmniGlossaryLinkRow({
    super.key,
    required this.label,
    this.category,
    this.subtitle,
  });

  final String label;
  final String? category;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return OmniGroupSection(
      children: [
        OmniGroupRow(
          icon: LucideIcons.bookOpen,
          title: label,
          subtitle: subtitle,
          onTap: () =>
              showOmniGlossarySheet(context, initialCategory: category),
        ),
      ],
    );
  }
}

/// Sheet giải thích nhanh một thuật ngữ, có nút mở toàn bộ từ điển theo nhóm.
Future<void> showOmniTermSheet(BuildContext context, String termCode) {
  final term = omniGlossaryByCode(termCode);
  if (term == null) return Future.value();
  final scheme = Theme.of(context).colorScheme;
  return showOmniSheet<void>(
    context: context,
    builder: (sheet) => OmniSheetBody(
      semanticsLabel: 'Giải thích ${term.code}',
      header: OmniSheetHeader(title: term.title, subtitle: 'Mã: ${term.code}'),
      children: [
        OmniGroupSection(
          dividerIndent: OmniSpacing.lg,
          children: [
            Padding(
              padding: const EdgeInsets.all(OmniSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    term.detail,
                    style: OmniType.body.copyWith(color: scheme.onSurface),
                  ),
                  if (term.example case final ex?) ...[
                    const SizedBox(height: OmniSpacing.sm),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: OmniSpacing.md,
                        vertical: OmniSpacing.sm,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(OmniRadius.md),
                      ),
                      child: Text(
                        ex,
                        style: OmniType.bodySm.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.sheetGap),
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('glossary-open-all'),
              icon: LucideIcons.bookOpen,
              title: 'Xem tất cả thuật ngữ',
              onTap: () {
                Navigator.of(sheet).pop();
                showOmniGlossarySheet(context, initialCategory: term.cat);
              },
            ),
          ],
        ),
      ],
    ),
  );
}

/// Sheet tra cứu toàn bộ Từ điển thuật ngữ (37 mục / 5 nhóm, tìm không dấu).
Future<void> showOmniGlossarySheet(
  BuildContext context, {
  String? initialCategory,
  String? initialQuery,
}) {
  return showOmniSheet<void>(
    context: context,
    builder: (sheet) => _GlossarySheetContent(
      initialCategory: initialCategory ?? 'all',
      initialQuery: initialQuery ?? '',
    ),
  );
}

class _GlossarySheetContent extends StatefulWidget {
  const _GlossarySheetContent({
    required this.initialCategory,
    required this.initialQuery,
  });

  final String initialCategory;
  final String initialQuery;

  @override
  State<_GlossarySheetContent> createState() => _GlossarySheetContentState();
}

class _GlossarySheetContentState extends State<_GlossarySheetContent> {
  late String _category = widget.initialCategory;
  late String _query = widget.initialQuery;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final items = searchOmniGlossary(_query, category: _category);

    return OmniSheetBody(
      semanticsLabel: 'Từ điển thuật ngữ',
      header: const OmniSheetHeader(title: 'Từ điển thuật ngữ'),
      children: [
        OmniSearchField(
          fieldKey: const ValueKey('glossary-search'),
          initialValue: _query,
          hint: 'Tìm mã hoặc thuật ngữ (KG, RTV, CBM…)',
          debounce: Duration.zero,
          onChanged: (v) => setState(() => _query = v),
        ),
        const SizedBox(height: OmniSpacing.sm),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _CatChip(
                label: 'Tất cả (${omniGlossaryTerms.length})',
                selected: _category == 'all',
                onTap: () => setState(() => _category = 'all'),
              ),
              for (final cat in omniGlossaryCategories) ...[
                const SizedBox(width: OmniSpacing.xs),
                _CatChip(
                  label: cat.id == 'phieu_kho'
                      ? cat.label
                      : '${cat.label} (${omniGlossaryCountIn(cat.id)})',
                  selected: _category == cat.id,
                  onTap: () => setState(() => _category = cat.id),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: OmniSpacing.md),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: OmniSpacing.section),
            child: Text(
              'Không tìm thấy thuật ngữ phù hợp.',
              key: const ValueKey('glossary-empty'),
              textAlign: TextAlign.center,
              style: OmniType.body.copyWith(color: scheme.onSurfaceVariant),
            ),
          )
        else
          OmniGroupSection(
            dividerIndent: OmniSpacing.lg,
            children: [
              for (final term in items)
                Padding(
                  key: ValueKey('glossary-item-${term.id}'),
                  padding: const EdgeInsets.all(OmniSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: OmniSpacing.sm,
                        runSpacing: OmniSpacing.xxs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: OmniSpacing.sm,
                              vertical: OmniSpacing.xxs,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(
                                OmniRadius.sm,
                              ),
                              border: Border.all(color: scheme.outlineVariant),
                            ),
                            child: Text(
                              term.code,
                              style: OmniType.caption.copyWith(
                                fontWeight: FontWeight.w700,
                                color: scheme.onSurface,
                              ),
                            ),
                          ),
                          Text(
                            term.title,
                            style: OmniType.body.copyWith(
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurface,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: OmniSpacing.xs),
                      Text(
                        term.detail,
                        style: OmniType.bodySm.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      if (term.example case final ex?) ...[
                        const SizedBox(height: OmniSpacing.xxs),
                        Text(
                          ex,
                          style: OmniType.caption.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        const SizedBox(height: OmniSpacing.sm),
      ],
    );
  }
}

class _CatChip extends StatelessWidget {
  const _CatChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? scheme.onSurface : scheme.surface,
        shape: StadiumBorder(
          side: BorderSide(
            color: selected ? scheme.onSurface : scheme.outlineVariant,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 36),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: OmniSpacing.md,
                vertical: OmniSpacing.xs,
              ),
              child: Center(
                child: Text(
                  label,
                  maxLines: 1,
                  style: OmniType.caption.copyWith(
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? scheme.surface : scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
