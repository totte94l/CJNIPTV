import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../core/models.dart';
import '../core/network.dart';
import '../core/storage.dart';
import '../features/accounts/provider.dart';
import '../features/epg/xmltv.dart';
import '../features/playback/coordinator.dart';
import '../features/search/search_index.dart';
import '../features/themes/theme_controller.dart';

enum GuideStatus { queued, loading, ready, empty, failed }

class AppState extends ChangeNotifier {
  AppState({
    required this.store,
    required this.vault,
    required this.http,
    required this.playback,
    required this.provider,
    DateTime Function()? clock,
  }) : clock = clock ?? DateTime.now,
       themes = ThemeController(store);
  final LocalStore store;
  final ThemeController themes;
  final SecretStore vault;
  final BoundedHttp http;
  final PlaybackCoordinator playback;
  final DateTime Function() clock;
  ChannelProvider provider;
  List<Channel> channels = [];
  final Map<String, List<Program>> providerGuide = {};
  final Map<String, GuideStatus> guideStatus = {};
  final _guideQueue = Queue<Channel>();
  final _guidePriority = <String>{};
  Timer? _guideUpdates;
  Timer? _guideSearch;
  int guideCompleted = 0, guideTotal = 0;
  String? selectedList;
  Map<String, dynamic> get channelLists => Map<String, dynamic>.from(
    store.data['lists:${provider.accountId}'] as Map? ?? {},
  );
  List<String> listMembers(String id) =>
      List<String>.from((channelLists[id] as Map?)?['channels'] as List? ?? []);
  String listName(String id) =>
      (channelLists[id] as Map?)?['name'] as String? ?? 'Channel list';
  Future<void> saveList(String id, String name, List<String> members) async {
    if (name.trim().isEmpty)
      throw const AppFailure('Give your channel list a name.');
    final key = 'lists:${provider.accountId}';
    final previous = store.data[key];
    store.data[key] = channelLists
      ..[id] = {'name': name.trim(), 'channels': members.toSet().toList()};
    try {
      await store.save();
    } catch (_) {
      if (previous == null) {
        store.data.remove(key);
      } else {
        store.data[key] = previous;
      }
      rethrow;
    }
    _notify();
  }

  Future<void> deleteList(String id) async {
    final key = 'lists:${provider.accountId}';
    final previous = store.data[key];
    store.data[key] = channelLists..remove(id);
    try {
      await store.save();
    } catch (_) {
      store.data[key] = previous;
      rethrow;
    }
    if (selectedList == id) selectedList = null;
    _notify();
  }

  void selectList(String? id) {
    selectedList = id;
    category = 'All';
    _notify();
  }

  String guideLabel(Channel c) {
    final status = guideStatus[c.id];
    final available = guide(c).any((p) => p.end.isAfter(clock().toUtc()));
    if (available) {
      return status == GuideStatus.loading || status == GuideStatus.queued
          ? 'Saved guide · updating…'
          : status == GuideStatus.failed
          ? 'Saved guide · update failed'
          : 'Guide available';
    }
    return switch (status) {
      GuideStatus.queued => 'Guide queued · loading soon',
      GuideStatus.loading => 'Loading guide…',
      GuideStatus.empty =>
        'Provider has no upcoming listings · import XMLTV in Settings',
      GuideStatus.failed => 'Guide request failed · retry or import XMLTV',
      GuideStatus.ready => 'No upcoming listings · check guide mapping',
      null => 'Guide not loaded · retry or import XMLTV',
    };
  }

  String get guideProgress => guideCompleted < guideTotal
      ? 'Loading provider guide · $guideCompleted / $guideTotal channels checked'
      : 'Provider guide checked · $guideCompleted channels. Missing listings? Add XMLTV in Settings.';
  // Promoting visible/playing rows changes metadata priority only, never playback.
  void prioritizeGuide(Channel c) {
    if (guideStatus[c.id] == GuideStatus.queued && _guidePriority.add(c.id)) {
      _guideQueue.addFirst(c);
    }
  }

