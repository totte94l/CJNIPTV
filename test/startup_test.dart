import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cjn_iptv/app/startup.dart';

class FrameReadyView extends StatefulWidget {
  const FrameReadyView({super.key, required this.ready});
  final Completer<void> ready;
  @override
  State<FrameReadyView> createState() => _FrameReadyViewState();
}

class _FrameReadyViewState extends State<FrameReadyView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => widget.ready.complete(),
    );
  }

  @override
  Widget build(BuildContext context) =>
      const MaterialApp(home: Scaffold(body: Text('Channels are visible')));
}

void main() {
  testWidgets(
    'mounts and paints the application before awaiting frame-dependent player setup',
    (tester) async {
      final pending = Completer<ApplicationSession>();
      final frame = Completer<void>();
      var initialized = 0, closed = 0;
      await tester.pumpWidget(ApplicationStartup(create: () => pending.future));
      expect(find.text('Starting CJN Live…'), findsOneWidget);
      pending.complete(
        ApplicationSession(
          app: FrameReadyView(ready: frame),
          initialize: () async {
            // media_kit's attached video controller has this same dependency.
            expect(frame.isCompleted, isTrue);
            await frame.future;
            initialized++;
          },
          dispose: () async {
            closed++;
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Channels are visible'), findsOneWidget);
      expect(initialized, 1);
      expect(closed, 0);
      await tester.pumpWidget(const SizedBox());
      expect(closed, 1);
    },
  );

  testWidgets(
    'failed initialization shows a redacted retry and closes the failed session once',
    (tester) async {
      var attempts = 0, closed = 0;
      await tester.pumpWidget(
        ApplicationStartup(
          create: () async {
            final attempt = ++attempts;
            return ApplicationSession(
              app: const MaterialApp(home: Text('App mounted')),
              initialize: () async {
                if (attempt == 1)
                  throw StateError(
                    'https://private:password@example.invalid/secret',
                  );
              },
              dispose: () async {
                closed++;
              },
            );
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('CJN Live could not start.'), findsOneWidget);
      expect(find.textContaining('password'), findsNothing);
      expect(closed, 1);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('App mounted'), findsOneWidget);
      expect(attempts, 2);
      await tester.pumpWidget(const SizedBox());
      expect(closed, 2);
    },
  );

  testWidgets(
    'a hung startup times out visibly and a late session cannot replace a successful retry',
    (tester) async {
      final late = Completer<ApplicationSession>();
      var attempts = 0, lateClosed = 0;
      await tester.pumpWidget(
        ApplicationStartup(
          timeout: const Duration(milliseconds: 100),
          create: () {
            if (++attempts == 1) return late.future;
            return Future.value(
              ApplicationSession(
                app: const MaterialApp(home: Text('Recovered app')),
                initialize: () async {},
                dispose: () async {},
              ),
            );
          },
        ),
      );
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      late.complete(
        ApplicationSession(
          app: const MaterialApp(home: Text('Stale app')),
          initialize: () async {},
          dispose: () async {
            lateClosed++;
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Recovered app'), findsOneWidget);
      expect(find.text('Stale app'), findsNothing);
      expect(lateClosed, 1);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
