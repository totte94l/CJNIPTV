class Channel {
  const Channel({
    required this.id,
    required this.name,
    required this.category,
    required this.streamId,
    this.epgId = '',
    this.logoUrl = '',
  });
  final String id, name, category, streamId, epgId;
  // Provider artwork URLs can contain tokens. Keep them in memory only.
  final String logoUrl;
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'category': category,
    'streamId': streamId,
    'epgId': epgId,
  };
  factory Channel.fromJson(Map<String, dynamic> j) => Channel(
    id: j['id'] as String,
    name: j['name'] as String,
    category: j['category'] as String,
    streamId: j['streamId'] as String,
    epgId: j['epgId'] as String? ?? '',
  );
}

class Program {
  const Program({
    required this.channelId,
    required this.title,
    required this.start,
    required this.end,
    required this.source,
    this.description = '',
  });
  final String channelId, title, description, source;
  final DateTime start, end;
  bool current(DateTime now) => !now.isBefore(start) && now.isBefore(end);
  double progress(DateTime now) =>
      ((now.millisecondsSinceEpoch - start.millisecondsSinceEpoch) /
              (end.millisecondsSinceEpoch - start.millisecondsSinceEpoch))
          .clamp(0.0, 1.0)
          .toDouble();
  Map<String, dynamic> toJson() => {
    'channel': channelId,
    'title': title,
    'start': start.toIso8601String(),
    'end': end.toIso8601String(),
    'source': source,
    'description': description,
  };
  factory Program.fromJson(Map<String, dynamic> j) => Program(
    channelId: j['channel'] as String,
    title: j['title'] as String,
    start: DateTime.parse(j['start'] as String).toUtc(),
    end: DateTime.parse(j['end'] as String).toUtc(),
    source: j['source'] as String,
    description: j['description'] as String? ?? '',
  );
}

class AppFailure implements Exception {
  const AppFailure(this.message);
  final String message;
  @override
  String toString() => message; // Only deliberate, credential-free text.
}

Uri safeUrl(String value, {bool allowHttp = false}) {
  final u = Uri.tryParse(value.trim());
  if (u == null ||
      u.host.isEmpty ||
      u.userInfo.isNotEmpty ||
      u.fragment.isNotEmpty ||
      (u.scheme != 'https' && !(allowHttp && u.scheme == 'http'))) {
    throw const AppFailure(
      'Use a valid HTTPS URL. HTTP requires explicit consent.',
    );
  }
  return u;
}
