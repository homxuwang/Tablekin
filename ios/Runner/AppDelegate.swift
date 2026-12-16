import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var pushChannel: FlutterMethodChannel?
  private var cachedDeviceToken: String?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let channel = FlutterMethodChannel(
      name: "com.tablejo.tablejo/push",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    self.pushChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "getPermissionStatus":
        UNUserNotificationCenter.current().getNotificationSettings { settings in
          DispatchQueue.main.async {
            result(self.mapStatus(settings.authorizationStatus))
          }
        }
      case "requestPermissionAndRegister":
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
          DispatchQueue.main.async {
            if granted {
              UIApplication.shared.registerForRemoteNotifications()
              if let token = self.cachedDeviceToken {
                self.emitTokenToFlutter(token)
              }
            }
            UNUserNotificationCenter.current().getNotificationSettings { settings in
              DispatchQueue.main.async {
                result(self.mapStatus(settings.authorizationStatus))
              }
            }
          }
        }
      case "syncRegistrationIfAuthorized":
        UNUserNotificationCenter.current().getNotificationSettings { settings in
          DispatchQueue.main.async {
            let status = self.mapStatus(settings.authorizationStatus)
            if settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional {
              UIApplication.shared.registerForRemoteNotifications()
              if let token = self.cachedDeviceToken {
                self.emitTokenToFlutter(token)
              }
            }
            result(status)
          }
        }
      case "openSystemSettings":
        if let url = URL(string: UIApplication.openSettingsURLString) {
          UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func mapStatus(_ status: UNAuthorizationStatus) -> String {
    switch status {
    case .authorized, .ephemeral:
      return "authorized"
    case .provisional:
      return "provisional"
    case .denied:
      return "denied"
    case .notDetermined:
      return "notDetermined"
    @unknown default:
      return "unknown"
    }
  }

  private func emitTokenToFlutter(_ token: String) {
    #if DEBUG
    let env = "sandbox"
    #else
    let env = "production"
    #endif
    pushChannel?.invokeMethod("onToken", arguments: [
      "token": token,
      "platform": "ios",
      "environment": env,
    ])
  }

  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    let token = deviceToken.map { String(format: "%02x", $0) }.joined()
    self.cachedDeviceToken = token
    emitTokenToFlutter(token)
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }

  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    super.application(application, didFailToRegisterForRemoteNotificationsWithError: error)
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    if #available(iOS 14.0, *) {
      completionHandler([.banner, .list, .sound, .badge])
    } else {
      completionHandler([.alert, .sound, .badge])
    }
  }
}
