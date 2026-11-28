import 'dart:async';
import 'package:flutter/material.dart';

/// Resources owned by one application launch, including failed/late launches.
class ApplicationSession {
  ApplicationSession({
    required this.app,
    required this.initialize,
    required Future<void> Function() dispose,
  }) : _dispose = dispose;

  final Widget app;
  final Future<void> Function() initialize;
  final Future<void> Function() _dispose;
  bool _closed = false;

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _dispose();
  }
}

/// Paint before loading services, then mount the video before player commands.
/// media_kit's attached VideoController initializes in a post-frame callback.
class ApplicationStartup extends StatefulWidget {
  const ApplicationStartup({
    super.key,
    required this.create,
    this.timeout = const Duration(seconds: 30),
    this.onFailure,
  });
  final Future<ApplicationSession> Function() create;
  final Duration timeout;
  final void Function()? onFailure;

  @override
  State<ApplicationStartup> createState() => _ApplicationStartupState();
}

class _ApplicationStartupState extends State<ApplicationStartup> {
  ApplicationSession? _session;
  bool _failed = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_launch()));
  }

  Future<void> _close(ApplicationSession session) async {
    try {
      await session.close();
    } catch (_) {
      // Shutdown errors may contain private native URLs. Never display them.
    }
  }

  Future<void> _launch() async {
    if (!mounted) return;
    final generation = ++_generation;
    setState(() => _failed = false);
    var abandoned = false;
    ApplicationSession? session;
    try {
      final pending = widget.create();
      unawaited(
        pending.then<void>((value) {
          if (abandoned || !mounted || generation != _generation) {
            unawaited(_close(value));
          }
        }, onError: (Object _, StackTrace __) {}),
      );
      session = await pending.timeout(widget.timeout);
      if (!mounted || generation != _generation) {
        await _close(session);
        return;
      }
      setState(() => _session = session);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || generation != _generation) return;
      await session.initialize().timeout(widget.timeout);
    } catch (_) {
      abandoned = true;
      if (mounted && generation == _generation) {
        setState(() {
          _session = null;
          _failed = true;
        });
        widget.onFailure?.call();
      }
      if (session != null) unawaited(_close(session));
    }
  }

  @override
  void dispose() {
    _generation++;
    final session = _session;
    if (session != null) unawaited(_close(session));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _session?.app ??
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(),
        home: Scaffold(
          backgroundColor: const Color(0xff0b1018),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!_failed) const CircularProgressIndicator(),
                  const SizedBox(height: 20),
                  Text(
                    _failed
                        ? 'CJN Live could not start.'
                        : 'Starting CJN Live…',
                  ),
                  if (_failed) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'Check available storage and try again. Your saved account has not been cleared.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    FilledButton(
                      autofocus: true,
                      onPressed: () => unawaited(_launch()),
                      child: const Text('Retry'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
}
