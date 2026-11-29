// Deliberately separate from mock CI. Requires a real target and permitted media.
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart' show MediaKit;
import 'package:media_kit_video/media_kit_video.dart';
import 'package:http/http.dart' as http;
import 'package:cjn_iptv/app/shell.dart';
import 'package:cjn_iptv/app/state.dart';
import 'package:cjn_iptv/core/network.dart';
import 'package:cjn_iptv/core/models.dart';
import 'package:cjn_iptv/core/storage.dart';
import 'package:cjn_iptv/features/accounts/provider.dart';
import 'package:cjn_iptv/features/playback/coordinator.dart';
import 'package:cjn_iptv/features/playback/diagnostics.dart';
import 'package:cjn_iptv/features/playback/native_player.dart';
import 'package:cjn_iptv/features/themes/theme_definition.dart';
import 'package:cjn_iptv/features/themes/theme_presets.dart';
import '../test/support.dart' show MemoryVault;

class CountingNative implements PlayerPort, PlayerDiagnosticsPort {
  @override
  Future<PlaybackDiagnostics> diagnostics() => native.diagnostics();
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
      if (!Platform.isAndroid) {
        final original = state.channels;
        state.channels = List.generate(
          10000,
          (i) => Channel(
            id: 'stress:$i',
            name: 'Synthetic station $i',
            category: 'Stress',
            streamId: '$i',
          ),
        );
        state.filter('All');
        await elapse(const Duration(milliseconds: 350));
        final list = find.byKey(const ValueKey('channel-scroll-list'));
        final scroll = tester.widget<ListView>(list).controller!;
        final rect = tester.getRect(list);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset(rect.right - 5, rect.top + 12));
        await mouse.down(Offset(rect.right - 5, rect.top + 12));
        for (var step = 1; step <= 12; step++) {
          await mouse.moveTo(
            Offset(
              rect.right - 5,
              rect.top + 12 + (rect.height - 40) * step / 12,
            ),
          );
          await elapse(const Duration(milliseconds: 25));
        }
        await mouse.up();
        await mouse.removePointer();
        expect(
          scroll.offset,
          greaterThan(scroll.position.maxScrollExtent * .8),
        );
        expect(port.opens, 1);
        state.channels = original;
        state.filter('All');
        await elapse(const Duration(milliseconds: 350));
      }
      final info = await port.diagnostics();
      expect(info.width, 1280);
      expect(info.height, 720);
      expect(info.audioChannels, greaterThan(0));
      expect(info.sampleRate, greaterThan(0));
      expect(info.videoCodec, 'h264');
      expect(info.audioCodec, 'aac');
      expect(info.fps, greaterThan(0));
      expect(info.fields.values.any((value) => value.contains('://')), isFalse);
      await tester.tap(find.byKey(const ValueKey('player-surface')));
      await elapse(const Duration(milliseconds: 350));
      await tester.ensureVisible(find.byTooltip('Player info'));
      await tester.tap(find.byTooltip('Player info'));
      await tester.pump();
      await elapse(const Duration(seconds: 1));
      expect(find.text('1280 × 720'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pump();
      if (!Platform.isAndroid) {
        Future<void> doubleClick() async {
          final point = tester.getCenter(
            find.byKey(const ValueKey('player-surface')),
          );
          await tester.tapAt(point);
          await elapse(const Duration(milliseconds: 60));
          await tester.tapAt(point);
          await elapse(const Duration(milliseconds: 350));
        }

        await doubleClick();
        expect(coordinator.presentation, Presentation.full);
        await doubleClick();
        expect(coordinator.presentation, Presentation.split);
        expect(port.opens, 1);
      }
      await tester.tap(find.byKey(const ValueKey('player-surface')));
      await elapse(const Duration(milliseconds: 350));
      await tester.tap(find.byTooltip('Add playing channel to lists'));
      await elapse(const Duration(milliseconds: 250));
      await tester.enterText(
        find.widgetWithText(TextField, 'New list name'),
        'Native collection',
      );
      await tester.tap(find.text('Save lists'));
      await elapse(const Duration(milliseconds: 250));
      expect(state.channelLists, hasLength(1));
      expect(state.listMembers(state.channelLists.keys.single), [
        state.channels.first.id,
      ]);
      if (!Platform.isAndroid) {
        addTearDown(tester.view.resetPhysicalSize);
        for (final size in [const Size(1600, 1000), const Size(800, 600)]) {
          tester.view.physicalSize = size * tester.view.devicePixelRatio;
          await elapse(const Duration(seconds: 1));
          expect(port.opens, 1);
          expect(port.native.player.state.playing, isTrue);
          expect(tester.takeException(), isNull);
        }
      }
      final identity = coordinator.session;
      final volume = port.native.player.state.volume;
      var position = port.native.player.state.position;
      final custom = await state.themes.save(
        ThemeDefinition.create(
          name: 'Native theme fixture',
          brightness: Brightness.dark,
          colors: defaultTheme.definition.tokens.colors,
          cornerRadius: 20,
        ),
      );
      for (final presentation in Presentation.values) {
        coordinator.present(presentation);
        for (final id in [...builtInThemes.map((t) => t.id), custom]) {
          await state.themes.select(id);
          await elapse(const Duration(milliseconds: 180));
          expect(port.opens, 1);
          expect(coordinator.session, identity);
        }
        for (final route in ['Channels', 'Favorites', 'Search', 'Guide']) {
          state.navigate(route);
          await elapse(const Duration(milliseconds: 250));
        }
        if (presentation == Presentation.full) {
          await tester.tap(find.byKey(const ValueKey('player-surface')));
          await elapse(const Duration(milliseconds: 350));
          await tester.tap(find.byTooltip('Hide controls'));
          await tester.pump();
          expect(find.byKey(const ValueKey('player-controls')), findsNothing);
          expect(
            find.byKey(const ValueKey('player-channel-label')),
            findsNothing,
          );
          await elapse(const Duration(milliseconds: 250));
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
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
      coordinator.present(Presentation.full);
      await tester.tap(find.byKey(const ValueKey('player-surface')));
      await elapse(const Duration(milliseconds: 350));
      expect(find.byKey(const ValueKey('player-controls')), findsOneWidget);
      await elapse(const Duration(milliseconds: 3100));
      expect(find.byKey(const ValueKey('player-controls')), findsNothing);
      expect(find.byKey(const ValueKey('player-channel-label')), findsNothing);
      expect(port.native.player.state.position, greaterThan(position));
      expect(port.opens, 1);
      expect(coordinator.session, identity);
      expect(port.native.player.state.audioParams.channelCount, greaterThan(0));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(find.byKey(const ValueKey('player-controls')), findsOneWidget);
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
