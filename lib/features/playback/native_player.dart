import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:media_kit_video/media_kit_video.dart';
import '../../platform/video_capabilities.dart';
import 'coordinator.dart';
import 'diagnostics.dart';

class NativePlayer implements PlayerPort, PlayerDiagnosticsPort {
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
  Future<PlaybackDiagnostics> diagnostics() async {
    // Only these metadata properties are read. Never expose path, playlist,
    // network headers, backend logs, or a stream URL in the info panel.
    final native = player.platform;
    Future<String?> property(String name) async {
      if (native is! mk.NativePlayer) return null;
      try {
        return await native
            .getProperty(name)
            .timeout(const Duration(milliseconds: 750));
      } catch (_) {
        return null;
      }
    }

    final values = await Future.wait([
      property('video-codec'),
      property('audio-codec'),
      property('estimated-vf-fps'),
      property('video-bitrate'),
      property('audio-bitrate'),
      property('demuxer-cache-duration'),
      property('hwdec-current'),
    ]);
    double? number(String? value) {
      final n = double.tryParse(value ?? '');
      return n != null && n.isFinite && n > 0 ? n : null;
    }

    String? label(String? value) =>
        value != null && RegExp(r'^[A-Za-z0-9_. -]{1,64}$').hasMatch(value)
        ? value
        : null;
    final state = player.state;
    return PlaybackDiagnostics(
      width: state.videoParams.w ?? state.width,
      height: state.videoParams.h ?? state.height,
      sampleRate: state.audioParams.sampleRate,
      audioChannels: state.audioParams.channelCount,
      fps: number(values[2]),
      videoBitrate: number(values[3]),
      audioBitrate: number(values[4]) ?? state.audioBitrate,
      bufferSeconds: number(values[5]),
      videoCodec: label(values[0]),
      audioCodec: label(values[1]),
      hardwareDecoder: label(values[6]),
    );
  }

  @override
  Future<void> dispose() async {
    for (final s in _subscriptions) {
      await s.cancel();
    }
    await player.dispose();
    await _events.close();
  }
}
