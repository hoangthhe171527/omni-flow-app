import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../application/tasks_providers.dart';
import '../../data/tasks_api.dart';
import '../../domain/reminder_presets.dart';
import '../../domain/task_reminder.dart';

/// Chọn ngày + giờ nhắc; null = huỷ. Tiêm được để test không mở lịch / đồng
/// hồ của hệ thống.
typedef ReminderPicker = Future<DateTime?> Function(BuildContext context);

/// Lịch rồi đồng hồ, THEO GIỜ VIỆT NAM (web `vnDateTime`), không theo múi
/// giờ máy. Ngày từ hôm nay (VN) tới +365 (server: `after:now`,
/// `before:+366 days`).
Future<DateTime?> pickReminderTime(BuildContext context) async {
  final vnToday = VnTime.today();
  final today = DateTime(vnToday.year, vnToday.month, vnToday.day);
  final day = await pickOmniDate(
    context: context,
    initialDate: today,
    firstDate: today,
    lastDate: today.add(const Duration(days: 365)),
  );
  if (day == null || !context.mounted) return null;
  final next = VnTime.now().add(const Duration(hours: 1));
  final time = await pickOmniTime(
    context: context,
    initialTime: TimeOfDay(hour: next.hour, minute: 0),
  );
  if (time == null) return null;

  return vnDateTime(day, time.hour, time.minute);
}

/// Sheet "Nhắc việc" (artifact viec-nhac; web `reminders-section.tsx`).
///
///  * Danh sách lời nhắc người này thấy (`GET /tasks/{id}/reminders`): giờ,
///    "Chỉ tôi / Mọi người · Chờ gửi / Đã gửi / Bỏ qua".
///  * Mốc nhanh như web (`reminderPresets`, giờ VN) + "Chọn ngày giờ…", Gửi
///    cho "Chỉ tôi | Mọi người" (chỉ khi [canEveryone]: server — sửa được
///    việc), nút đáy "Đặt nhắc …" → `POST {remind_at, audience}`.
///  * × xoá: lời nhắc của mình, hoặc `everyone` khi [canManage] (server:
///    người khác → 403); chỉ lời nhắc còn chờ.
Future<void> showReminderSheet(
  BuildContext context, {
  required String taskId,
  required String? myUserId,
  required bool canEveryone,
  required bool canManage,
  ReminderPicker pick = pickReminderTime,
  DateTime Function() clock = DateTime.now,
}) {
  final messenger = ScaffoldMessenger.of(context);

  return showOmniViecSheet<void>(
    context: context,
    builder: (_) => ReminderSheet(
      taskId: taskId,
      myUserId: myUserId,
      canEveryone: canEveryone,
      canManage: canManage,
      pick: pick,
      clock: clock,
      messenger: messenger,
    ),
  );
}

class ReminderSheet extends ConsumerStatefulWidget {
  const ReminderSheet({
    super.key,
    required this.taskId,
    required this.myUserId,
    required this.canEveryone,
    required this.canManage,
    required this.pick,
    required this.messenger,
    this.clock = DateTime.now,
  });

  final String taskId;
  final String? myUserId;
  final bool canEveryone;
  final bool canManage;
  final ReminderPicker pick;
  final DateTime Function() clock;
  final ScaffoldMessengerState messenger;

  @override
  ConsumerState<ReminderSheet> createState() => _ReminderSheetState();
}

class _ReminderSheetState extends ConsumerState<ReminderSheet> {
  bool _everyone = false;
  bool _busy = false;

  /// Mốc đã chọn (mốc nhanh hoặc tự chọn) và khoá mốc nhanh (null = tự chọn).
  DateTime? _at;
  String? _presetKey;
  String? _error;

  static const _invalid =
      'Chọn một thời điểm trong tương lai, trong vòng một năm.';

