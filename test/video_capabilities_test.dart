import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cjn_iptv/platform/video_capabilities.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'macOS renderer uses a safe fallback when its GPU capability is absent',
    () async {
      const channel = MethodChannel('dev.cjn.live/playback_capabilities');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      var calls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls++;
        expect(call.method, 'supportsHardwareVideoRendering');
        return true;
      });
      expect(await hardwareVideoAvailable(TargetPlatform.android), isTrue);
      expect(await hardwareVideoAvailable(TargetPlatform.windows), isTrue);
      expect(calls, 0);
      expect(await hardwareVideoAvailable(TargetPlatform.macOS), isTrue);
      messenger.setMockMethodCallHandler(channel, (_) async => false);
      expect(await hardwareVideoAvailable(TargetPlatform.macOS), isFalse);
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => throw PlatformException(code: 'unavailable'),
      );
      expect(await hardwareVideoAvailable(TargetPlatform.macOS), isFalse);
      messenger.setMockMethodCallHandler(channel, null);
      expect(await hardwareVideoAvailable(TargetPlatform.macOS), isFalse);
    },
  );
}
