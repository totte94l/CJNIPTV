import 'dart:async';
import 'dart:collection';
import 'package:flutter/foundation.dart';
import '../../core/models.dart';

enum PlaybackPhase {
  idle,
  connecting,
  playing,
  buffering,
  recovering,
  stopped,
  failed,
}

enum PlayerSignal { playing, buffering, error, ended }

enum Presentation { full, overlay, split, mini }

abstract interface class PlayerPort {
  Stream<PlayerSignal> get signals;
  Future<void> open(Uri uri);
  Future<void> stop();
  Future<void> volume(double value);
  Future<void> dispose();
}

class PlaybackCoordinator extends ChangeNotifier {
  PlaybackCoordinator(this.player) {
    _subscription = player.signals.listen(_signal);
  }
  final PlayerPort player;
  late final StreamSubscription<PlayerSignal> _subscription;
  PlaybackPhase phase = PlaybackPhase.idle;
  Presentation presentation = Presentation.split;
  Channel? channel;
  String? error;
  double volume = 80;
  bool muted = false;
  int session = 0, _generation = 0, _retries = 0;
  int _activeGeneration = -1;
  bool _disposed = false;
  final _commands =
      Queue<({Future<void> Function() action, Completer<void> done})>();
  bool _draining = false;
  Timer? _recovery;
  Future<Uri> Function(Channel)? _resolver;
  void present(Presentation value) {
    presentation = value;
    notifyListeners();
  }

  Future<void> tune(
    Channel target,
    Future<Uri> Function(Channel) resolve,
  ) async {
    final generation = ++_generation;
    _recovery?.cancel();
    _retries = 0;
    channel = target;
    _resolver = resolve;
    error = null;
    phase = PlaybackPhase.connecting;
    notifyListeners();
    try {
      final uri = await resolve(target);
      if (_disposed || generation != _generation) return;
      // Serializes native commands. An old open may finish, but cannot execute
      // after the newest open or resurrect after Stop/account removal.
      await _enqueue(() async {
        if (_disposed || generation != _generation) return;
        _activeGeneration = generation;
        session++;
        await player.open(uri);
      });
    } catch (error) {
      if (!_disposed && generation == _generation)
        _fail(
          error is AppFailure
              ? error.message
              : 'Unable to play this channel. Check your connection or try again.',
        );
    }
  }

  Future<void> _enqueue(Future<void> Function() action) {
    final done = Completer<void>();
    _commands.add((action: action, done: done));
    if (!_draining) {
      _draining = true;
      unawaited(_drain());
    }
    return done.future;
  }

  Future<void> _drain() async {
    while (_commands.isNotEmpty) {
      final command = _commands.removeFirst();
      try {
        await command.action();
        command.done.complete();
      } catch (error, stack) {
        command.done.completeError(error, stack);
      }
    }
    _draining = false;
  }

  void _signal(PlayerSignal signal) {
    if (_disposed ||
        _activeGeneration != _generation ||
        channel == null ||
        phase == PlaybackPhase.stopped)
      return;
    switch (signal) {
      case PlayerSignal.playing:
        phase = PlaybackPhase.playing;
        error = null;
      case PlayerSignal.buffering:
        phase = PlaybackPhase.buffering;
      case PlayerSignal.error:
      case PlayerSignal.ended:
        if (_recovery?.isActive ?? false) return;
        if (_retries >= 2) {
          _fail(
            'The stream was interrupted. Retry when your connection is ready.',
          );
          return;
        }
        phase = PlaybackPhase.recovering;
        final generation = _generation;
        _recovery = Timer(Duration(seconds: 1 << _retries++), () async {
          if (_disposed || generation != _generation || channel == null) return;
          try {
            final uri = await _resolver!(channel!);
            if (_disposed || generation != _generation) return;
            await _enqueue(() async {
              if (!_disposed && generation == _generation)
                await player.open(uri);
            });
          } catch (_) {
            if (!_disposed && generation == _generation)
              _signal(PlayerSignal.error);
          }
        });
    }
    notifyListeners();
  }

  void _fail(String message) {
    phase = PlaybackPhase.failed;
    error = message;
    notifyListeners();
  }

  Future<void> retry() async {
    if (channel != null && _resolver != null) await tune(channel!, _resolver!);
  }

  Future<void> setVolume(double value) async {
    if (_disposed) return;
    volume = value.clamp(0, 100).toDouble();
    await player.volume(muted ? 0 : volume);
    if (!_disposed) notifyListeners();
  }

  Future<void> toggleMute() async {
    if (_disposed) return;
    muted = !muted;
    await player.volume(muted ? 0 : volume);
    if (!_disposed) notifyListeners();
  }

  Future<void> stop() async {
    ++_generation;
    _recovery?.cancel();
    channel = null;
    _resolver = null;
    phase = PlaybackPhase.stopped;
    error = null;
    notifyListeners();
    await _enqueue(player.stop);
  }

  Future<void> shutdown() async {
    _disposed = true;
    ++_generation;
    _recovery?.cancel();
    await _subscription.cancel();
    await _enqueue(player.dispose);
    super.dispose();
  }
}
