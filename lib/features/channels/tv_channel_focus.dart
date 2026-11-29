import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Only mounted rows own focus nodes. A strong outline distinguishes remote
/// focus from the playing-channel tint. Moving focus never activates the row.
class TvChannelFocus extends StatefulWidget {
  const TvChannelFocus({
    super.key,
    required this.id,
    required this.color,
    required this.radius,
    required this.register,
    required this.move,
    required this.leave,
    required this.builder,
  });
  final String id;
  final Color color;
  final double radius;
  final void Function(String, FocusNode, bool) register;
  final void Function(int) move;
  final VoidCallback leave;
  final Widget Function(FocusNode) builder;
  @override
  State<TvChannelFocus> createState() => _TvChannelFocusState();
}

class _TvChannelFocusState extends State<TvChannelFocus> {
  late final _body = FocusNode(debugLabel: 'Channel ${widget.id}');
  bool _focused = false;
  @override
  void initState() {
    super.initState();
    widget.register(widget.id, _body, true);
  }

  @override
  void dispose() {
    widget.register(widget.id, _body, false);
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    skipTraversal: true,
    canRequestFocus: false,
    onFocusChange: (value) {
      if (_focused != value) setState(() => _focused = value);
    },
    onKeyEvent: (_, event) {
      if (event is KeyUpEvent) return KeyEventResult.ignored;
      if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
        widget.move(1);
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
        widget.move(-1);
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.arrowLeft &&
          _body.hasPrimaryFocus) {
        widget.leave();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    child: DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(widget.radius),
        border: Border.all(
          color: _focused ? widget.color : Colors.transparent,
          width: 3,
        ),
      ),
      child: widget.builder(_body),
    ),
  );
}
