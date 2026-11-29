import 'dart:async';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:cjn_iptv/app/shell.dart';
import 'package:cjn_iptv/app/state.dart';
import 'package:cjn_iptv/core/models.dart';
import 'package:cjn_iptv/core/network.dart';
import 'package:cjn_iptv/core/storage.dart';
import 'package:cjn_iptv/features/accounts/provider.dart';
import 'package:cjn_iptv/features/channels/artwork.dart';
import 'package:cjn_iptv/features/playback/coordinator.dart';
import 'package:cjn_iptv/features/playback/diagnostics.dart';
import 'shell_test.dart' show SurfaceProbe;
import 'support.dart';

class ControlledGuide extends MockProvider {
  final requests = <String, Completer<List<Program>>>{};
  @override
  Future<List<Program>> guide(Channel channel) =>
      (requests[channel.id] = Completer<List<Program>>()).future;
}

class InfoPlayer extends FakePlayer implements PlayerDiagnosticsPort {
  @override
  Future<PlaybackDiagnostics> diagnostics() async => const PlaybackDiagnostics(
    width: 1920,
    height: 1080,
    fps: 50,
    videoBitrate: 6500000,
    audioBitrate: 192000,
    videoCodec: 'h264',
    audioCodec: 'aac',
    audioChannels: 2,
  );
}

AppState makeState(
  FakePlayer player,
  http.Client client, {
  LocalStore? store,
  ChannelProvider? provider,
}) => AppState(
  store: store ?? MemoryStore(),
  vault: MemoryVault(),
  http: BoundedHttp(client),
  playback: PlaybackCoordinator(player),
  provider: provider ?? MockProvider(media: 'https://example.invalid/live.ts'),
);

