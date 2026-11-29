import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../core/models.dart';
import '../../core/network.dart';

// Only visible rows request artwork. URLs/bytes stay in memory; errors never
// expose a provider URL. Bound network work and the compressed LRU cache.
class ChannelArtwork {
  ChannelArtwork(this.http);
  final BoundedHttp http;
  final _cache = LinkedHashMap<String, Uint8List>();
  final _queue = Queue<_ArtworkRequest>();
  int _active = 0;
  Future<Uint8List?> load(
    String value,
    bool allowHttp,
    RequestCancellation cancel,
  ) async {
    Uri uri;
    try {
      uri = safeUrl(value, allowHttp: allowHttp);
    } catch (_) {
      return null;
    }
    final cached = _cache.remove(value);
    if (cached != null) {
      _cache[value] = cached;
      return cached;
    }
    if (_queue.length >= 32 || cancel.cancelled) return null;
    final request = _ArtworkRequest(uri, cancel);
    _queue.add(request);
    unawaited(
      cancel.future.then((_) {
        if (_queue.remove(request) && !request.done.isCompleted)
          request.done.complete(null);
      }),
    );
    _drain();
    return request.done.future;
  }

  void _drain() {
    while (_active < 4 && _queue.isNotEmpty) {
      final request = _queue.removeFirst();
      _active++;
      unawaited(_fetch(request));
    }
  }

  Future<void> _fetch(_ArtworkRequest request) async {
    Uint8List? result;
    try {
      final bytes = await http.get(
        request.uri,
        limit: 512 * 1024,
        cancellation: request.cancel,
        attempts: 1,
        timeout: const Duration(seconds: 5),
      );
      if (!request.cancel.cancelled) {
        result = Uint8List.fromList(bytes);
        _cache[request.uri.toString()] = result;
        while (_cache.length > 128) {
          _cache.remove(_cache.keys.first);
        }
      }
    } catch (_) {
      /* Artwork is optional; keep the initials fallback. */
    }
    request.done.complete(result);
    _active--;
    _drain();
  }
}

class _ArtworkRequest {
  _ArtworkRequest(this.uri, this.cancel);
  final Uri uri;
  final RequestCancellation cancel;
  final done = Completer<Uint8List?>();
}

class ChannelLogo extends StatefulWidget {
  const ChannelLogo({
    super.key,
    required this.channel,
    required this.artwork,
    required this.allowHttp,
  });
  final Channel channel;
  final ChannelArtwork artwork;
  final bool allowHttp;
  @override
  State<ChannelLogo> createState() => _ChannelLogoState();
}

class _ChannelLogoState extends State<ChannelLogo> {
  RequestCancellation? _cancel;
  Uint8List? _bytes;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ChannelLogo old) {
    super.didUpdateWidget(old);
    if (old.channel.logoUrl != widget.channel.logoUrl ||
        old.allowHttp != widget.allowHttp)
      _load();
  }

  void _load() {
    _cancel?.cancel();
    _bytes = null;
    if (widget.channel.logoUrl.isEmpty) return;
    final cancel = _cancel = RequestCancellation();
    unawaited(
      widget.artwork
          .load(widget.channel.logoUrl, widget.allowHttp, cancel)
          .then((bytes) {
            if (mounted && !cancel.cancelled) setState(() => _bytes = bytes);
          }),
    );
  }

  @override
  void dispose() {
    _cancel?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.channel.name;
    final fallback = Center(
      child: Text(
        name.characters.take(2).toString().toUpperCase(),
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
    );
    return Container(
      width: 56,
      height: 40,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: _bytes == null
          ? fallback
          : Padding(
              padding: const EdgeInsets.all(4),
              child: Image(
                image: ResizeImage(
                  MemoryImage(_bytes!),
                  width: 96,
                  height: 96,
                  policy: ResizeImagePolicy.fit,
                ),
                fit: BoxFit.contain,
                filterQuality: FilterQuality.medium,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => fallback,
              ),
            ),
    );
  }
}
