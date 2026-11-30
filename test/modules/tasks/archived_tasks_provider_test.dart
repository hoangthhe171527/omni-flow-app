import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/network/api_envelope.dart';
import 'package:omni_app/modules/tasks/application/tasks_providers.dart';
import 'package:omni_app/modules/tasks/data/tasks_api.dart';
import 'package:omni_app/modules/tasks/domain/task.dart';

class _ArchivedApi implements TasksApi {
  final pages = <int>[];

  @override
  Future<Paged<Task>> archived({
    String? projectId,
    int page = 1,
    int perPage = 100,
  }) async {
    pages.add(page);
    return Paged(
      items: [
        Task.fromJson({'id': 'a$page', 'title': 'x'}),
      ],
      pagination: const ApiPagination.empty(),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Tín hiệu realtime không mở kênh: chỉ để bơm tay.
class _Signal extends TaskRealtimeSignal {
  @override
  int build() => 0;
}

ProviderContainer _container(_ArchivedApi api) {
  final container = ProviderContainer(
    overrides: [
      tasksApiProvider.overrideWithValue(api),
      taskRealtimeSignalProvider.overrideWith(_Signal.new),
    ],
  );
  addTearDown(container.dispose);
  container.listen(allArchivedTasksProvider, (_, _) {});
  return container;
}

void main() {
  test('việc đã lưu trữ không tải lại theo tín hiệu realtime', () async {
    final api = _ArchivedApi();
    final container = _container(api);

    final first = await container.read(allArchivedTasksProvider.future);
    expect(first.tasks, hasLength(1));
    expect(api.pages, [1]);

    final signal = container.read(taskRealtimeSignalProvider.notifier);
    for (var i = 0; i < 5; i++) {
      signal.bump();
    }
    await Future<void>.delayed(Duration.zero);
    await container.read(allArchivedTasksProvider.future);
    expect(api.pages, [1], reason: 'bơm tín hiệu 5 lần vẫn đúng 1 lượt gọi');
  });

  test('làm mới tay (kéo / sau khôi phục) vẫn tải lại', () async {
    final api = _ArchivedApi();
    final container = _container(api);
    await container.read(allArchivedTasksProvider.future);

    container.invalidate(allArchivedTasksProvider);
    await container.read(allArchivedTasksProvider.future);
    expect(api.pages, [1, 1]);
  });
}
