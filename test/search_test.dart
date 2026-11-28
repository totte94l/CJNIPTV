import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:cjn_iptv/app/state.dart';
import 'package:cjn_iptv/core/models.dart';
import 'package:cjn_iptv/core/network.dart';
import 'package:cjn_iptv/core/storage.dart';
import 'package:cjn_iptv/features/accounts/provider.dart';
import 'package:cjn_iptv/features/epg/xmltv.dart';
import 'package:cjn_iptv/features/playback/coordinator.dart';
import 'package:cjn_iptv/features/search/search_index.dart';
import 'support.dart';

void main() {
  test(
    'search indexes resolved guide titles and treats name/category/program terms together',
    () async {
      final now = DateTime.utc(2026, 11, 28);
      const c = Channel(
        id: 'a:1',
        name: 'North One',
        category: 'News',
        streamId: '1',
        epgId: 'station',
      );
      final guide = GuideData(
        {'station': 'One'},
        [
          Program(
            channelId: 'station',
            title: 'Morning journal',
            start: now,
            end: now.add(const Duration(hours: 1)),
            source: 's',
          ),
        ],
      );
      final rows = await buildSearchIndexAsync((
        channels: [c],
        provider: {},
        cached: {},
        external: {'s': guide},
        mappings: {},
        now: now,
      ));
      expect(findMatches(rows, ' north JOURNAL '), [c.id]);
      expect(findMatches(rows, 'News morning'), [c.id]);
      expect(findMatches(rows, 'cinema'), isEmpty);
      expect(guide.forChannel('station'), hasLength(1));
      expect(() => guide.forChannel('station').clear(), throwsUnsupportedError);
      final resolved = resolveGuide(c, [], {'s': guide}, {}, now);
      resolved.clear();
      expect(guide.forChannel('station'), hasLength(1));
    },
  );
  test(
    'debounced search keeps only latest query and never changes playback',
    () async {
      final dir = await Directory.systemTemp.createTemp('cjn-search-');
      final player = FakePlayer(), client = http.Client();
      final p = PlaybackCoordinator(player);
      final state = AppState(
        store: LocalStore(File('${dir.path}/state.json')),
        vault: MemoryVault(),
        http: BoundedHttp(client),
        playback: p,
        provider: MockProvider(media: 'https://example.invalid/demo'),
      );
      state.channels = await state.provider.channels();
      for (final c in state.channels) {
        state.providerGuide[c.id] = await state.provider.guide(c);
      }
      await state.watch(state.channels.first);
      state.search('North');
      state.search('Atlas culture');
      await finishSearch(state);
      expect(state.visible, isNotEmpty);
      expect(
        state.visible.every(
          (c) => c.name.startsWith('Atlas') && c.category == 'Culture',
        ),
        isTrue,
      );
      state.search('daily edition');
      await finishSearch(state);
      expect(state.visible, hasLength(48));
      state.search('unavailable');
      state.search('');
      await Future<void>.delayed(const Duration(milliseconds: 220));
      expect(state.visible, hasLength(48));
      expect(player.calls, ['open']);
      state.dispose();
      await p.shutdown();
      client.close();
      await dir.delete(recursive: true);
    },
  );
}
