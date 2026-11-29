import '../../app/managed_dialog.dart';
import '../../app/tv_value_stepper.dart';
import 'dart:convert';
import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/models.dart';
import 'theme_controller.dart';
import 'theme_definition.dart';
import 'theme_presets.dart';

bool supportsThemeFileExport(TargetPlatform platform) =>
    platform == TargetPlatform.macOS ||
    platform == TargetPlatform.windows ||
    platform == TargetPlatform.linux;
TargetPlatform _themeHost() => Platform.isMacOS
    ? TargetPlatform.macOS
    : Platform.isWindows
    ? TargetPlatform.windows
    : Platform.isAndroid
    ? TargetPlatform.android
    : Platform.isIOS
    ? TargetPlatform.iOS
    : TargetPlatform.linux;

class ThemeSettings extends StatelessWidget {
  const ThemeSettings({
    super.key,
    required this.controller,
    required this.tv,
    this.platform,
  });
  final ThemeController controller;
  final bool tv;
  final TargetPlatform? platform;
  Future<void> _run(
    BuildContext context,
    Future<void> Function() action,
  ) async {
    try {
      if (controller.busy)
        throw const AppFailure('A theme is being saved. Please try again.');
      await action();
    } catch (error) {
      if (context.mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is AppFailure
                  ? error.message
                  : 'The theme file could not be read or saved. Check file access and retry.',
            ),
          ),
        );
    }
  }

  Future<void> _edit(BuildContext context, {String? id}) => showDialog<void>(
    context: context,
    builder: (_) => ThemeEditor(
      controller: controller,
      initial: id == null ? controller.active : controller.definition(id)!,
      id: id,
      tv: tv,
    ),
  );
  Future<void> _import(BuildContext context) => _run(context, () async {
    final file = await openFile(
      acceptedTypeGroups: [
        const XTypeGroup(label: 'CJN theme', extensions: ['json']),
      ],
    );
    if (file == null) return;
    final bytes = <int>[];
    await for (final chunk in file.openRead()) {
      if (bytes.length + chunk.length > 64 * 1024)
        throw const AppFailure('Theme files must be smaller than 64 KiB.');
      bytes.addAll(chunk);
    }
    final definition = ThemeDefinition.decode(utf8.decode(bytes));
    if (context.mounted)
      await showDialog<void>(
        context: context,
        builder: (_) => ThemeEditor(
          controller: controller,
          initial: definition,
          tv: tv,
          imported: true,
        ),
      );
  });
  Future<void> _paste(BuildContext context) async {
    final text = TextEditingController();
    final result = await showManagedDialog<ThemeDefinition>(
      context: context,
      controllers: [text],
      builder: (context) => _PasteTheme(controller: text),
    );
    if (result != null && context.mounted)
      await showDialog<void>(
        context: context,
        builder: (_) => ThemeEditor(
          controller: controller,
          initial: result,
          tv: tv,
          imported: true,
        ),
      );
  }

  Future<void> _export(BuildContext context, ThemeDefinition definition) =>
      _run(context, () async {
        final target = await getSaveLocation(
          suggestedName: 'cjn-theme.json',
          acceptedTypeGroups: [
            const XTypeGroup(label: 'CJN theme', extensions: ['json']),
          ],
        );
        if (target != null)
          await XFile.fromData(
            Uint8List.fromList(utf8.encode(definition.encode())),
            mimeType: 'application/json',
            name: 'cjn-theme.json',
          ).saveTo(target.path);
      });
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Appearance',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        const Text(
          'Choose a look, or make it your own. Theme changes keep your live channel playing.',
        ),
        const SizedBox(height: 12),
        if (controller.warning != null)
          Text(
            controller.warning!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        for (final preset in builtInThemes)
          _tile(
            context,
            preset.id,
            preset.definition,
            preset.description,
            custom: false,
          ),
        for (final entry in controller.custom.entries)
          _tile(context, entry.key, entry.value, 'Custom theme', custom: true),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: () => _run(context, () => _edit(context)),
              icon: const Icon(Icons.palette_outlined),
              label: const Text('Create theme'),
            ),
            OutlinedButton(
              onPressed: () => _import(context),
              child: const Text('Import theme file'),
            ),
            TextButton(
              onPressed: () => _run(context, () => _paste(context)),
              child: const Text('Paste theme'),
            ),
          ],
        ),
      ],
    ),
  );
  Widget _tile(
    BuildContext context,
    String id,
    ThemeDefinition definition,
    String description, {
    required bool custom,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Material(
      color: themeTokens(context).row,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(themeTokens(context).cornerRadius),
        side: BorderSide(
          color: controller.selected == id
              ? themeTokens(context).accent
              : Colors.transparent,
        ),
      ),
      child: ListTile(
        key: ValueKey('theme-$id'),
        selected: controller.selected == id,
        // Guard repeat actions without disabling the focused row during disk I/O.
        enabled: true,
        onTap: () => _run(context, () => controller.select(id)),
        leading: ThemeSwatch(definition: definition),
        title: Text(
          definition.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          description,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (controller.selected == id)
              Icon(
                Icons.check_circle,
                color: themeTokens(context).accent,
                semanticLabel: 'Selected theme',
              ),
            PopupMenuButton<String>(
              tooltip: '${definition.name} theme options',
              enabled: true,
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'edit',
                  child: Text(custom ? 'Edit theme' : 'Customize a copy'),
                ),
                if (custom)
                  const PopupMenuItem(
                    value: 'duplicate',
                    child: Text('Duplicate theme'),
                  ),
                if (supportsThemeFileExport(platform ?? _themeHost()))
                  const PopupMenuItem(
                    value: 'export',
                    child: Text('Export theme file'),
                  ),
                const PopupMenuItem(
                  value: 'copy',
                  child: Text('Copy theme JSON'),
                ),
                if (custom)
                  const PopupMenuItem(
                    value: 'delete',
                    child: Text('Delete theme'),
                  ),
              ],
              onSelected: (action) async {
                if (controller.busy) {
                  await _run(context, () async {});
                  return;
                }
                if (action == 'edit') {
                  if (custom) {
                    await _edit(context, id: id);
                  } else if (context.mounted) {
                    await showDialog<void>(
                      context: context,
                      builder: (_) => ThemeEditor(
                        controller: controller,
                        initial: definition,
                        tv: tv,
                      ),
                    );
                  }
                } else if (action == 'duplicate') {
                  if (context.mounted)
                    await showDialog<void>(
                      context: context,
                      builder: (_) => ThemeEditor(
                        controller: controller,
                        initial: definition,
                        tv: tv,
                      ),
                    );
                } else if (action == 'export') {
                  await _export(context, definition);
                } else if (action == 'copy') {
                  if (context.mounted)
                    await _run(context, () async {
                      await Clipboard.setData(
                        ClipboardData(text: definition.encode()),
                      );
                      if (context.mounted)
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Theme copied.')),
                        );
                    });
                } else if (action == 'delete' && context.mounted) {
                  final remove = await showDialog<bool>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: Text('Delete ${definition.name}?'),
                      content: const Text(
                        'If this theme is active, Midnight Mint will be restored.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('Delete theme'),
                        ),
                      ],
                    ),
                  );
                  if (remove == true && context.mounted)
                    await _run(context, () => controller.remove(id));
                }
              },
            ),
          ],
        ),
      ),
    ),
  );
}

