import 'dart:convert';
import 'package:crypto/crypto.dart';
import '../../core/models.dart';
import '../../core/network.dart';

abstract interface class ChannelProvider {
  String get accountId;
  void cancelPending();
  Future<List<Channel>> channels();
  Future<Uri> stream(Channel channel);
  Future<List<Program>> guide(Channel channel);
}

class XtreamAccount {
  XtreamAccount(
    String url,
    this.username,
    this.password, {
    this.allowHttp = false,
    this.format = 'ts',
  }) : base = _normalize(url, allowHttp) {
    if (!['ts', 'm3u8'].contains(format)) {
      throw const AppFailure('Choose MPEG-TS or HLS.');
    }
    if (username.trim().isEmpty || password.isEmpty || base.hasQuery) {
      throw const AppFailure(
        'Enter a server URL without a query, username, and password.',
      );
    }
  }
  static Uri _normalize(String url, bool allowHttp) {
    final uri = safeUrl(url, allowHttp: allowHttp);
    return uri.replace(path: uri.path.replaceAll(RegExp(r'/+$'), ''));
  }

  final Uri base;
  final String username, password;
  final bool allowHttp;
  final String format;
  String get id => sha256
      .convert(utf8.encode('${base.toString()}|$username'))
      .toString()
      .substring(0, 24);
  Uri endpoint(String leaf, [Map<String, String>? query]) => base.replace(
    path: '${base.path.replaceAll(RegExp(r'/+$'), '')}/$leaf',
    queryParameters: query,
  );
  String serialize() => jsonEncode({
    'url': base.toString(),
    'username': username,
    'password': password,
    'http': allowHttp,
    'format': format,
  });
  factory XtreamAccount.restore(String value) {
    final j = jsonDecode(value) as Map<String, dynamic>;
    return XtreamAccount(
      j['url'] as String,
      j['username'] as String,
      j['password'] as String,
      allowHttp: j['http'] == true,
      format: j['format'] as String? ?? 'ts',
    );
  }
}

class XtreamProvider implements ChannelProvider {
  XtreamProvider(this.account, this.http);
  final XtreamAccount account;
  final BoundedHttp http;
  RequestCancellation _requests = RequestCancellation();
  @override
  void cancelPending() {
    _requests.cancel();
    _requests = RequestCancellation();
  }

  @override
  String get accountId => account.id;
  Future<dynamic> _api([
    String? action,
    Map<String, String> extra = const {},
    RequestCancellation? cancellation,
  ]) async {
    final uri = account.endpoint('player_api.php', {
      'username': account.username,
      'password': account.password,
      if (action != null) 'action': action,
      ...extra,
    });
    final bytes = await http.get(uri, cancellation: cancellation ?? _requests);
    try {
      return jsonDecode(utf8.decode(bytes));
    } catch (_) {
      throw const AppFailure('The provider returned malformed data.');
    }
  }

  Future<void> authenticate([RequestCancellation? cancellation]) async {
    final j = await _api(null, const {}, cancellation);
    if (j is! Map || j['user_info'] is! Map)
      throw const AppFailure('Invalid account response.');
    final info = j['user_info'] as Map;
    final status = '${info['status']}'.toLowerCase();
    if ((info['auth'] != true && '${info['auth']}' != '1') ||
        (status != 'active' && status != 'null')) {
      throw const AppFailure(
        'Account inactive, expired, or credentials incorrect.',
      );
    }
    final expires = int.tryParse('${info['exp_date']}');
    if (expires != null &&
        expires > 0 &&
        expires * 1000 < DateTime.now().millisecondsSinceEpoch) {
      throw const AppFailure('This account has expired.');
    }
  }

