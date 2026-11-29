import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:cjn_iptv/app/shell.dart';
import 'package:cjn_iptv/app/state.dart';
import 'package:cjn_iptv/core/models.dart';
import 'package:cjn_iptv/core/network.dart';
import 'package:cjn_iptv/features/accounts/provider.dart';
import 'package:cjn_iptv/features/playback/coordinator.dart';
import 'support.dart';
import 'shell_test.dart' show SurfaceProbe;

String? get remoteFocus => FocusManager.instance.primaryFocus?.debugLabel;
Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Future<void> reach(
  WidgetTester tester,
  String label,
  LogicalKeyboardKey direction, {
  int limit = 15,
}) async {
  for (var i = 0; i < limit && remoteFocus != label; i++) {
    await key(tester, direction);
  }
  expect(remoteFocus, label);
}

AppState fixture(http.Client client, FakePlayer player) => AppState(
  store: MemoryStore(),
  vault: MemoryVault(),
  http: BoundedHttp(client),
  playback: PlaybackCoordinator(player),
  provider: MockProvider(media: 'https://example.invalid/test'),
);

void main() {
  testWidgets(
    'D-pad-only navigation crosses virtual rows, escapes sections, selects explicitly and restores browsing after fullscreen',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final client = http.Client(), player = FakePlayer();
      final state = fixture(client, player);
      state.channels = List.generate(
        1000,
        (i) => Channel(
          id: 'demo:$i',
          name: 'Station $i',
          category: 'News',
          streamId: '$i',
        ),
      );
      state.playback.present(Presentation.overlay);
      SurfaceProbe.mounts = SurfaceProbe.disposals = 0;
      await tester.pumpWidget(
        TelevisionApp(state: state, video: const SurfaceProbe(), tv: true),
      );
      await tester.pumpAndSettle();
      expect(remoteFocus, 'Navigation Channels');
      await reach(tester, 'Channel demo:0', LogicalKeyboardKey.arrowDown);
      for (var i = 0; i < 60; i++) {
        await key(tester, LogicalKeyboardKey.arrowDown);
        if (i == 29) {
          state.providerGuide[state.channels[30].id] = await state.provider
              .guide(state.channels[30]);
          state.filter('All');
          await tester.pumpAndSettle();
          expect(remoteFocus, 'Channel demo:30');
        }
      }
      expect(remoteFocus, 'Channel demo:60');
      expect(find.text('Station 60'), findsOneWidget);
      expect(player.calls, isEmpty);
      expect(find.byType(ListTile).evaluate().length, lessThan(30));
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(remoteFocus, 'Navigation Channels');
      state.filter('All');
      await tester.pumpAndSettle();
      expect(
        remoteFocus,
        'Navigation Channels',
        reason: 'Metadata rebuilds must not steal navigation focus.',
      );
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(remoteFocus, 'Navigation Favorites');
      await key(tester, LogicalKeyboardKey.select);
      expect(state.section, 'Favorites');
      await key(tester, LogicalKeyboardKey.arrowLeft);
      await key(tester, LogicalKeyboardKey.select);
      expect(state.section, 'Channels');
      await reach(tester, 'Channel demo:60', LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.select);
      expect(player.calls, ['open']);
      // Back to the player, reveal with OK, then activate Browse with another OK.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(state.playback.presentation, Presentation.full);
      await tester.pump(const Duration(milliseconds: 3100));
      expect(find.byKey(const ValueKey('player-controls')), findsNothing);
      await key(tester, LogicalKeyboardKey.select);
      await key(tester, LogicalKeyboardKey.select);
      expect(state.playback.presentation, Presentation.overlay);
      expect(remoteFocus, 'Channel demo:60');
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(remoteFocus, 'Navigation Channels');
      expect(player.calls, ['open']);
      expect(SurfaceProbe.mounts, 1);
      expect(SurfaceProbe.disposals, 0);
      await tester.pumpWidget(const SizedBox());
      state.dispose();
      await shutdownWidget(tester, state.playback);
      client.close();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'D-pad leaves Search and editable account fields instead of trapping focus',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final client = http.Client(), player = FakePlayer();
      final s = fixture(client, player);
      s.channels = await s.provider.channels();
      s.playback.present(Presentation.overlay);
      await tester.pumpWidget(
        TelevisionApp(state: s, video: const SizedBox(), tv: true),
      );
      await tester.pumpAndSettle();
      await reach(tester, 'Navigation Search', LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.select);
      expect(s.section, 'Search');
      for (
        var i = 0;
        i < 8 &&
            FocusManager.instance.primaryFocus?.context
                    ?.findAncestorWidgetOfExactType<EditableText>() ==
                null;
        i++
      ) {
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      // Typing is performed by the system IME; every app-navigation step uses D-pad.
      await tester.enterText(find.byType(TextField), 'North');
      await tester.pump(const Duration(milliseconds: 200));
      for (var i = 0; i < 200 && s.searching; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(s.searching, isFalse);
      await tester.pumpAndSettle();
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(remoteFocus, 'Channel demo:0');
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(remoteFocus, 'Navigation Search');
      await reach(tester, 'Navigation Settings', LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.select);
      expect(s.section, 'Settings');
      bool inside(Finder finder) {
        final targets = finder.evaluate().toSet();
        var result = false;
        final context = FocusManager.instance.primaryFocus?.context;
        if (context is Element)
          context.visitAncestorElements((element) {
            result |= targets.contains(element);
            return !result;
          });
        return result;
      }

      final connect = find.ancestor(
        of: find.text('Connect account'),
        matching: find.byWidgetPredicate((w) => w is FilledButton),
      );
      final visited = <String>[];
      for (var i = 0; i < 12 && !inside(connect); i++) {
        visited.add(
          '${remoteFocus}: ${FocusManager.instance.primaryFocus?.context?.widget}',
        );
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(inside(connect), isTrue, reason: visited.join('\n'));
      await key(tester, LogicalKeyboardKey.select);
      expect(find.byType(AlertDialog), findsOneWidget);
      final fields = find.byType(TextField);
      expect(inside(fields.at(0)), isTrue);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(inside(fields.at(1)), isTrue);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(inside(fields.at(2)), isTrue);
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(inside(fields.at(1)), isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(player.calls, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      s.dispose();
      await shutdownWidget(tester, s.playback);
      client.close();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
  testWidgets(
    'TV volume actions can be entered and exited using only left right and OK',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final client = http.Client(), player = FakePlayer();
      final s = fixture(client, player);
      s.channels = await s.provider.channels();
      await s.watch(s.channels.first);
      s.playback.present(Presentation.full);
      await tester.pumpWidget(
        TelevisionApp(state: s, video: const SizedBox(), tv: true),
      );
      await tester.pumpAndSettle();
      expect(remoteFocus, 'Player first control');
      expect(find.byType(Slider), findsNothing);
      bool at(String tooltip) {
        final target = find
            .ancestor(
              of: find.byTooltip(tooltip),
              matching: find.byType(IconButton),
            )
            .evaluate()
            .toSet();
        // Tooltip can wrap the button's internal subtree. Test focus by the
        // button's explicit tooltip property instead of relying on that shape.
        var found = false;
        FocusManager.instance.primaryFocus?.context?.visitAncestorElements((
          element,
        ) {
          final w = element.widget;
          found |= w is IconButton && w.tooltip == tooltip;
          return !found;
        });
        return found ||
            target.contains(FocusManager.instance.primaryFocus?.context);
      }

      for (var i = 0; i < 12 && !at('Decrease volume'); i++) {
        await key(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(at('Decrease volume'), isTrue);
      final before = s.playback.volume;
      await key(tester, LogicalKeyboardKey.select);
      expect(s.playback.volume, before - 5);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(at('Increase volume'), isTrue);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(at('Favorite playing channel'), isTrue);
      expect(player.calls.where((call) => call == 'open'), hasLength(1));
      expect(player.calls, isNot(contains('stop')));
      await tester.pumpWidget(const SizedBox());
      s.dispose();
      await shutdownWidget(tester, s.playback);
      client.close();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