class ThemeSwatch extends StatelessWidget {
  const ThemeSwatch({super.key, required this.definition});
  final ThemeDefinition definition;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: 42,
      height: 42,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: definition.tokens.background,
        border: Border.all(color: definition.tokens.outline),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        children: [
          Expanded(child: Container(color: definition.tokens.panel)),
          const SizedBox(height: 3),
          Expanded(
            child: Row(
              children: [
                Expanded(child: Container(color: definition.tokens.accent)),
                const SizedBox(width: 3),
                Expanded(child: Container(color: definition.tokens.text)),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class ThemeEditor extends StatefulWidget {
  const ThemeEditor({
    super.key,
    required this.controller,
    required this.initial,
    required this.tv,
    this.id,
    this.imported = false,
  });
  final ThemeController controller;
  final ThemeDefinition initial;
  final bool tv, imported;
  final String? id;
  @override
  State<ThemeEditor> createState() => _ThemeEditorState();
}

class _ThemeEditorState extends State<ThemeEditor> {
  late final _name = TextEditingController(
    text: widget.id != null || widget.imported
        ? widget.initial.name
        : '${widget.initial.name} copy',
  );
  late final _colors = Map<ThemeRole, Color>.of(widget.initial.tokens.colors);
  late Brightness _brightness = widget.initial.brightness;
  late double _radius = widget.initial.tokens.cornerRadius;
  late ThemeDefinition _preview = widget.initial;
  ThemeDefinition? _valid;
  String? _error;
  bool _saving = false;
  @override
  void initState() {
    super.initState();
    _validate();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _validate() {
    try {
      _valid = ThemeDefinition.create(
        name: _name.text,
        brightness: _brightness,
        colors: _colors,
        cornerRadius: _radius,
      );
      _preview = _valid!;
      _error = null;
    } on AppFailure catch (error) {
      _valid = null;
      _error = error.message;
    }
  }

  Future<void> _save() async {
    if (_valid == null || _saving) return;
    setState(() => _saving = true);
    try {
      await widget.controller.save(_valid!, id: widget.id);
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted)
        setState(() {
          _saving = false;
          _error = error is AppFailure
              ? error.message
              : 'The theme could not be saved. Please retry.';
        });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.id == null ? 'Create custom theme' : 'Edit custom theme',
    ),
    content: SizedBox(
      width: 550,
      height: 520,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              maxLength: 48,
              enabled: !_saving,
              onChanged: (_) => setState(_validate),
              decoration: const InputDecoration(labelText: 'Theme name'),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<Brightness>(
              initialValue: _brightness,
              decoration: const InputDecoration(labelText: 'Appearance'),
              items: const [
                DropdownMenuItem(value: Brightness.dark, child: Text('Dark')),
                DropdownMenuItem(value: Brightness.light, child: Text('Light')),
              ],
              onChanged: _saving
                  ? null
                  : (value) => setState(() {
                      _brightness = value!;
                      _validate();
                    }),
            ),
            const SizedBox(height: 12),
            Text(
              _valid == null ? 'Preview · last valid combination' : 'Preview',
            ),
            const SizedBox(height: 8),
            Theme(
              data: _preview.material(tv: widget.tv),
              child: Builder(
                builder: (context) => Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: themeTokens(context).background,
                    border: Border.all(color: themeTokens(context).outline),
                    borderRadius: BorderRadius.circular(
                      _preview.tokens.cornerRadius,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _preview.name,
                        style: TextStyle(
                          color: themeTokens(context).text,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Material(
                        color: themeTokens(context).row,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            _preview.tokens.cornerRadius,
                          ),
                          side: BorderSide(
                            color: themeTokens(context).accent,
                            width: 2,
                          ),
                        ),
                        child: ListTile(
                          leading: Icon(
                            Icons.live_tv,
                            color: themeTokens(context).accent,
                          ),
                          title: const Text('Live television'),
                          subtitle: const Text('Channel and guide preview'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            for (final role in ThemeRole.values)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(role.label),
                subtitle: Text(themeHex(_colors[role]!)),
                leading: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: _colors[role],
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outline,
                    ),
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                trailing: const Icon(Icons.edit_outlined),
                enabled: !_saving,
                onTap: () async {
                  final color = await showDialog<Color>(
                    context: context,
                    builder: (_) =>
                        _ColorPicker(role: role, color: _colors[role]!),
                  );
                  if (color != null && mounted)
                    setState(() {
                      _colors[role] = color;
                      _validate();
                    });
                },
              ),
            Text('Corner roundness · ${_radius.round()}'),
            if (widget.tv)
              TvValueStepper(
                label: 'Corner roundness',
                value: _radius,
                min: 0,
                max: 24,
                step: 1,
                onChanged: _saving
                    ? null
                    : (value) => setState(() {
                        _radius = value;
                        _validate();
                      }),
              )
            else
              Slider(
                semanticFormatterCallback: (value) =>
                    'Corner roundness ${value.round()}',
                value: _radius,
                min: 0,
                max: 24,
                divisions: 24,
                onChanged: _saving
                    ? null
                    : (value) => setState(() {
                        _radius = value;
                        _validate();
                      }),
              ),
            const Text(
              'Text, accents and notices require 4.5:1 contrast on every surface. Borders require 3:1.',
            ),
          ],
        ),
      ),
    ),
    actions: [
      if (_error != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _valid == null || _saving ? null : _save,
        child: Text(_saving ? 'Saving…' : 'Save and use'),
      ),
    ],
  );
}

class _ColorPicker extends StatefulWidget {
  const _ColorPicker({required this.role, required this.color});
  final ThemeRole role;
  final Color color;
  @override
  State<_ColorPicker> createState() => _ColorPickerState();
}

class _ColorPickerState extends State<_ColorPicker> {
  late final _hex = TextEditingController(text: themeHex(widget.color));
  String? _error;
  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final choices = <String, Color>{};
    for (final preset in builtInThemes) {
      final color = preset.definition.tokens[widget.role];
      choices['${preset.definition.name} ${themeHex(color)}'] = color;
    }
    for (final e in <String, String>{
      'White': '#FFFFFF',
      'Black': '#000000',
      'Silver': '#C8CDD4',
      'Navy': '#101C30',
      'Pink': '#FFC0DA',
      'Gold': '#FFDD88',
      'Turquoise': '#90EFDC',
      'Violet': '#D8BFFF',
    }.entries) {
      choices[e.key] = parseThemeColor(e.value);
    }
    return AlertDialog(
      title: Text(widget.role.label),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final entry in choices.entries)
                    Tooltip(
                      message: entry.key,
                      child: Semantics(
                        label: entry.key,
                        child: SizedBox(
                          width: 52,
                          height: 52,
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              backgroundColor: entry.value,
                              foregroundColor: readableOn(entry.value),
                              padding: EdgeInsets.zero,
                              side: BorderSide(
                                color: Theme.of(context).colorScheme.outline,
                              ),
                            ),
                            onPressed: () =>
                                Navigator.pop(context, entry.value),
                            child: Icon(
                              entry.value == widget.color
                                  ? Icons.check
                                  : Icons.circle,
                              size: 16,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _hex,
                maxLength: 7,
                decoration: InputDecoration(
                  labelText: 'Custom color (#RRGGBB)',
                  errorText: _error,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            try {
              Navigator.pop(context, parseThemeColor(_hex.text.trim()));
            } on AppFailure catch (e) {
              setState(() => _error = e.message);
            }
          },
          child: const Text('Use color'),
        ),
      ],
    );
  }
}

class _PasteTheme extends StatefulWidget {
  const _PasteTheme({required this.controller});
  final TextEditingController controller;
  @override
  State<_PasteTheme> createState() => _PasteThemeState();
}

class _PasteThemeState extends State<_PasteTheme> {
  String? _error;
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Paste theme'),
    content: SizedBox(
      width: 500,
      child: TextField(
        controller: widget.controller,
        maxLines: 10,
        maxLength: 65536,
        decoration: InputDecoration(
          labelText: 'CJN theme JSON',
          errorText: _error,
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          try {
            Navigator.pop(
              context,
              ThemeDefinition.decode(widget.controller.text),
            );
          } on AppFailure catch (e) {
            setState(() => _error = e.message);
          }
        },
        child: const Text('Preview theme'),
      ),
    ],
  );
}
