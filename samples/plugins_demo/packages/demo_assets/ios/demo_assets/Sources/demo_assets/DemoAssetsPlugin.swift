import Flutter
import UIKit

/// Gives the app the image of this package's asset catalog, as the device draws it in light or dark mode.
public class DemoAssetsPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "demo_assets", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(DemoAssetsPlugin(), channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "image" else {
      result(FlutterMethodNotImplemented)
      return
    }
    let dark = (call.arguments as? [String: Any])?["dark"] as? Bool ?? false
    let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
    guard let image = UIImage(named: "DemoImage", in: Bundle.module, compatibleWith: traits),
      let png = image.pngData()
    else {
      result(nil)
      return
    }
    result(FlutterStandardTypedData(bytes: png))
  }
}
