import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/realtime/realtime_client.dart';
import '../../../security/session/session_controller.dart';
import '../../tasks/tasks_domain.dart';
import '../data/org_units_api.dart';
import '../data/plans_api.dart';
import '../domain/board_person.dart';
import '../domain/org_unit.dart';
import '../domain/plan.dart';
import '../domain/plan_permissions.dart';
import '../domain/trashed_item.dart';

final _planEntityChannelProvider = Provider<String?>((ref) {
  final tenantId = ref.watch(sessionProvider).tenant?.id;
  return (tenantId == null || tenantId.isEmpty)
      ? null
      : 'tenant.$tenantId.entities';
});

/// Tín hiệu làm mới bảng / cơ cấu khi một thiết bị khác thay đổi nó.
final planRealtimeSignalProvider = NotifierProvider<PlanRealtimeSignal, int>(
  PlanRealtimeSignal.new,
);

class PlanRealtimeSignal extends Notifier<int> {
  static const _coalesceWindow = Duration(milliseconds: 400);
  Timer? _coalesce;

  @override
  int build() {
    final channel = ref.watch(_planEntityChannelProvider);
    if (channel != null) {
      final unsubscribe = ref
          .watch(realtimeClientProvider)
          .subscribePrivate(channel, _onEvent);
      ref.onDispose(unsubscribe);
    }
    ref.onDispose(() => _coalesce?.cancel());
    return 0;
  }

  void _onEvent(RealtimeEvent event) {
    if (event.event != 'entity.changed') return;
    if (!const {'project', 'org_unit'}.contains(event.data['type'])) return;

    _coalesce?.cancel();
    _coalesce = Timer(_coalesceWindow, () => state = state + 1);
  }

  void bump() {
    _coalesce?.cancel();
    state = state + 1;
  }
}

/// Ba bảng hệ thống (Đàn cơ, Đàn điện, Việc lẻ) cho các ô chọn bảng — lọc
/// Việc đã lưu trữ, Tiến độ. Mục Dự án đã bỏ (15/12/2026): `GET /projects`
/// còn trả dự án cũ tới khi API dọn dữ liệu, app chỉ giữ bảng hệ thống.
final systemPlansProvider = FutureProvider.autoDispose<List<Plan>>((ref) async {
  ref.lingerAfterLastListener();
  ref.watch(planRealtimeSignalProvider);
  final plans = await ref.watch(plansApiProvider).plans();
  return [
    for (final p in plans)
      if (p.isSystem) p,
  ];
});

/// autoDispose có ân hạn như các provider của bảng (xem [kBoardKeepAlive]):
/// trước đây mọi kế hoạch từng mở trong phiên vẫn tải lại ở mỗi tick realtime.
final planProvider = FutureProvider.autoDispose.family<Plan, String>((ref, id) {
  ref.lingerAfterLastListener();
  ref.watch(planRealtimeSignalProvider);
  return ref.watch(plansApiProvider).plan(id);
});

/// Quãng ân hạn trước khi bảng / KPI / dòng việc bị dọn sau khi rời màn.
///
/// Ba provider ấy theo dõi tín hiệu realtime — và KHÔNG autoDispose thì sau
/// khi đóng bảng, mỗi tick ở xưởng vẫn kéo theo một lượt tải lại toàn bộ việc
/// của dự án đó, cho một màn hình không ai còn nhìn. Mở mười bảng trong ngày
/// là mười lượt tải lại cho mỗi sự kiện.
///
/// Không autoDispose trần: quản đốc mở một cây đàn ra xem rồi quay lại bảng
/// trong vài giây, và bảng phải còn nguyên. Hai phút là đủ cho một lượt đi
/// về như thế, và đủ ngắn để không giữ mười bảng cả buổi.
const kBoardKeepAlive = Duration(minutes: 2);

