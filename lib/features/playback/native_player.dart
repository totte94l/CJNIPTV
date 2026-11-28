import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '../../platform/video_capabilities.dart';
import 'coordinator.dart';

class NativePlayer implements PlayerPort {
  NativePlayer._({required bool hardwareVideo}) {
    video = VideoController(
      player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: hardwareVideo,
      ),
    );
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
  static Future<NativePlayer> create() async => NativePlayer._(
    // Integration-test bindings can override defaultTargetPlatform for widgets.
    // Native capabilities must always follow the actual host.
    hardwareVideo: await hardwareVideoAvailable(
      Platform.isMacOS ? TargetPlatform.macOS : TargetPlatform.android,
    ),
  );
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
