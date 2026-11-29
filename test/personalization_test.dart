import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
import 'support.dart';
import 'shell_test.dart' show SurfaceProbe;

class CountingGuide extends MockProvider {
  CountingGuide({required this.now});
  DateTime now;
  final requested = <String>[];
  bool fail = false;
  @override
  Future<List<Channel>> channels() async =>
      (await super.channels()).take(8).toList();
  @override
  Future<List<Program>> guide(Channel c) async {
    requested.add(c.id);
    if (fail) throw StateError('private provider URL');
    // Empty results must also be cached, so unavailable guides are not hammered.
    if (c.id.endsWith(':1')) return [];
    return [
      Program(
        channelId: c.id,
        title: 'Synthetic show',
        start: now,
        end: now.add(const Duration(hours: 12)),
        source: 'provider',
      ),
    ];
  }
}

class QueuedGuide extends MockProvider {
  final requested = <String>[];
  final pending = <Completer<List<Program>>>[];
  @override
  Future<List<Program>> guide(Channel c) {
    requested.add(c.id);
    final gate = Completer<List<Program>>();
    pending.add(gate);
    return gate.future;
  }
}

class RejectListStore extends MemoryStore {
  bool reject = false;
  @override
  Future<void> save() async {
    if (reject) throw StateError('private disk path');
  }
}

AppState stateFor(
  LocalStore store,
  ChannelProvider provider,
  FakePlayer player,
  http.Client client, {
  DateTime Function()? clock,
}) => AppState(
  store: store,
  vault: MemoryVault(),
  http: BoundedHttp(client),
  provider: provider,
  playback: PlaybackCoordinator(player),
  clock: clock,
);

