import 'package:flutter/material.dart';

/// A remote has no Tab key. Unlike a slider consuming all four arrows, these
/// explicit actions leave directional keys available for focus traversal.
class TvValueStepper extends StatelessWidget {
  const TvValueStepper({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.onChanged,
    this.suffix = '',
  });
  final String label, suffix;
  final double value, min, max, step;
  final ValueChanged<double>? onChanged;
  void _adjust(double delta) {
    final next = (value + delta).clamp(min, max).toDouble();
    if (next != value) onChanged?.call(next);
  }

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: 'Decrease ${label.toLowerCase()}',
        onPressed: onChanged == null ? null : () => _adjust(-step),
        icon: const Icon(Icons.remove),
      ),
      Semantics(
        label: label,
        value: '${value.round()}$suffix',
        child: Text('${value.round()}$suffix'),
      ),
      IconButton(
        tooltip: 'Increase ${label.toLowerCase()}',
        onPressed: onChanged == null ? null : () => _adjust(step),
        icon: const Icon(Icons.add),
      ),
    ],
  );
}
