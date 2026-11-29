import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:cjn_iptv/app/state.dart';
import 'package:cjn_iptv/core/network.dart';
import 'package:cjn_iptv/core/storage.dart';
import 'package:cjn_iptv/features/accounts/provider.dart';
import 'package:cjn_iptv/features/playback/coordinator.dart';
import 'support.dart';

void main() {
  test(
    'missing secure credentials stay actionable and deleting that account preserves an unrelated demo session',
    () async {
      final dir = await Directory.systemTemp.createTemp('cjn-missing-secret-');
      final store = LocalStore(File('${dir.path}/state.json'));
      store.data['account'] = 'missing-account';
      store.data['favorites'] = ['missing-account:1'];
      store.data['mappings'] = {'missing-account:1': 'source|station'};
      final player = FakePlayer(), client = http.Client();
      final playback = PlaybackCoordinator(player);
      final state = AppState(
        store: store,
        vault: MemoryVault(),
        http: BoundedHttp(client),
        playback: playback,
        provider: MockProvider(media: 'https://example.invalid/demo'),
      );
      await state.start();
      expect(state.demo, isTrue);
      expect(state.message, contains('credentials unavailable'));
      final demo = state.channels.first;
      await state.watch(demo);
      await state.favorite(demo);
      final session = playback.session;
      await state.removeAccount();
      expect(playback.session, session);
      expect(playback.channel?.id, demo.id);
      expect(player.calls, ['open']);
      expect(store.favorites, {demo.id});
      expect(state.mappings, isEmpty);
      expect(store.data.containsKey('account'), isFalse);
      state.dispose();
      await store.save();
      await playback.shutdown();
      client.close();
      await dir.delete(recursive: true);
    },
  );

  test(
    'account, URL import, mapping, search, offline cache, restart and deletion work together',
    () async {
      final dir = await Directory.systemTemp.createTemp('cjn-account-flow-');
      final now = DateTime.utc(2026, 10, 25);
      final vault = MemoryVault();
      var offline = false;
      final client = MockClient((request) async {
        if (offline) return http.Response('', 401);
        if (request.url.path == '/guide.xml')
          return http.Response.bytes(
            await File('test/fixtures/guide.xml').readAsBytes(),
            200,
          );
        final Object payload = switch (request.url.queryParameters['action']) {
          'get_live_categories' => [
            {'category_id': 1, 'category_name': 'News'},
          ],
          'get_live_streams' => [
            {
              'stream_id': 1,
              'name': 'Synthetic One',
              'category_id': 1,
              'epg_channel_id': 'station',
            },
          ],
          'get_short_epg' => {'epg_listings': []},
          _ => {
            'user_info': {'auth': true, 'status': 'Active'},
          },
        };
        return http.Response(jsonEncode(payload), 200);
      });
      final file = File('${dir.path}/state.json');
      AppState make(LocalStore store, PlaybackCoordinator player) => AppState(
        store: store,
        vault: vault,
        http: BoundedHttp(client),
        playback: player,
        provider: MockProvider(),
        clock: () => now,
      );
      final player = FakePlayer();
      final p = PlaybackCoordinator(player);
      final state = make(LocalStore(file), p);
      await state.connect(
        XtreamAccount(
          'https://example.invalid/prefix/',
          'synthetic',
          'test-secret-password',
        ),
      );
      final channel = state.channels.single;
      await state.watch(channel);
      final session = p.session;
      await state.favorite(channel);
      await state.addSource(
        'Remote synthetic',
        'https://example.invalid/guide.xml?token=test-source-token',
      );
      final source = state.sources.keys.single;
      await state.mapChannel(channel, '$source|station');
      state.navigate('Favorites');
      expect(state.visible.single.id, channel.id);
      state.navigate('Search');
      state.search('clocks change');
      await finishSearch(state);
      expect(state.visible.single.id, channel.id);
      state.navigate('Guide');
      expect(state.guide(channel), isNotEmpty);
      expect(p.session, session);
      expect(player.opened, hasLength(1));
      final ordinary = await file.readAsString();
      expect(ordinary, isNot(contains('test-secret-password')));
      expect(ordinary, isNot(contains('test-source-token')));
      offline = true;
      await state.refresh();
      expect(state.channels.single.id, channel.id);
      expect(state.message, contains('Access denied'));
      state.dispose();
      await p.shutdown();
      final restoredStore = LocalStore(file);
      await restoredStore.load();
      final nextPlayer = PlaybackCoordinator(FakePlayer());
      final restored = make(restoredStore, nextPlayer);
      await restored.start();
      expect(restored.store.favorites, contains(channel.id));
      expect(restored.mappings[channel.id], '$source|station');
      expect(restored.guide(channel), isNotEmpty);
      await restored.removeAccount();
      expect(vault.values.keys.any((k) => k.startsWith('account:')), isFalse);
      expect(restored.store.favorites, isEmpty);
      expect(restored.mappings, isEmpty);
      expect(
        restored.store.data.containsKey('cache:${channel.id.split(':').first}'),
        isFalse,
      );
      await restored.removeSource(source);
      expect(vault.values, isEmpty);
      restored.dispose();
      await nextPlayer.shutdown();
      client.close();
      await dir.delete(recursive: true);
    },
  );
}
