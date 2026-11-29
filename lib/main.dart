import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart' show MediaKit;
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path_provider/path_provider.dart';
import 'package:http/http.dart' as http;
import 'app/shell.dart';
import 'app/state.dart';
import 'app/startup.dart';
import 'core/network.dart';
import 'core/licenses.dart';
import 'core/storage.dart';
import 'features/accounts/provider.dart';
import 'features/playback/coordinator.dart';
import 'features/playback/native_player.dart';
import 'platform/startup_probe.dart';

Future<void> main() async {
  await runZonedGuarded<Future<void>>(
    _start,
    (error, stack) {
      // Never expose plugin exceptions that may include authenticated stream URIs.
      StartupProbe.failed();
    },
    zoneSpecification: ZoneSpecification(
      print: (self, parent, zone, line) {
        // Third-party native wrappers sometimes print URIs. Console telemetry is off.
      },
    ),
  );
}

Future<void> _start() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerNativeLicenses();
  // Never emit raw uncaught player/network exceptions: their URIs can contain secrets.
  FlutterError.onError = (_) {
    StartupProbe.failed();
    debugPrint('A UI operation failed. No private diagnostic data recorded.');
  };
  final boundary = GlobalKey();
  runApp(
    RepaintBoundary(
      key: boundary,
      child: ApplicationStartup(
        create: () => _createSession(boundary),
        onFailure: StartupProbe.failed,
      ),
    ),
  );
}

Future<ApplicationSession> _createSession(GlobalKey boundary) async {
  MediaKit.ensureInitialized();
  final dir = await getApplicationSupportDirectory();
  final store = LocalStore(File('${dir.path}/state.json'));
  await store.load().timeout(const Duration(seconds: 15));
  final native = await NativePlayer.create();
  final coordinator = PlaybackCoordinator(native);
  if (Platform.isAndroid || const bool.fromEnvironment('TV')) {
    coordinator.present(Presentation.overlay);
  }
  final client = http.Client();
  final state = AppState(
    store: store,
    vault: const Vault(),
    http: BoundedHttp(client),
    playback: coordinator,
    provider: MockProvider(media: const String.fromEnvironment('TEST_MEDIA')),
  );
  state.busy = true;
  return ApplicationSession(
    app: TelevisionApp(
      state: state,
      tv: const bool.fromEnvironment('TV') || Platform.isAndroid,
      video: Video(
        key: const ValueKey('permanent-video-surface'),
        controller: native.video,
        controls: NoVideoControls,
      ),
    ),
    initialize: () async {
      // Attached media_kit video initialization needs a painted frame. Never
      // await a player command before ApplicationStartup mounts this view.
      await coordinator.setVolume(80).timeout(const Duration(seconds: 15));
      final started = state.start(restorePlayback: !StartupProbe.enabled);
      if (StartupProbe.enabled) {
        await started;
        await StartupProbe.capture(
          boundary,
          demo:
              state.demo &&
              store.data['account'] == null &&
              state.sources.isEmpty &&
              store.favorites.isEmpty &&
              state.mappings.isEmpty &&
              state.channelLists.isEmpty &&
              state.rememberedChannelId == null &&
              state.themes.custom.isEmpty,
          channels: state.channels.length,
          volume: native.player.state.volume,
        );
      } else {
        unawaited(started);
      }
    },
    dispose: () async {
      state.dispose();
      try {
        await state.flushPreferences();
      } catch (_) {}
      client.close();
      await coordinator.shutdown();
    },
  );
}
