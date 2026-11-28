import 'dart:convert';
import 'package:flutter/material.dart';
import '../../core/models.dart';

enum ThemeRole {
  background,
  surface,
  panel,
  row,
  accent,
  text,
  muted,
  outline,
  warning,
}

extension ThemeRoleLabel on ThemeRole {
  String get label => switch (this) {
    ThemeRole.background => 'Background',
    ThemeRole.surface => 'Dialogs and surfaces',
    ThemeRole.panel => 'Browsing panel',
    ThemeRole.row => 'Channel rows and cards',
    ThemeRole.accent => 'Accent and focus',
    ThemeRole.text => 'Primary text',
    ThemeRole.muted => 'Secondary text',
    ThemeRole.outline => 'Borders and scrollbar',
    ThemeRole.warning => 'Notices and errors',
  };
}

Color parseThemeColor(String value) {
  if (!RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(value)) {
    throw const AppFailure('Use an opaque color in #RRGGBB format.');
  }
  return Color(0xff000000 | int.parse(value.substring(1), radix: 16));
}

String themeHex(Color color) =>
    '#${(color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0').toUpperCase()}';
double contrastRatio(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return ((x > y ? x : y) + .05) / ((x < y ? x : y) + .05);
}

Color readableOn(Color color) =>
    contrastRatio(color, Colors.white) > contrastRatio(color, Colors.black)
    ? Colors.white
    : Colors.black;

/// Portable, data-only themes. No fonts, executable code, images or network URLs.
class ThemeDefinition {
  ThemeDefinition._(this.name, this.brightness, this.tokens);
  factory ThemeDefinition.create({
    required String name,
    required Brightness brightness,
    required Map<ThemeRole, Color> colors,
    double cornerRadius = 12,
  }) {
    if (name.trim().isEmpty || name.trim().length > 48) {
      throw const AppFailure('Use a theme name between 1 and 48 characters.');
    }
    if (colors.length != ThemeRole.values.length ||
        !ThemeRole.values.every(colors.containsKey) ||
        colors.values.any((c) => (c.toARGB32() >> 24) != 255)) {
      throw const AppFailure('Every theme color must be present and opaque.');
    }
    if (!cornerRadius.isFinite || cornerRadius < 0 || cornerRadius > 24) {
      throw const AppFailure('Corner radius must be between 0 and 24.');
    }
    for (final base in [
      ThemeRole.background,
      ThemeRole.surface,
      ThemeRole.panel,
      ThemeRole.row,
    ]) {
      for (final foreground in [
        ThemeRole.text,
        ThemeRole.muted,
        ThemeRole.accent,
        ThemeRole.warning,
      ]) {
        if (contrastRatio(colors[base]!, colors[foreground]!) < 4.5) {
          throw AppFailure(
            '${foreground.label} needs at least 4.5:1 contrast against ${base.label.toLowerCase()}. Choose a ${brightness == Brightness.dark ? 'lighter foreground or darker surface' : 'darker foreground or lighter surface'}.',
          );
        }
      }
      final focused = Color.alphaBlend(
        colors[ThemeRole.accent]!.withValues(alpha: .22),
        colors[base]!,
      );
      for (final foreground in [
        ThemeRole.text,
        ThemeRole.muted,
        ThemeRole.accent,
        ThemeRole.warning,
      ]) {
        if (contrastRatio(focused, colors[foreground]!) < 4.5) {
          throw AppFailure(
            '${foreground.label} needs at least 4.5:1 contrast against focused ${base.label.toLowerCase()}.',
          );
        }
      }
      if (contrastRatio(colors[base]!, colors[ThemeRole.outline]!) < 3) {
        throw AppFailure(
          'Borders need at least 3:1 contrast against ${base.label.toLowerCase()}.',
        );
      }
    }
    return ThemeDefinition._(
      name.trim(),
      brightness,
      ThemeTokens(colors: colors, cornerRadius: cornerRadius),
    );
  }
  final String name;
  final Brightness brightness;
  final ThemeTokens tokens;
  Map<String, dynamic> toJson() => {
    'format': 'cjn-theme',
    'version': 1,
    'name': name,
    'brightness': brightness.name,
    'cornerRadius': tokens.cornerRadius,
    'colors': {
      for (final role in ThemeRole.values) role.name: themeHex(tokens[role]),
    },
  };
  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());
  factory ThemeDefinition.decode(String text) {
    if (text.length > 64 * 1024 || utf8.encode(text).length > 64 * 1024)
      throw const AppFailure('Theme files must be smaller than 64 KiB.');
    try {
      return ThemeDefinition.fromJson(jsonDecode(text));
    } on AppFailure {
      rethrow;
    } catch (_) {
      throw const AppFailure('This is not a valid CJN theme file.');
    }
  }
  factory ThemeDefinition.fromJson(Object? value) {
    if (value is! Map ||
        value['format'] != 'cjn-theme' ||
        (value['version'] is! int || value['version'] != 1) ||
        value.keys.any(
          (k) => ![
            'format',
            'version',
            'name',
            'brightness',
            'cornerRadius',
            'colors',
          ].contains(k),
        ) ||
        value['name'] is! String ||
        !['dark', 'light'].contains(value['brightness']) ||
        value['cornerRadius'] is! num ||
        value['colors'] is! Map) {
      throw const AppFailure(
        'Use CJN theme format version 1 with all required fields.',
      );
    }
    final colors = value['colors'] as Map;
    if (colors.length != ThemeRole.values.length ||
        colors.values.any((v) => v is! String)) {
      throw const AppFailure('The theme must define every supported color.');
    }
    final parsed = <ThemeRole, Color>{};
    for (final role in ThemeRole.values) {
      final v = colors[role.name];
      if (v is! String)
        throw const AppFailure('The theme has a missing or unknown color.');
      parsed[role] = parseThemeColor(v);
    }
    return ThemeDefinition.create(
      name: value['name'] as String,
      brightness: value['brightness'] == 'dark'
          ? Brightness.dark
          : Brightness.light,
      colors: parsed,
      cornerRadius: (value['cornerRadius'] as num).toDouble(),
    );
  }

  ThemeData material({bool tv = false}) {
    final t = tokens;
    final scheme =
        ColorScheme.fromSeed(
          seedColor: t.accent,
          brightness: brightness,
        ).copyWith(
          primary: t.accent,
          onPrimary: readableOn(t.accent),
          primaryContainer: t.row,
          onPrimaryContainer: t.text,
          secondary: t.accent,
          onSecondary: readableOn(t.accent),
          secondaryContainer: t.row,
          onSecondaryContainer: t.text,
          surface: t.surface,
          onSurface: t.text,
          onSurfaceVariant: t.muted,
          surfaceContainer: t.row,
          surfaceContainerLow: t.panel,
          surfaceContainerHigh: t.row,
          surfaceContainerHighest: t.panel,
          outline: t.outline,
          outlineVariant: t.outline,
          error: t.warning,
          onError: readableOn(t.warning),
          errorContainer: t.row,
          onErrorContainer: t.warning,
          surfaceTint: Colors.transparent,
        );
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
    );
    final text =
        (tv
                ? base.textTheme.copyWith(
                    bodyMedium: const TextStyle(fontSize: 18),
                    bodySmall: const TextStyle(fontSize: 16),
                    titleMedium: const TextStyle(fontSize: 22),
                    labelLarge: const TextStyle(fontSize: 18),
                  )
                : base.textTheme)
            .apply(bodyColor: t.text, displayColor: t.text);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(t.cornerRadius),
    );
    final focusBorder = WidgetStateProperty.resolveWith<BorderSide?>(
      (states) => states.contains(WidgetState.focused)
          ? BorderSide(color: t.accent, width: 2)
          : const BorderSide(color: Colors.transparent, width: 2),
    );
    final focusOverlay = WidgetStateProperty.resolveWith<Color?>(
      (states) =>
          states.contains(WidgetState.focused) ||
              states.contains(WidgetState.pressed)
          ? t.accent.withValues(alpha: .08)
          : states.contains(WidgetState.hovered)
          ? t.accent.withValues(alpha: .04)
          : Colors.transparent,
    );
    return base.copyWith(
      extensions: [t],
      textTheme: text,
      scaffoldBackgroundColor: t.background,
      canvasColor: t.background,
      focusColor: t.accent.withValues(alpha: .12),
      hoverColor: t.accent.withValues(alpha: .06),
      iconTheme: IconThemeData(color: t.text),
      disabledColor: t.muted.withValues(alpha: .55),
      dividerColor: t.outline,
      cardTheme: CardThemeData(elevation: 0, color: t.row, shape: shape),
      dialogTheme: DialogThemeData(backgroundColor: t.surface, shape: shape),
      listTileTheme: ListTileThemeData(
        textColor: t.text,
        iconColor: t.muted,
        selectedColor: t.accent,
        shape: shape,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(side: focusBorder, overlayColor: focusOverlay),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          side: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.focused)
                ? BorderSide(color: readableOn(t.accent), width: 2)
                : const BorderSide(color: Colors.transparent, width: 2),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(side: focusBorder, overlayColor: focusOverlay),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStatePropertyAll(shape),
          overlayColor: focusOverlay,
          side: WidgetStateProperty.resolveWith(
            (states) => BorderSide(
              color: states.contains(WidgetState.focused)
                  ? t.accent
                  : t.outline,
              width: states.contains(WidgetState.focused) ? 2 : 1,
            ),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(t.cornerRadius),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(t.cornerRadius),
          borderSide: BorderSide(color: t.outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(t.cornerRadius),
          borderSide: BorderSide(color: t.accent, width: 2),
        ),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStatePropertyAll(t.outline),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: t.row,
        contentTextStyle: TextStyle(color: t.text),
      ),
    );
  }
}

