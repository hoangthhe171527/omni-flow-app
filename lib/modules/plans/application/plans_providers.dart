import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/active_tenant.dart';
import '../../../core/realtime/realtime_client.dart';
import '../../../security/session/session_controller.dart';
import '../../tasks/application/tasks_providers.dart';
import '../../tasks/domain/task.dart';
import '../data/org_units_api.dart';
import '../data/plans_api.dart';
import '../domain/board_person.dart';
import '../domain/org_unit.dart';
import '../domain/plan.dart';
import '../domain/plan_permissions.dart';
import '../domain/trashed_item.dart';
import '../domain/workshop_kpi.dart';
import '../domain/team.dart';

/// Một team cùng các dự án của nó, đã ghép sẵn để vẽ một khối trên màn.
class TeamWithPlans {
  const TeamWithPlans({
    required this.team,
    required this.plans,
    this.closedPlans = const [],
    this.synthetic = false,
  });

  final Team team;

  /// Kế hoạch đang chạy (`status` active, hoặc lạ / thiếu).
  final List<Plan> plans;

  /// Kế hoạch đã đóng (`done`) hoặc lưu trữ (`archived`): gập dưới dòng
  /// "Đã đóng (N)" ở cuối khối, không bị giấu khỏi app.
  final List<Plan> closedPlans;
  final bool synthetic;
}

final _planEntityChannelProvider = Provider<String?>((ref) {
  final tenantId = ref.watch(sessionProvider).tenant?.id;
  return (tenantId == null || tenantId.isEmpty)
      ? null
      : 'tenant.$tenantId.entities';
});

/// Tín hiệu làm mới cây Team → Dự án khi một thiết bị khác thay đổi nó.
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

/// Cây Teams cho màn danh sách.
///
/// Gọi hai lần rồi ghép ở client thay vì thêm một endpoint gộp: hai danh sách
/// này nhỏ (một xưởng có một team và hai dự án), và endpoint gộp sẽ là một
/// hình dạng thứ ba phải giữ đồng bộ với hai cái đã có.
///
/// autoDispose + [kBoardKeepAlive]: không autoDispose thì cả phiên mỗi sự kiện
/// project/org_unit kéo theo hai request cho một màn không ai nhìn.
final teamsWithPlansProvider = FutureProvider.autoDispose<List<TeamWithPlans>>((
  ref,
) async {
  ref.lingerAfterLastListener();
  ref.watch(planRealtimeSignalProvider);
  final api = ref.watch(plansApiProvider);
  final (teams, plans) = await (api.teams(), api.plans()).wait;

  return groupTeamsWithPlans(teams, plans);
});

/// Cây Teams lọc theo chữ ở SERVER (`GET /teams?search=`, `GET /projects?search=`).
///
/// Chuỗi rỗng là đúng [teamsWithPlansProvider]. Có chữ thì mỗi danh sách lọc
/// riêng theo TÊN của chính nó, nên một kế hoạch khớp mà team không khớp vẫn
/// hiện — dưới khối dựng từ `team_name` của nó, như mọi kế hoạch có team ngoài
/// danh sách. Để dành cho khi danh sách có phân trang; tab Việc hôm nay lọc
/// phía app trên dữ liệu đã tải đủ.
final teamsWithPlansSearchProvider = FutureProvider.autoDispose
    .family<List<TeamWithPlans>, String>((ref, search) async {
      final query = search.trim();
      if (query.isEmpty) return ref.watch(teamsWithPlansProvider.future);

      ref.watch(planRealtimeSignalProvider);
      final api = ref.watch(plansApiProvider);
      final (teams, plans) = await (
        api.teams(search: query),
        api.plans(search: query),
      ).wait;

      return groupTeamsWithPlans(teams, plans);
    });

