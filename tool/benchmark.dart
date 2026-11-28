import 'dart:convert';
import 'dart:io';
import '../lib/features/epg/xmltv.dart';
import '../lib/features/search/search_index.dart';
import 'synthetic_guide.dart';

Future<void> main(List<String> args) async {
  final fixture = syntheticGuide();
  final watch = Stopwatch()..start();
  final guide = await importXmltv(fixture.xml, 'synthetic', fixture.now);
  final parseMs = watch.elapsedMicroseconds / 1000;
  watch.reset();
  var count = 0;
  for (final c in fixture.channels) {
    count += resolveGuide(c, [], {'synthetic': guide}, {}, fixture.now).length;
  }
  if (count != 100000)
    throw StateError('Guide lookup count is incorrect: $count');
  final lookupMs = watch.elapsedMicroseconds / 1000;
  watch.reset();
  final index = await buildSearchIndexAsync((
    channels: fixture.channels,
    provider: {},
    cached: {},
    external: {'synthetic': guide},
    mappings: {},
    now: fixture.now,
  ));
  final indexMs = watch.elapsedMicroseconds / 1000;
  final times = <double>[];
  for (var i = 0; i < 20; i++) {
    watch.reset();
    final result = await findMatchesAsync(index, 'Synthetic 9999');
    if (result.length != 1 || result.single != 'bench:9999')
      throw StateError('Search result mismatch');
    times.add(watch.elapsedMicroseconds / 1000);
  }
  times.sort();
  final report = {
    'recordedUtc': DateTime.now().toUtc().toIso8601String(),
    'runner': Platform.operatingSystemVersion,
    'runtime': Platform.version,
    'logicalProcessors': Platform.numberOfProcessors,
    'mode': 'Dart VM JIT, synthetic data, no player',
    'channels': fixture.channels.length,
    'programs': guide.programs.length,
    'xmlBytes': fixture.xml.length,
    'parseInWorkerMs': parseMs,
    'allChannelsLookupMs': lookupMs,
    'buildSearchIndexInWorkerMs': indexMs,
    'searchWorkerMedianMs': times[times.length ~/ 2],
    'searchWorkerMaxMs': times.last,
    'searchSamples': times.length,
    'peakRssMiB': ProcessInfo.maxRss / (1024 * 1024),
    'limits':
        'Development-runner measurements only. Target-device playback/frame timing budgets remain unestablished.',
  };
  final output = const JsonEncoder.withIndent('  ').convert(report);
  if (args.isNotEmpty) await File(args.first).writeAsString('$output\n');
  stdout.writeln(output);
}
