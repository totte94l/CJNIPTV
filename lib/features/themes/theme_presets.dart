import 'package:flutter/material.dart';
import 'theme_definition.dart';

class ThemePreset {
  const ThemePreset(this.id, this.description, this.definition);
  final String id, description;
  final ThemeDefinition definition;
}

ThemeDefinition _dark(
  String name,
  String accent, {
  String background = '#0B1018',
  String panel = '#0F1722',
  String surface = '#141C28',
  String row = '#172130',
  String outline = '#75859B',
  double radius = 12,
}) => ThemeDefinition.create(
  name: name,
  brightness: Brightness.dark,
  cornerRadius: radius,
  colors: {
    ThemeRole.background: parseThemeColor(background),
    ThemeRole.panel: parseThemeColor(panel),
    ThemeRole.surface: parseThemeColor(surface),
    ThemeRole.row: parseThemeColor(row),
    ThemeRole.accent: parseThemeColor(accent),
    ThemeRole.text: parseThemeColor('#F4F7FA'),
    ThemeRole.muted: parseThemeColor('#B6C0CD'),
    ThemeRole.outline: parseThemeColor(outline),
    ThemeRole.warning: parseThemeColor('#FFD080'),
  },
);
final builtInThemes = List<ThemePreset>.unmodifiable([
  ThemePreset(
    'mint',
    'The original calm mint and midnight palette.',
    _dark('Midnight Mint', '#B6F2D6'),
  ),
  ThemePreset(
    'ocean',
    'Cool blue highlights over deep navy.',
    _dark(
      'Ocean',
      '#93D5FF',
      background: '#08101E',
      panel: '#0C192A',
      surface: '#101E30',
      row: '#14263B',
      outline: '#8096B0',
    ),
  ),
  ThemePreset(
    'ember',
    'Warm amber with charcoal surfaces.',
    _dark(
      'Ember',
      '#FFC18A',
      background: '#15100D',
      panel: '#1C1612',
      surface: '#241C17',
      row: '#2C221C',
      outline: '#A18D7F',
    ),
  ),
  ThemePreset(
    'amethyst',
    'Soft violet with rich plum shadows.',
    _dark(
      'Amethyst',
      '#D8BFFF',
      background: '#110C19',
      panel: '#1B1427',
      surface: '#21192E',
      row: '#2B203C',
      outline: '#9988B1',
      radius: 18,
    ),
  ),
  ThemePreset(
    'paper',
    'A clean light theme for daytime desktop viewing.',
    ThemeDefinition.create(
      name: 'Paper',
      brightness: Brightness.light,
      cornerRadius: 10,
      colors: {
        ThemeRole.background: parseThemeColor('#F3F5F8'),
        ThemeRole.panel: parseThemeColor('#FFFFFF'),
        ThemeRole.surface: parseThemeColor('#FFFFFF'),
        ThemeRole.row: parseThemeColor('#E9EEF4'),
        ThemeRole.accent: parseThemeColor('#00594E'),
        ThemeRole.text: parseThemeColor('#17202D'),
        ThemeRole.muted: parseThemeColor('#3E4C60'),
        ThemeRole.outline: parseThemeColor('#718095'),
        ThemeRole.warning: parseThemeColor('#872D11'),
      },
    ),
  ),
  ThemePreset(
    'contrast',
    'Black surfaces, clear boundaries and bright yellow focus.',
    ThemeDefinition.create(
      name: 'High Contrast',
      brightness: Brightness.dark,
      cornerRadius: 4,
      colors: {
        ThemeRole.background: Colors.black,
        ThemeRole.panel: Colors.black,
        ThemeRole.surface: Colors.black,
        ThemeRole.row: const Color(0xff101010),
        ThemeRole.accent: const Color(0xffffff00),
        ThemeRole.text: Colors.white,
        ThemeRole.muted: const Color(0xffeeeeee),
        ThemeRole.outline: const Color(0xffaaaaaa),
        ThemeRole.warning: const Color(0xffffcf80),
      },
    ),
  ),
]);
ThemePreset get defaultTheme => builtInThemes.first;
