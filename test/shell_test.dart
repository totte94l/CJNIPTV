import 'dart:io';
import 'dart:async';
import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:cjn_iptv/app/shell.dart';
import 'package:cjn_iptv/app/state.dart';
import 'package:cjn_iptv/core/network.dart';
import 'package:cjn_iptv/core/models.dart';
import 'package:cjn_iptv/features/epg/xmltv.dart';
import 'package:cjn_iptv/core/storage.dart';
import 'package:cjn_iptv/features/accounts/provider.dart';
import 'package:cjn_iptv/features/playback/coordinator.dart';
import 'support.dart';

class SurfaceProbe extends StatefulWidget {
  const SurfaceProbe({super.key});
  static int mounts = 0, disposals = 0;
  @override
  State<SurfaceProbe> createState() => _SurfaceProbeState();
}

class _SurfaceProbeState extends State<SurfaceProbe> {
  @override
  void initState() {
    super.initState();
    SurfaceProbe.mounts++;
  }

  @override
  void dispose() {
    SurfaceProbe.disposals++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const ColoredBox(color: Colors.black);
}

class DelayedProvider extends MockProvider {
  final pending = Completer<Uri>();
  @override
  Future<Uri> stream(Channel channel) => pending.future;
}

void main() {
  testWidgets(
    'loading and failed playback never claim successful live playback or expose backend traces',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final player = FakePlayer(), client = http.Client();
      final playback = PlaybackCoordinator(player),
          provider = DelayedProvider();
      final state = AppState(
        store: MemoryStore(),
        vault: MemoryVault(),
        http: BoundedHttp(client),
        playback: playback,
        provider: provider,
      );
      state.channels = [(await provider.channels()).first];
      await tester.pumpWidget(
        TelevisionApp(state: state, video: const SizedBox()),
      );
      await tester.tap(find.text('North 1'));
      await tester.pump();
      await revealPlayer(tester);
      expect(playback.phase, PlaybackPhase.connecting);
      expect(find.text('CONNECTING'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('playback-status'))).data,
        isNot('LIVE'),
      );
      provider.pending.completeError(
        StateError(
          'https://user:private-password@example.invalid/private-stream',
        ),
      );
      await tester.pumpAndSettle();
      expect(playback.phase, PlaybackPhase.failed);
      expect(find.text('UNAVAILABLE'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('playback-status'))).data,
        isNot('LIVE'),
      );
      expect(find.textContaining('private-password'), findsNothing);
      expect(playback.error, isNot(contains('private-stream')));
      expect(player.calls, isEmpty);
      await tester.pumpWidget(const SizedBox());
      state.dispose();
      await shutdownWidget(tester, playback);
      client.close();
    },
  );

  testWidgets(
    'mapping dialog searches, assigns and clears a guide without tuning',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final player = FakePlayer(), client = http.Client();
      final playback = PlaybackCoordinator(player);
      final now = DateTime.utc(2026, 11, 28);
      final state = AppState(
        store: MemoryStore(),
        vault: MemoryVault(),
        http: BoundedHttp(client),
        playback: playback,
        provider: MockProvider(),
        clock: () => now,
      );
      const channel = Channel(
        id: 'demo:1',
        name: 'Synthetic channel',
        category: 'News',
        streamId: '1',
      );
      state.channels = [channel];
      state.external['s'] = GuideData(
        {'guide.one': 'External station'},
        [
          Program(
            channelId: 'guide.one',
            title: 'Synthetic program',
            start: now,
            end: now.add(const Duration(hours: 1)),
            source: 's',
          ),
        ],
      );
      state.store.data['sources'] = {
        's': {'name': 'Synthetic source', 'enabled': true, 'hours': 24},
      };
      state.navigate('Settings');
      await tester.pumpWidget(
        TelevisionApp(state: state, video: const SizedBox()),
      );
      await tester.pumpAndSettle();
      Future<void> openMapping() async {
        await tester.scrollUntilVisible(
          find.text('Channel mapping'),
          350,
          scrollable: find
              .descendant(
                of: find.byType(ListView).first,
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.tap(find.text('Channel mapping'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Synthetic channel'),
          ),
        );
        await tester.pumpAndSettle();
      }

      await openMapping();
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'External',
      );
      await tester.pumpAndSettle();
      expect(find.text('Synthetic program'), findsOneWidget);
      await tester.tap(find.text('External station · Synthetic source'));
      await tester.pumpAndSettle();
      expect(state.mappings[channel.id], 's|guide.one');
      expect(state.guide(channel).single.title, 'Synthetic program');
      await openMapping();
      await tester.tap(find.text('Clear explicit mapping'));
      await tester.pumpAndSettle();
      expect(state.mappings, isEmpty);
      expect(state.guide(channel), isEmpty);
      expect(player.calls, isEmpty);
      await tester.pumpWidget(const SizedBox());
      state.dispose();
      await shutdownWidget(tester, playback);
      client.close();
    },
  );

  for (final tv in [false, true]) {
    testWidgets(
      '${tv ? 'TV' : 'desktop'} browsing, focus, hover, scrolling, search, guide, resizing and presentation never tune',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final dir = await tester.runAsync(
          () => Directory.systemTemp.createTemp('cjn-ui-'),
        );
        final client = http.Client();
        final player = FakePlayer();
        final p = PlaybackCoordinator(player);
        final s = AppState(
          store: LocalStore(File('${dir!.path}/state.json')),
          vault: MemoryVault(),
          http: BoundedHttp(client),
          playback: p,
          provider: MockProvider(media: 'https://example.invalid/test.ts'),
        );
        s.channels = await s.provider.channels();
        for (final channel in s.channels) {
          s.providerGuide[channel.id] = await s.provider.guide(channel);
        }
        SurfaceProbe.mounts = SurfaceProbe.disposals = 0;
        await tester.pumpWidget(
          TelevisionApp(state: s, video: const SurfaceProbe(), tv: tv),
        );
        await tester.pumpAndSettle();
        expect(find.text('North 1'), findsOneWidget);
        // Deliberate channel row activation tunes exactly once.
        await tester.tap(find.text('North 1'));
        await tester.pumpAndSettle();
        expect(player.calls, ['open']);
        final channel = p.channel;
        final session = p.session;
        if (tv) {
          p.present(Presentation.overlay);
          await tester.pumpAndSettle();
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: const Offset(300, 300));
        await mouse.moveTo(const Offset(360, 350));
        await tester.pump();
        await tester.drag(find.byType(ListView).last, const Offset(0, -300));
        await tester.pumpAndSettle();
        for (final section in ['Favorites', 'Channels', 'Search', 'Guide']) {
          await tester.tap(find.byTooltip(section));
          await tester.pumpAndSettle();
          if (section == 'Search') {
            await tester.enterText(find.byType(TextField), 'Atlas');
            await tester.pump(const Duration(milliseconds: 200));
            for (var i = 0; i < 100 && s.searching; i++) {
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 10)),
              );
              await tester.pump();
            }
            expect(s.searching, isFalse);
            await tester.pumpAndSettle();
          }
        }
        final strips = find.byWidgetPredicate(
          (w) =>
              w is SingleChildScrollView &&
              w.scrollDirection == Axis.horizontal &&
              w.controller != null,
        );
        expect(strips.evaluate().length, greaterThan(1));
        await tester.drag(strips.first, const Offset(-140, 0));
        await tester.pumpAndSettle();
        final offsets = tester
            .widgetList<SingleChildScrollView>(strips)
            .map((w) => w.controller!.offset)
            .toList();
        expect(offsets.first, greaterThan(0));
        expect(
          offsets.every((offset) => (offset - offsets.first).abs() < .5),
          isTrue,
        );
        final guideButtons = find.widgetWithText(
          OutlinedButton,
          'The daily edition',
        );
        expect(guideButtons, findsWidgets);
        {
          await tester.tap(guideButtons.first);
          await tester.pumpAndSettle();
          expect(find.byType(AlertDialog), findsOneWidget);
          await tester.tap(find.text('Close'));
          await tester.pumpAndSettle();
        }
        for (final mode in Presentation.values) {
          p.present(mode);
          await tester.pumpAndSettle();
          if (mode == Presentation.full) {
            await tester.tap(find.byTooltip('Hide controls'));
            await tester.pumpAndSettle();
            expect(find.byTooltip('Mute'), findsNothing);
            expect(find.byKey(const ValueKey('player-controls')), findsNothing);
            expect(
              find.byKey(const ValueKey('player-channel-label')),
              findsNothing,
            );
            await tester.sendKeyEvent(LogicalKeyboardKey.enter);
            await tester.pumpAndSettle();
            expect(find.byTooltip('Mute'), findsOneWidget);
          }
        }
        tester.view.physicalSize = const Size(800, 800);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(player.calls, ['open']);
        expect(p.channel, channel);
        expect(p.session, session);
        expect(SurfaceProbe.mounts, 1);
        expect(SurfaceProbe.disposals, 0);
        await mouse.removePointer();
        await tester.pumpWidget(const SizedBox());
        s.dispose();
        await shutdownWidget(tester, p);

        client.close();
        await tester.runAsync(() => dir.delete(recursive: true));
      },
    );
  }
  testWidgets('Back closes TV overlay without stopping playback', (
    tester,
  ) async {
    final dir = await tester.runAsync(
      () => Directory.systemTemp.createTemp('cjn-back-'),
    );
    final client = http.Client();
    final p = PlaybackCoordinator(FakePlayer());
    final s = AppState(
      store: LocalStore(File('${dir!.path}/state.json')),
      vault: MemoryVault(),
      http: BoundedHttp(client),
      playback: p,
      provider: MockProvider(),
    );
    p.present(Presentation.overlay);
    await tester.pumpWidget(
      TelevisionApp(state: s, video: const SizedBox(), tv: true),
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(p.presentation, Presentation.full);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Exit CJN Live?'), findsOneWidget);
    await tester.tap(find.text('Keep watching'));
    await tester.pumpAndSettle();
    expect(p.presentation, Presentation.full);
    expect((p.player as FakePlayer).calls, isEmpty);
    await tester.pumpWidget(const SizedBox());
    s.dispose();
    await shutdownWidget(tester, p);

    client.close();
    await tester.runAsync(() => dir.delete(recursive: true));
  });
}