/// Semantic tokens consumed by custom widgets as well as Material components.
class ThemeTokens extends ThemeExtension<ThemeTokens> {
  ThemeTokens({required Map<ThemeRole, Color> colors, this.cornerRadius = 12})
    : colors = Map.unmodifiable(colors);
  final Map<ThemeRole, Color> colors;
  final double cornerRadius;
  Color operator [](ThemeRole role) => colors[role]!;
  Color get background => this[ThemeRole.background];
  Color get surface => this[ThemeRole.surface];
  Color get panel => this[ThemeRole.panel];
  Color get row => this[ThemeRole.row];
  Color get accent => this[ThemeRole.accent];
  Color get text => this[ThemeRole.text];
  Color get muted => this[ThemeRole.muted];
  Color get outline => this[ThemeRole.outline];
  Color get warning => this[ThemeRole.warning];
  @override
  ThemeTokens copyWith({Map<ThemeRole, Color>? colors, double? cornerRadius}) =>
      ThemeTokens(
        colors: colors ?? this.colors,
        cornerRadius: cornerRadius ?? this.cornerRadius,
      );
  @override
  ThemeTokens lerp(covariant ThemeTokens? other, double t) => other == null
      ? this
      : ThemeTokens(
          colors: {
            for (final role in ThemeRole.values)
              role: Color.lerp(this[role], other[role], t)!,
          },
          cornerRadius: cornerRadius + (other.cornerRadius - cornerRadius) * t,
        );
}

ThemeTokens themeTokens(BuildContext context) =>
    Theme.of(context).extension<ThemeTokens>()!;
