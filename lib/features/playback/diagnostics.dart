import 'dart:async';
import 'package:flutter/material.dart';
import 'coordinator.dart';

// mpv can return a codec description. Keep a short token, never URL/path syntax.
String? codecLabel(String? value) {
  if (value == null || !RegExp(r'^[A-Za-z0-9_. ()/-]{1,128}$').hasMatch(value))
    return null;
  return RegExp(
    r'^([A-Za-z0-9_.-]{1,32})(?:$|[ (])',
  ).firstMatch(value)?.group(1);
}

class PlaybackDiagnostics {
  const PlaybackDiagnostics({
    this.width,
    this.height,
    this.fps,
    this.videoBitrate,
    this.audioBitrate,
    this.sampleRate,
    this.audioChannels,
    this.bufferSeconds,
    this.videoCodec,
    this.audioCodec,
    this.hardwareDecoder,
  });
  final int? width, height, sampleRate, audioChannels;
  final double? fps, videoBitrate, audioBitrate, bufferSeconds;
  final String? videoCodec, audioCodec, hardwareDecoder;
  Map<String, String> get fields => {
    'Resolution': width == null || height == null
        ? 'Not reported'
        : '$width × $height',
    'Video codec': videoCodec ?? 'Not reported',
    'Frame rate': fps == null
        ? 'Not reported'
        : '${fps!.toStringAsFixed(2)} fps',
    'Video bitrate': _bitrate(videoBitrate),
    'Audio codec': audioCodec ?? 'Not reported',
    'Audio bitrate': _bitrate(audioBitrate),
    'Audio sample rate': sampleRate == null ? 'Not reported' : '$sampleRate Hz',
    'Audio channels': audioChannels?.toString() ?? 'Not reported',
    'Buffered ahead': bufferSeconds == null
        ? 'Not reported'
        : '${bufferSeconds!.toStringAsFixed(1)} s',
    'Hardware decoder': hardwareDecoder ?? 'Not reported',
  };
  static String _bitrate(double? value) => value == null
      ? 'Not reported'
      : value >= 1000000
      ? '${(value / 1000000).toStringAsFixed(2)} Mbps'
      : '${(value / 1000).toStringAsFixed(0)} kbps';
}

abstract interface class PlayerDiagnosticsPort {
  Future<PlaybackDiagnostics> diagnostics();
}

class PlayerInfoDialog extends StatefulWidget {
  const PlayerInfoDialog({super.key, required this.playback});
  final PlaybackCoordinator playback;
  @override
  State<PlayerInfoDialog> createState() => _PlayerInfoDialogState();
}

class _PlayerInfoDialogState extends State<PlayerInfoDialog> {
  PlaybackDiagnostics _data = const PlaybackDiagnostics();
  Timer? _timer;
  bool _reading = false;
  @override
  void initState() {
    super.initState();
    unawaited(_read());
    _timer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => unawaited(_read()),
    );
  }

  Future<void> _read() async {
    if (_reading) return;
    _reading = true;
    final p = widget.playback;
    final channel = p.channel?.id, session = p.session;
    var data = const PlaybackDiagnostics();
    try {
      final player = p.player;
      if (channel != null && player is PlayerDiagnosticsPort) {
        data = await (player as PlayerDiagnosticsPort).diagnostics().timeout(
          const Duration(seconds: 3),
        );
      }
    } catch (_) {
      /* Unsupported properties remain explicitly unavailable. */
    }
    _reading = false;
    if (!mounted) return;
    setState(
      () => _data = channel == p.channel?.id && session == p.session
          ? data
          : const PlaybackDiagnostics(),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Player info'),
    content: SizedBox(
      width: 430,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.playback.channel?.name ?? 'No channel playing',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            for (final field in _data.fields.entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Expanded(child: Text(field.key)),
                    const SizedBox(width: 12),
                    Flexible(child: Text(field.value)),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            const Text(
              'Live readings update every two seconds. Bitrates are reported estimates or stream metadata, not network throughput. Missing values are not reported by this stream or player.',
              style: TextStyle(fontSize: 12, color: Colors.white60),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
    ],
  );
}
