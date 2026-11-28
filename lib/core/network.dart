import 'dart:async';
import 'package:http/http.dart' as http;
import 'models.dart';

class RequestCancellation {
  final _done = Completer<void>();
  Future<void> get future => _done.future;
  bool get cancelled => _done.isCompleted;
  void cancel() {
    if (!_done.isCompleted) _done.complete();
  }
}

class BoundedHttp {
  BoundedHttp(this.client);
  final http.Client client;
  Future<List<int>> get(
    Uri uri, {
    int limit = 16 * 1024 * 1024,
    RequestCancellation? cancellation,
  }) async {
    // No redirects: prevents scheme downgrade and credential forwarding.
    for (var attempt = 0; attempt < 3; attempt++) {
      final deadline = RequestCancellation();
      final timer = Timer(const Duration(seconds: 45), deadline.cancel);
      try {
        if (cancellation?.cancelled ?? false)
          throw const AppFailure('Request cancelled.');
        final request = http.AbortableRequest(
          'GET',
          uri,
          abortTrigger: Future.any([
            deadline.future,
            if (cancellation != null) cancellation.future,
          ]),
        )..followRedirects = false;
        final response = await client
            .send(request)
            .timeout(const Duration(seconds: 15));
        if (response.statusCode == 401 || response.statusCode == 403) {
          throw const AppFailure(
            'Access denied. Check your account or source credentials.',
          );
        }
        if (response.statusCode >= 500 && attempt < 2) {
          deadline.cancel();
          await Future<void>.delayed(
            Duration(milliseconds: 250 * (1 << attempt)),
          );
          continue;
        }
        if (response.statusCode != 200) {
          throw const AppFailure(
            'The server did not provide usable data. Redirects are not followed.',
          );
        }
        final result = <int>[];
        await for (final chunk in response.stream.timeout(
          const Duration(seconds: 15),
        )) {
          if (result.length + chunk.length > limit)
            throw const AppFailure('Download exceeds the import limit.');
          result.addAll(chunk);
        }
        return result;
      } on AppFailure {
        rethrow;
      } catch (_) {
        if (cancellation?.cancelled ?? false)
          throw const AppFailure('Request cancelled.');
        if (attempt == 2)
          throw const AppFailure(
            'Connection failed. Check your network and retry.',
          );
        await Future<void>.delayed(
          Duration(milliseconds: 250 * (1 << attempt)),
        );
      } finally {
        timer.cancel();
        deadline.cancel();
      }
    }
    throw const AppFailure('Connection failed.');
  }
}
