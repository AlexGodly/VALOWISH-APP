import Cocoa
import FlutterMacOS

/// The icon in the Dock while VALOWISH is open; none puts its own back.
public class VwIconPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "valowish/icon", binaryMessenger: registrar.messenger)
    registrar.addMethodCallDelegate(VwIconPlugin(), channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "dock" else { return result(FlutterMethodNotImplemented) }
    if let png = call.arguments as? FlutterStandardTypedData {
      NSApp.applicationIconImage = NSImage(data: png.data)
    } else {
      NSApp.applicationIconImage = nil
    }
    result(true)
  }
}