  void _publishGuide() {
    _guideUpdates ??= Timer(const Duration(milliseconds: 200), () {
      _guideUpdates = null;
      _searchIndex = null;
      if (query.trim().isNotEmpty) {
        _guideSearch ??= Timer(const Duration(seconds: 2), () {
          _guideSearch = null;
          if (_alive) _invalidateSearch();
        });
      }
      _notify();
    });
  }

  Future<void> retryGuide(Channel c) async {
    if (guideStatus[c.id] == GuideStatus.loading) return;
    final epoch = _epoch;
    final wasQueued = guideStatus[c.id] == GuideStatus.queued;
    guideStatus[c.id] = GuideStatus.loading;
    _notify();
    await _fetchGuide(c, provider, epoch);
    if (epoch == _epoch) {
      if (wasQueued) guideCompleted++;
      await store.save();
      _invalidateSearch();
      _notify();
    }
  }

  Future<void> _fetchGuide(
    Channel c,
    ChannelProvider current,
    int epoch,
  ) async {
    try {
      final result = await current.guide(c);
      if (epoch != _epoch) return;
      providerGuide[c.id] = result;
      store.data['epg:${c.id}'] = result.map((p) => p.toJson()).toList();
      guideStatus[c.id] = result.isEmpty
          ? GuideStatus.empty
          : GuideStatus.ready;
    } catch (_) {
      if (epoch == _epoch) guideStatus[c.id] = GuideStatus.failed;
    }
  }

  final Map<String, GuideData> external = {};
  final Map<String, String> sourceErrors = {};
  final Set<String> refreshingSources = {};
  final Map<String, RequestCancellation> _sourceRequests = {};
  String section = 'Channels', query = '', category = 'All';
  String? message;
  bool busy = false;
  int _epoch = 0;
  Timer? _timer;
  Timer? _searchTimer;
  int _searchGeneration = 0;
  List<SearchRow>? _searchIndex;
  Set<String>? _searchMatches;
  bool searching = false;
  bool _alive = true;
  void _notify() {
    if (_alive) notifyListeners();
  }

