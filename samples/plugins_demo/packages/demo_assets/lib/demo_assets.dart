import 'package:flutter/services.dart';

/// The image of the plugin's asset catalog (`DemoImage`), as the device draws it in light or dark mode.
class DemoAssets {
  static const _channel = MethodChannel('demo_assets');

  /// The PNG of the image for [dark] or light mode, or null when the catalog has no such image.
  static Future<Uint8List?> image({required bool dark}) =>
      _channel.invokeMethod<Uint8List>('image', {'dark': dark});
}
