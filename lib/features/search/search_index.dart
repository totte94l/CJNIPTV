import 'dart:isolate';
import '../../core/models.dart';
import '../epg/xmltv.dart';

typedef SearchRow = ({String id, String text});
typedef SearchSnapshot = ({
  List<Channel> channels,
  Map<String, List<Program>> provider,
  Map<String, dynamic> cached,
  Map<String, GuideData> external,
  Map<String, String> mappings,
  DateTime now,
});

List<SearchRow> buildSearchIndex(SearchSnapshot snapshot) {
  final rows = <SearchRow>[];
  for (final channel in snapshot.channels) {
    var provider = snapshot.provider[channel.id];
    if (provider == null) {
      final cached = snapshot.cached[channel.id];
      if (cached is List) {
        try {
          provider = cached
              .map((p) => Program.fromJson(Map<String, dynamic>.from(p as Map)))
              .toList();
        } catch (_) {
          provider = [];
        }
      }
    }
    final guide = resolveGuide(
      channel,
      provider ?? [],
      snapshot.external,
      snapshot.mappings,
      snapshot.now,
    );
    rows.add((
      id: channel.id,
      text:
          '${channel.name} ${channel.category} ${guide.map((p) => p.title).join(' ')}'
              .toLowerCase(),
    ));
  }
  return rows;
}

List<String> findMatches(List<SearchRow> index, String query) {
  final terms = query
      .toLowerCase()
      .trim()
      .split(RegExp(r'\s+'))
      .where((s) => s.isNotEmpty)
      .toList();
  return index
      .where((row) => terms.every(row.text.contains))
      .map((row) => row.id)
      .toList();
}

Future<List<SearchRow>> buildSearchIndexAsync(SearchSnapshot snapshot) =>
    Isolate.run(() => buildSearchIndex(snapshot));
Future<List<String>> findMatchesAsync(List<SearchRow> index, String query) =>
    Isolate.run(() => findMatches(index, query));
Future<GuideData> restoreGuideAsync(Map<String, dynamic> value) =>
    Isolate.run(() => GuideData.fromJson(value));