void main() {
  test(
    'restart restores account-scoped list and selected channel; autoplay requires opt-in and a surviving ID',
    () async {
      final dir = await Directory.systemTemp.createTemp('cjn-view-'),
          client = http.Client();
      final file = File('${dir.path}/state.json'),
          provider = MockProvider(media: 'https://example.invalid/test');
      final original = stateFor(
        LocalStore(file),
        provider,
        FakePlayer(),
        client,
      );
      original.channels = await provider.channels();
      final last = original.channels.last;
      await original.saveList('sv', 'Svenska kanaler', [last.id]);
      original.selectList('sv');
      original.navigate('Guide');
      await original.watch(last);
      await original.flushPreferences();
      expect(
        original.store.data['view:demo'].toString(),
        isNot(contains('https:')),
      );
      original.dispose();
      await original.playback.shutdown();
      final store = LocalStore(file);
      await store.load();
      final player = FakePlayer(), restoredPlayer = FakePlayer();
      final restored = stateFor(store, provider, restoredPlayer, client);
      await restored.start();
      await restored.refreshProviderGuide();
      expect(restored.selectedList, 'sv');
      expect(restored.section, 'Guide');
      expect(restored.resumeChannel?.id, last.id);
      expect(restored.visible.single.id, last.id);
      expect(restoredPlayer.calls, isEmpty);
      await restored.setPlayOnLaunch(true);
      restored.dispose();
      await restored.playback.shutdown();
      final nextStore = LocalStore(file);
      await nextStore.load();
      final next = stateFor(nextStore, provider, player, client);
      await next.start();
      await next.refreshProviderGuide();
      expect(player.calls, ['open']);
      expect(next.playback.channel?.id, last.id);
      next.dispose();
      await next.playback.shutdown();
      nextStore.data['view:demo'] = {
        'list': 'deleted',
        'channel': 'demo:missing',
        'category': 'Removed',
      };
      final missingPlayer = FakePlayer();
      final missing = stateFor(nextStore, provider, missingPlayer, client);
      await missing.start();
      await missing.refreshProviderGuide();
      expect(missing.selectedList, isNull);
      expect(missing.category, 'All');
      expect(missing.resumeChannel, isNull);
      expect(missingPlayer.calls, isEmpty);
      missing.dispose();
      await missing.playback.shutdown();
      client.close();
      await dir.delete(recursive: true);
    },
  );

  test(
    'provider EPG reuses persisted results across launch, obeys cadence/manual mode and backs off failed refreshes',
    () async {
      var now = DateTime.utc(2026, 11, 29, 10);
      final dir = await Directory.systemTemp.createTemp('cjn-guide-age-'),
          client = http.Client();
      final file = File('${dir.path}/state.json'),
          firstProvider = CountingGuide(now: now);
      final first = stateFor(
        LocalStore(file),
        firstProvider,
        FakePlayer(),
        client,
        clock: () => now,
      );
      await first.start();
      await first.refreshProviderGuide();
      expect(firstProvider.requested, hasLength(8));
      first.dispose();
      await first.playback.shutdown();
      final store = LocalStore(file);
      await store.load();
      final next = stateFor(
        store,
        CountingGuide(now: now),
        FakePlayer(),
        client,
        clock: () => now,
      );
      await next.start();
      await next.refreshProviderGuide();
      final requests = (next.provider as CountingGuide).requested;
      expect(
        requests,
        isEmpty,
        reason:
            'Fresh guide, including empty results, survives a real disk reload.',
      );
      expect(next.guide(next.channels.first).single.title, 'Synthetic show');
      now = now.add(const Duration(hours: 7));
      await next.refreshProviderGuide();
      expect(requests, hasLength(8));
      await next.setProviderGuideHours(0);
      requests.clear();
      now = now.add(const Duration(days: 1));
      await next.refreshProviderGuide();
      expect(requests, isEmpty);
      await next.refreshProviderGuide(force: true);
      expect(requests, hasLength(8));
      requests.clear();
      now = now.add(const Duration(hours: 2));
      (next.provider as CountingGuide).fail = true;
      await next.refreshProviderGuide(force: true);
      expect(next.providerGuide[next.channels.first.id], isNotEmpty);
      expect(next.guideLabel(next.channels.first), contains('failed'));
      await next.setProviderGuideHours(1);
      requests.clear();
      await next.refreshProviderGuide();
      expect(requests, isEmpty);
      now = now.add(const Duration(minutes: 16));
      await next.refreshProviderGuide();
      expect(requests, hasLength(8));
      expect(next.playback.session, 0);
      next.dispose();
      await next.playback.shutdown();
      client.close();
      await dir.delete(recursive: true);
    },
  );

  test(
    'all curated channels are requested ahead of visible ordinary channels with at most four workers',
    () async {
      final client = http.Client(),
          provider = QueuedGuide(),
          store = MemoryStore(),
          player = FakePlayer();
      final state = stateFor(store, provider, player, client);
      final channels = await provider.channels(),
          curated = channels.sublist(35, 43);
      await state.saveList(
        'sv',
        'Svenska kanaler',
        curated.map((c) => c.id).toList(),
      );
      await state.refresh();
      expect(provider.requested, curated.take(4).map((c) => c.id));
      state.prioritizeGuide(channels.first);
      for (var i = 0; i < 4; i++) {
        provider.pending[i].complete([]);
        await Future<void>.delayed(Duration.zero);
      }
      expect(provider.requested.take(8), curated.map((c) => c.id));
      expect(provider.pending.where((p) => !p.isCompleted), hasLength(4));
      // Clean up the complete worker run, including the normal queue.
      final job = state.refreshProviderGuide();
      while (state.guideCompleted < channels.length) {
        for (final p in provider.pending.toList()) {
          if (!p.isCompleted) p.complete([]);
        }
        await Future<void>.delayed(Duration.zero);
      }
      await job;
      expect(player.calls, isEmpty);
      state.dispose();
      await state.playback.shutdown();
      client.close();
    },
  );

  test(
    'partial guide progress reaches disk before the remaining catalogue finishes',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'cjn-guide-checkpoint-',
      );
      final file = File('${dir.path}/state.json'),
          provider = QueuedGuide(),
          client = http.Client(),
          player = FakePlayer();
      final state = AppState(
        store: LocalStore(file),
        vault: MemoryVault(),
        http: BoundedHttp(client),
        playback: PlaybackCoordinator(player),
        provider: provider,
        guideCheckpointDelay: const Duration(milliseconds: 10),
      );
      await state.refresh();
      final first = state.channels.first;
      provider.pending.first.complete(await MockProvider().guide(first));
      // Wait for a real atomic disk checkpoint while other requests remain blocked.
      LocalStore? saved;
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final candidate = LocalStore(file);
        await candidate.load();
        if (candidate.data['epg-meta:${first.id}'] != null) {
          saved = candidate;
          break;
        }
      }
      expect(saved, isNotNull);
      expect(saved!.data['epg:${first.id}'], isNotEmpty);
      expect(state.guideCompleted, 1);
      expect(state.guideTotal, greaterThan(1));
      expect(provider.pending.where((p) => !p.isCompleted), hasLength(4));
      expect(player.calls, isEmpty);
      state.dispose();
      for (final pending in provider.pending) {
        if (!pending.isCompleted) pending.complete([]);
      }
      await state.playback.shutdown();
      client.close();
      await dir.delete(recursive: true);
    },
  );

  test(
    'membership update is atomic on persistence failure and preserves other channels/order',
    () async {
      final store = RejectListStore(),
          client = http.Client(),
          player = FakePlayer();
      final state = stateFor(store, MockProvider(), player, client);
      state.channels = await state.provider.channels();
      final first = state.channels.first, last = state.channels.last;
      await state.saveList('sv', 'Swedish', [last.id]);
      store.reject = true;
      await expectLater(
        state.setChannelLists(first, {'sv'}, newListName: 'News'),
        throwsStateError,
      );
      expect(state.channelLists.keys, ['sv']);
      expect(state.listMembers('sv'), [last.id]);
      store.reject = false;
      await state.setChannelLists(first, {'sv'}, newListName: 'News');
      expect(state.listMembers('sv'), [last.id, first.id]);
      expect(state.channelLists.keys, hasLength(2));
      await state.setChannelLists(first, {});
      expect(state.listMembers('sv'), [last.id]);
      expect(player.calls, isEmpty);
      state.dispose();
      await state.playback.shutdown();
      client.close();
    },
  );

  testWidgets(
    'actual wide and portrait logo decodes retain their proportions',
    (tester) async {
      for (final size in [const Size(240, 60), const Size(60, 240)]) {
        final bytes = await tester.runAsync(() async {
          final recorder = ui.PictureRecorder(), canvas = Canvas(recorder);
          canvas.drawRect(Offset.zero & size, Paint()..color = Colors.blue);
          final image = await recorder.endRecording().toImage(
            size.width.toInt(),
            size.height.toInt(),
          );
          final data = (await image.toByteData(
            format: ui.ImageByteFormat.png,
          ))!;
          image.dispose();
          return data.buffer.asUint8List();
        });
        final client = MockClient(
          (_) async => http.Response.bytes(bytes!, 200),
        );
        final artwork = ChannelArtwork(BoundedHttp(client));
        final channel = Channel(
          id: 'demo:logo',
          name: 'Logo',
          category: 'Test',
          streamId: 'logo',
          logoUrl: 'https://example.invalid/${size.width}',
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: ChannelLogo(
                  key: ValueKey(size),
                  channel: channel,
                  artwork: artwork,
                  allowHttp: false,
                ),
              ),
            ),
          ),
        );
        for (var i = 0; i < 15; i++) {
          await tester.runAsync(() async {
            await Future<void>.delayed(const Duration(milliseconds: 20));
          });
          await tester.pump();
          if (find.byType(RawImage).evaluate().isNotEmpty &&
              tester.renderObject<RenderImage>(find.byType(RawImage)).image !=
                  null)
            break;
        }
        final rendered = tester.renderObject<RenderImage>(
          find.byType(RawImage),
        );
        expect(rendered.image, isNotNull);
        expect(
          rendered.image!.width / rendered.image!.height,
          closeTo(size.aspectRatio, .01),
        );
        expect(rendered.image!.width, lessThanOrEqualTo(96));
        expect(rendered.image!.height, lessThanOrEqualTo(96));
        expect(rendered.fit, BoxFit.contain);
        await tester.pumpWidget(const SizedBox());
        client.close();
      }
    },
  );

  testWidgets(
    'playing channel can be added to existing/new lists across resizing without reopening video',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final player = FakePlayer(),
          client = http.Client(),
          store = MemoryStore();
      final state = stateFor(
        store,
        MockProvider(media: 'https://example.invalid/live'),
        player,
        client,
      );
      state.channels = await state.provider.channels();
      await state.saveList('sv', 'Svenska kanaler', []);
      await state.watch(state.channels.first);
      SurfaceProbe.mounts = SurfaceProbe.disposals = 0;
      await tester.pumpWidget(
        TelevisionApp(state: state, video: const SurfaceProbe()),
      );
      await tester.pumpAndSettle();
      await revealPlayer(tester);
      await tester.tap(find.byTooltip('Add playing channel to lists'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(CheckboxListTile));
      await tester.enterText(
        find.widgetWithText(TextField, 'New list name'),
        'News',
      );
      await tester.tap(find.text('Save lists'));
      await tester.pumpAndSettle();
      expect(state.listMembers('sv'), [state.channels.first.id]);
      expect(state.channelLists.keys, hasLength(2));
      expect(find.byTooltip('Mini player'), findsNothing);
      final wide = tester.getRect(find.byKey(const ValueKey('player-surface')));
      tester.view.physicalSize = const Size(800, 600);
      await tester.pumpAndSettle();
      final compact = tester.getRect(
            find.byKey(const ValueKey('player-surface')),
          ),
          list = tester.getRect(
            find.byKey(const ValueKey('channel-scroll-list')),
          );
      expect(compact.bottom, lessThan(list.top));
      expect(compact.width, greaterThan(600));
      expect(wide.left, greaterThan(800));
      expect(tester.takeException(), isNull);
      expect(player.calls, ['open']);
      expect(SurfaceProbe.mounts, 1);
      expect(SurfaceProbe.disposals, 0);
      await tester.pumpWidget(const SizedBox());
      state.dispose();
      await shutdownWidget(tester, state.playback);
      client.close();
    },
  );
}