extension on Ref<Object?> {
  /// Sống thêm [kBoardKeepAlive] sau khi người nghe cuối cùng rời đi.
  void lingerAfterLastListener() {
    final link = keepAlive();
    final timer = Timer(kBoardKeepAlive, link.close);
    // Đóng link CŨ mỗi lần rebuild, không chỉ huỷ timer: Riverpod không dọn
    // danh sách link khi rebuild, nên một link còn mở mà timer của nó đã bị
    // huỷ là một provider không bao giờ được dọn.
    onDispose(() {
      timer.cancel();
      link.close();
    });
  }
}

/// Mọi việc trong một dự án — hết các trang, không chỉ trang đầu.
///
/// Theo dõi [taskRealtimeSignalProvider]: hai người cùng mở bảng, một người
/// chuyển công đoạn, và người kia phải thấy. Không có dòng này thì bảng đứng
/// yên cho tới khi ai đó kéo để tải lại — và trên một bảng, "đứng yên" đọc
/// giống hệt "không có gì thay đổi".
///
/// autoDispose có ân hạn (xem [kBoardKeepAlive]): rời màn đủ lâu thì tín hiệu
/// realtime không còn kéo theo lượt tải lại nào cho bảng này nữa.
final planTasksProvider = FutureProvider.autoDispose.family<PlanTasks, String>((
  ref,
  planId,
) {
  ref.lingerAfterLastListener();
  ref.watch(taskRealtimeSignalProvider);

  return loadAllTasksInPlan(ref.watch(plansApiProvider), planId);
});

/// Khoá của một bảng theo phạm vi lưu trữ (Bộ lọc › Lưu trữ).
typedef PlanTasksScope = ({String planId, String archived});

/// Việc của kế hoạch theo phạm vi lưu trữ: `active` là đúng
/// [planTasksProvider] (cùng một lượt tải, cùng realtime); `archived` / `all`
/// tải riêng (`GET /tasks?archived=`) — server lọc, như web.
final planTasksScopedProvider = FutureProvider.autoDispose
    .family<PlanTasks, PlanTasksScope>((ref, key) {
      if (key.archived == 'active') {
        return ref.watch(planTasksProvider(key.planId).future);
      }
      ref.watch(taskRealtimeSignalProvider);
      return loadAllTasksInPlan(
        ref.watch(plansApiProvider),
        key.planId,
        archived: key.archived,
      );
    });

/// Id kế hoạch hệ thống Đàn cơ (`GET /tasks/ap/project`) cho mục menu Đàn cơ.
/// Server lấy hoặc tạo một lần mỗi công ty; giữ trong phiên.
final acousticPlanIdProvider = FutureProvider.autoDispose<String>((ref) {
  ref.lingerAfterLastListener();
  return ref.watch(plansApiProvider).acousticPlanId();
});

/// Thùng rác công việc của một kế hoạch.
final trashedTasksProvider = FutureProvider.autoDispose
    .family<List<TrashedItem>, String>((ref, planId) {
      ref.watch(taskRealtimeSignalProvider);
      return ref.watch(plansApiProvider).trashedTasks(planId: planId);
    });

/// Khoá của một bảng đang nhìn: dự án nào, lọc theo ai.
///
/// Record, nên hai khoá cùng giá trị là một — và [BoardPerson] có `==`.
typedef BoardKey = ({String planId, BoardPerson person});

/// Bảng đã lọc theo người và chia cột — kết quả của [boardBucketsProvider].
class BoardBuckets {
  const BoardBuckets({
    required this.columns,
    required this.buckets,
    required this.truncated,
  });

