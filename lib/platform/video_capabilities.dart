import 'package:flutter/services.dart';

const _capabilities = MethodChannel('dev.cjn.live/playback_capabilities');

/// The macOS plugin force-unwraps its OpenGL pixel format. Probe first so
/// virtualized/unsupported GPUs can use the same native player's CPU renderer.
Future<bool> hardwareVideoAvailable(TargetPlatform platform) async {
  if (platform != TargetPlatform.macOS) return true;
  try {
    return await _capabilities.invokeMethod<bool>(
          'supportsHardwareVideoRendering',
        ) ==
        true;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
}
