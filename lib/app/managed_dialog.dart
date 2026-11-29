import 'package:flutter/material.dart';

/// A popped route can keep painting during its reverse transition. Controllers
/// belong to its widget lifetime, not the earlier-completing Navigator future.
Future<T?> showManagedDialog<T>({
  required BuildContext context,
  required List<TextEditingController> controllers,
  required WidgetBuilder builder,
}) => showDialog<T>(
  context: context,
  builder: (context) =>
      _DialogControllers(controllers: controllers, builder: builder),
);

class _DialogControllers extends StatefulWidget {
  const _DialogControllers({required this.controllers, required this.builder});
  final List<TextEditingController> controllers;
  final WidgetBuilder builder;
  @override
  State<_DialogControllers> createState() => _DialogControllersState();
}

class _DialogControllersState extends State<_DialogControllers> {
  @override
  void dispose() {
    for (final controller in widget.controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