  Map<String, dynamic> get sources =>
      Map<String, dynamic>.from(store.data['sources'] as Map? ?? {});
  Map<String, String> get mappings =>
      Map<String, String>.from(store.data['mappings'] as Map? ?? {});
  bool get demo => provider is MockProvider;
  Future<void> start() async {
    String? startupWarning;
    final active = store.data['account'] as String?;
    if (active != null) {
      try {
        final secret = await vault.read('account:$active');
        if (secret == null)
          throw const AppFailure(
            'Reconnect your account: secure credentials are unavailable.',
          );
        provider = XtreamProvider(XtreamAccount.restore(secret), http);
      } catch (_) {
        startupWarning =
            'Account credentials unavailable. Demo mode is active; reconnect in Settings.';
      }
    }
    final cache = store.data['cache:${provider.accountId}'] as List?;
    if (cache != null) {
      try {
        channels = cache
            .map((c) => Channel.fromJson(Map<String, dynamic>.from(c as Map)))
            .toList();
      } catch (_) {}
    }
    for (final entry in sources.entries) {
      try {
        final j = entry.value as Map;
        final cached = store.data['guide:${entry.key}'];
        if (j['enabled'] != false && cached is Map)
          external[entry.key] = await restoreGuideAsync(
            Map<String, dynamic>.from(cached),
          );
      } catch (_) {
        sourceErrors[entry.key] =
            'Cached guide could not be read. Refresh this source.';
      }
    }
    await refresh();
    if (!_alive) return;
    if (startupWarning != null) {
      message = startupWarning;
      _notify();
    }
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      _invalidateSearch();
      _notify();
      unawaited(refreshDue());
    });
    unawaited(refreshDue());
  }

  Future<void> refresh() async {
    provider.cancelPending();
    final epoch = ++_epoch;
    final current = provider;
    busy = true;
    _notify();
    try {
      final loaded = await current.channels();
      if (epoch != _epoch) return;
      channels = loaded;
      store.data['cache:${current.accountId}'] = loaded
          .map((c) => c.toJson())
          .toList();
      await store.save();
      message = loaded.isEmpty ? 'This account has no live channels.' : null;
      providerGuide.clear();
      _invalidateSearch();
      unawaited(_loadGuide(loaded, current, epoch));
    } catch (error) {
      if (epoch == _epoch)
        message = error is AppFailure
            ? '${error.message} Saved channels remain available.'
            : 'Refresh failed. Check account/network in Settings. Saved channels remain available.';
    } finally {
      if (epoch == _epoch) {
        busy = false;
        _notify();
      }
    }
  }

  Future<void> _loadGuide(
    List<Channel> list,
    ChannelProvider current,
    int epoch,
  ) async {
    _guideQueue.clear();
    _guidePriority.clear();
    guideStatus.clear();
    guideCompleted = 0;
    guideTotal = list.length;
    for (final c in list) {
      guideStatus[c.id] = GuideStatus.queued;
    }
    _guideQueue.addAll(list);
    final playing = playback.channel;
    if (playing != null) prioritizeGuide(playing);
    await Future.wait(
      List.generate(4, (_) async {
        while (_guideQueue.isNotEmpty && epoch == _epoch) {
          final c = _guideQueue.removeFirst();
          if (guideStatus[c.id] != GuideStatus.queued) continue;
          guideStatus[c.id] = GuideStatus.loading;
          _publishGuide();
          await _fetchGuide(c, current, epoch);
          if (epoch != _epoch) return;
          guideCompleted++;
          _publishGuide();
        }
      }),
    );
    if (epoch == _epoch) {
      try {
        await store.save();
      } catch (_) {
        message = 'Guide cache could not be saved. Check disk space and retry.';
      }
      _invalidateSearch();
      _notify();
    }
  }

  void navigate(String value) {
    section = value;
    _notify();
  }

  void search(String value) {
    query = value;
    _searchTimer?.cancel();
    final generation = ++_searchGeneration;
    _searchMatches = null;
    searching = value.trim().isNotEmpty;
    if (searching) {
      _searchTimer = Timer(const Duration(milliseconds: 180), () {
        unawaited(_performSearch(value, generation));
      });
    }
    _notify();
  }

  void _invalidateSearch() {
    _searchIndex = null;
    if (query.trim().isNotEmpty) search(query);
  }

  Future<void> _performSearch(String value, int generation) async {
    try {
      final snapshot = (
        channels: List<Channel>.of(channels),
        provider: Map<String, List<Program>>.of(providerGuide),
        cached: <String, dynamic>{
          for (final c in channels)
            if (store.data['epg:${c.id}'] != null)
              c.id: store.data['epg:${c.id}'],
        },
        external: Map<String, GuideData>.of(external),
        mappings: mappings,
        now: clock().toUtc(),
      );
      final index = _searchIndex ?? await buildSearchIndexAsync(snapshot);
      if (!_alive || generation != _searchGeneration) return;
      _searchIndex = index;
      final matches = await findMatchesAsync(index, value);
      if (!_alive || generation != _searchGeneration) return;
      _searchMatches = matches.toSet();
    } catch (_) {
      if (!_alive || generation != _searchGeneration) return;
      message = 'Search could not complete. Try again.';
      _searchMatches = {};
    }
    searching = false;
    _notify();
  }

  void filter(String value) {
    category = value;
    _notify();
  }

  List<Channel>? _categoryChannels;
  List<String> _categories = const ['All'];
  List<String> get categories {
    if (!identical(_categoryChannels, channels)) {
      _categoryChannels = channels;
      _categories = [
        'All',
        ...(channels.map((c) => c.category).toSet().toList()..sort()),
      ];
    }
    return _categories;
  }

  List<Channel> get visible {
    final favorites = store.favorites;
    final members = selectedList == null ? null : listMembers(selectedList!);
    final membership = members?.toSet();
    final result = channels.where((c) {
      if (section == 'Favorites' && !favorites.contains(c.id)) return false;
      if (membership != null && !membership.contains(c.id)) return false;
      if (category != 'All' && category != c.category) return false;
      return query.trim().isEmpty || (_searchMatches?.contains(c.id) ?? false);
    }).toList();
    if (members != null) {
      final order = {for (var i = 0; i < members.length; i++) members[i]: i};
      result.sort((a, b) => order[a.id]!.compareTo(order[b.id]!));
    }
    return result;
  }

  List<Program> guide(Channel c) {
    var p = providerGuide[c.id];
    if (p == null) {
      final cache = store.data['epg:${c.id}'] as List?;
      try {
        p = cache
            ?.map((j) => Program.fromJson(Map<String, dynamic>.from(j as Map)))
            .toList();
        if (p != null) providerGuide[c.id] = p;
      } catch (_) {}
    }
    return resolveGuide(c, p ?? [], external, mappings, clock().toUtc())
      ..sort((a, b) => a.start.compareTo(b.start));
  }

  Future<void> favorite(Channel c) async {
    await store.favorite(c.id);
    _notify();
  }

  Future<void> watch(Channel c) {
    prioritizeGuide(c);
    return playback.tune(c, provider.stream);
  }

  Future<void> connect(XtreamAccount account) async {
    final next = XtreamProvider(account, http);
    final result = await next
        .channels(); // Do not destroy a working account on failed auth.
    await vault.write('account:${account.id}', account.serialize());
    provider.cancelPending();
    final previous = store.data['account'] as String?;
    await playback.stop();
    ++_epoch;
    provider = next;
    channels = result;
    providerGuide.clear();
    category = 'All';
    selectedList = null;
    search('');
    _invalidateSearch();
    store.data['account'] = account.id;
    store.data['cache:${account.id}'] = result.map((c) => c.toJson()).toList();
    await store.save();
    if (previous != null && previous != account.id)
      await vault.delete('account:$previous');
    message = null;
    _notify();
    unawaited(_loadGuide(channels, next, _epoch));
  }

  Future<void> removeAccount() async {
    provider.cancelPending();
    final id = store.data['account'] as String? ?? provider.accountId;
    final active = store.data['account'] as String?;
    if (playback.channel?.id.startsWith('$id:') ?? false) await playback.stop();
    ++_epoch;
    if (active != null) await vault.delete('account:$active');
    store.data.remove('account');
    store.data.remove('cache:$id');
    store.data.remove('lists:$id');
    store.data.removeWhere((key, _) => key.startsWith('epg:$id:'));
    store.data['favorites'] = store.favorites
        .where((c) => !c.startsWith('$id:'))
        .toList();
    store.data['mappings'] = mappings
      ..removeWhere((key, _) => key.startsWith('$id:'));
    providerGuide.clear();
    provider = MockProvider(
      clock: clock,
      media: const String.fromEnvironment('TEST_MEDIA'),
    );
    category = 'All';
    selectedList = null;
    search('');
    _invalidateSearch();
    await store.save();
    await refresh();
  }

  Future<void> mapChannel(Channel c, String? value) async {
    final m = mappings;
    if (value == null) {
      m.remove(c.id);
    } else {
      m[c.id] = value;
    }
    store.data['mappings'] = m;
    await store.save();
    _invalidateSearch();
    _notify();
  }

  Future<void> addSource(
    String name,
    String location, {
    bool file = false,
    bool allowHttp = false,
  }) async {
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    if (!file) safeUrl(location, allowHttp: allowHttp);
    final config = {
      'name': name.trim().isEmpty ? 'Guide' : name.trim(),
      'file': file,
      'enabled': true,
      'hours': 24,
      'updated': null,
    };
    // URL/path can contain private access tokens: keep it entirely in the vault.
    await vault.write('source:$id', location);
    store.data['sources'] = sources..[id] = config;
    await store.save();
    _notify();
    await refreshSource(id);
  }

  Future<void> refreshSource(String id) async {
    if (!refreshingSources.add(id)) return;
    final cancellation = RequestCancellation();
    _sourceRequests[id] = cancellation;
    sourceErrors.remove(id);
    _notify();
    try {
      final config = sources[id] as Map?;
      if (config == null) return;
      final location = await vault.read('source:$id');
      if (location == null)
        throw const AppFailure(
          'Source credentials unavailable. Re-add this source.',
        );
      List<int> bytes;
      if (config['file'] == true) {
        final f = File(location);
        if (await f.length() > maxInput)
          throw const AppFailure('File exceeds 16 MiB.');
        bytes = <int>[];
        await for (final chunk in f.openRead().timeout(
          const Duration(seconds: 15),
        )) {
          if (cancellation.cancelled)
            throw const AppFailure('Import cancelled.');
          if (bytes.length + chunk.length > maxInput) {
            throw const AppFailure('File exceeds 16 MiB.');
          }
          bytes.addAll(chunk);
        }
      } else {
        bytes = await http.get(
          safeUrl(location, allowHttp: location.startsWith('http:')),
          limit: maxInput,
          cancellation: cancellation,
        );
      }
      final parsed = await importXmltv(
        bytes,
        id,
        clock().toUtc(),
        cancellation: cancellation.future,
      );
      // Removal/disable while a request is running must not resurrect it.
      final latest = sources;
      if (!latest.containsKey(id)) return;
      final updated = Map<String, dynamic>.from(latest[id] as Map);
      updated['updated'] = clock().toUtc().toIso8601String();
      latest[id] = updated;
      final oldSources = store.data['sources'];
      final oldGuide = store.data['guide:$id'];
      final replacement = parsed.toJson();
      store.data['sources'] = latest;
      store.data['guide:$id'] = replacement;
      try {
        await store.save();
      } catch (_) {
        // Revert this failed snapshot without overwriting a concurrent removal
        // or a newer configuration change.
        if (identical(store.data['sources'], latest))
          store.data['sources'] = oldSources;
        if (identical(store.data['guide:$id'], replacement)) {
          if (oldGuide == null) {
            store.data.remove('guide:$id');
          } else {
            store.data['guide:$id'] = oldGuide;
          }
        }
        rethrow;
      }
      if (sources.containsKey(id) && (sources[id] as Map)['enabled'] != false) {
        external[id] = parsed;
      }
      _invalidateSearch();
    } catch (_) {
      if (sources.containsKey(id))
        sourceErrors[id] =
            'Refresh failed. Check location, permissions, XML and size. Previous guide retained.';
    } finally {
      cancellation.cancel();
      _sourceRequests.remove(id);
      refreshingSources.remove(id);
      _notify();
    }
  }

  Future<void> configureSource(
    String id, {
    String? name,
    bool? enabled,
    int? hours,
  }) async {
    final s = sources;
    final j = Map<String, dynamic>.from(s[id] as Map);
    if (name != null && name.trim().isNotEmpty) j['name'] = name.trim();
    if (hours != null) j['hours'] = hours.clamp(1, 168);
    if (enabled != null) j['enabled'] = enabled;
    s[id] = j;
    store.data['sources'] = s;
    if (j['enabled'] == false) {
      external.remove(id);
    } else if (store.data['guide:$id'] is Map) {
      final restored = await restoreGuideAsync(
        Map<String, dynamic>.from(store.data['guide:$id'] as Map),
      );
      if ((sources[id] as Map?)?['enabled'] != false &&
          sources.containsKey(id)) {
        external[id] = restored;
      }
    }
    await store.save();
    _invalidateSearch();
    _notify();
  }

  Future<void> removeSource(String id) async {
    _sourceRequests[id]?.cancel();
    await vault.delete('source:$id');
    store.data['sources'] = sources..remove(id);
    store.data.remove('guide:$id');
    store.data['mappings'] = mappings
      ..removeWhere((_, v) => v.startsWith('$id|'));
    external.remove(id);
    sourceErrors.remove(id);
    await store.save();
    _invalidateSearch();
    _notify();
  }

  Future<void> refreshDue() async {
    for (final entry in sources.entries) {
      final c = entry.value as Map;
      final last = DateTime.tryParse('${c['updated']}');
      if (c['enabled'] != false &&
          (last == null ||
              clock().difference(last).inHours >= (c['hours'] as int? ?? 24))) {
        await refreshSource(entry.key);
      }
    }
  }

  @override
  void dispose() {
    provider.cancelPending();
    for (final request in _sourceRequests.values) {
      request.cancel();
    }
    _alive = false;
    themes.dispose();
    ++_epoch;
    _guideUpdates?.cancel();
    _guideSearch?.cancel();
    _timer?.cancel();
    _searchTimer?.cancel();
    ++_searchGeneration;
    super.dispose();
  }
}