  @override
  Future<List<Channel>> channels() async {
    final cancellation = _requests;
    await authenticate(cancellation);
    dynamic categories;
    try {
      categories = await _api('get_live_categories', const {}, cancellation);
    } catch (_) {
      if (cancellation.cancelled) rethrow;
      // Categories are optional; channel retrieval can still succeed.
    }
    final names = <String, String>{};
    if (categories is List) {
      for (final c in categories.whereType<Map>()) {
        names['${c['category_id']}'] = '${c['category_name'] ?? 'Other'}';
      }
    }
    final rows = await _api('get_live_streams', const {}, cancellation);
    if (rows is! List)
      throw const AppFailure('The provider returned an invalid channel list.');
    final result = <String, Channel>{};
    for (final c in rows.whereType<Map>()) {
      final id = '${c['stream_id'] ?? ''}';
      if (!RegExp(r'^\d+$').hasMatch(id)) continue;
      result[id] = Channel(
        id: '$accountId:$id',
        streamId: id,
        name: '${c['name'] ?? 'Unnamed channel'}',
        category: names['${c['category_id']}'] ?? 'Other',
        epgId: '${c['epg_channel_id'] ?? ''}',
        logoUrl: '${c['stream_icon'] ?? ''}',
      );
    }
    return result.values.toList();
  }

  @override
  Future<Uri> stream(Channel channel) async {
    if (!channel.id.startsWith('$accountId:'))
      throw const AppFailure('Channel belongs to another account.');
    // Uri pathSegments encodes reserved characters in both credentials.
    return account.base.replace(
      pathSegments: [
        ...account.base.pathSegments.where((s) => s.isNotEmpty),
        'live',
        account.username,
        account.password,
        '${channel.streamId}.${account.format}',
      ],
    );
  }

  @override
  Future<List<Program>> guide(Channel channel) async {
    final data = await _api('get_short_epg', {
      'stream_id': channel.streamId,
      'limit': '20',
    });
    if (data is! Map || data['epg_listings'] is! List) {
      throw const AppFailure('The provider did not return a usable guide.');
    }
    String decode(Object? v) {
      try {
        return utf8.decode(base64.decode('$v'));
      } catch (_) {
        return '${v ?? ''}';
      }
    }

    final result = <Program>[];
    for (final row in (data['epg_listings'] as List).whereType<Map>()) {
      // Numeric epoch values are unambiguous; timezone-less provider strings are rejected.
      final a = int.tryParse('${row['start_timestamp']}');
      final b = int.tryParse(
        '${row['stop_timestamp'] ?? row['end_timestamp']}',
      );
      if (a == null || b == null || b <= a) continue;
      result.add(
        Program(
          channelId: channel.epgId,
          title: decode(row['title']),
          description: decode(row['description']),
          source: 'provider',
          start: DateTime.fromMillisecondsSinceEpoch(a * 1000, isUtc: true),
          end: DateTime.fromMillisecondsSinceEpoch(b * 1000, isUtc: true),
        ),
      );
    }
    if ((data['epg_listings'] as List).isNotEmpty && result.isEmpty) {
      throw const AppFailure(
        'The provider guide has no usable timestamps. Try an XMLTV source.',
      );
    }
    return result;
  }
}

class MockProvider implements ChannelProvider {
  MockProvider({DateTime Function()? clock, this.media = ''})
    : clock = clock ?? DateTime.now;
  final DateTime Function() clock;
  final String media;
  @override
  String get accountId => 'demo';
  @override
  void cancelPending() {}
  @override
  Future<List<Channel>> channels() async => List.generate(
    48,
    (i) => Channel(
      id: 'demo:$i',
      name: '${['North', 'Atlas', 'Studio', 'Field'][i % 4]} ${i + 1}',
      category: ['News', 'Culture', 'Cinema', 'Sport'][i % 4],
      streamId: '$i',
      epgId: 'demo.$i',
    ),
  );
  @override
  Future<Uri> stream(Channel channel) async {
    if (media.isEmpty)
      throw const AppFailure(
        'Demo video is not configured. Connect an account in Settings to watch live television.',
      );
    return Uri.parse(media);
  }

  @override
  Future<List<Program>> guide(Channel channel) async {
    final now = clock().toUtc();
    final start = DateTime.utc(now.year, now.month, now.day, now.hour);
    return List.generate(
      12,
      (i) => Program(
        channelId: channel.epgId,
        title: ['The daily edition', 'A wider world', 'In conversation'][i % 3],
        start: start.add(Duration(hours: i - 1)),
        end: start.add(Duration(hours: i)),
        source: 'provider',
        description: 'Synthetic guide data for ${channel.name}.',
      ),
    );
  }
}
