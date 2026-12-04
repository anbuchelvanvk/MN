import CoreMotion
import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate {
  private let pedometer = CMPedometer()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    // Show notifications (sound + banner) while the app is open too, and let
    // taps reach the app. Then register with Apple Push so Firebase gets a
    // token for pushes when the app is closed.
    UNUserNotificationCenter.current().delegate = self
    application.registerForRemoteNotifications()

    // Steps straight from the iPhone's motion chip (CoreMotion). Works even
    // when Apple Health access is not available; the app uses it when Apple
    // Health returns nothing.
    if let controller = window?.rootViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(
        name: "com.mnjewelpark.mn_family_app/pedometer",
        binaryMessenger: controller.binaryMessenger)
      channel.setMethodCallHandler { [weak self] call, result in
        guard call.method == "stepsBetween",
          let args = call.arguments as? [String: Any],
          let startMs = args["start"] as? Double,
          let endMs = args["end"] as? Double
        else {
          result(FlutterMethodNotImplemented)
          return
        }
        guard CMPedometer.isStepCountingAvailable() else {
          result(FlutterError(code: "unavailable", message: "Step counting is not available", details: nil))
          return
        }
        let start = Date(timeIntervalSince1970: startMs / 1000)
        let end = Date(timeIntervalSince1970: endMs / 1000)
        self?.pedometer.queryPedometerData(from: start, to: end) { data, error in
          DispatchQueue.main.async {
            if let error = error {
              result(FlutterError(code: "pedometer", message: error.localizedDescription, details: nil))
            } else {
              result(data?.numberOfSteps.intValue ?? 0)
            }
          }
        }
      }
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
