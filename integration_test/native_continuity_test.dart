// Deliberately separate from mock CI. Requires a real target and permitted media.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart' show MediaKit;
import 'package:media_kit_video/media_kit_video.dart';
import 'package:http/http.dart' as http;
import 'package:cjn_iptv/app/shell.dart';
import 'package:cjn_iptv/app/state.dart';
import 'package:cjn_iptv/core/network.dart';
import 'package:cjn_iptv/core/storage.dart';
import 'package:cjn_iptv/features/accounts/provider.dart';
import 'package:cjn_iptv/features/playback/coordinator.dart';
import 'package:cjn_iptv/features/playback/native_player.dart';
import '../test/support.dart' show MemoryVault;

class CountingNative implements PlayerPort {
  CountingNative(this.native);
  final NativePlayer native;
  int opens = 0, stops = 0, volumes = 0, disposals = 0;
  @override
  Stream<PlayerSignal> get signals => native.signals;
  @override
  Future<void> open(Uri uri) {
    opens++;
    return native.open(uri);
  }

  @override
  Future<void> stop() {
    stops++;
    return native.stop();
  }

  @override
  Future<void> volume(double value) {
    volumes++;
    return native.volume(value);
  }

  @override
  Future<void> dispose() {
    disposals++;
    return native.dispose();
  }
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets(
    'platform secure storage reads and deletes a synthetic credential',
    (tester) async {
      const vault = Vault();
      final key =
          'cjn-native-check:$pid:${DateTime.now().microsecondsSinceEpoch}';
      const value = 'SYNTHETIC_NATIVE_CREDENTIAL';
      try {
        await vault.write(key, value).timeout(const Duration(seconds: 15));
        expect(
          await vault.read(key).timeout(const Duration(seconds: 15)),
          value,
        );
      } finally {
        await vault.delete(key).timeout(const Duration(seconds: 15));
      }
      expect(
        await vault.read(key).timeout(const Duration(seconds: 15)),
        isNull,
      );
    },
  );
  testWidgets(
    'native decoder advances while the same surface traverses all presentations',
    (tester) async {
      const media = String.fromEnvironment('TEST_MEDIA');
      expect(
        media,
        isNotEmpty,
        reason:
            'Set TEST_MEDIA to your generated local file or deterministic local HTTP stream.',
      );
      MediaKit.ensureInitialized();
      final port = CountingNative(await NativePlayer.create());
      final errorKinds = <String>{};
      final errors = port.native.player.stream.error.listen((message) {
        final value = message.toLowerCase();
        errorKinds.add(
          value.contains('audio') || value.contains('wasapi')
              ? 'audio-output'
              : value.contains('http') || value.contains('connection')
              ? 'network'
              : value.contains('codec') || value.contains('decoder')
              ? 'decoder'
              : 'backend',
        );
      });
      addTearDown(errors.cancel);
      final coordinator = PlaybackCoordinator(port);
      final client = http.Client();
      final dir = await Directory.systemTemp.createTemp('cjn-native-');
      final state = AppState(
        store: LocalStore(File('${dir.path}/state.json')),
        vault: MemoryVault(),
        http: BoundedHttp(client),
        playback: coordinator,
        provider: MockProvider(media: media),
      );
      await state.start();
      await tester.pumpWidget(
        TelevisionApp(
          state: state,
          tv: Platform.isAndroid,
          video: Video(
            controller: port.native.video,
            controls: NoVideoControls,
          ),
        ),
      );
      await state.watch(state.channels.first);
      Future<void> elapse(Duration duration) async {
        await tester.runAsync(() => Future<void>.delayed(duration));
        await tester.pump();
      }

      String diagnostics() =>
          'phase=${coordinator.phase.name}, opens=${port.opens}, '
          'playing=${port.native.player.state.playing}, buffering=${port.native.player.state.buffering}, '
          'videoWidth=${port.native.player.state.videoParams.w}, audioChannels=${port.native.player.state.audioParams.channelCount}, '
          'backendErrorKinds=$errorKinds';
      // `playing` can become true before a decoder has produced output. Wait
      // for real media-clock progress and decoded audio/video parameters.
      for (var i = 0; i < 80; i++) {
        if (port.native.player.state.position >
                const Duration(milliseconds: 250) &&
            (port.native.player.state.videoParams.w ?? 0) > 0 &&
            (port.native.player.state.audioParams.channelCount ?? 0) > 0)
          break;
        await elapse(const Duration(milliseconds: 250));
      }
      expect(
        port.native.player.state.position,
        greaterThan(Duration.zero),
        reason: diagnostics(),
      );
      expect(port.native.player.state.playing, isTrue, reason: diagnostics());
      expect(port.opens, 1, reason: diagnostics());
      final identity = coordinator.session;
      final volume = port.native.player.state.volume;
      var position = port.native.player.state.position;
      for (final presentation in Presentation.values) {
        coordinator.present(presentation);
        for (final route in ['Channels', 'Favorites', 'Search', 'Guide']) {
          state.navigate(route);
          await elapse(const Duration(milliseconds: 250));
        }
        if (presentation == Presentation.full) {
          await tester.tap(find.byTooltip('Hide controls'));
          await tester.pump();
          expect(find.text('Show controls'), findsOneWidget);
          await elapse(const Duration(milliseconds: 250));
          await tester.tap(find.text('Show controls'));
          await tester.pump();
        }
        await elapse(const Duration(seconds: 2));
        final current = port.native.player.state.position;
        expect(current, greaterThan(position), reason: diagnostics());
        position = current;
        expect(port.native.player.state.videoParams.w, greaterThan(0));
        expect(
          port.native.player.state.audioParams.channelCount,
          greaterThan(0),
        );
        expect(coordinator.session, identity);
        expect(port.opens, 1);
        expect(port.stops, 0);
        expect(port.volumes, 0);
        expect(port.native.player.state.volume, volume);
        expect(port.disposals, 0);
      }
      // Decoded audio parameters and advancing time are not acoustic/surface proof.
      // Complete the visual/audible checklist in docs/NATIVE_VERIFICATION.md too.
      await tester.pumpWidget(const SizedBox());
      state.dispose();
      await coordinator.shutdown();
      client.close();
      await dir.delete(recursive: true);
    },
  );
}
