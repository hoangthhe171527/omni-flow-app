/// Tên route của module Góp ý. Như `tasks/routes.dart`: không import gì, để
/// module khác (thông báo, tài khoản) và tầng app mở màn mà không kéo theo
/// presentation của module này.
library;

abstract final class FeedbackRoutes {
  static const list = 'feedback.list';
  static const detail = 'feedback.detail';

  static const listPath = '/feedback';
}
