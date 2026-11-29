import 'package:flutter/material.dart';

// A dedicated controller and fixed row extent keep desktop thumb geometry
// stable as metadata arrives. Never share the route's PrimaryScrollController.
class StableChannelList extends StatefulWidget {
  const StableChannelList({
    super.key,
    required this.count,
    required this.extent,
    required this.itemBuilder,
    this.initialIndex = 0,
    this.onController,
  });
  final ValueChanged<ScrollController>? onController;
  final int initialIndex;
  final int count;
  final double extent;
  final IndexedWidgetBuilder itemBuilder;
  @override
  State<StableChannelList> createState() => _StableChannelListState();
}

class _StableChannelListState extends State<StableChannelList> {
  late final _controller = ScrollController(
    initialScrollOffset: widget.initialIndex * widget.extent,
  );
  @override
  void initState() {
    super.initState();
    widget.onController?.call(_controller);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScrollConfiguration(
    behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
    child: Scrollbar(
      controller: _controller,
      thumbVisibility: true,
      interactive: true,
      child: ListView.builder(
        key: const ValueKey('channel-scroll-list'),
        controller: _controller,
        primary: false,
        padding: const EdgeInsets.fromLTRB(12, 0, 16, 24),
        itemExtent: widget.extent,
        itemCount: widget.count,
        itemBuilder: widget.itemBuilder,
      ),
    ),
  );
}