/// Ghép team với kế hoạch của nó, giữ mọi kế hoạch — kể cả kế hoạch mồ côi.
List<TeamWithPlans> groupTeamsWithPlans(List<Team> teams, List<Plan> plans) {
  final byTeam = <String, List<Plan>>{};
  final closedByTeam = <String, List<Plan>>{};
  for (final plan in plans) {
    // Server không lọc theo `status` (trả cả `done` / `archived`). Kế hoạch
    // đang chạy hiện thẳng; đã đóng / lưu trữ gập dưới "Đã đóng (N)" — giấu
    // hẳn thì không còn chỗ nào trong app mở lại được. Trạng thái lạ đọc ra
    // `active` ([PlanStatus.parse]) nên không bị gập.
    final bucket = plan.planStatus == PlanStatus.active ? byTeam : closedByTeam;
    bucket.putIfAbsent(plan.teamId ?? '', () => []).add(plan);
  }

  final grouped = [
    for (final team in teams)
      TeamWithPlans(
        team: team,
        plans: byTeam[team.id] ?? const [],
        closedPlans: closedByTeam[team.id] ?? const [],
      ),
  ];

  // Dự án có team mà team ĐÓ không nằm trong danh sách vừa tải.
  //
  // Đây từng là chỗ dự án biến mất: app tra tên team trong `GET /teams` còn web
  // tra trong `GET /org-units` — hai bảng khác nhau — nên mỗi dự án tạo ở bên
  // này rơi vào "chưa xếp team" ở bên kia. API giờ giải sẵn `team_name`,
  // nên dựng được đúng khối cho nó thay vì dồn vào rổ mồ côi.
  //
  // Vẫn còn lý do khác để rơi vào đây: team bị lưu trữ (danh sách mặc định giấu
  // team đã lưu trữ), hoặc danh sách team tải hỏng. Cả hai đều KHÔNG được làm dự
  // án biến mất.
  final known = {for (final team in teams) team.id};
  final extraIds = <String>{
    for (final id in [...byTeam.keys, ...closedByTeam.keys])
      if (id.isNotEmpty && !known.contains(id)) id,
  };
  for (final id in extraIds) {
    final open = byTeam[id] ?? const <Plan>[];
    final closed = closedByTeam[id] ?? const <Plan>[];
    final name = [...open, ...closed]
        .map((p) => p.teamName)
        .firstWhere((n) => (n ?? '').isNotEmpty, orElse: () => null);

    grouped.add(
      TeamWithPlans(
        team: Team(id: id, name: name ?? 'Cần xếp lại team'),
        plans: open,
        closedPlans: closed,
        synthetic: true,
      ),
    );
  }

  // Dự án thật sự chưa xếp team. Chúng đi vào một khối riêng ở cuối chứ không
  // bị bỏ qua: giấu chúng nghĩa là công việc đang chạy biến mất khỏi app.
  final orphans = byTeam[''] ?? const <Plan>[];
  final closedOrphans = closedByTeam[''] ?? const <Plan>[];
  if (orphans.isNotEmpty || closedOrphans.isNotEmpty) {
    grouped.add(
      TeamWithPlans(
        team: const Team(id: '', name: 'Chưa xếp team'),
        plans: orphans,
        closedPlans: closedOrphans,
        synthetic: true,
      ),
    );
  }

  return grouped;
}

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

/// Thùng rác dự án của công ty.
final trashedPlansProvider = FutureProvider.autoDispose<List<TrashedItem>>((
  ref,
) {
  ref.watch(planRealtimeSignalProvider);
  return ref.watch(plansApiProvider).trashedPlans();
});

/// Số cây xong tháng này và mốc thưởng kế tiếp.
///
/// Tách khỏi [workshopFeedProvider]: hai lượt gọi mạng độc lập, và KPI phải
/// quét nhật ký cả tháng trong khi dòng hoạt động chỉ lấy vài chục dòng mới
/// nhất. Buộc chúng vào nhau là để cái chậm giữ cái nhanh lại.
final workshopKpiProvider = FutureProvider.autoDispose<WorkshopKpi>((ref) {
  ref.lingerAfterLastListener();
  ref.watch(taskRealtimeSignalProvider);

  return ref.watch(plansApiProvider).kpi(month: ref.watch(kpiMonthProvider));
});

/// KPI của MỘT kế hoạch trong một tháng (`/tasks/kpi?project_id=&month=`),
/// cho màn Báo cáo kế hoạch. Tháng là ngày 1 của tháng đó.
typedef PlanKpiKey = ({String planId, DateTime month});