  /// Chia việc vào cột theo `section_id`, sau khi lọc theo [person].
  ///
  /// Lọc TRƯỚC khi chia cột, nên con số cạnh tên nhóm việc là số việc của
  /// người đang lọc chứ không phải của cả nhóm. Ngược lại thì cột ghi "8 việc"
  /// mà chỉ vẽ ra 2 — và người đọc tin con số.
  ///
  /// Việc không thuộc nhóm nào — hoặc thuộc một nhóm đã bị xoá — rơi vào cột
  /// ĐẦU chứ không bị bỏ đi. Một cây đàn không ai thấy là một cây đàn không ai
  /// làm. Dự án chưa khai nhóm việc nào vẫn xem được: một cột duy nhất.
  ///
  /// Kho nối Xưởng: việc tân trang mà cây đã giao khách
  /// ([Task.isDeliveredRefurbish]) nằm ở cột ảo [PlanSection.delivered] đứng
  /// CUỐI, thay cho nhóm việc đã lưu. Cột ảo chỉ có khi có việc như vậy, và luôn
  /// đứng cuối nên chỉ số các cột thật không đổi. [sections] có lẫn cột ảo
  /// (gọi lại với `board.columns`) thì nó bị bỏ ra trước khi chia.
  factory BoardBuckets.build(
    PlanTasks loaded,
    List<PlanSection> sections,
    BoardPerson person,
  ) {
    final real = [
      for (final s in sections)
        if (!s.isDelivered) s,
    ];
    final columns = real.isEmpty
        ? const [PlanSection(id: '', name: 'Tất cả công việc')]
        : real;
    final byId = {for (var i = 0; i < columns.length; i++) columns[i].id: i};
    final buckets = List.generate(columns.length, (_) => <Task>[]);
    final delivered = <Task>[];

    for (final task in loaded.tasks) {
      if (!person.matches(task.assigneeIds)) continue;
      if (task.isDeliveredRefurbish) {
        delivered.add(task);
        continue;
      }
      buckets[byId[task.sectionId ?? ''] ?? 0].add(task);
    }

    return BoardBuckets(
      columns: delivered.isEmpty
          ? columns
          : [...columns, PlanSection.delivered],
      buckets: delivered.isEmpty ? buckets : [...buckets, delivered],
      truncated: loaded.truncated,
    );
  }

  /// Các cột của bảng — ít nhất một.
  final List<PlanSection> columns;

  /// Việc của từng cột, thẳng hàng với [columns].
  final List<List<Task>> buckets;

  /// Dự án vượt trần [kMaxTasksOnBoard]: bảng chỉ vẽ được một phần.
  final bool truncated;

  int countOf(int index) => buckets[index].length;

  /// Tổng số việc đang hiện trên mọi cột.
  int get total => buckets.fold<int>(0, (sum, b) => sum + b.length);

  /// Bảng sau khi việc [taskId] được thả vào cột [toColumn] tại chỉ số
  /// [index] (tính trong cột đích SAU khi đã bỏ việc đó), mang `sectionId`
  /// mới. Số cột giữ nguyên; không có việc đó, hoặc [toColumn] nằm ngoài bảng,
  /// thì trả nguyên bảng.
  BoardBuckets moved(String taskId, int toColumn, int index, String sectionId) {
    if (toColumn < 0 || toColumn >= buckets.length) return this;
    Task? found;
    for (final bucket in buckets) {
      for (final task in bucket) {
        if (task.id == taskId) found = task;
      }
    }
    if (found == null) return this;
    final next = [
      for (final bucket in buckets)
        [
          for (final task in bucket)
            if (task.id != taskId) task,
        ],
    ];
    final target = next[toColumn];
    target.insert(
      index.clamp(0, target.length),
      found.copyWith(sectionId: sectionId),
    );

    return BoardBuckets(columns: columns, buckets: next, truncated: truncated);
  }

  /// Chỉ giữ các việc có id trong [ids] (kết quả tìm). Cột giữ nguyên, kể cả
  /// cột rỗng: số 0 cạnh tên nhóm cũng là một câu trả lời.
  BoardBuckets only(Set<String> ids) => BoardBuckets(
    columns: columns,
    buckets: [
      for (final bucket in buckets)
        [
          for (final task in bucket)
            if (ids.contains(task.id)) task,
        ],
    ],
    truncated: truncated,
  );
}