  Future<void> _run(Future<void> Function(TasksApi api) write) async {
    if (_busy) return;
    // Container giữ trước lượt chờ: người dùng có thể đóng sheet giữa chừng,
    // và `ref` của một widget đã huỷ thì ném.
    final container = ProviderScope.containerOf(context, listen: false);
    final api = container.read(tasksApiProvider);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await write(api);
      container.invalidate(taskRemindersProvider(widget.taskId));
    } on ValidationException catch (e) {
      if (mounted) {
        setState(() => _error = e.firstFor('remind_at') ?? e.message);
      }
    } on AppException catch (e) {
      showOmniToast(null, e.message, messenger: widget.messenger);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _custom() async {
    final at = await widget.pick(context);
    if (at == null || !mounted) return;
    if (!isValidReminderTime(at, widget.clock())) {
      setState(() => _error = _invalid);
      return;
    }
    setState(() {
      _at = at;
      _presetKey = null;
      _error = null;
    });
  }

  Future<void> _add() async {
    final at = _at;
    if (at == null) return;
    // Mốc đã chọn có thể đã qua trong lúc sheet mở.
    if (!isValidReminderTime(at, widget.clock())) {
      setState(() => _error = _invalid);
      return;
    }
    final everyone = widget.canEveryone && _everyone;
    await _run((api) async {
      await api.addReminder(widget.taskId, at, everyone: everyone);
      if (mounted) {
        setState(() {
          _at = null;
          _presetKey = null;
        });
      }
      showOmniToast(
        null,
        'Đã đặt nhắc lúc ${_stamp(at)}.',
        messenger: widget.messenger,
      );
    });
  }

  bool _canDelete(TaskReminder r) {
    if (!r.isPending || r.id.isEmpty) return false;
    final mine = widget.myUserId != null && r.createdBy == widget.myUserId;

    return mine || (r.forEveryone && widget.canManage);
  }

  /// "09:00 hôm nay", "08:00 ngày mai", ngày khác "09:00 10/12" (giờ VN).
  String _stamp(DateTime at) {
    final days = VnTime.day(at).difference(VnTime.today(widget.clock())).inDays;
    final time = Formatters.time(at);
    return switch (days) {
      0 => '$time hôm nay',
      1 => '$time ngày mai',
      _ => '$time ${Formatters.dayMonth(at)}',
    };
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final secondary = scheme.onSurfaceVariant;
    final list = ref.watch(taskRemindersProvider(widget.taskId));
    final now = widget.clock();
    final presets = reminderPresets(now);
    final at = _at;

    return Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      label: 'Nhắc việc',
      child: OmniSheetBody(
        header: OmniSheetHeader(
          title: 'Nhắc việc',
          closeButton: OmniSheetCloseButton(
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ),
        footer: FilledButton(
          key: const Key('reminder-set'),
          onPressed: at == null || _busy ? null : _add,
          child: Text(
            at == null ? 'Đặt nhắc' : 'Đặt nhắc ${_stamp(at)}',
            maxLines: 1,
          ),
        ),
        children: [
          list.when(
            loading: () =>
                const OmniSkeletonList(count: 2, height: 56, inline: true),
            error: (e, _) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
              child: Text(
                e is AppException
                    ? e.message
                    : 'Chưa tải được lời nhắc. Thử lại khi có mạng.',
                textAlign: TextAlign.center,
                style: OmniType.bodySm.copyWith(color: secondary),
              ),
            ),
            data: (items) => items.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    child: Text(
                      'Chưa có lời nhắc nào.',
                      textAlign: TextAlign.center,
                      style: OmniType.bodySm.copyWith(color: secondary),
                    ),
                  )
                : OmniGroupSection(
                    dividerIndent: 46,
                    children: [
                      for (final r in items) _row(r, scheme, secondary),
                    ],
                  ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in presets)
                OmniChoicePill(
                  key: ValueKey('reminder-preset-${p.key}'),
                  label: p.label,
                  selected: _presetKey == p.key,
                  onTap: _busy
                      ? null
                      : () => setState(() {
                          _at = p.at;
                          _presetKey = p.key;
                          _error = null;
                        }),
                ),
              OmniChoicePill(
                key: const ValueKey('reminder-custom'),
                label: _presetKey == null && at != null
                    ? _stamp(at)
                    : 'Chọn ngày giờ…',
                icon: LucideIcons.calendarClock,
                selected: _presetKey == null && at != null,
                onTap: _busy ? null : _custom,
              ),
            ],
          ),
          if (_error case final e?)
            Text(
              e,
              key: const Key('reminder-error'),
              style: OmniType.bodySm.copyWith(color: scheme.error),
            ),
          if (widget.canEveryone) ...[
            OmniSegmented(
              key: const Key('reminder-audience'),
              labels: const ['Chỉ tôi', 'Mọi người'],
              index: _everyone ? 1 : 0,
              onChanged: (i) {
                if (!_busy) setState(() => _everyone = i == 1);
              },
            ),
            Text(
              '“Mọi người” gửi cho người làm, người giao và người theo dõi.',
              style: OmniType.bodySm.copyWith(color: secondary),
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(TaskReminder r, ColorScheme scheme, Color secondary) {
    final at = r.remindAt;
    final who = r.forEveryone ? 'Mọi người' : 'Chỉ tôi';
    final state = switch (r.status) {
      'sent' => 'Đã gửi',
      'skipped' => 'Bỏ qua',
      _ => 'Chờ gửi',
    };
    final by =
        r.createdBy != null &&
            r.createdBy != widget.myUserId &&
            r.createdByName != null
        ? ' · ${r.createdByName}'
        : '';

    return OmniGroupRow(
      key: ValueKey('reminder-${r.id}'),
      icon: r.isPending ? LucideIcons.alarmClock : LucideIcons.alarmClockOff,
      title: at == null ? 'Không rõ giờ' : _stamp(at),
      subtitle: '$who · $state$by',
      chevron: false,
      trailing: _canDelete(r)
          ? IconButton(
              tooltip: 'Xoá lời nhắc',
              onPressed: _busy
                  ? null
                  : () =>
                        _run((api) => api.deleteReminder(widget.taskId, r.id)),
              style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
              icon: Icon(
                LucideIcons.x,
                size: OmniIconSize.md,
                color: secondary,
              ),
            )
          : null,
    );
  }
}
