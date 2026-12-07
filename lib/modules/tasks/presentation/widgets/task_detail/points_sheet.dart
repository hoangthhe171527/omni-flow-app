import 'package:flutter/material.dart';

import '../../../../../core/error/app_exception.dart';
import '../../../../../design/components/components.dart';
import '../../../../../design/tokens/tokens.dart';
import '../../../domain/task_points.dart';

/// Ghi điểm KPI; null = về mặc định kế hoạch. Ném [AppException] thì sheet ở
/// lại và báo lỗi.
typedef PointsSave = Future<void> Function(int? points);

/// Sheet "Điểm KPI" (artifact viec-diem; web `points-section.tsx`): bước −/+
/// to, "Về mặc định" một chạm, câu chia điểm khi nhiều người làm. Lưu →
/// `PUT /tasks/{id}/points`; 422 hiện dưới số (`errors.points`).
///
/// [points] là điểm riêng của việc (null = đang theo mặc định), [defaultPoints]
/// điểm mặc định kế hoạch, [people] số người làm, [kpiSections] tên các nhóm
/// "Đếm vào KPI tháng".
Future<void> showPointsSheet(
  BuildContext context, {
  required int? points,
  required int defaultPoints,
  required int people,
  required List<String> kpiSections,
  required PointsSave onSave,
}) => showOmniSheet<void>(
  context: context,
  builder: (_) => _PointsSheet(
    points: points,
    defaultPoints: defaultPoints,
    people: people,
    kpiSections: kpiSections,
    onSave: onSave,
  ),
);

class _PointsSheet extends StatefulWidget {
  const _PointsSheet({
    required this.points,
    required this.defaultPoints,
    required this.people,
    required this.kpiSections,
    required this.onSave,
  });

  final int? points;
  final int defaultPoints;
  final int people;
  final List<String> kpiSections;
  final PointsSave onSave;

  @override
  State<_PointsSheet> createState() => _PointsSheetState();
}

class _PointsSheetState extends State<_PointsSheet> {
  late int _value = widget.points ?? widget.defaultPoints;

  /// Đang theo mặc định kế hoạch (chưa bấm −/+ kể từ lần về mặc định).
  late bool _isDefault = widget.points == null;
  bool _busy = false;
  String? _error;

  Future<void> _save() async {
    if (_busy) return;
    final navigator = Navigator.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSave(_isDefault ? null : _value);
      navigator.pop();
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.firstFor('points') ?? e.message;
      });
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurfaceVariant;
    final names = widget.kpiSections.map((n) => '“$n”').join(', ');
    final explain = names.isEmpty
        ? 'Khi việc xong, điểm cộng cho người thực hiện.'
        : 'Khi việc xong hoặc vào nhóm $names, điểm cộng cho người thực hiện.';
    final share = widget.people >= 2
        ? ' ${widget.people} người làm: mỗi người '
              '${formatPoints(sharePoints(_value, widget.people))} điểm.'
        : ' Nhiều người làm thì chia đều.';

    return OmniSheetBody(
      semanticsLabel: 'Điểm KPI',
      header: const OmniSheetHeader(title: 'Điểm KPI'),
      footer: FilledButton(
        key: const Key('points-save'),
        onPressed: _busy ? null : _save,
        child: Text(
          _busy ? 'Đang lưu…' : 'Lưu ${formatPoints(_value)} điểm',
          maxLines: 1,
        ),
      ),
      children: [
        Center(
          child: OmniStepper(
            key: const Key('points-stepper'),
            large: true,
            value: _value,
            min: 0,
            max: kMaxTaskPoints,
            decrementLabel: 'Bớt 1 điểm',
            incrementLabel: 'Thêm 1 điểm',
            onChanged: _busy
                ? null
                : (n) => setState(() {
                    _value = n;
                    _isDefault = false;
                  }),
          ),
        ),
        if (_error case final e?)
          Text(
            e,
            key: const Key('points-error'),
            textAlign: TextAlign.center,
            style: OmniType.bodySm.copyWith(color: scheme.error),
          ),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Mặc định kế hoạch: ${formatPoints(widget.defaultPoints)} điểm',
              style: OmniType.bodySm.copyWith(color: muted),
            ),
            if (_isDefault)
              Text(
                ' · đang theo mặc định',
                style: OmniType.bodySm.copyWith(color: muted),
              )
            else
              TextButton(
                key: const Key('points-reset'),
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        _value = widget.defaultPoints;
                        _isDefault = true;
                      }),
                style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
                child: const Text('Về mặc định'),
              ),
          ],
        ),
        Text(
          '$explain$share',
          key: const Key('points-explain'),
          textAlign: TextAlign.center,
          style: OmniType.bodySm.copyWith(color: muted),
        ),
      ],
    );
  }
}
