import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:xml/xml.dart';
import '../../core/models.dart';

class GuideData {
  GuideData(Map<String, String> channels, List<Program> programs)
    : channels = Map.unmodifiable(channels),
      programs = List.unmodifiable(programs) {
    for (final program in this.programs) {
      (_byChannel[program.channelId] ??= []).add(program);
    }
    _byChannel.updateAll((_, entries) => List.unmodifiable(entries));
  }
  final Map<String, String> channels;
  final List<Program> programs;
  final Map<String, List<Program>> _byChannel = {};
  List<Program> forChannel(String id) => _byChannel[id] ?? const [];
  Map<String, dynamic> toJson() => {
    'channels': channels,
    'programs': programs.map((p) => p.toJson()).toList(),
  };
  factory GuideData.fromJson(Map<String, dynamic> j) => GuideData(
    Map<String, String>.from(j['channels'] as Map),
    (j['programs'] as List)
        .map((p) => Program.fromJson(Map<String, dynamic>.from(p as Map)))
        .toList(),
  );
}

DateTime? xmlTime(String? value) {
  if (value == null) return null;
  final m = RegExp(
    r'^(\d{4})(\d\d)(\d\d)(\d\d)(\d\d)(\d\d)\s*([+-])(\d\d)(\d\d)$',
  ).firstMatch(value.trim());
  if (m == null) return null; // Missing offset is deliberately not guessed.
  final n = [for (var i = 1; i <= 6; i++) int.parse(m[i]!)];
  final h = int.parse(m[8]!), min = int.parse(m[9]!);
  if (h > 14 || min > 59 || (h == 14 && min != 0)) return null;
  final date = DateTime.utc(n[0], n[1], n[2], n[3], n[4], n[5]);
  if (date.year != n[0] ||
      date.month != n[1] ||
      date.day != n[2] ||
      date.hour != n[3] ||
      date.minute != n[4] ||
      date.second != n[5])
    return null;
  return date.subtract(
    Duration(minutes: (h * 60 + min) * (m[7] == '+' ? 1 : -1)),
  );
}

const maxInput = 16 * 1024 * 1024;
const maxExpanded = 32 * 1024 * 1024;

class _LimitedSink implements Sink<List<int>> {
  final bytes = <int>[];
  @override
  void add(List<int> chunk) {
    if (bytes.length + chunk.length > maxExpanded)
      throw const AppFailure('Expanded guide exceeds 32 MiB.');
    bytes.addAll(chunk);
  }

  @override
  void close() {}
}

