import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Presentation-only activity tracking. The permanent video child is never
/// removed, and revealing/hiding chrome has no access to playback commands.
class PlayerChrome extends StatefulWidget {
  const PlayerChrome({
    super.key,
    required this.child,
    required this.header,
    required this.controls,
    required this.fullScreen,
    required this.tv,
    required this.enabled,
  });
  final Widget child, header;
  final Widget Function(VoidCallback hide, FocusNode firstControl) controls;
  final bool fullScreen, tv, enabled;
  @override
  State<PlayerChrome> createState() => _PlayerChromeState();
}

class _PlayerChromeState extends State<PlayerChrome> {
  final _surface = FocusNode(debugLabel: 'Player surface');
  final _firstControl = FocusNode(debugLabel: 'Player first control');
  final _pressed = <int>{};
  Timer? _idle;
  late bool _visible = widget.tv;
  bool _hover = false, _keyboard = false, _touch = false;
  bool _ignoreFocusReveal = false;
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_hardwareActivity);
    if (widget.fullScreen) {
      _visible = true;
      _arm();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _visible && widget.enabled) _firstControl.requestFocus();
      });
    }
  }

  @override
  void didUpdateWidget(PlayerChrome old) {
    super.didUpdateWidget(old);
    if (old.fullScreen != widget.fullScreen || old.enabled != widget.enabled) {
      _idle?.cancel();
      _visible =
          widget.enabled &&
          (widget.fullScreen || widget.tv || _hover || _keyboard);
      _arm();
      if (widget.enabled && widget.fullScreen && !_surface.hasFocus) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && widget.fullScreen && widget.enabled)
            _firstControl.requestFocus();
        });
      }
    }
  }

  void _arm() {
    _idle?.cancel();
    if (!widget.enabled ||
        !_visible ||
        _pressed.isNotEmpty ||
        !(widget.fullScreen || _touch))
      return;
    _idle = Timer(const Duration(seconds: 3), _hide);
  }

  void _show({bool focusControls = false}) {
    if (!widget.enabled) return;
    _ignoreFocusReveal = false;
    if (!_visible) setState(() => _visible = true);
    _arm();
    if (focusControls) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _visible && widget.enabled) _firstControl.requestFocus();
      });
    }
  }

  void _hide() {
    _idle?.cancel();
    if (!_visible || _pressed.isNotEmpty) return;
    // Move focus only when it belongs to the controls being removed. Search,
    // navigation and modal focus elsewhere in the app must never be stolen.
    final returnFocus = _surface.hasFocus && !_surface.hasPrimaryFocus;
    _ignoreFocusReveal = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scheduleMicrotask(() {
        if (mounted) _ignoreFocusReveal = false;
      });
    });
    setState(() => _visible = false);
    if (returnFocus) _surface.requestFocus();
  }

  // Descendant buttons/sliders can consume a key before Focus.onKeyEvent
  // bubbles to us. Observe activity without consuming or changing the action.
  bool _hardwareActivity(KeyEvent event) {
    if (widget.enabled &&
        _surface.hasFocus &&
        event is! KeyUpEvent &&
        event.logicalKey != LogicalKeyboardKey.escape &&
        event.logicalKey != LogicalKeyboardKey.goBack) {
      _keyboard = true;
      _touch = false;
      if (_visible) _arm();
    }
    return false;
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (!widget.enabled ||
        event is KeyUpEvent ||
        event.logicalKey == LogicalKeyboardKey.escape ||
        event.logicalKey == LogicalKeyboardKey.goBack)
      return KeyEventResult.ignored;
    final hidden = !_visible;
    final enterControls = hidden || _surface.hasPrimaryFocus;
    _keyboard = true;
    _touch = false;
    _show(focusControls: enterControls);
    return enterControls ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _idle?.cancel();
    HardwareKeyboard.instance.removeHandler(_hardwareActivity);
    _surface.dispose();
    _firstControl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    key: const ValueKey('player-interaction'),
    autofocus: false,
    canRequestFocus: widget.enabled,
    skipTraversal: !widget.enabled || _visible,
    descendantsAreFocusable: widget.enabled,
    focusNode: _surface,
    onKeyEvent: _key,
    onFocusChange: (focused) {
      if (focused && !_visible && !_ignoreFocusReveal)
        _show(focusControls: true);
      if (!focused && !widget.tv && !widget.fullScreen && !_hover) _hide();
    },
    child: Semantics(
      label: widget.enabled && !_visible ? 'Show player controls' : null,
      button: widget.enabled && !_visible,
      onTap: widget.enabled && !_visible
          ? () {
              _keyboard = true;
              _show(focusControls: true);
            }
          : null,
      child: MouseRegion(
        onEnter: (_) {
          _hover = true;
          _keyboard = false;
          _touch = false;
          _show();
        },
        onHover: (_) {
          _hover = true;
          _keyboard = false;
          _touch = false;
          _show();
        },
        onExit: (_) {
          _hover = false;
          if (widget.fullScreen) {
            _arm();
          } else if (!widget.tv && !_keyboard) {
            _hide();
          }
        },
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (event) {
            _pressed.add(event.pointer);
            _touch = event.kind != PointerDeviceKind.mouse;
            if (!_visible) _surface.requestFocus();
            _show();
          },
          onPointerMove: (_) => _show(),
          onPointerUp: (event) {
            _pressed.remove(event.pointer);
            if (!widget.tv &&
                !widget.fullScreen &&
                !_hover &&
                !_keyboard &&
                !_touch) {
              _hide();
            } else {
              _arm();
            }
          },
          onPointerCancel: (event) {
            _pressed.remove(event.pointer);
            _arm();
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              widget.child,
              if (widget.enabled && _visible) ...[
                Positioned(
                  left: 10,
                  right: 10,
                  top: 8,
                  child: IgnorePointer(
                    child: KeyedSubtree(
                      key: const ValueKey('player-channel-label'),
                      child: widget.header,
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 8,
                  child: KeyedSubtree(
                    key: const ValueKey('player-controls'),
                    child: widget.controls(_hide, _firstControl),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}
