import 'dart:io';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:cjn_iptv/app/shell.dart';
import 'package:cjn_iptv/app/state.dart';
import 'package:cjn_iptv/core/models.dart';
import 'package:cjn_iptv/core/network.dart';
import 'package:cjn_iptv/core/storage.dart';
import 'package:cjn_iptv/features/accounts/provider.dart';
import 'package:cjn_iptv/features/playback/coordinator.dart';
import 'package:cjn_iptv/features/themes/theme_controller.dart';
import 'package:cjn_iptv/features/themes/theme_definition.dart';
import 'package:cjn_iptv/features/themes/theme_presets.dart';
import 'package:cjn_iptv/features/themes/theme_settings.dart';
import 'support.dart';
import 'shell_test.dart' show SurfaceProbe;

class GatedThemeStore extends MemoryStore {
  Completer<void>? gate;
  @override
  Future<void> save() => gate?.future ?? Future.value();
}

class RejectThemeSave extends MemoryStore {
  bool reject = false;
  @override
  Future<void> save() async {
    if (reject) throw StateError('private disk path');
  }
}

void main() {
  testWidgets(
    'theme sharing exposes file export only on supported platforms and JSON copy everywhere',
    (tester) async {
      tester.view.physicalSize = const Size(900, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = ThemeController(MemoryStore());
      for (final platform in [
        TargetPlatform.android,
        TargetPlatform.macOS,
        TargetPlatform.windows,
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: defaultTheme.definition.material(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: ThemeSettings(
                  controller: controller,
                  tv: platform == TargetPlatform.android,
                  platform: platform,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Midnight Mint theme options'));
        await tester.pumpAndSettle();
        expect(find.text('Copy theme JSON'), findsOneWidget);
        expect(
          find.text('Export theme file'),
          platform == TargetPlatform.android ? findsNothing : findsOneWidget,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  test(
    'all supplied themes round-trip, meet contrast requirements and produce TV/desktop tokens',
    () {
      expect(builtInThemes.length, 6);
      final example = ThemeDefinition.decode(
        File('themes/cinema.json').readAsStringSync(),
      );
      expect(example.name, 'Cinema Mint');
      expect(
        ThemeDefinition.decode(example.encode()).toJson(),
        example.toJson(),
      );
      for (final preset in builtInThemes) {
        final theme = ThemeDefinition.decode(preset.definition.encode());
        expect(theme.toJson(), preset.definition.toJson());
        for (final tv in [false, true]) {
          final material = theme.material(tv: tv);
          expect(
            material.extension<ThemeTokens>()!.accent,
            theme.tokens.accent,
          );
          expect(material.scaffoldBackgroundColor, theme.tokens.background);
          expect(material.colorScheme.onSurface, theme.tokens.text);
          expect(material.colorScheme.onSurfaceVariant, theme.tokens.muted);
        }
      }
      expect(
        builtInThemes.firstWhere((p) => p.id == 'paper').definition.brightness,
        Brightness.light,
      );
    },
  );
  test(
    'theme imports reject unknown fields/versions, missing tokens, unsafe colors and low contrast',
    () {
      final good = defaultTheme.definition.toJson();
      final bad = <Object?>[
        {'...': 'not a theme'},
        {...good, 'version': 2},
        {...good, 'script': 'https://example.invalid/execute'},
        {...good, 'cornerRadius': -1},
        {...good, 'brightness': 'system'},
        {
          ...good,
          'colors': {...good['colors'] as Map, 'accent': '#00000000'},
        },
        {
          ...good,
          'colors': {...good['colors'] as Map, 'text': '#0B1018'},
        },
        {
          ...good,
          'colors': {...good['colors'] as Map, 'text': 'url(private)'},
        },
      ];
      for (final value in bad) {
        expect(
          () => ThemeDefinition.fromJson(value),
          throwsA(isA<AppFailure>()),
        );
      }
      expect(
        () => ThemeDefinition.decode(' ' * (64 * 1024 + 1)),
        throwsA(isA<AppFailure>()),
      );
      expect(
        () => ThemeDefinition.decode('<script>private</script>'),
        throwsA(isA<AppFailure>()),
      );
      expect(() => parseThemeColor('#F00'), throwsA(isA<AppFailure>()));
    },
  );
  test(
    'theme selection, custom themes and deletion survive real storage restart without losing user data',
    () async {
      final dir = await Directory.systemTemp.createTemp('cjn-themes-');
      try {
        final file = File('${dir.path}/state.json');
        final store = LocalStore(file)..data['favorites'] = ['synthetic:1'];
        final controller = ThemeController(store);
        await controller.select('paper');
        final initial = builtInThemes
            .firstWhere((p) => p.id == 'ocean')
            .definition;
        final theme = ThemeDefinition.create(
          name: 'My Cinema',
          brightness: initial.brightness,
          colors: initial.tokens.colors,
          cornerRadius: 20,
        );
        final id = await controller.save(theme);
        final nextStore = LocalStore(file);
        await nextStore.load();
        final next = ThemeController(nextStore);
        expect(next.selected, id);
        expect(next.active.name, 'My Cinema');
        expect(next.active.tokens.cornerRadius, 20);
        expect(nextStore.favorites, {'synthetic:1'});
        await next.remove(id);
        final finalStore = LocalStore(file);
        await finalStore.load();
        final restored = ThemeController(finalStore);
        expect(restored.selected, 'mint');
        expect(restored.custom, isEmpty);
        expect(finalStore.favorites, {'synthetic:1'});
        controller.dispose();
        next.dispose();
        restored.dispose();
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );
  test(
    'failed appearance save leaves the active theme and persisted settings intact',
    () async {
      final store = RejectThemeSave();
      final actual = ThemeController(store);
      await actual.select('ocean');
      final before = store.data['appearance'];
      store.reject = true;
      await expectLater(actual.select('paper'), throwsA(isA<AppFailure>()));
      expect(actual.selected, 'ocean');
      expect(store.data['appearance'], before);
      expect(actual.busy, isFalse);
      actual.dispose();
    },
  );
  test(
    'corrupt saved themes fall back safely and builtin definitions cannot be overwritten',
    () async {
      final store = MemoryStore()
        ..data['appearance'] = {
          'version': 1,
          'selected': 'custom-1',
          'custom': {
            'custom-1': {'name': 'broken'},
          },
        };
      final c = ThemeController(store);
      expect(c.selected, 'mint');
      expect(c.warning, isNotNull);
      await expectLater(
        c.save(defaultTheme.definition, id: 'mint'),
        throwsA(isA<AppFailure>()),
      );
      await c.select('contrast');
      expect(c.warning, isNull);
      c.dispose();
    },
  );
  for (final tv in [false, true]) {
    testWidgets(
      '${tv ? 'TV' : 'desktop'} theme changes preserve focus, scroll, player surface and all playback commands',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final player = FakePlayer(), client = http.Client();
        final store = GatedThemeStore();
        final s = AppState(
          store: store,
          vault: MemoryVault(),
          http: BoundedHttp(client),
          playback: PlaybackCoordinator(player),
          provider: MockProvider(media: 'https://example.invalid/live.ts'),
        );
        s.channels = await s.provider.channels();
        await s.watch(s.channels.first);
        SurfaceProbe.mounts = SurfaceProbe.disposals = 0;
        await tester.pumpWidget(
          TelevisionApp(state: s, video: const SurfaceProbe(), tv: tv),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Settings'));
        await tester.pumpAndSettle();
        final tile = find.byKey(const ValueKey('theme-ocean'));
        await tester.ensureVisible(tile);
        await tester.pumpAndSettle();
        if (tv) {
          final rowFocus = Focus.of(tester.element(find.text('Ocean')));
          rowFocus.requestFocus();
          await tester.pumpAndSettle();
          final saving = store.gate = Completer<void>();
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pump(const Duration(milliseconds: 16));
          expect(s.themes.busy, isTrue);
          expect(
            rowFocus.hasFocus,
            isTrue,
            reason: 'A slow disk write must not unfocus the selected TV row.',
          );
          saving.complete();
          store.gate = null;
        } else {
          await tester.tap(tile);
        }
        await tester.pumpAndSettle();
        expect(s.themes.selected, 'ocean');
        // Keyboard focus and scroll position belong to the existing shell, not a new app tree.
        final focus = FocusManager.instance.primaryFocus;
        final scroll = tester
            .state<ScrollableState>(
              find
                  .descendant(
                    of: find.byType(ListView),
                    matching: find.byType(Scrollable),
                  )
                  .first,
            )
            .position;
        final offset = scroll.pixels;
        for (final preset in builtInThemes) {
          await s.themes.select(preset.id);
          await tester.pumpAndSettle();
          final theme = Theme.of(tester.element(find.byType(LiveShell)));
          expect(theme.colorScheme.primary, preset.definition.tokens.accent);
          expect(scroll.pixels, offset);
          expect(FocusManager.instance.primaryFocus, focus);
        }
        final custom = ThemeDefinition.create(
          name: 'Saved custom',
          brightness: Brightness.dark,
          colors: defaultTheme.definition.tokens.colors,
          cornerRadius: 22,
        );
        await s.themes.save(custom);
        await tester.pumpAndSettle();
        for (final presentation in Presentation.values) {
          s.playback.present(presentation);
          for (final id in ['paper', 'contrast', 'mint']) {
            await s.themes.select(id);
            await tester.pumpAndSettle();
          }
        }
        expect(player.calls, ['open']);
        expect(s.playback.session, 1);
        expect(SurfaceProbe.mounts, 1);
        expect(SurfaceProbe.disposals, 0);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        s.dispose();
        await shutdownWidget(tester, s.playback);
        client.close();
      },
    );
  }
  testWidgets(
    'custom theme editor and paste/import preview work in a compact window without tuning',
    (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final player = FakePlayer(), client = http.Client();
      final s = AppState(
        store: MemoryStore(),
        vault: MemoryVault(),
        http: BoundedHttp(client),
        playback: PlaybackCoordinator(player),
        provider: MockProvider(
          media: 'https://example.invalid/theme-fixture.ts',
        ),
      );
      s.channels = await s.provider.channels();
      await s.watch(s.channels.first);
      s.navigate('Settings');
      await tester.pumpWidget(TelevisionApp(state: s, video: const SizedBox()));
      await tester.pumpAndSettle();
      Future<void> reveal(Finder f) async {
        if (f.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            f,
            300,
            scrollable: find
                .descendant(
                  of: find.byType(ListView).first,
                  matching: find.byType(Scrollable),
                )
                .first,
          );
        } else {
          await tester.ensureVisible(f);
        }
        await tester.pumpAndSettle();
      }

      await reveal(find.text('Create theme'));
      await tester.tap(find.text('Create theme'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Theme name'),
        'My Cinema',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save and use'));
      await tester.pumpAndSettle();
      expect(s.themes.active.name, 'My Cinema');
      final selected = s.themes.selected;
      await reveal(find.text('Paste theme'));
      await tester.tap(find.text('Paste theme'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField),
        builtInThemes.firstWhere((p) => p.id == 'paper').definition.encode(),
      );
      await tester.tap(find.text('Preview theme'));
      await tester.pumpAndSettle();
      expect(s.themes.selected, selected); // Preview has no side effects.
      await reveal(find.text('Primary text'));
      await tester.tap(find.text('Primary text'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('White'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Save and use'),
            )
            .onPressed,
        isNull,
      );
      expect(find.textContaining('contrast against'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(s.themes.selected, selected);
      expect(s.themes.custom.length, 1);
      expect(player.calls, ['open']);
      expect(s.playback.session, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      s.dispose();
      await shutdownWidget(tester, s.playback);
      client.close();
    },
  );
}
