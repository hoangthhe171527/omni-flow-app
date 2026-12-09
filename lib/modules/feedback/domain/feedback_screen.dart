import '../../../core/nav/screen_menu.dart';
import 'feedback_models.dart';

/// Chọn màn theo menu (artifact "Góp ý: chọn màn theo menu", duyệt
/// 09/12/2026). Hàm thuần, chép luật của web `feedback/domain/screen.ts`: cây
/// màn ([ScreenMenu]) do tầng app dựng từ menu, ở đây chỉ đổi qua lại giữa
/// lựa chọn, thân gửi API và chữ hiển thị.

const feedbackScreenSeparator = ' › ';

/// Chữ của "Khác / không rõ màn" — cũng là nhãn lưu kèm `kind: other`.
const feedbackOtherScreenLabel = 'Khác / không rõ màn';

/// Màn đã lưu mà không còn trong menu của người xem, phiếu không lưu nhãn.
const feedbackGoneScreenLabel = 'Không còn trong menu';

/// Lựa chọn ở ô "Màn hình". [label] chỉ dùng khi màn không còn trong cây (sửa
/// phiếu cũ mà người sửa không thấy màn đó): giữ nguyên nhãn đã lưu.
sealed class FeedbackScreenPick {
  const FeedbackScreenPick({this.label});

  final String? label;

  /// Khoá so hai lựa chọn (bỏ qua nhãn).
  String get id;

  @override
  bool operator ==(Object other) =>
      other is FeedbackScreenPick && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

final class PickScreenItem extends FeedbackScreenPick {
  const PickScreenItem(this.app, this.item, {super.label});

  final String app;
  final String item;

  @override
  String get id => '$app/$item';
}

final class PickScreenApp extends FeedbackScreenPick {
  const PickScreenApp(this.app, {super.label});

  final String app;

  @override
  String get id => app;
}

final class PickScreenOther extends FeedbackScreenPick {
  const PickScreenOther({super.label});

  @override
  String get id => '~other';
}

/// Kiểu của màn đã lưu; phiếu cũ không có `kind` nhưng có `app`/`item` (API
/// suy từ đường dẫn) thì suy như API.
FeedbackScreenKind? feedbackScreenKind(FeedbackScreen? s) {
  if (s == null) return null;
  if (s.kind != null) return s.kind;
  if (s.item != null && s.app != null) return FeedbackScreenKind.item;
  if (s.app != null) return FeedbackScreenKind.app;
  return null;
}

/// Lựa chọn từ màn đã lưu (sửa góp ý). Phiếu cũ chỉ có nhãn / link → null.
FeedbackScreenPick? feedbackPickOf(FeedbackScreen? s) {
  final kind = feedbackScreenKind(s);
  if (s == null || kind == null) return null;
  return switch (kind) {
    FeedbackScreenKind.item when s.app != null && s.item != null =>
      PickScreenItem(s.app!, s.item!, label: s.label),
    FeedbackScreenKind.app when s.app != null => PickScreenApp(
      s.app!,
      label: s.label,
    ),
    FeedbackScreenKind.other => PickScreenOther(label: s.label),
    _ => null,
  };
}

/// Nhãn của lựa chọn: "Ứng dụng › Màn", "Ứng dụng", hoặc "Khác" — theo tên
/// HIỆN TẠI trong menu; màn không còn thì nhãn đã lưu; không có gì nữa thì
/// [fallback] (không bao giờ khoá thô).
String feedbackPickLabel(
  FeedbackScreenPick pick,
  ScreenMenu menu, {
  String fallback = feedbackOtherScreenLabel,
}) {
  switch (pick) {
    case PickScreenOther():
      return feedbackOtherScreenLabel;
    case PickScreenApp(:final app):
      return menu.app(app)?.name ?? _nonEmpty(pick.label) ?? fallback;
    case PickScreenItem(:final app, :final item):
      final a = menu.app(app);
      final i = menu.item(app, item);
      if (a != null && i != null) {
        return '${a.name}$feedbackScreenSeparator${i.label}';
      }
      return _nonEmpty(pick.label) ?? fallback;
  }
}

String? _nonEmpty(String? v) {
  final t = v?.trim() ?? '';
  return t.isEmpty ? null : t;
}

String? _clean(String? v, int max) {
  final t = v?.trim() ?? '';
  if (t.isEmpty) return null;
  return t.length > max ? t.substring(0, max) : t;
}

/// Thân `screen` gửi API (hợp đồng API #299). Chưa chọn màn mà có link / nhãn
/// rời → `{kind: null, label, url}` như phiếu cũ; không có gì → null. Luôn đủ
/// sáu trường (trống = null).
FeedbackScreen? feedbackScreenPayload({
  required FeedbackScreenPick? pick,
  required ScreenMenu menu,
  String? url,
  String? record,

  /// Nhãn không gắn menu (phiếu cũ, màn ngoài menu khi "Báo lỗi màn này") —
  /// chỉ dùng khi chưa chọn màn.
  String? looseLabel,
}) {
  final link = _clean(url, 1000);
  if (pick == null) {
    final label = _clean(looseLabel, 200);
    return link == null && label == null
        ? null
        : FeedbackScreen(label: label, url: link);
  }
  final rec = _clean(record, 100);
  final label = _clean(feedbackPickLabel(pick, menu), 200);
  return switch (pick) {
    PickScreenItem(:final app, :final item) => FeedbackScreen(
      kind: FeedbackScreenKind.item,
      app: app,
      item: item,
      label: label,
      url: link,
      record: rec,
    ),
    PickScreenApp(:final app) => FeedbackScreen(
      kind: FeedbackScreenKind.app,
      app: app,
      label: label,
      url: link,
      record: rec,
    ),
    PickScreenOther() => FeedbackScreen(
      kind: FeedbackScreenKind.other,
      label: label,
      url: link,
      record: rec,
    ),
  };
}

/// So hai màn theo các trường gửi đi (sửa góp ý: chỉ gửi `screen` khi đổi).
bool feedbackSameScreen(FeedbackScreen? a, FeedbackScreen? b) {
  String norm(FeedbackScreen? s) {
    if (s == null) return '';
    final kind = feedbackScreenKind(s);
    return [
      kind?.name,
      s.app,
      s.item,
      s.url,
      s.record,
      // Không gắn menu thì nhãn là phần duy nhất người dùng thấy và sửa được.
      if (kind == null) s.label,
    ].map((v) => v ?? '').join('\u0001');
  }

  return norm(a) == norm(b);
}

bool _isUnder(String path, String to) =>
    to == '/' ? path == '/' : path == to || path.startsWith('$to/');

/// Kết quả "Báo lỗi màn này": mục khớp + có đang xem sâu hơn mục (một bản
/// ghi) không.
typedef FeedbackScreenMatch = ({
  PickScreenItem pick,
  ScreenMenuItem item,
  bool detail,
});

/// Màn của đường dẫn đang mở = mục có đường dẫn là tiền tố DÀI NHẤT (như menu
/// sáng mục nào). Không mục nào khớp → null.
FeedbackScreenMatch? feedbackScreenForPath(ScreenMenu menu, String url) {
  final raw = url.split(RegExp('[?#]')).first;
  final trimmed = raw.replaceFirst(RegExp(r'/+$'), '');
  var path = trimmed.isEmpty ? '/' : trimmed;
  path = menu.canonicalPath?.call(path) ?? path;
  ScreenMenuItem? best;
  for (final app in menu.apps) {
    for (final item in app.items) {
      final to = item.to;
      if (to == null || !_isUnder(path, to)) continue;
      if (best == null || to.length > best.to!.length) best = item;
    }
  }
  if (best == null) return null;
  return (
    pick: PickScreenItem(best.app, best.key),
    item: best,
    detail: path != best.to,
  );
}

/// Mã bản ghi khi đang xem một bản ghi: tiêu đề thanh trên (bỏ phần phụ sau
/// " · ") nếu khác tên màn, không thì đoạn cuối đường dẫn.
String? feedbackRecordOf(String url, ScreenMenuItem item, String? heading) {
  final h = _clean(heading?.split(' · ').first, 100);
  if (h != null && h.toLowerCase() != item.label.toLowerCase()) return h;
  final path = url.split(RegExp('[?#]')).first;
  final segments = path.split('/').where((s) => s.isNotEmpty).toList();
  if (segments.isEmpty) return null;
  final last = segments.last;
  try {
    return _clean(Uri.decodeComponent(last), 100);
  } on Object {
    return _clean(last, 100);
  }
}

/// Chữ hiển thị một màn đã lưu: ứng dụng (cho ô màu), đường menu theo tên
/// hiện tại, tên màn ngắn (dòng danh sách), mã bản ghi.
class FeedbackScreenView {
  const FeedbackScreenView({
    required this.kind,
    required this.text,
    required this.short,
    this.app,
    this.record,
    this.url,
  });

