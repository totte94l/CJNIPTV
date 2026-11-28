import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:cjn_iptv/core/models.dart';
import 'package:cjn_iptv/core/network.dart';
import 'package:cjn_iptv/features/accounts/provider.dart';

void main() {
  XtreamAccount account() =>
      XtreamAccount('https://example.invalid:8443/prefix/', 'user @', 'p/a?ss');
  test(
    'prefix, port, credential encoding, heterogeneous IDs and provider EPG',
    () async {
      final client = MockClient((request) async {
        expect(request.url.path, '/prefix/player_api.php');
        expect(request.url.port, 8443);
        final action = request.url.queryParameters['action'];
        expect(request.url.queryParameters['password'], 'p/a?ss');
        final Object payload = switch (action) {
          'get_live_categories' => [
            {'category_id': 7, 'category_name': 'News'},
          ],
          'get_live_streams' => [
            {
              'stream_id': '11',
              'name': 'Synthetic',
              'category_id': '7',
              'epg_channel_id': 'station',
              'stream_icon': 'https://example.invalid/logo.png?token=synthetic',
            },
          ],
          'get_short_epg' => {
            'epg_listings': [
              {
                'title': base64.encode(utf8.encode('Program')),
                'start_timestamp': '1700000000',
                'stop_timestamp': 1700003600,
              },
            ],
          },
          _ => {
            'user_info': {'auth': '1', 'status': 'Active', 'exp_date': null},
          },
        };
        return http.Response(jsonEncode(payload), 200);
      });
      final provider = XtreamProvider(account(), BoundedHttp(client));
      final channels = await provider.channels();
      expect(channels.single.category, 'News');
      expect(channels.single.logoUrl, contains('logo.png'));
      expect(jsonEncode(channels.single.toJson()), isNot(contains('token')));
      expect(Channel.fromJson(channels.single.toJson()).logoUrl, isEmpty);
      expect(channels.single.id, startsWith('${account().id}:'));
      final uri = await provider.stream(channels.single);
      expect(uri.pathSegments, ['prefix', 'live', 'user @', 'p/a?ss', '11.ts']);
      expect((await provider.guide(channels.single)).single.title, 'Program');
      client.close();
    },
  );
  test('equivalent trailing slashes share an account identity', () {
    expect(
      XtreamAccount('https://example.invalid/prefix/', 'u', 'p').id,
      XtreamAccount('https://example.invalid/prefix', 'u', 'p').id,
    );
  });
  test(
    'invalid auth and malformed responses produce sanitized failures',
    () async {
      for (final body in [
        '<html>private backend data</html>',
        '{"user_info":{"auth":0,"status":"Expired"}}',
      ]) {
        final client = MockClient((_) async => http.Response(body, 200));
        final p = XtreamProvider(account(), BoundedHttp(client));
        await expectLater(p.authenticate(), throwsA(isA<AppFailure>()));
        client.close();
      }
    },
  );
  test('HTTP needs explicit consent; unsafe URL forms rejected', () {
    expect(
      () => XtreamAccount('http://example.invalid', 'a', 'b'),
      throwsA(isA<AppFailure>()),
    );
    expect(
      XtreamAccount(
        'http://example.invalid',
        'a',
        'b',
        allowHttp: true,
      ).base.scheme,
      'http',
    );
    for (final url in [
      'file:///tmp/list',
      'https://secret@example.invalid',
      'https://example.invalid?token=a',
    ]) {
      expect(() => XtreamAccount(url, 'a', 'b'), throwsA(isA<AppFailure>()));
    }
  });
  test(
    'redirect is rejected instead of leaking credentials or downgrading TLS',
    () async {
      final client = MockClient(
        (_) async => http.Response(
          '',
          302,
          headers: {'location': 'http://example.invalid'},
        ),
      );
      await expectLater(
        BoundedHttp(client).get(Uri.parse('https://example.invalid')),
        throwsA(isA<AppFailure>()),
      );
      client.close();
    },
  );
}
