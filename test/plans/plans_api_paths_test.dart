import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/plans/data/plans_api.dart';

/// App gọi ĐÚNG địa chỉ nào.
///
/// Lỗ hổng mà bài này bịt: test hợp đồng đọc bản ghi từ FILE, nên nó chứng
/// minh app hiểu được hình dạng phản hồi — nhưng không hề chạm tới địa chỉ đã
/// gửi đi. `feed()` (Dòng việc, đã bỏ) từng viết `'/feed'` thay vì `'/tasks/feed'`, gọi vào một
/// đường dẫn không tồn tại, và mọi bài kiểm vẫn xanh. Nó chỉ lộ ra khi mở app
/// thật lên và thấy màn hình báo "The route api/v1/feed could not be found."
///
/// Đây là lần thứ tư trong dự án này app đánh trượt một thứ API không phục vụ.
/// Ba lần trước là tên trường; lần này là đường dẫn.
void main() {
  late _RecordingAdapter adapter;
  late PlansApi api;

  setUp(() {
    adapter = _RecordingAdapter();
    api = PlansApi(ApiClient(Dio()..httpClientAdapter = adapter));
  });

  String pathOf() => adapter.singleRequest.uri.path;

  test('plans gọi /projects (đủ các trang)', () async {
    await api.plans();

    expect(pathOf(), '/api/v1/projects');
  });

  test('plan gọi /projects/{id}', () async {
    await api.plan('p1');

    expect(pathOf(), '/api/v1/projects/p1');
  });
}

class _RecordingAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  /// Thân phản hồi. Đổi được để kiểm những khoá NGOÀI `data` — `truncated`
  /// nằm ở cấp gốc, và nếu app không đọc nó thì trần 200 việc lại quay về cắt
  /// im lặng.
  String body = '{"success":true,"data":[]}';

  RequestOptions get singleRequest {
    expect(requests, hasLength(1));
    return requests.single;
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);

    // `data` phải là mảng cho feed và object cho phần còn lại; trả về mảng
    // rỗng thì `response.object` vẫn đọc được như map rỗng.
    return ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
