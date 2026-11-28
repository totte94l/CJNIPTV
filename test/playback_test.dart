import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:cjn_iptv/core/models.dart';
import 'package:cjn_iptv/features/playback/coordinator.dart';
import 'support.dart';

const a = Channel(id: 'demo:1', name: 'A', category: 'News', streamId: '1');
const b = Channel(id: 'demo:2', name: 'B', category: 'Culture', streamId: '2');

class FailingOncePlayer extends FakePlayer {
  bool fail = true;
  @override
  Future<void> open(Uri uri) async {
    if (fail) {
      fail = false;
      throw StateError('Synthetic player failure');
    }
    await super.open(uri);
  }
}

class BlockingPlayer extends FakePlayer {
  final gate = Completer<void>();
  @override
  Future<void> open(Uri uri) async {
    await gate.future;
    await super.open(uri);
  }
}

void main() {
  test(
    'presentations preserve session, channel, mute, volume and player commands',
    () async {
      final player = FakePlayer();
      final c = PlaybackCoordinator(player);
      await c.tune(a, (_) async => Uri.parse('https://example.invalid/a'));
      await c.setVolume(42);
      await c.toggleMute();
      final before = List<String>.from(player.calls);
      for (final mode in Presentation.values) {
        c.present(mode);
      }
      expect(player.calls, before);
      expect(c.channel, a);
      expect(c.session, 1);
      expect(c.volume, 42);
      expect(c.muted, true);
      await c.shutdown();
    },
  );
  test(
    'a stale asynchronous stream resolver cannot replace latest channel',
    () async {
      final player = FakePlayer(), first = Completer<Uri>();
      final p = PlaybackCoordinator(player);
      final old = p.tune(a, (_) => first.future);
      await p.tune(b, (_) async => Uri.parse('https://example.invalid/b'));
      first.complete(Uri.parse('https://example.invalid/a'));
      await old;
      expect(player.opened.map((u) => u.path), ['/b']);
      expect(p.channel, b);
      await p.shutdown();
    },
  );
  test('stop cancels an outstanding selection', () async {
    final player = FakePlayer(), pending = Completer<Uri>();
    final p = PlaybackCoordinator(player);
    final selection = p.tune(a, (_) => pending.future);
    await p.stop();
    pending.complete(Uri.parse('https://example.invalid/a'));
    await selection;
    expect(player.opened, isEmpty);
    expect(p.phase, PlaybackPhase.stopped);
    await p.shutdown();
  });
  test(
    'a failed native command does not poison subsequent tune or shutdown',
    () async {
      final player = FailingOncePlayer();
      final coordinator = PlaybackCoordinator(player);
      await coordinator.tune(
        a,
        (_) async => Uri.parse('https://example.invalid/a'),
      );
      expect(coordinator.phase, PlaybackPhase.failed);
      await coordinator.tune(
        b,
        (_) async => Uri.parse('https://example.invalid/b'),
      );
      expect(coordinator.phase, PlaybackPhase.playing);
      expect(player.opened.single.path, '/b');
      await coordinator.shutdown();
      expect(player.calls.last, 'dispose');
    },
  );
  test(
    'Stop waits for an in-flight open and suppresses the queued older selection',
    () async {
      final player = BlockingPlayer();
      final coordinator = PlaybackCoordinator(player);
      final first = coordinator.tune(
        a,
        (_) async => Uri.parse('https://example.invalid/a'),
      );
      await Future<void>.delayed(Duration.zero);
      final second = coordinator.tune(
        b,
        (_) async => Uri.parse('https://example.invalid/b'),
      );
      await Future<void>.delayed(Duration.zero);
      final stop = coordinator.stop();
      player.gate.complete();
      await Future.wait([first, second, stop]);
      expect(player.opened.map((uri) => uri.path), ['/a']);
      expect(player.calls, ['open', 'stop']);
      expect(coordinator.phase, PlaybackPhase.stopped);
      await coordinator.shutdown();
    },
  );
  testWidgets(
    'recovery retries only the same channel, is bounded, and stop cancels it',
    (tester) async {
      final player = FakePlayer();
      final p = PlaybackCoordinator(player);
      await p.tune(a, (_) async => Uri.parse('https://example.invalid/a'));
      player.events.add(PlayerSignal.error);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      player.events.add(PlayerSignal.error);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      player.events.add(PlayerSignal.error);
      expect(player.opened.length, 3);
      expect(player.opened.every((u) => u.path == '/a'), isTrue);
      expect(p.phase, PlaybackPhase.failed);
      await p.stop();
      player.events.add(PlayerSignal.error);
      await tester.pump(const Duration(seconds: 10));
      expect(player.opened.length, 3);
      await shutdownWidget(tester, p);
    },
  );
}
