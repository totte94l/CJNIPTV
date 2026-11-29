import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:cjn_iptv/core/models.dart';
import 'package:cjn_iptv/features/epg/xmltv.dart';

void main() {
  final now = DateTime.utc(2026, 10, 25);
  test('cancelling a guide import kills the parsing worker', () async {
    await expectLater(
      importXmltv(
        File('test/fixtures/guide.xml').readAsBytesSync(),
        's',
        now,
        cancellation: Future<void>.value(),
      ),
      throwsA(isA<AppFailure>()),
    );
  });
  test(
    'ordinary and gzip imports normalize DST offsets, duplicates, missing stops and overlaps',
    () {
      final bytes = File('test/fixtures/guide.xml').readAsBytesSync();
      for (final input in [bytes, gzip.encode(bytes)]) {
        final g = parseXmltv(input, 'test', now);
        expect(g.channels.length, 2);
        expect(g.programs.length, 4);
        expect(g.programs[0].start, DateTime.utc(2026, 10, 25, 0, 30));
        expect(g.programs[0].end, DateTime.utc(2026, 10, 25, 1, 30));
        expect(g.programs[1].end, DateTime.utc(2026, 10, 25, 2, 30));
        expect(g.programs[2].end, DateTime.utc(2026, 10, 25, 3));
      }
    },
  );
  test('unsafe, malformed, oversized and decompression-bomb inputs fail', () {
    for (final input in [
      utf8.encode('<!DOCTYPE tv [<!ENTITY x SYSTEM "file:///secret">]><tv/>'),
      utf8.encode('<tv><broken>'),
      List<int>.filled(maxInput + 1, 32),
      gzip.encode(List<int>.filled(maxExpanded + 1, 32)),
    ]) {
      expect(() => parseXmltv(input, 'test', now), throwsA(anything));
    }
    expect(xmlTime('20261025023000'), isNull);
    expect(xmlTime('20261025023000 +1460'), isNull);
  });
  test(
    'mapping precedence is deterministic and ambiguous names do not auto match',
    () {
      const c = Channel(
        id: 'account:1',
        name: 'Atlas 1',
        category: '',
        streamId: '1',
        epgId: 'station',
      );
      final external = parseXmltv(
        File('test/fixtures/guide.xml').readAsBytesSync(),
        'external',
        now,
      );
      final provider = [
        Program(
          channelId: 'station',
          title: 'Provider',
          start: now,
          end: now.add(const Duration(hours: 3)),
          source: 'provider',
        ),
      ];
      expect(
        resolveGuide(c, provider, {'external': external}, {}, now).single.title,
        'Provider',
      );
      expect(
        resolveGuide(
          c,
          provider,
          {'external': external},
          {c.id: 'external|station'},
          now,
        ).first.source,
        'external',
      );
      expect(
        resolveGuide(
          c,
          provider,
          {'external': external},
          {c.id: 'missing|station'},
          now,
        ),
        isEmpty,
      );
      expect(
        resolveGuide(c, [], {'a': external, 'b': external}, {}, now),
        isEmpty,
      );
      const noId = Channel(
        id: 'account:2',
        name: 'Atlas 1',
        category: '',
        streamId: '2',
      );
      expect(resolveGuide(noId, [], {'external': external}, {}, now), isEmpty);
    },
  );
  test('worker import succeeds without blocking the UI isolate', () async {
    final guide = await importXmltv(
      File('test/fixtures/guide.xml').readAsBytesSync(),
      'test',
      now,
    );
    expect(guide.programs, isNotEmpty);
  });
}
