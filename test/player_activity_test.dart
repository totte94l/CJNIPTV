import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:cjn_iptv/app/shell.dart';
import 'package:cjn_iptv/app/state.dart';
import 'package:cjn_iptv/core/network.dart';
import 'package:cjn_iptv/features/accounts/provider.dart';
import 'package:cjn_iptv/features/playback/coordinator.dart';
import 'support.dart';
import 'shell_test.dart' show SurfaceProbe;

void main() {
  testWidgets(
    'desktop hover controls and channel label share visibility without touching playback or focus outside the player',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final client = http.Client(), player = FakePlayer();
      final s = AppState(
        store: MemoryStore(),
        vault: MemoryVault(),
        http: BoundedHttp(client),
        playback: PlaybackCoordinator(player),
        provider: MockProvider(media: 'https://example.invalid/test'),
      );
      s.channels = await s.provider.channels();
      await s.watch(s.channels.first);
      SurfaceProbe.mounts = SurfaceProbe.disposals = 0;
      await tester.pumpWidget(
        TelevisionApp(state: s, video: const SurfaceProbe()),
      );
      await tester.pumpAndSettle();
      final controls = find.byKey(const ValueKey('player-controls')),
          label = find.byKey(const ValueKey('player-channel-label'));
      expect(controls, findsNothing);
      expect(label, findsNothing);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(300, 300));
      await mouse.moveTo(
        tester.getCenter(find.byKey(const ValueKey('player-surface'))),
      );
      await tester.pump();
      expect(controls, findsOneWidget);
      expect(label, findsOneWidget);
      await mouse.moveTo(tester.getCenter(find.byTooltip('Player info')));
      await tester.pump(const Duration(seconds: 4));
      expect(
        controls,
        findsOneWidget,
        reason:
            'Non-fullscreen hover stays visible, including over the toolbar.',
      );
      s.navigate('Search');
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextField));
      await tester.pump();
      final focus = FocusManager.instance.primaryFocus;
      await mouse.moveTo(const Offset(300, 300));
      await tester.pump();
      expect(controls, findsNothing);
      expect(label, findsNothing);
      expect(FocusManager.instance.primaryFocus, focus);
      expect(player.calls, ['open']);
      expect(SurfaceProbe.mounts, 1);
      expect(SurfaceProbe.disposals, 0);
      await mouse.removePointer();
      await tester.pumpWidget(const SizedBox());
      s.dispose();
      await shutdownWidget(tester, s.playback);
      client.close();
    },
  );

  for (final tv in [false, true]) {
    testWidgets(
      '${tv ? 'remote' : 'desktop'} fullscreen hides after three seconds, resets on activity and keeps controls during a held gesture',
      (tester) async {
        final client = http.Client(), player = FakePlayer();
        final s = AppState(
          store: MemoryStore(),
          vault: MemoryVault(),
          http: BoundedHttp(client),
          playback: PlaybackCoordinator(player),
          provider: MockProvider(media: 'https://example.invalid/test'),
        );
        s.channels = await s.provider.channels();
        await s.watch(s.channels.first);
        await tester.pumpWidget(
          TelevisionApp(state: s, video: const SizedBox(), tv: tv),
        );
        await tester.pumpAndSettle();
        s.playback.present(Presentation.full);
        await tester.pumpAndSettle();
        final controls = find.byKey(const ValueKey('player-controls')),
            label = find.byKey(const ValueKey('player-channel-label'));
        await tester.pump(const Duration(milliseconds: 2500));
        expect(controls, findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 2500));
        expect(controls, findsOneWidget);
        await tester.pump(const Duration(milliseconds: 600));
        expect(controls, findsNothing);
        expect(label, findsNothing);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(controls, findsOneWidget);
        expect(find.byTooltip('Browse'), findsOneWidget);
        if (!tv) {
          // Slider arrow keys are consumed by the slider's own shortcuts. They
          // still count as activity and must not let its controls disappear.
          for (
            var i = 0;
            i < 10 &&
                FocusManager.instance.primaryFocus?.context
                        ?.findAncestorWidgetOfExactType<Slider>() ==
                    null;
            i++
          ) {
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pump();
          }
          expect(
            FocusManager.instance.primaryFocus?.context
                ?.findAncestorWidgetOfExactType<Slider>(),
            isNotNull,
          );
          await tester.pump(const Duration(milliseconds: 2500));
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 2500));
          expect(controls, findsOneWidget);
          await tester.pump(const Duration(milliseconds: 600));
          expect(controls, findsNothing);
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pump();
        }
        final held = await tester.startGesture(
          tester.getCenter(find.byTooltip('Browse')),
        );
        await tester.pump(const Duration(seconds: 4));
        expect(controls, findsOneWidget);
        await held.cancel();
        await tester.pump(const Duration(milliseconds: 3100));
        expect(controls, findsNothing);
        expect(label, findsNothing);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(controls, findsOneWidget);
        expect(player.calls.where((call) => call == 'open'), hasLength(1));
        expect(
          player.calls.any((call) => call == 'stop' || call == 'dispose'),
          isFalse,
        );
        expect(s.playback.session, 1);
        await tester.pumpWidget(const SizedBox());
        s.dispose();
        await shutdownWidget(tester, s.playback);
        client.close();
      },
    );
  }
}
