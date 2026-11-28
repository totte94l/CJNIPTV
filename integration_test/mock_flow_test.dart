import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:cjn_iptv/app/shell.dart';
import 'package:cjn_iptv/app/state.dart';
import 'package:cjn_iptv/core/network.dart';
import 'package:cjn_iptv/core/storage.dart';
import 'package:cjn_iptv/features/accounts/provider.dart';
import 'package:cjn_iptv/features/playback/coordinator.dart';
import '../test/support.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'connect, browse, play, favorite, import, map, restart, recover and remove',
    (tester) async {
      final dir = await Directory.systemTemp.createTemp('cjn-integration-');
      final vault = MemoryVault();
      var offline = false;
      final client = MockClient((request) async {
        if (offline) return http.Response('', 401);
        final Object payload = switch (request.url.queryParameters['action']) {
          'get_live_categories' => [
            {'category_id': 1, 'category_name': 'News'},
          ],
          'get_live_streams' => [
            {
              'stream_id': 1,
              'name': 'Synthetic One',
              'category_id': 1,
              'epg_channel_id': 'one',
            },
          ],
          'get_short_epg' => {'epg_listings': []},
          _ => {
            'user_info': {'auth': 1, 'status': 'Active'},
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
      );
      final player = FakePlayer();
      final p = PlaybackCoordinator(player);
      final state = make(LocalStore(file), p);
      await state.connect(
        XtreamAccount('https://example.invalid', 'synthetic', 'fake-password'),
      );
      player.calls.clear();
      await tester.pumpWidget(
        TelevisionApp(state: state, video: const SizedBox()),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Synthetic One'));
      await tester.pumpAndSettle();
      final channel = state.channels.single;
      await state.favorite(channel);
      state.navigate('Favorites');
      state.navigate('Search');
      state.search('Synthetic');
      state.navigate('Guide');
      final xml = File('${dir.path}/synthetic.xml');
      final day = DateTime.now().toUtc();
      String stamp(DateTime t) =>
          '${t.year}${t.month.toString().padLeft(2, '0')}${t.day.toString().padLeft(2, '0')}${t.hour.toString().padLeft(2, '0')}0000 +0000';
      await xml.writeAsString(
        '<tv><channel id="one"><display-name>One</display-name></channel><programme channel="one" start="${stamp(day)}" stop="${stamp(day.add(const Duration(hours: 1)))}"><title>Synthetic show</title></programme></tv>',
      );
      await state.addSource('Synthetic guide', xml.path, file: true);
      final source = state.sources.keys.single;
      await state.mapChannel(channel, '$source|one');
      expect(state.guide(channel).single.title, 'Synthetic show');
      expect(player.calls, ['open']);
      offline = true;
      await state.refresh();
      expect(state.channels.single.id, channel.id);
      expect(state.message, isNotNull);
      await tester.pumpWidget(const SizedBox());
      state.dispose();
      await p.shutdown();
      final restoredStore = LocalStore(file);
      await restoredStore.load();
      final nextPlayer = PlaybackCoordinator(FakePlayer());
      final restored = make(restoredStore, nextPlayer);
      await restored.start();
      expect(restored.store.favorites, contains(channel.id));
      expect(restored.mappings[channel.id], '$source|one');
      expect(restored.guide(channel).single.title, 'Synthetic show');
      await restored.removeAccount();
      expect(vault.values.keys.any((k) => k.startsWith('account:')), isFalse);
      expect(restored.store.favorites, isEmpty);
      expect(restored.mappings, isEmpty);
      restored.dispose();
      await nextPlayer.shutdown();
      client.close();
      await dir.delete(recursive: true);
    },
  );
}
