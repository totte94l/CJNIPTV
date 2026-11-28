import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart' show MediaKit;
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path_provider/path_provider.dart';
import 'package:http/http.dart' as http;
import 'app/shell.dart';
import 'app/state.dart';
import 'core/network.dart';
import 'core/licenses.dart';
import 'core/storage.dart';
import 'features/accounts/provider.dart';
import 'features/playback/coordinator.dart';
import 'features/playback/native_player.dart';

Future<void> main() async {
  await runZonedGuarded<Future<void>>(
    _start,
    (error, stack) {
      // Never expose plugin exceptions that may include authenticated stream URIs.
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
    debugPrint('A UI operation failed. No private diagnostic data recorded.');
  };
  try {
    MediaKit.ensureInitialized();
    final dir = await getApplicationSupportDirectory();
    final store = LocalStore(File('${dir.path}/state.json'));
    await store.load();
    final native = await NativePlayer.create();
    final coordinator = PlaybackCoordinator(native);
    await coordinator.setVolume(80);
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
    runApp(_Lifetime(state: state, native: native, client: client));
    unawaited(state.start());
  } catch (_) {
    runApp(
      MaterialApp(
        theme: ThemeData.dark(),
        home: const Scaffold(
          body: Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: Text(
                'CJN could not initialize storage or the native player. Check platform setup in README and restart. No private diagnostic data was recorded.',
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Lifetime extends StatefulWidget {
  const _Lifetime({
    required this.state,
    required this.native,
    required this.client,
  });
  final AppState state;
  final NativePlayer native;
  final http.Client client;
  @override
  State<_Lifetime> createState() => _LifetimeState();
}

class _LifetimeState extends State<_Lifetime> {
  @override
  void dispose() {
    widget.state.dispose();
    unawaited(widget.state.playback.shutdown());
    widget.client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TelevisionApp(
    state: widget.state,
    tv: const bool.fromEnvironment('TV') || Platform.isAndroid,
    video: Video(
      key: const ValueKey('permanent-video-surface'),
      controller: widget.native.video,
      controls: NoVideoControls,
    ),
  );
}