/// Bảng đã lọc và chia cột, tính MỘT lần cho mỗi (dự án, bộ lọc).
///
/// Trước đây `_Board.build` lọc 500 việc rồi chia cột ở mỗi lần dựng lại —
/// và nó dựng lại mỗi cú vuốt sang trang (setState cho chỉ báo), mỗi lần
/// quyền đổi, mỗi lần cha dựng lại vì bất kỳ lý do gì. Ở đây chỉ tính lại khi
/// việc, cột, hay bộ lọc đổi.
///
/// Trạng thái đang tải / lỗi của nguồn đi thẳng ra, KỂ CẢ khi đã có dữ liệu:
/// tải lại theo realtime thì bảng vẫn vẽ rổ cũ (màn đọc `valueOrNull`), không
/// nháy sang vòng xoay. `whenData` sẽ đánh rơi dữ liệu cũ đúng lúc đó.
final boardBucketsProvider = Provider.autoDispose
    .family<AsyncValue<BoardBuckets>, BoardKey>((ref, key) {
      final sections =
          ref.watch(
            planProvider(
              key.planId,
            ).select((plan) => plan.valueOrNull?.sections),
          ) ??
          const <PlanSection>[];
      final tasks = ref.watch(planTasksProvider(key.planId));
      final loaded = tasks.valueOrNull;

      if (loaded == null) {
        return switch (tasks) {
          AsyncError(:final error, :final stackTrace) => AsyncError(
            error,
            stackTrace,
          ),
          _ => const AsyncLoading(),
        };
      }

      final built = AsyncData(BoardBuckets.build(loaded, sections, key.person));
      if (tasks.isLoading) {
        return const AsyncLoading<BoardBuckets>().copyWithPrevious(
          built,
          isRefresh: tasks.isRefreshing,
        );
      }
      if (tasks.hasError) {
        return AsyncError<BoardBuckets>(
          tasks.error!,
          tasks.stackTrace!,
        ).copyWithPrevious(built);
      }

      return built;
    }, name: 'boardBuckets');

/// Bảng hệ thống đang chạy mà người dùng quản lý được (server trả 403 cho
/// bảng khác) — như web `SendWorkshopDialog`.
final workshopPlansProvider = FutureProvider.autoDispose<List<Plan>>((
  ref,
) async {
  final session = ref.watch(sessionProvider);
  final me = session.user?.id;
  final manageAll = ref.watch(taskAccessProvider).isAssigner;
  final plans = await ref.watch(plansApiProvider).plans();
  return [
    for (final p in plans)
      if (p.isSystem &&
          p.planStatus == PlanStatus.active &&
          (manageAll || (me != null && p.roleOf(me).canManagePlan)))
        p,
  ];
});

/// Luật quyền trên một dự án cho người đang đăng nhập (VIEC-6): một chỗ cho
/// mọi màn — xem [PlanPermissions] (nguồn từng luật ở API).
final planPermissionsProvider = Provider<PlanPermissions>((ref) {
  final access = ref.watch(taskAccessProvider);
  return PlanPermissions(
    userId: ref.watch(sessionProvider.select((s) => s.user?.id)),
    canWrite: access.canUpdate,
    manageAll: access.isAssigner,
  );
});

/// Quyền đọc cơ cấu tổ chức (`organization.org_units.read`) — thiếu thì
/// không gọi `/org-units` (API 403), như web #274.
const orgUnitsReadPermission = 'organization.org_units.read';

/// Cơ cấu tổ chức (`GET /org-units`) cho Cài đặt công việc và sheet Tạo
/// nhóm làm việc. Rỗng khi thiếu [orgUnitsReadPermission] (không gọi mạng).
final orgUnitsProvider = FutureProvider.autoDispose<List<OrgUnit>>((ref) {
  ref.watch(planRealtimeSignalProvider);
  if (!ref.watch(accessProvider).can(orgUnitsReadPermission)) {
    return const <OrgUnit>[];
  }
  return ref.watch(orgUnitsApiProvider).list();
});
