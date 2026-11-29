import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart' show ValueKey;
import 'package:cjn_iptv/app/state.dart';
import 'package:cjn_iptv/core/storage.dart';
import 'package:cjn_iptv/features/playback/coordinator.dart';

class MemoryVault implements SecretStore {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

class FakePlayer implements PlayerPort {
  final events = StreamController<PlayerSignal>.broadcast(sync: true);
  final calls = <String>[];
  final opened = <Uri>[];
  @override
  Stream<PlayerSignal> get signals => events.stream;
  @override
  Future<void> open(Uri uri) async {
    calls.add('open');
    opened.add(uri);
    events.add(PlayerSignal.playing);
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
  }

  @override
  Future<void> volume(double value) async {
    calls.add('volume:$value');
  }

  @override
  Future<void> dispose() async {
    calls.add('dispose');
    await events.close();
  }
}

Future<void> shutdownWidget(
  WidgetTester tester,
  PlaybackCoordinator coordinator,
) async {
  await tester.runAsync(
    () => coordinator.shutdown().timeout(const Duration(seconds: 5)),
  );
}

Future<void> finishSearch(AppState state) async {
  await Future<void>(() async {
    while (state.searching) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }).timeout(const Duration(seconds: 5));
}

class MemoryStore extends LocalStore {
  MemoryStore() : super(File('unused-memory-store'));
  @override
  Future<void> load() async {}
  @override
  Future<void> save() async {}
}

Future<void> revealPlayer(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('player-surface')));
  await tester.pump(const Duration(milliseconds: 350));
}
