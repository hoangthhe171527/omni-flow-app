/// Mặt công khai của module Góp ý: tên route, cờ "dùng được không", và sheet
/// "Báo lỗi màn này" cho màn Tài khoản.
library;

export 'application/feedback_providers.dart' show feedbackAvailableProvider;
export 'domain/feedback_models.dart'
    show FeedbackPermissions, feedbackCapability, feedbackFeature;
export 'presentation/feedback_create_sheet.dart'
    show FeedbackSheetResult, showFeedbackCreateSheet;
export 'routes.dart';
