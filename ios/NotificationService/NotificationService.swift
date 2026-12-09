import UserNotifications

/// Gắn ảnh xem trước vào thông báo đẩy (duyệt 09/12, 2B).
///
/// Máy chủ gửi `mutable-content: 1` + `fcm_options.image` (và `image_url` trong
/// dữ liệu) khi tin có ảnh. iOS chỉ hiện ảnh nếu một Notification Service
/// Extension tải ảnh về rồi gắn thành `UNNotificationAttachment`.
///
/// Viết Swift thuần, không dùng pod Firebase: extension không phải khai trong
/// Podfile, nên `pod install` và target Runner không đổi gì. Tải hỏng, quá
/// giờ, không phải https → hiện thông báo chữ như cũ, không bao giờ nuốt tin.
final class NotificationService: UNNotificationServiceExtension {
  private let lock = NSLock()
  private var contentHandler: ((UNNotificationContent) -> Void)?
  private var content: UNMutableNotificationContent?

  override func didReceive(
    _ request: UNNotificationRequest,
    withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
  ) {
    guard let content = request.content.mutableCopy() as? UNMutableNotificationContent,
      let url = Self.imageURL(request.content.userInfo)
    else {
      contentHandler(request.content)
      return
    }
    lock.lock()
    self.contentHandler = contentHandler
    self.content = content
    lock.unlock()

    URLSession.shared.downloadTask(with: url) { [weak self] location, response, _ in
      defer { self?.finish() }
      guard let location,
        let http = response as? HTTPURLResponse,
        (200..<300).contains(http.statusCode)
      else { return }
      let target = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString)
        .appendingPathExtension(Self.fileExtension(http.mimeType, url))
      do {
        try FileManager.default.moveItem(at: location, to: target)
        let attachment = try UNNotificationAttachment(identifier: "image", url: target)
        self?.attach(attachment)
      } catch {
        // Ảnh hỏng / định dạng lạ: giữ thông báo chữ.
      }
    }.resume()
  }

  /// iOS sắp cắt giờ (~30 giây): gửi ngay bản đang có, kèm ảnh hay không.
  override func serviceExtensionTimeWillExpire() {
    finish()
  }

  private func attach(_ attachment: UNNotificationAttachment) {
    lock.lock()
    content?.attachments = [attachment]
    lock.unlock()
  }

  /// Gọi đúng một lần dù tải xong và hết giờ cùng lúc.
  private func finish() {
    lock.lock()
    let handler = contentHandler
    let current = content
    contentHandler = nil
    lock.unlock()
    if let handler, let current { handler(current) }
  }

  static func imageURL(_ userInfo: [AnyHashable: Any]) -> URL? {
    let fcm = userInfo["fcm_options"] as? [String: Any]
    let raw = (fcm?["image"] as? String) ?? (userInfo["image_url"] as? String)
    guard let raw, let url = URL(string: raw), url.scheme == "https" else { return nil }
    return url
  }

  /// `UNNotificationAttachment` nhận dạng ảnh theo đuôi tệp.
  static func fileExtension(_ mime: String?, _ url: URL) -> String {
    switch mime?.lowercased() {
    case "image/png": return "png"
    case "image/gif": return "gif"
    case "image/heic": return "heic"
    case "image/jpeg", "image/jpg": return "jpg"
    default:
      let ext = url.pathExtension.lowercased()
      return ["png", "gif", "heic", "jpg", "jpeg"].contains(ext) ? ext : "jpg"
    }
  }
}
