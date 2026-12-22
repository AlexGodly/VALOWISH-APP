import Flutter
import UIKit

/// Only here so CocoaPods embeds the Discord framework; VALOWISH uses it through dart:ffi.
public class DiscordSocialPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {}
}