GuideData parseXmltv(List<int> input, String source, DateTime now) {
  if (input.length > maxInput) throw const AppFailure('Guide exceeds 16 MiB.');
  List<int> bytes = input;
  if (input.length > 2 && input[0] == 0x1f && input[1] == 0x8b) {
    final sink = _LimitedSink();
    final decoder = gzip.decoder.startChunkedConversion(sink);
    for (var offset = 0; offset < input.length; offset += 4096) {
      decoder.add(
        input.sublist(offset, (offset + 4096).clamp(0, input.length).toInt()),
      );
    }
    decoder.close();
    bytes = sink.bytes;
  }
  final text = utf8.decode(bytes);
  if (RegExp(r'<!\s*(DOCTYPE|ENTITY)', caseSensitive: false).hasMatch(text)) {
    throw const AppFailure('DTD and entity declarations are not accepted.');
  }
  final doc = XmlDocument.parse(text);
  if (doc.rootElement.name.local != 'tv')
    throw const AppFailure('This is not an XMLTV guide.');
  final channels = <String, String>{};
  for (final c in doc.rootElement.findElements('channel')) {
    final id = c.getAttribute('id');
    if (id != null && id.isNotEmpty)
      channels[id] = c.getElement('display-name')?.innerText ?? id;
  }
  final groups =
      <
        String,
        List<
          ({DateTime start, DateTime? end, String title, String description})
        >
      >{};
  var count = 0;
  for (final p in doc.rootElement.findElements('programme')) {
    if (++count > 100000)
      throw const AppFailure('Guide exceeds 100,000 programs.');
    final channel = p.getAttribute('channel');
    final start = xmlTime(p.getAttribute('start'));
    final title = p.getElement('title')?.innerText.trim() ?? '';
    if (channel == null ||
        start == null ||
        title.isEmpty ||
        start.isBefore(now.subtract(const Duration(days: 1))) ||
        start.isAfter(now.add(const Duration(days: 14))))
      continue;
    (groups[channel] ??= []).add((
      start: start,
      end: xmlTime(p.getAttribute('stop')),
      title: title,
      description: p.getElement('desc')?.innerText ?? '',
    ));
  }
  final result = <Program>[];
  for (final group in groups.entries) {
    final ordered = group.value
      ..sort((a, b) {
        final time = a.start.compareTo(b.start);
        return time != 0 ? time : a.title.compareTo(b.title);
      });
    final seen = <String>{};
    final rows = ordered.where((r) => seen.add('${r.start}')).toList();
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      final next = i + 1 < rows.length ? rows[i + 1].start : null;
      var end =
          row.end ??
          (next != null && next.difference(row.start).inHours <= 4
              ? next
              : row.start.add(const Duration(minutes: 30)));
      if (next != null && next.isAfter(row.start) && end.isAfter(next))
        end = next;
      if (!end.isAfter(row.start)) continue;
      result.add(
        Program(
          channelId: group.key,
          title: row.title,
          start: row.start,
          end: end,
          source: source,
          description: row.description,
        ),
      );
    }
  }
  return GuideData(channels, result);
}

Future<GuideData> importXmltv(
  List<int> bytes,
  String source,
  DateTime now, {
  Future<void>? cancellation,
}) async {
  final port = ReceivePort();
  final worker = await Isolate.spawn(_worker, [
    port.sendPort,
    bytes,
    source,
    now,
  ]);
  try {
    final response = await Future.any<Object?>([
      port.first,
      if (cancellation != null) cancellation.then((_) => 'cancelled'),
    ]).timeout(const Duration(seconds: 10));
    if (response == 'cancelled')
      throw const AppFailure('Guide import cancelled.');
    if (response is GuideData) return response;
    throw const AppFailure(
      'Guide rejected. Check XML, offsets, size, and compression.',
    );
  } on TimeoutException {
    throw const AppFailure(
      'Guide parsing exceeded 10 seconds. Use a smaller guide.',
    );
  } finally {
    worker.kill(priority: Isolate.immediate);
    port.close();
  }
}

void _worker(List<dynamic> args) {
  final port = args[0] as SendPort;
  try {
    port.send(
      parseXmltv(args[1] as List<int>, args[2] as String, args[3] as DateTime),
    );
  } catch (_) {
    port.send(false);
  }
}

String normalized(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
List<Program> resolveGuide(
  Channel channel,
  List<Program> provider,
  Map<String, GuideData> sources,
  Map<String, String> mappings,
  DateTime now,
) {
  final explicit = mappings[channel.id];
  if (explicit != null) {
    for (final s in sources.entries) {
      final prefix = '${s.key}|';
      if (explicit.startsWith(prefix)) {
        // Explicit invalid mapping stays visible and never silently falls back.
        return List.of(s.value.forChannel(explicit.substring(prefix.length)));
      }
    }
    return [];
  }
  final usable = provider.where((p) => p.end.isAfter(now)).toList();
  if (usable.isNotEmpty) return usable;
  final matches = <List<Program>>[];
  for (final s in sources.values) {
    if (channel.epgId.isNotEmpty && s.channels.containsKey(channel.epgId)) {
      matches.add(List.of(s.forChannel(channel.epgId)));
    }
  }
  return matches.length == 1 ? matches.single : [];
}
