import 'dart:async';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'coordinator.dart';

class NativePlayer implements PlayerPort {
  NativePlayer() {
    video = VideoController(player);
    _subscriptions.add(
      player.stream.playing.listen((v) {
        if (v) _events.add(PlayerSignal.playing);
      }),
    );
    _subscriptions.add(
      player.stream.buffering.listen((v) {
        _events.add(v ? PlayerSignal.buffering : PlayerSignal.playing);
      }),
    );
    _subscriptions.add(
      player.stream.error.listen((_) => _events.add(PlayerSignal.error)),
    );
    _subscriptions.add(
      player.stream.completed.listen((v) {
        if (v) _events.add(PlayerSignal.ended);
      }),
    );
  }
  final Player player = Player(
    configuration: const PlayerConfiguration(logLevel: MPVLogLevel.error),
  );
  late final VideoController video;
  final _events = StreamController<PlayerSignal>.broadcast();
  final _subscriptions = <StreamSubscription<dynamic>>[];
  @override
  Stream<PlayerSignal> get signals => _events.stream;
  @override
  Future<void> open(Uri uri) => player.open(Media(uri.toString()));
  @override
  Future<void> stop() => player.stop();
  @override
  Future<void> volume(double value) => player.setVolume(value);
  @override
  Future<void> dispose() async {
    for (final s in _subscriptions) {
      await s.cancel();
    }
    await player.dispose();
    await _events.close();
  }
}