  final FeedbackScreenKind? kind;

  /// Khoá ứng dụng còn trong menu (để vẽ ô màu); null = không vẽ.
  final String? app;

  /// "Nhập khẩu › Lô hàng" / "Nhập khẩu" / "Khác / không rõ màn" / nhãn cũ.
  final String text;

  /// Tên màn không kèm ứng dụng (dòng phụ danh sách).
  final String short;
  final String? record;
  final String? url;
}

FeedbackScreenView? feedbackScreenView(FeedbackScreen? s, ScreenMenu menu) {
  if (s == null) return null;
  final kind = feedbackScreenKind(s);
  final record = _nonEmpty(s.record);
  if (kind == FeedbackScreenKind.other) {
    return FeedbackScreenView(
      kind: kind,
      text: feedbackOtherScreenLabel,
      short: feedbackOtherScreenLabel,
      record: record,
      url: s.url,
    );
  }
  if (kind != null) {
    final pick = feedbackPickOf(s);
    final text = pick == null
        ? (_nonEmpty(s.label) ?? feedbackGoneScreenLabel)
        : feedbackPickLabel(pick, menu, fallback: feedbackGoneScreenLabel);
    final app = menu.app(s.app);
    final item = kind == FeedbackScreenKind.item
        ? menu.item(s.app, s.item)
        : null;
    final String short;
    if (kind == FeedbackScreenKind.item) {
      short = item?.label ?? _lastPart(text);
    } else {
      short = app?.name ?? text;
    }
    return FeedbackScreenView(
      kind: kind,
      app: app?.key,
      text: text,
      short: short,
      record: record,
      url: s.url,
    );
  }
  final text = _nonEmpty(s.label) ?? _nonEmpty(s.url);
  if (text == null) return null;
  return FeedbackScreenView(
    kind: null,
    text: text,
    short: _lastTwo(text),
    record: record,
    url: s.url,
  );
}

String _lastPart(String text) => text.split(feedbackScreenSeparator).last;

/// Nhãn cũ dài ("Kho › Nhập hàng › Lô") → hai phần cuối, như dòng cũ.
String _lastTwo(String text) {
  final parts = text.split(feedbackScreenSeparator);
  return parts
      .sublist(parts.length > 2 ? parts.length - 2 : 0)
      .join(feedbackScreenSeparator);
}
