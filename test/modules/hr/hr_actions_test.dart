import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/hr/application/hr_actions.dart';
import 'package:omni_app/modules/hr/application/hr_providers.dart';
import 'package:omni_app/modules/hr/data/hr_api.dart';
import 'package:omni_app/modules/hr/domain/hr_models.dart';

/// Ghi lại lượt gọi; mọi phương thức khác không được dùng.
class _FakeHrApi implements HrApi {
  final calls = <String>[];
  Object? failWith;

  Future<T> _record<T>(String call, T value) async {
    calls.add(call);
    if (failWith != null) throw failWith!;
    return value;
  }

  @override
  Future<HrRequest> submitRequest(Map<String, dynamic> body) => _record(
    'submit:${body['type']}',
    HrRequest.fromJson({'id': 'r1', 'type': 'phep', 'status': 'cho'}),
  );

  @override
  Future<void> cancelRequest(String id) => _record('cancel:$id', null);

  @override
  Future<Payslip> ackPayslip(String period, {required bool ok, String? note}) =>
      _record('ack:$period:$ok:${note ?? ''}', Payslip.fromJson(period, {}));

  @override
  Future<int> remind() => _record('remind', 3);

  @override
  Future<void> decideOtPending(
    String membershipId,
    String date, {
    required bool approve,
  }) => _record('ot:$membershipId:$date:$approve', null);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _FakeHrApi api;
  late ProviderContainer container;
  var requests = 0;
  var payslips = 0;
  var payslipOne = 0;
  var workshop = 0;

  setUp(() {
    api = _FakeHrApi();
    requests = payslips = payslipOne = workshop = 0;
    container = ProviderContainer(
      overrides: [
        hrApiProvider.overrideWithValue(api),
        hrMyRequestsProvider.overrideWith((ref) async {
          requests++;
          return const HrMyRequests();
        }),
        hrPayslipsProvider.overrideWith((ref) async {
          payslips++;
          return const <PayslipSummary>[];
        }),
        hrPayslipProvider.overrideWith((ref, period) async {
          payslipOne++;
          return Payslip.fromJson(period, {});
        }),
        hrWorkshopProvider.overrideWith((ref) async {
          workshop++;
          throw StateError('không cần dữ liệu');
        }),
      ],
    );
    addTearDown(container.dispose);
    // Giữ các provider autoDispose sống để đếm được lượt tải lại.
    container
      ..listen(hrMyRequestsProvider, (_, _) {})
      ..listen(hrPayslipsProvider, (_, _) {})
      ..listen(hrPayslipProvider('2026-10'), (_, _) {})
      ..listen(hrWorkshopProvider, (_, _) {});
  });

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('gửi đơn: gọi API rồi tải lại Đơn của tôi', () async {
    await settle();
    expect(requests, 1);
    await container.read(hrActionsProvider).submitRequest({'type': 'phep'});
    await settle();
    expect(api.calls, ['submit:phep']);
    expect(requests, 2);
  });

  test('gửi đơn lỗi: không tải lại, lỗi ném ra cho màn hiển thị', () async {
    await settle();
    api.failWith = StateError('422');
    await expectLater(
      container.read(hrActionsProvider).submitRequest({'type': 'phep'}),
      throwsStateError,
    );
    await settle();
    expect(requests, 1);
  });

  test('huỷ đơn: gọi API rồi tải lại Đơn của tôi', () async {
    await settle();
    await container.read(hrActionsProvider).cancelRequest('r9');
    await settle();
    expect(api.calls, ['cancel:r9']);
    expect(requests, 2);
  });

  test('xác nhận / hỏi lại phiếu lương: tải lại phiếu và danh sách', () async {
    await settle();
    final actions = container.read(hrActionsProvider);
    await actions.ackPayslip('2026-10', ok: true);
    await settle();
    expect(payslips, 2);
    expect(payslipOne, 2);
    await actions.ackPayslip('2026-10', ok: false, note: 'sai OT');
    await settle();
    expect(api.calls, ['ack:2026-10:true:', 'ack:2026-10:false:sai OT']);
    expect(payslips, 3);
  });

  test('nhắc chấm công: trả số người, không đụng danh sách', () async {
    await settle();
    final sent = await container.read(hrActionsProvider).remind();
    await settle();
    expect(sent, 3);
    expect(requests, 1);
    expect(workshop, 1);
  });

  test('duyệt OT: gọi API rồi tải lại bảng xưởng', () async {
    await settle();
    await container
        .read(hrActionsProvider)
        .decideOtPending('m1', '2026-11-29', approve: true);
    await settle();
    expect(api.calls, ['ot:m1:2026-11-29:true']);
    expect(workshop, 2);
  });
}
