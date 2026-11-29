import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:cjn_iptv/app/state.dart';
import 'package:cjn_iptv/core/models.dart';
import 'package:cjn_iptv/core/network.dart';
import 'package:cjn_iptv/features/accounts/provider.dart';
import 'package:cjn_iptv/features/playback/coordinator.dart';
import 'package:cjn_iptv/features/search/search_index.dart';
import 'support.dart';

class RefreshGuide extends MockProvider {
  RefreshGuide() : super(media: 'https://example.invalid/test');
  final pending = <String, Completer<List<Program>>>{};
  @override
  Future<List<Program>> guide(Channel c) =>
      (pending[c.id] = Completer<List<Program>>()).future;
}

Future<void> until(bool Function() ready) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!ready() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(ready(), isTrue);
}

void main() {
  test(
    'guide batches refresh existing search results silently, coalesce workers and reject an old query completion',
    () async {
      final client = http.Client(),
          player = FakePlayer(),
          provider = RefreshGuide();
      Completer<void>? gate;
      var builds = 0, active = 0, maxActive = 0;
      final s = AppState(
        store: MemoryStore(),
        vault: MemoryVault(),
        http: BoundedHttp(client),
        playback: PlaybackCoordinator(player),
        provider: provider,
        searchIndexBuilder: (snapshot) async {
          builds++;
          active++;
          if (active > maxActive) maxActive = active;
          try {
            if (gate != null) await gate.future;
            return buildSearchIndex(snapshot);
          } finally {
            active--;
          }
        },
      );
      await s.refresh();
      await s.watch(s.channels.first);
      s.search('North');
      await finishSearch(s);
      final before = s.visible.map((c) => c.id).toList();
      expect(before, isNotEmpty);
      var blank = false, spinner = false;
      void observe() {
        if (s.query == 'North') {
          blank |= s.visible.isEmpty;
          spinner |= s.searching;
        }
      }

      s.addListener(observe);
      gate = Completer<void>();
      provider.pending[s.channels.first.id]!.complete(
        await MockProvider().guide(s.channels.first),
      );
      await until(() => s.refreshingSearch);
      expect(s.visible.map((c) => c.id), before);
      expect(s.searching, isFalse);
      // Further invalidations while a worker is blocked queue only one follow-up.
      for (final c in s.channels.take(4).skip(1)) {
        await s.mapChannel(c, null);
      }
      expect(builds, 2);
      expect(maxActive, 1);
      final old = gate;
      gate = null;
      old.complete();
      await until(() => builds == 3 && !s.refreshingSearch);
      expect(blank, isFalse);
      expect(spinner, isFalse);
      expect(s.visible.map((c) => c.id), before);
      // A changed query clears old matches, and a late old-query worker cannot
      // overwrite the new result or start overlapping work.
      gate = Completer<void>();
      await s.mapChannel(s.channels.first, null);
      await until(() => s.refreshingSearch);
      s.search('Atlas');
      expect(s.visible, isEmpty);
      expect(s.searching, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 220));
      final blocked = gate;
      gate = null;
      blocked.complete();
      await finishSearch(s);
      await until(() => !s.refreshingSearch);
      expect(s.visible.every((c) => c.name.startsWith('Atlas')), isTrue);
      expect(s.visible, isNotEmpty);
      expect(maxActive, 1);
      expect(player.calls, ['open']);
      s.removeListener(observe);
      s.dispose();
      for (final p in provider.pending.values) {
        if (!p.isCompleted) p.complete([]);
      }
      await s.playback.shutdown();
      client.close();
    },
  );

  test(
    'failed background index keeps the previous result instead of clearing the list',
    () async {
      final client = http.Client(), player = FakePlayer();
      var fail = false;
      final s = AppState(
        store: MemoryStore(),
        vault: MemoryVault(),
        http: BoundedHttp(client),
        playback: PlaybackCoordinator(player),
        provider: MockProvider(),
        searchIndexBuilder: (snapshot) async {
          if (fail) throw StateError('private backend details');
          return buildSearchIndex(snapshot);
        },
      );
      s.channels = await s.provider.channels();
      s.search('North');
      await finishSearch(s);
      final before = s.visible.map((c) => c.id).toList();
      fail = true;
      await s.mapChannel(s.channels.first, null);
      await until(() => s.message != null);
      expect(s.visible.map((c) => c.id), before);
      expect(s.searching, isFalse);
      expect(s.message, isNot(contains('private')));
      expect(player.calls, isEmpty);
      s.dispose();
      await s.playback.shutdown();
      client.close();
    },
  );
  test(
    'new programme matches appear atomically while existing programme matches remain visible',
    () async {
      final client = http.Client(), player = FakePlayer();
      final now = DateTime.now().toUtc();
      final s = AppState(
        store: MemoryStore(),
        vault: MemoryVault(),
        http: BoundedHttp(client),
        playback: PlaybackCoordinator(player),
        provider: MockProvider(),
        searchIndexBuilder: (snapshot) async => buildSearchIndex(snapshot),
      );
      s.channels = (await s.provider.channels()).take(2).toList();
      List<Program> programme(Channel c) => [
        Program(
          channelId: c.id,
          title: 'Evening bulletin',
          start: now,
          end: now.add(const Duration(hours: 1)),
          source: 'provider',
        ),
      ];
      s.providerGuide[s.channels.first.id] = programme(s.channels.first);
      s.search('Evening bulletin');
      await finishSearch(s);
      expect(s.visible, hasLength(1));
      var vanished = false;
      s.addListener(() {
        vanished |= s.visible.isEmpty || s.searching;
      });
      s.providerGuide[s.channels.last.id] = programme(s.channels.last);
      await s.mapChannel(s.channels.last, null);
      await until(() => s.visible.length == 2);
      expect(vanished, isFalse);
      expect(player.calls, isEmpty);
      s.dispose();
      await s.playback.shutdown();
      client.close();
    },
  );
}