void main() {
  testWidgets('player info is directly reachable in a narrow TV split layout', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(960, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final player = InfoPlayer(), client = http.Client();
    final s = makeState(player, client);
    s.channels = await s.provider.channels();
    await s.watch(s.channels.first);
    await tester.pumpWidget(
      TelevisionApp(state: s, video: const SizedBox(), tv: true),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Player info').hitTestable(), findsOneWidget);
    await revealPlayer(tester);
    await tester.tap(find.byTooltip('Player info'));
    await tester.pumpAndSettle();
    expect(find.text('1920 × 1080'), findsOneWidget);
    expect(player.calls, ['open']);
    await tester.pumpWidget(const SizedBox());
    s.dispose();
    await shutdownWidget(tester, s.playback);
    client.close();
  });

  test(
    'native codec descriptions produce compact labels without exposing URL/path syntax',
    () {
      expect(
        codecLabel('h264 (H.264 / AVC / MPEG-4 AVC / MPEG-4 part 10)'),
        'h264',
      );
      expect(codecLabel('aac (AAC (Advanced Audio Coding))'), 'aac');
      for (final unsafe in [
        'https://example.invalid/private',
        '/private/file',
        'C:\\private',
        'token?value=secret',
      ]) {
        expect(codecLabel(unsafe), isNull);
      }
    },
  );

  test(
    'guide publishes partial results, prioritizes visible channels and distinguishes empty/failure',
    () async {
      final client = http.Client(),
          player = FakePlayer(),
          provider = ControlledGuide();
      final s = makeState(player, client, provider: provider);
      var updates = 0;
      s.addListener(() => updates++);
      await s.refresh();
      expect(provider.requests.length, 4);
      final first = s.channels.first, priority = s.channels.last;
      expect(s.guideLabel(first), 'Loading guide…');
      expect(s.guideLabel(priority), contains('queued'));
      s.prioritizeGuide(priority);
      provider.requests[first.id]!.complete(await MockProvider().guide(first));
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(s.guide(first), isNotEmpty);
      expect(s.guideCompleted, 1);
      expect(updates, greaterThan(2));
      expect(provider.requests.containsKey(priority.id), isTrue);
      provider.requests[priority.id]!.complete([]);
      final second = s.channels[1];
      provider.requests[second.id]!.completeError(
        StateError('private backend URL'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(s.guideLabel(priority), contains('no upcoming listings'));
      expect(s.guideLabel(second), contains('failed'));
      expect(player.calls, isEmpty);
      s.dispose();
      for (final request in provider.requests.values) {
        if (!request.isCompleted) request.complete([]);
      }
      await s.playback.shutdown();
      client.close();
    },
  );

  test(
    'curated channel order and unavailable members survive restart, refresh and account scoping',
    () async {
      final dir = await Directory.systemTemp.createTemp('cjn-lists-');
      final client = http.Client(), player = FakePlayer();
      final file = File('${dir.path}/state.json');
      final s = makeState(player, client, store: LocalStore(file));
      s.channels = await s.provider.channels();
      final first = s.channels.first, last = s.channels.last;
      await s.saveList('swedish', 'Svenska kanaler', [
        last.id,
        first.id,
        first.id,
        'demo:unavailable',
      ]);
      await s.store.favorite(first.id);
      await s.store.save();
      final restored = LocalStore(file);
      await restored.load();
      final next = makeState(FakePlayer(), client, store: restored);
      next.channels = await next.provider.channels();
      next.selectList('swedish');
      expect(next.visible.map((c) => c.id), [last.id, first.id]);
      expect(next.listMembers('swedish'), [
        last.id,
        first.id,
        'demo:unavailable',
      ]);
      expect(restored.favorites, contains(first.id));
      next.provider = XtreamProvider(
        XtreamAccount('https://example.invalid', 'synthetic', 'synthetic'),
        BoundedHttp(client),
      );
      expect(next.channelLists, isEmpty);
      expect(player.calls, isEmpty);
      s.dispose();
      next.dispose();
      await s.playback.shutdown();
      await next.playback.shutdown();
      client.close();
      await dir.delete(recursive: true);
    },
  );

  test(
    'artwork rejects unsafe/HTTP URLs without consent and bounds downloads',
    () async {
      var requests = 0;
      final client = MockClient((_) async {
        requests++;
        return http.Response.bytes(List.filled(512 * 1024 + 1, 0), 200);
      });
      final artwork = ChannelArtwork(BoundedHttp(client));
      for (final value in [
        'file:///private/logo',
        'http://example.invalid/logo',
        'https://secret@example.invalid/logo',
      ]) {
        expect(await artwork.load(value, false, RequestCancellation()), isNull);
      }
      expect(requests, 0);
      expect(
        await artwork.load(
          'https://example.invalid/oversized',
          false,
          RequestCancellation(),
        ),
        isNull,
      );
      expect(requests, 1);
      client.close();
    },
  );

  testWidgets(
    'double click and player info preserve the decoder and return to previous layout',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final player = InfoPlayer(), client = http.Client();
      final s = makeState(player, client);
      s.channels = await s.provider.channels();
      await s.watch(s.channels.first);
      SurfaceProbe.mounts = SurfaceProbe.disposals = 0;
      await tester.pumpWidget(
        TelevisionApp(state: s, video: const SurfaceProbe()),
      );
      await tester.pumpAndSettle();
      Future<void> doubleClick() async {
        final point = tester.getCenter(
          find.byKey(const ValueKey('player-surface')),
        );
        await tester.tapAt(point);
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tapAt(point);
        await tester.pumpAndSettle();
      }

      for (final layout in [Presentation.split, Presentation.overlay]) {
        s.playback.present(layout);
        await tester.pumpAndSettle();
        await doubleClick();
        expect(s.playback.presentation, Presentation.full);
        await doubleClick();
        expect(s.playback.presentation, layout);
      }
      s.playback.present(Presentation.split);
      await tester.pumpAndSettle();
      await revealPlayer(tester);
      await tester.tap(find.byTooltip('Player info'));
      await tester.pumpAndSettle();
      expect(find.text('1920 × 1080'), findsOneWidget);
      expect(find.text('6.50 Mbps'), findsOneWidget);
      expect(find.text('Not reported'), findsWidgets);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(player.calls, ['open']);
      expect(s.playback.session, 1);
      expect(SurfaceProbe.mounts, 1);
      expect(SurfaceProbe.disposals, 0);
      await tester.pumpWidget(const SizedBox());
      s.dispose();
      await shutdownWidget(tester, s.playback);
      client.close();
    },
  );

  testWidgets(
    'macOS scrollbar thumb drags through 10000 channels during playback and metadata updates',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final player = FakePlayer(), client = http.Client();
      final s = makeState(player, client);
      s.channels = List.generate(
        10000,
        (i) => Channel(
          id: 'demo:$i',
          name:
              'Station $i with a long channel name that must not wrap and change scroll geometry',
          category: 'News',
          streamId: '$i',
        ),
      );
      await s.watch(s.channels.first);
      SurfaceProbe.mounts = SurfaceProbe.disposals = 0;
      await tester.pumpWidget(
        TelevisionApp(state: s, video: const SurfaceProbe()),
      );
      await tester.pumpAndSettle();
      for (final section in ['Channels', 'Guide']) {
        s.navigate(section);
        await tester.pumpAndSettle();
        final list = find.byKey(const ValueKey('channel-scroll-list'));
        final controller = tester.widget<ListView>(list).controller!;
        final rect = tester.getRect(list);
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(
          location: Offset(rect.right - 5, rect.top + 12),
        );
        await gesture.down(Offset(rect.right - 5, rect.top + 12));
        for (var i = 1; i <= 20; i++) {
          await gesture.moveTo(
            Offset(rect.right - 5, rect.top + 12 + (rect.height - 40) * i / 20),
          );
          if (i == 10) {
            s.providerGuide[s.channels[5000].id] = await s.provider.guide(
              s.channels[5000],
            );
            s.filter('All');
          }
          await tester.pump(const Duration(milliseconds: 16));
        }
        await gesture.up();
        await gesture.removePointer();
        await tester.pumpAndSettle();
        expect(
          controller.offset,
          greaterThan(controller.position.maxScrollExtent * .8),
          reason:
              'The actual scrollbar thumb must move, rather than simulating wheel scrolling.',
        );
        expect(tester.takeException(), isNull);
        expect(find.byType(ListTile).evaluate().length, lessThan(30));
        s.navigate('Favorites');
        await tester.pumpAndSettle();
      }
      expect(player.calls, ['open']);
      expect(SurfaceProbe.mounts, 1);
      expect(SurfaceProbe.disposals, 0);
      await tester.pumpWidget(const SizedBox());
      s.dispose();
      await shutdownWidget(tester, s.playback);
      client.close();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets('create and edit curated lists without tuning a channel', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final player = FakePlayer(), client = http.Client();
    final s = makeState(player, client);
    s.channels = await s.provider.channels();
    await tester.pumpWidget(TelevisionApp(state: s, video: const SizedBox()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Lists'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create channel list'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Svenska kanaler');
    await tester.enterText(find.byType(TextField).last, 'North');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add matching'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save list'));
    await tester.pumpAndSettle();
    final id = s.channelLists.keys.single;
    expect(s.listMembers(id).length, 12);
    await tester.tap(find.text('Svenska kanaler'));
    await tester.pumpAndSettle();
    expect(s.visible.length, 12);
    expect(player.calls, isEmpty);
    await tester.pumpWidget(const SizedBox());
    s.dispose();
    await shutdownWidget(tester, s.playback);
    client.close();
  });
}
