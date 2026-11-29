import 'dart:io';
import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:cjn_iptv/app/state.dart';
import 'package:cjn_iptv/core/network.dart';
import 'package:cjn_iptv/core/models.dart';
import 'package:cjn_iptv/core/storage.dart';
import 'package:cjn_iptv/features/accounts/provider.dart';
import 'package:cjn_iptv/features/playback/coordinator.dart';
import 'support.dart';

class FailingStore extends LocalStore {
  FailingStore(super.file);
  bool failNext = false;
  @override
  Future<void> save() async {
    if (failNext) {
      failNext = false;
      throw const AppFailure('Synthetic disk failure.');
    }
    await super.save();
  }
}

void main() {
  test(
    'removing a source during download cannot restore its data or credentials',
    () async {
      final dir = await Directory.systemTemp.createTemp('cjn-source-cancel-');
      final started = Completer<void>(), release = Completer<void>();
      final client = MockClient((_) async {
        started.complete();
        await release.future;
        return http.Response.bytes(
          await File('test/fixtures/guide.xml').readAsBytes(),
          200,
        );
      });
      final vault = MemoryVault(), player = FakePlayer();
      final playback = PlaybackCoordinator(player);
      final store = LocalStore(File('${dir.path}/state.json'));
      final state = AppState(
        store: store,
        vault: vault,
        http: BoundedHttp(client),
        playback: playback,
        provider: MockProvider(),
        clock: () => DateTime.utc(2026, 10, 25),
      );
      final addition = state.addSource(
        'Synthetic',
        'https://example.invalid/guide',
      );
      await started.future;
      final id = state.sources.keys.single;
      await state.removeSource(id);
      release.complete();
      await addition;
      expect(state.sources, isEmpty);
      expect(state.external, isEmpty);
      expect(store.data.containsKey('guide:$id'), isFalse);
      expect(vault.values, isEmpty);
      expect(player.calls, isEmpty);
      state.dispose();
      await playback.shutdown();
      client.close();
      await dir.delete(recursive: true);
    },
  );
  test(
    'failed source refresh retains last guide and mappings; enable/remove are persistent',
    () async {
      final dir = await Directory.systemTemp.createTemp('cjn-sources-');
      final vault = MemoryVault(),
          player = FakePlayer(),
          client = http.Client();
      final p = PlaybackCoordinator(player);
      final store = FailingStore(File('${dir.path}/state.json'));
      final state = AppState(
        store: store,
        vault: vault,
        http: BoundedHttp(client),
        playback: p,
        provider: MockProvider(),
        clock: () => DateTime.utc(2026, 10, 25),
      );
      final input = File('${dir.path}/guide.xml');
      await input.writeAsBytes(
        await File('test/fixtures/guide.xml').readAsBytes(),
      );
      await state.addSource('Local guide', input.path, file: true);
      final id = state.sources.keys.single;
      final channel = (await state.provider.channels()).first;
      await state.mapChannel(channel, '$id|station');
      final before = state.guide(channel);
      expect(before, isNotEmpty);
      await input.writeAsString('<broken>');
      await state.refreshSource(id);
      expect(
        state.guide(channel).map((p) => p.title),
        before.map((p) => p.title),
      );
      expect(state.sourceErrors[id], isNotNull);
      await input.writeAsString(
        (await File('test/fixtures/guide.xml').readAsString()).replaceAll(
          'Before the clocks change',
          'A new guide title',
        ),
      );
      store.failNext = true;
      await state.refreshSource(id);
      expect(
        state.guide(channel).map((p) => p.title),
        before.map((p) => p.title),
      );
      expect(
        store.data['guide:$id'].toString(),
        isNot(contains('A new guide title')),
      );
      expect(state.sourceErrors[id], isNotNull);
      expect(vault.values['source:$id'], input.path);
      expect(await store.file.readAsString(), isNot(contains(input.path)));
      await state.configureSource(id, enabled: false);
      expect(state.guide(channel), isEmpty);
      expect(state.mappings[channel.id], '$id|station');
      await state.configureSource(id, enabled: true);
      expect(state.guide(channel), isNotEmpty);
      await state.removeSource(id);
      expect(state.mappings, isEmpty);
      expect(vault.values.containsKey('source:$id'), isFalse);
      expect(player.calls, isEmpty);
      state.dispose();
      await p.shutdown();
      client.close();
      await dir.delete(recursive: true);
    },
  );
}
