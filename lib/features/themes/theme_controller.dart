import 'package:flutter/foundation.dart';
import '../../core/models.dart';
import '../../core/storage.dart';
import 'theme_definition.dart';
import 'theme_presets.dart';

class ThemeController extends ChangeNotifier {
  ThemeController(this.store) {
    _restore();
  }
  final LocalStore store;
  final _custom = <String, ThemeDefinition>{};
  Map<String, ThemeDefinition> get custom => Map.unmodifiable(_custom);
  String _selected = 'mint';
  String get selected => _selected;
  bool busy = false;
  bool _alive = true;
  String? warning;
  ThemeDefinition get active =>
      definition(_selected) ?? defaultTheme.definition;
  ThemeDefinition? definition(String id) =>
      _custom[id] ??
      builtInThemes.where((p) => p.id == id).firstOrNull?.definition;
  void _restore() {
    final raw = store.data['appearance'];
    if (raw == null) return;
    try {
      if (raw is! Map ||
          raw['version'] != 1 ||
          raw['custom'] is! Map ||
          (raw['custom'] as Map).length > 32)
        throw const FormatException();
      for (final entry in (raw['custom'] as Map).entries) {
        try {
          if (entry.key is! String ||
              !RegExp(r'^custom-[0-9]+$').hasMatch(entry.key))
            throw const FormatException();
          _custom[entry.key as String] = ThemeDefinition.fromJson(entry.value);
        } catch (_) {
          warning =
              'A saved custom theme could not be loaded. Built-in themes remain available.';
        }
      }
      if (raw['selected'] is String &&
          definition(raw['selected'] as String) != null) {
        _selected = raw['selected'] as String;
      } else {
        warning = 'The saved theme is unavailable. Midnight Mint is active.';
      }
    } catch (_) {
      warning =
          'Saved appearance settings could not be read. Midnight Mint is active.';
    }
  }

  Future<void> _write(
    Map<String, ThemeDefinition> custom,
    String selected,
  ) async {
    if (busy)
      throw const AppFailure('A theme is being saved. Please try again.');
    busy = true;
    notifyListeners();
    final previous = store.data['appearance'];
    store.data['appearance'] = {
      'version': 1,
      'selected': selected,
      'custom': {for (final e in custom.entries) e.key: e.value.toJson()},
    };
    try {
      await store.save();
      if (!_alive) return;
      _custom
        ..clear()
        ..addAll(custom);
      _selected = selected;
      warning = null;
    } catch (_) {
      if (previous == null) {
        store.data.remove('appearance');
      } else {
        store.data['appearance'] = previous;
      }
      throw const AppFailure(
        'Appearance could not be saved. Check disk space and retry.',
      );
    } finally {
      busy = false;
      if (_alive) notifyListeners();
    }
  }

  Future<void> select(String id) async {
    if (definition(id) == null)
      throw const AppFailure('Choose an available theme.');
    await _write(Map.of(_custom), id);
  }

  Future<String> save(ThemeDefinition definition, {String? id}) async {
    if (id != null && !_custom.containsKey(id))
      throw const AppFailure(
        'Built-in themes cannot be overwritten. Create a copy.',
      );
    if (id == null && _custom.length >= 32)
      throw const AppFailure(
        'You can save up to 32 custom themes. Delete one before adding another.',
      );
    var key = id ?? 'custom-${DateTime.now().microsecondsSinceEpoch}';
    while (id == null && _custom.containsKey(key)) {
      key = 'custom-${int.parse(key.substring(7)) + 1}';
    }
    await _write(Map.of(_custom)..[key] = definition, key);
    return key;
  }

  Future<void> remove(String id) async {
    if (!_custom.containsKey(id))
      throw const AppFailure('Only custom themes can be deleted.');
    await _write(
      Map.of(_custom)..remove(id),
      _selected == id ? 'mint' : _selected,
    );
  }

  @override
  void dispose() {
    _alive = false;
    super.dispose();
  }
}
