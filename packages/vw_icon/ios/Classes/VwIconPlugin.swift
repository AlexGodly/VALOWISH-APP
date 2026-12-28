import Flutter
import UIKit

/// The icon on the home screen: one of the app's alternate icons, or its own.
public class VwIconPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "valowish/icon", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(VwIconPlugin(), channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "home" else { return result(FlutterMethodNotImplemented) }
    let picked = call.arguments as? String ?? ""
    let name: String? = picked.isEmpty ? nil : picked
    guard UIApplication.shared.supportsAlternateIcons else { return result(false) }
    if UIApplication.shared.alternateIconName == name { return result(true) }
    UIApplication.shared.setAlternateIconName(name) { error in result(error == nil) }
  }
}