final planKpiProvider = FutureProvider.autoDispose
    .family<WorkshopKpi, PlanKpiKey>((ref, key) {
      ref.watch(taskRealtimeSignalProvider);

      return ref
          .watch(plansApiProvider)
          .kpi(planId: key.planId, month: key.month);
    });

/// Tháng đang xem trên thẻ KPI. Luôn là ngày 1 của tháng đó.
///
/// Cuối tháng chủ xưởng đọc con số để trao thưởng (§B4) — nhưng ngày mùng 1
/// thì con số đã về 0, và tháng vừa khép lại là thứ không còn xem được ở đâu
/// cả. API nhận `?month=` từ lâu; app thì chưa từng gửi.
///
/// Không autoDispose: quản đốc lùi về tháng trước, mở một cây đàn ra xem, rồi
/// quay lại — và tháng phải còn nguyên. Dọn nó đi là đưa họ về tháng này mà
/// không nói gì.
final kpiMonthProvider = StateProvider<DateTime>((ref) {
  ref.watch(activeTenantIdProvider);
  final now = DateTime.now();

  return DateTime(now.year, now.month);
});

/// Số việc xong của tháng LIỀN TRƯỚC tháng đang xem — mốc so sánh cho thẻ KPI.
///
/// Provider riêng, không nhét vào [workshopKpiProvider]: lượt gọi này hỏng
/// thì thẻ chỉ mất một dòng "+6 so với tháng 8", chứ không được kéo cả con số
/// chính xuống theo. Không theo dõi tín hiệu realtime — một tháng đã khép
/// không đổi vì ai đó vừa tick một việc của tháng này.
final kpiPreviousDeliveredProvider = FutureProvider<int>((ref) async {
  final month = ref.watch(kpiMonthProvider);
  // `DateTime(y, 0)` tự lùi về tháng 12 năm trước.
  final previous = DateTime(month.year, month.month - 1);
  final kpi = await ref.watch(plansApiProvider).kpi(month: previous);

  return kpi.delivered;
});

/// Chuyện gì vừa xảy ra ở xưởng — chỉ những việc đã đánh dấu xong.
final workshopFeedProvider = FutureProvider.autoDispose<WorkshopFeed>((ref) {
  ref.lingerAfterLastListener();
  ref.watch(taskRealtimeSignalProvider);

  return ref.watch(plansApiProvider).feed(types: kFeedCompletionTypes);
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

/// Kế hoạch đang chạy mà người dùng quản lý được (server trả 403 cho kế hoạch
/// khác) — như web `SendWorkshopDialog`.
final workshopPlansProvider = FutureProvider.autoDispose<List<Plan>>((
  ref,
) async {
  final session = ref.watch(sessionProvider);
  final me = session.user?.id;
  final manageAll = ref.watch(taskAccessProvider).isAssigner;
  final plans = await ref.watch(plansApiProvider).plans();
  return [
    for (final p in plans)
      if (p.planStatus == PlanStatus.active &&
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

/// Mẫu dự án (phân đoạn Mẫu, `GET /projects?templates=1`). Chỉ tải khi mở
/// phân đoạn đó (web `enabled: tab === "templates"`).
final planTemplatesProvider = FutureProvider.autoDispose<List<Plan>>((ref) {
  ref.watch(planRealtimeSignalProvider);
  return ref.watch(plansApiProvider).templates();
});

/// Quyền đọc cơ cấu tổ chức (`organization.org_units.read`) — thiếu thì
/// không gọi `/org-units` (API 403), như web #274.
const orgUnitsReadPermission = 'organization.org_units.read';

/// Cơ cấu tổ chức (`GET /org-units`) cho màn Cơ cấu tổ chức và sheet Tạo
/// nhóm làm việc. Rỗng khi thiếu [orgUnitsReadPermission] (không gọi mạng).
final orgUnitsProvider = FutureProvider.autoDispose<List<OrgUnit>>((ref) {
  ref.watch(planRealtimeSignalProvider);
  if (!ref.watch(accessProvider).can(orgUnitsReadPermission)) {
    return const <OrgUnit>[];
  }
  return ref.watch(orgUnitsApiProvider).list();
});
