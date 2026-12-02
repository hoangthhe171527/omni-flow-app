import AVFAudio
import CallKit
import Flutter
import PushKit
import UIKit
import flutter_callkit_incoming
#if canImport(WebRTC)
import WebRTC
#endif

@main
@objc class AppDelegate: FlutterAppDelegate, PKPushRegistryDelegate, CallkitIncomingAppDelegate {
  private var voipRegistry: PKPushRegistry?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Gọi thoại Đợt 3: đăng ký plugin vào "launch engine" NGAY lúc khởi động
    // (FlutterAppDelegate tạo engine chạy main() không cần màn hình, rồi
    // FlutterViewController của storyboard nhận lại engine này). iOS đánh thức
    // app ở NỀN bằng push VoIP — chưa có scene nào — mà Dart vẫn phải chạy để
    // gọi `accept` + WebRTC khi bấm Nhận trên màn khoá. (Trước đây plugin đăng
    // ký trong didInitializeImplicitFlutterEngine: engine đó chỉ có khi scene
    // được nối, tức là không có khi app được đánh thức ở nền.)
    GeneratedPluginRegistrant.register(with: self)

    let registry = PKPushRegistry(queue: DispatchQueue.main)
    registry.delegate = self
    registry.desiredPushTypes = [PKPushType.voIP]
    voipRegistry = registry

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // MARK: - PushKit

  func pushRegistry(
    _ registry: PKPushRegistry,
    didUpdate credentials: PKPushCredentials,
    for type: PKPushType
  ) {
    let token = credentials.token.map { String(format: "%02x", $0) }.joined()
    // Dart đọc bằng getDevicePushTokenVoIP + nhận sự kiện "token đổi" → gửi
    // `voip_token` cùng POST /devices/push-tokens.
    SwiftFlutterCallkitIncomingPlugin.sharedInstance?.setDevicePushTokenVoIP(token)
  }

  func pushRegistry(_ registry: PKPushRegistry, didInvalidatePushTokenFor type: PKPushType) {
    SwiftFlutterCallkitIncomingPlugin.sharedInstance?.setDevicePushTokenVoIP("")
  }

  /// Luật Apple: MỌI push VoIP phải báo CallKit ngay (không thì iOS giết app và
  /// thôi giao VoIP). Kể cả khi app đang mở: báo rồi Dart đóng lặng ngay
  /// (màn đến trong app lo) — xem SystemCallCoordinator.
  func pushRegistry(
    _ registry: PKPushRegistry,
    didReceiveIncomingPushWith payload: PKPushPayload,
    for type: PKPushType,
    completion: @escaping () -> Void
  ) {
    guard type == .voIP else {
      completion()
      return
    }
    let p = payload.dictionaryPayload
    let callId = (p["id"] as? String) ?? UUID().uuidString.lowercased()
    let name = (p["nameCaller"] as? String) ?? "Viomni"
    let data = flutter_callkit_incoming.Data(
      id: callId,
      nameCaller: name,
      handle: (p["handle"] as? String) ?? name,
      type: 0
    )
    data.appName = "Viomni"
    data.duration = (p["duration"] as? Int) ?? 45000
    data.extra = (p["extra"] as? NSDictionary) ?? ["call_id": callId]
    data.handleType = "generic"
    data.supportsVideo = false
    data.supportsDTMF = false
    data.supportsHolding = false
    data.supportsGrouping = false
    data.supportsUngrouping = false
    data.maximumCallGroups = 1
    data.maximumCallsPerCallGroup = 1
    data.includesCallsInRecents = false
    data.audioSessionMode = "voiceChat"
    // Máy chủ gửi push "Cuộc gọi nhỡ" riêng (có Gọi lại): tắt bản của plugin.
    data.isShowMissedCallNotification = false
    guard let plugin = SwiftFlutterCallkitIncomingPlugin.sharedInstance else {
      completion()
      return
    }
    plugin.showCallkitIncoming(data, fromPushKit: true) {
      completion()
    }
  }

  // MARK: - CallkitIncomingAppDelegate
  // Lệnh REST (accept / reject / end) do Dart gửi khi nhận sự kiện của plugin
  // (cùng máy trạng thái với Đợt 2), nên ở đây xác nhận hành động ngay.

  func onAccept(_ call: Call, _ action: CXAnswerCallAction) {
    action.fulfill()
  }

  func onDecline(_ call: Call, _ action: CXEndCallAction) {
    action.fulfill()
  }

  func onEnd(_ call: Call, _ action: CXEndCallAction) {
    action.fulfill()
  }

  func onTimeOut(_ call: Call) {}

  /// CallKit bật / tắt phiên âm thanh → báo WebRTC (flutter_webrtc) dùng
  /// đúng phiên đó (README của flutter_callkit_incoming, mục WebRTC).
  func didActivateAudioSession(_ audioSession: AVAudioSession) {
    #if canImport(WebRTC)
    RTCAudioSession.sharedInstance().audioSessionDidActivate(audioSession)
    #endif
  }

  func didDeactivateAudioSession(_ audioSession: AVAudioSession) {
    #if canImport(WebRTC)
    RTCAudioSession.sharedInstance().audioSessionDidDeactivate(audioSession)
    #endif
  }

  func providerDidReset() {}
}
