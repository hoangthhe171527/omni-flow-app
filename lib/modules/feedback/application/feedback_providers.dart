import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/config/app_config.dart';
import '../../../core/device/platform_label.dart';
import '../../../core/network/api_client.dart';
import '../../../security/session/session_controller.dart';
import '../data/feedback_api.dart';
import '../domain/feedback_models.dart';

/// Phiên dùng được Góp ý: cờ `app_feedback` không tắt, API có
/// `feedback.core`, và có `feedback.report` hoặc `feedback.manage`. Thiếu một
/// trong ba thì mọi lối vào (menu Hệ thống, Tài khoản) ẩn.
final feedbackAvailableProvider = Provider<bool>((ref) {
  final s = ref.watch(sessionProvider);
  return s.featureEnabled(feedbackFeature) &&
      s.apiSupports(feedbackCapability) &&
      s.policy.canAny(FeedbackPermissions.any);
});

/// Bộ lọc của màn danh sách — sống tới khi rời màn.
final feedbackQueryProvider = StateProvider.autoDispose<FeedbackQuery>(
  (_) => const FeedbackQuery(),
);

/// Số trang đã nạp ("Xem thêm" tăng lên). Đổi bộ lọc thì về 1.
final feedbackPagesProvider = StateProvider.autoDispose<int>((ref) {
  ref.watch(feedbackQueryProvider);
  return 1;
});

/// Danh sách theo bộ lọc: nạp đủ [pages] trang, ghép lại; `meta` của trang
/// cuối (số đếm không theo bộ lọc nên trang nào cũng như nhau).
final feedbackListProvider = FutureProvider.autoDispose
    .family<FeedbackPage, (FeedbackQuery, int)>((ref, arg) async {
      final (query, pages) = arg;
      final api = ref.watch(feedbackApiProvider);
      final items = <FeedbackSummary>[];
      FeedbackListMeta meta = const FeedbackListMeta();
      for (var p = 1; p <= pages; p++) {
        final page = await api.list(query, page: p);
        items.addAll(page.items);
        meta = page.meta;
        if (p >= page.meta.lastPage) break;
      }
      return FeedbackPage(items: items, meta: meta);
    });

final feedbackDetailProvider = FutureProvider.autoDispose
    .family<FeedbackDetail, String>(
      (ref, id) => ref.watch(feedbackApiProvider).show(id),
    );

/// Ảnh màn hình: chụp hoặc chọn từ thư viện.
enum FeedbackImageSource { camera, gallery }

/// Trình chọn ảnh của máy; test ghi đè. Đọc sẵn byte để chạy cả bản web.
typedef FeedbackImagePicker =
    Future<UploadSource?> Function(FeedbackImageSource source);

/// Trình chọn không mở được (từ chối quyền…); [message] cho người dùng.
class FeedbackPickError implements Exception {
  const FeedbackPickError(this.message);
  final String message;
}

/// Trần `POST /feedback/{id}/attachments` (10MB).
const feedbackImageMaxBytes = 10 * 1024 * 1024;

/// Tối đa 10 tệp mỗi góp ý (§2.2).
const feedbackMaxImages = 10;

final feedbackImagePickerProvider = Provider<FeedbackImagePicker>(
  (_) => _pickOnDevice,
);

Future<UploadSource?> _pickOnDevice(FeedbackImageSource source) async {
  try {
    final x = await ImagePicker().pickImage(
      source: source == FeedbackImageSource.camera
          ? ImageSource.camera
          : ImageSource.gallery,
      imageQuality: 85,
      maxWidth: 2400,
      maxHeight: 2400,
    );
    if (x == null) return null;
    return (
      name: x.name,
      path: kIsWeb ? null : x.path,
      bytes: await x.readAsBytes(),
    );
  } on PlatformException {
    throw FeedbackPickError(
      source == FeedbackImageSource.camera
          ? 'Không mở được máy ảnh — kiểm tra quyền máy ảnh trong Cài đặt.'
          : 'Không mở được thư viện ảnh — kiểm tra quyền trong Cài đặt.',
    );
  }
}

/// Ngữ cảnh tự ghi khi gửi (§2.5 `context`): app, phiên bản, hệ điều hành,
/// khung nhìn (điểm logic).
FeedbackDraftContext feedbackDeviceContext(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return FeedbackDraftContext(
    client: 'app',
    version: AppConfig.appVersion,
    platform: runtimePlatformLabel(),
    viewport: '${size.width.round()}x${size.height.round()}',
  );
}

/// Thân `POST /feedback` (§2.2): chỉ khoá có giá trị.
Map<String, dynamic> feedbackCreateBody({
  required String title,
  String? description,
  String? screenLabel,
  String? screenUrl,
  String? priority,
  FeedbackDraftContext? context,
}) {
  final d = description?.trim() ?? '';
  final label = screenLabel?.trim() ?? '';
  return {
    'title': title.trim(),
    if (d.isNotEmpty) 'description': d,
    if (label.isNotEmpty)
      'screen': {
        'label': label,
        if ((screenUrl ?? '').trim().isNotEmpty) 'url': screenUrl!.trim(),
      },
    'priority': ?priority,
    if (context != null) 'context': context.toJson(),
  };
}

/// Mọi lệnh ghi của màn Góp ý; ghi xong làm mới danh sách + chi tiết.
class FeedbackActions {
  FeedbackActions(this._ref);

  final Ref _ref;

  FeedbackApi get _api => _ref.read(feedbackApiProvider);

  void _refresh([String? id]) {
    _ref.invalidate(feedbackListProvider);
    if (id != null) _ref.invalidate(feedbackDetailProvider(id));
  }

  /// Gửi góp ý rồi tải ảnh lần lượt. Trả góp ý mới + số ảnh không tải được.
  Future<(FeedbackDetail, int)> create(
    Map<String, dynamic> body, {
    List<UploadSource> images = const [],
  }) async {
    final created = await _api.create(body);
    final failed = await _upload(created.id, images);
    // Chi tiết của góp ý mới chưa ai mở: chỉ làm mới danh sách.
    _refresh();
    return (created, failed);
  }

  /// Sửa góp ý của mình khi còn Mới (+ ảnh mới). Trả số ảnh không tải được.
  Future<int> update(
    String id,
    Map<String, dynamic> fields, {
    List<UploadSource> images = const [],
  }) async {
    if (fields.isNotEmpty) await _api.update(id, fields);
    final failed = await _upload(id, images);
    _refresh(id);
    return failed;
  }

  Future<int> _upload(String id, List<UploadSource> images) async {
    var failed = 0;
    for (final img in images) {
      try {
        await _api.uploadAttachment(id, img);
      } on Object {
        failed++;
      }
    }
    return failed;
  }

  Future<void> setPriority(String id, String priority) async {
    await _api.update(id, {'priority': priority});
    _refresh(id);
  }

  Future<void> start(String id) async {
    await _api.changeStatus(id, FeedbackStatus.dangLam);
    _refresh(id);
  }

  Future<void> fix(String id, {String? comment, String? prUrl}) async {
    await _api.changeStatus(
      id,
      FeedbackStatus.daSua,
      comment: comment,
      prUrl: prUrl,
    );
    _refresh(id);
  }

  Future<void> verify(String id) async {
    await _api.verify(id);
    _refresh(id);
  }

  Future<void> reopen(String id, {String? comment}) async {
    await _api.reopen(id, comment: comment);
    _refresh(id);
  }

  Future<void> reply(String id, String body) async {
    await _api.comment(id, body.trim());
    _refresh(id);
  }
}

final feedbackActionsProvider = Provider<FeedbackActions>(FeedbackActions.new);
