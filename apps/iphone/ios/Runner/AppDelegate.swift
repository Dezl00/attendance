import Flutter
import LocalAuthentication
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "beyond/device_security",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    let urlChannel = FlutterMethodChannel(
      name: "beyond/open_url",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    urlChannel.setMethodCallHandler { call, result in
      if call.method == "open",
         let args = call.arguments as? [String: Any],
         let raw = args["url"] as? String,
         let url = URL(string: raw) {
        UIApplication.shared.open(url)
      }
      result(nil)
    }
    channel.setMethodCallHandler { call, result in
      guard call.method == "available" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil))
    }
  }
}
