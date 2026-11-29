import 'dart:async';
import 'dart:math' as math;
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/models.dart';
import '../features/accounts/provider.dart';
import '../features/channels/artwork.dart';
import '../features/channels/channel_lists.dart';
import '../features/channels/stable_channel_list.dart';
import '../features/channels/tv_channel_focus.dart';
import '../features/playback/diagnostics.dart';
import '../features/themes/theme_definition.dart';
import '../features/themes/theme_presets.dart';
import '../features/themes/theme_settings.dart';
import '../features/epg/xmltv.dart';
import '../features/playback/coordinator.dart';
import '../features/playback/player_chrome.dart';
import 'state.dart';
import 'managed_dialog.dart';
import 'tv_value_stepper.dart';

class TelevisionApp extends StatelessWidget {
  const TelevisionApp({
    super.key,
    required this.state,
    required this.video,
    this.tv = false,
  });
  final AppState state;
  final Widget video;
  final bool tv;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: state.themes,
    builder: (context, _) => MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'CJN · Live',
      theme: state.themes.active.material(tv: tv),
      // Avoid color interpolation hiding focus or creating low-contrast frames.
      themeAnimationDuration: Duration.zero,
      shortcuts: tv
          ? {
              ...WidgetsApp.defaultShortcuts,
              const SingleActivator(LogicalKeyboardKey.select):
                  const ActivateIntent(),
              const SingleActivator(LogicalKeyboardKey.gameButtonA):
                  const ActivateIntent(),
            }
          : null,
      builder: tv
          ? (context, child) => Shortcuts(
              shortcuts: const {
                SingleActivator(
                  LogicalKeyboardKey.arrowDown,
                ): DirectionalFocusIntent(
                  TraversalDirection.down,
                  ignoreTextFields: false,
                ),
                SingleActivator(
                  LogicalKeyboardKey.arrowUp,
                ): DirectionalFocusIntent(
                  TraversalDirection.up,
                  ignoreTextFields: false,
                ),
              },
              child: child!,
            )
          : null,
      home: LiveShell(state: state, video: video, tv: tv),
    ),
  );
}

class LiveShell extends StatefulWidget {
  const LiveShell({
    super.key,
    required this.state,
    required this.video,
    required this.tv,
  });
  final AppState state;
  final Widget video;
  final bool tv;
  @override
  State<LiveShell> createState() => _LiveShellState();
}

class _LiveShellState extends State<LiveShell> {
  AppState get s => widget.state;
  PlaybackCoordinator get p => s.playback;
  ThemeTokens get palette => themeTokens(context);
  Color get accent => palette.accent;
  final search = TextEditingController();
  final scopes = <String, FocusScopeNode>{};
  late final artwork = ChannelArtwork(s.http);
  Presentation _beforeFull = Presentation.split;
  final focusedChannel = <String, String>{};
  final guideOffset = ValueNotifier<double>(0);
  bool _atTvRoot = false;
  final _navigationFocus = <String, FocusNode>{};
  final _searchFocus = FocusNode(debugLabel: 'Search input');
  final _tvRows = <String, FocusNode>{};
  ScrollController? _channelScroll;
  double _channelExtent = 106;
  int _tvFocusGeneration = 0;
  String? _pendingTvChannel;
  bool _focusSearchResults = false;
  late String _observedSection = s.section;
  late Presentation _observedPresentation = p.presentation;

  @override
  void initState() {
    super.initState();
    s.addListener(_tvStateChanged);
    p.addListener(_tvPresentationChanged);
  }

  void _tvStateChanged() {
    if (!widget.tv) return;
    if (_observedSection != s.section) {
      _observedSection = s.section;
      _focusSearchResults = false;
      _focusTvNavigation();
    } else if (_focusSearchResults && !s.searching && s.visible.isNotEmpty) {
      _focusSearchResults = false;
      _focusTvChannel(0);
    }
  }

  void _tvPresentationChanged() {
    if (!widget.tv || _observedPresentation == p.presentation) return;
    _observedPresentation = p.presentation;
    if (p.presentation != Presentation.full) _focusTvContent();
  }

  void _focusTvNavigation() {
    ++_tvFocusGeneration;
    _pendingTvChannel = null;
    final current = _navigationFocus[s.section];
    if (current?.context != null && p.presentation != Presentation.full) {
      current!.requestFocus();
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && p.presentation != Presentation.full)
        _navigationFocus[s.section]?.requestFocus();
    });
  }

  void _focusTvContent() {
    final section = s.section;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          s.section != section ||
          p.presentation == Presentation.full)
        return;
      if (section == 'Search') {
        _searchFocus.requestFocus();
        return;
      }
      if (const ['Channels', 'Favorites', 'Guide'].contains(section) &&
          s.visible.isNotEmpty) {
        final index = s.visible.indexWhere(
          (c) => c.id == (focusedChannel[section] ?? s.rememberedChannelId),
        );
        _focusTvChannel(index < 0 ? 0 : index);
        return;
      }
      if (const ['Channels', 'Favorites', 'Guide'].contains(section)) {
        _focusTvNavigation();
        return;
      }
      final scope = scopes[section];
      if (scope?.context != null) {
        FocusTraversalGroup.of(
          scope!.context!,
        ).findFirstFocus(scope, ignoreCurrentFocus: true)?.requestFocus();
      }
    });
  }

  void _registerTvRow(String id, FocusNode node, bool attached) {
    if (attached) {
      _tvRows[id] = node;
    } else if (identical(_tvRows[id], node)) {
      _tvRows.remove(id);
    }
  }

  void _moveTvChannel(String from, int delta) {
    final list = s.visible;
    final current = list.indexWhere((c) => c.id == (_pendingTvChannel ?? from));
    if (current < 0) return;
    final target = current + delta;
    if (target < 0) {
      _focusTvNavigation();
    } else if (target < list.length) {
      _focusTvChannel(target);
    }
  }

  void _focusTvChannel(int index) {
    final list = s.visible;
    if (!widget.tv || index < 0 || index >= list.length) return;
    final id = list[index].id, section = s.section;
    final generation = ++_tvFocusGeneration;
    _pendingTvChannel = id;
    final controller = _channelScroll;
    if (controller != null && controller.hasClients) {
      final start = index * _channelExtent, end = (index + 1) * _channelExtent;
      final viewport = controller.position.viewportDimension;
      final offset = start < controller.offset
          ? start
          : end > controller.offset + viewport
          ? end - viewport
          : controller.offset;
      controller.jumpTo(offset.clamp(0.0, controller.position.maxScrollExtent));
    }
    void apply() {
      if (!mounted ||
          generation != _tvFocusGeneration ||
          s.section != section ||
          p.presentation == Presentation.full)
        return;
      final node = _tvRows[id];
      if (node != null && node.context != null) {
        _pendingTvChannel = null;
        node.requestFocus();
      }
    }

    // A remote can move past the currently built cache. Scroll first, then
    // focus the newly mounted target instead of falling into an empty scope.
    WidgetsBinding.instance.addPostFrameCallback((_) => apply());
    if (_tvRows[id]?.context != null) apply();
  }

  void _tvSearchSubmitted() {
    _focusSearchResults = true;
    if (!s.searching && s.visible.isNotEmpty) {
      _focusSearchResults = false;
      _focusTvChannel(0);
    }
  }

  @override
  void dispose() {
    s.removeListener(_tvStateChanged);
    p.removeListener(_tvPresentationChanged);
    for (final node in _navigationFocus.values) {
      node.dispose();
    }
    _searchFocus.dispose();
    search.dispose();
    guideOffset.dispose();
    for (final f in scopes.values) {
      f.dispose();
    }
    super.dispose();
  }

  void _toggleFull() {
    if (p.presentation == Presentation.full) {
      p.present(_beforeFull);
    } else {
      _beforeFull = p.presentation;
      p.present(Presentation.full);
    }
  }

  void dismiss() {
    if (p.presentation == Presentation.overlay) {
      _atTvRoot = widget.tv;
      p.present(Presentation.full);
    } else if (p.presentation == Presentation.full) {
      if (widget.tv && _atTvRoot) {
        unawaited(_confirmExit());
      } else {
        p.present(widget.tv ? Presentation.overlay : Presentation.split);
      }
    }
  }

  Future<void> _confirmExit() async {
    final exit = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Exit CJN Live?'),
        content: const Text('Playback will stop when you exit.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep watching'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Exit'),
          ),
        ],
      ),
    );
    if (exit == true && mounted) {
      await run(() async {
        await p.stop();
        await SystemNavigator.pop();
      });
    }
  }

  Future<void> run(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is AppFailure
                ? e.message
                : 'The operation could not complete. Check access and retry.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([s, p]),
    builder: (context, _) => LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth, height = box.maxHeight;
        final full = p.presentation == Presentation.full;
        final overlay = p.presentation == Presentation.overlay;
        final stacked = !widget.tv && width < 1100 && !full && !overlay;
        final side = widget.tv ? 112.0 : 88.0;
        final contentWidth = overlay
            ? math.min(width * .48, 650.0)
            : (stacked ? width - side : (width - side) * .51);
        final videoRect = full || overlay
            ? Rect.fromLTWH(0, 0, width, height)
            : stacked
            ? Rect.fromLTWH(
                side + 16,
                12,
                math.max(0, width - side - 32),
                math.max(
                  160,
                  math.min((width - side - 32) * .5625, height * .36),
                ),
              )
            : Rect.fromLTWH(
                side + contentWidth + 24,
                80,
                math.max(0, width - side - contentWidth - 48),
                math.max(150, (width - side - contentWidth - 48) * .5625),
              );
        return PopScope(
          canPop: !full && !overlay,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) dismiss();
          },
          child: Shortcuts(
            shortcuts: const {
              SingleActivator(LogicalKeyboardKey.escape): DismissIntent(),
            },
            child: Actions(
              actions: {
                DismissIntent: CallbackAction<DismissIntent>(
                  onInvoke: (_) {
                    dismiss();
                    return null;
                  },
                ),
              },
              child: Scaffold(
                body: SafeArea(
                  child: Stack(
                    children: [
                      // This stays the first child, at one stable tree location in every layout.
                      Positioned.fromRect(
                        rect: videoRect,
                        child: PlayerChrome(
                          enabled: !overlay || full,
                          fullScreen: full,
                          tv: widget.tv,
                          controls: (hide, firstControl) =>
                              _controls(hide, firstControl),
                          header: Row(
                            children: [
                              if (p.channel != null) _LiveBadge(phase: p.phase),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  p.channel?.name ?? 'CJN / LIVE',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                    backgroundColor: Colors.black87,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(
                              full || overlay ? 0 : palette.cornerRadius + 6,
                            ),
                            child: GestureDetector(
                              key: const ValueKey('player-surface'),
                              behavior: HitTestBehavior.opaque,
                              onDoubleTap: widget.tv ? null : _toggleFull,
                              child: ColoredBox(
                                color: Colors.black,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    widget.video,
                                    if (p.channel == null)
                                      Center(
                                        child: Padding(
                                          padding: const EdgeInsets.fromLTRB(
                                            16,
                                            32,
                                            16,
                                            60,
                                          ),
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                s.resumeChannel?.name ??
                                                    'Your next live moment',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .titleLarge
                                                    ?.copyWith(
                                                      color: Colors.white,
                                                    ),
                                              ),
                                              const SizedBox(height: 8),
                                              if (s.resumeChannel != null)
                                                FilledButton.icon(
                                                  onPressed: () => run(
                                                    () => s.watch(
                                                      s.resumeChannel!,
                                                    ),
                                                  ),
                                                  icon: const Icon(
                                                    Icons.play_arrow,
                                                  ),
                                                  label: const Text(
                                                    'Resume channel',
                                                  ),
                                                )
                                              else
                                                const Text(
                                                  'Choose a channel to begin',
                                                  style: TextStyle(
                                                    color: Colors.white70,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    if (p.phase == PlaybackPhase.connecting ||
                                        p.phase == PlaybackPhase.buffering ||
                                        p.phase == PlaybackPhase.recovering)
                                      const Center(
                                        child: CircularProgressIndicator(
                                          color: Colors.white,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (!full) ...[
                        if (!overlay)
                          Positioned(
                            left: 0,
                            top: 0,
                            bottom: 0,
                            width: side,
                            child: _navigation(),
                          ),
                        Positioned(
                          left: overlay ? null : side,
                          right: overlay ? 0 : null,
                          top: overlay
                              ? 16
                              : stacked
                              ? videoRect.bottom + 12
                              : 0,
                          bottom: overlay ? 16 : 0,
                          width: contentWidth,
                          child: Material(
                            color: palette.panel,
                            borderRadius: BorderRadius.circular(
                              overlay ? palette.cornerRadius + 8 : 0,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (overlay)
                                  SizedBox(
                                    height: 64,
                                    child: _navigation(horizontal: true),
                                  ),
                                _heading(),
                                if (s.busy || s.searching)
                                  const LinearProgressIndicator(minHeight: 2),
                                if (s.message != null)
                                  Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Text(
                                      s.message!,
                                      style: TextStyle(color: palette.warning),
                                    ),
                                  ),
                                Expanded(
                                  child: FocusScope(
                                    node: scopes.putIfAbsent(
                                      s.section,
                                      () => FocusScopeNode(
                                        debugLabel: 'Browsing ${s.section}',
                                        traversalEdgeBehavior:
                                            TraversalEdgeBehavior.parentScope,
                                        directionalTraversalEdgeBehavior:
                                            TraversalEdgeBehavior.parentScope,
                                      ),
                                    ),
                                    child: _content(),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                      if (overlay)
                        Positioned(
                          left: 20,
                          bottom: 20,
                          child: FilledButton.icon(
                            onPressed: dismiss,
                            icon: const Icon(Icons.close),
                            label: const Text('Close browsing'),
                          ),
                        ),
                      if (p.error != null)
                        Positioned(
                          left: videoRect.left + 12,
                          top: videoRect.top + 50,
                          width: math.max(
                            100,
                            math.min(videoRect.width - 24, 420),
                          ),
                          child: Card(
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(p.error!),
                                  Wrap(
                                    spacing: 8,
                                    children: [
                                      TextButton(
                                        onPressed: () => run(p.retry),
                                        child: const Text('Retry'),
                                      ),
                                      TextButton(
                                        onPressed: () => p.present(
                                          widget.tv
                                              ? Presentation.overlay
                                              : Presentation.split,
                                        ),
                                        child: const Text('Browse'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      if (!full && !overlay && !stacked)
                        Positioned(
                          left: videoRect.left,
                          top: videoRect.bottom + 24,
                          width: videoRect.width,
                          child: _nowPlaying(),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
  Widget _navigation({bool horizontal = false}) {
    const names = [
      'Channels',
      'Favorites',
      'Lists',
      'Search',
      'Guide',
      'Settings',
    ];
    const icons = [
      Icons.live_tv,
      Icons.star_border,
      Icons.playlist_play,
      Icons.search,
      Icons.view_timeline_outlined,
      Icons.tune,
    ];
    final items = List.generate(
      names.length,
      (i) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 3),
        child: IconButton(
          autofocus: i == 0,
          focusNode: _navigationFocus.putIfAbsent(
            names[i],
            () => FocusNode(debugLabel: 'Navigation ${names[i]}'),
          ),
          tooltip: names[i],
          isSelected: s.section == names[i],
          style: IconButton.styleFrom(
            backgroundColor: s.section == names[i]
                ? accent.withValues(alpha: .14)
                : Colors.transparent,
            foregroundColor: s.section == names[i] ? accent : palette.muted,
            minimumSize: Size(widget.tv ? 66 : 54, widget.tv ? 60 : 50),
          ),
          onPressed: () {
            if (names[i] != 'Search') {
              search.clear();
              s.search('');
            }
            s.navigate(names[i]);
            if (widget.tv) _focusTvContent();
          },
          icon: Icon(icons[i]),
        ),
      ),
    );
    return horizontal
        ? SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: items),
          )
        : Column(
            children: [
              const SizedBox(height: 24),
              Text(
                'CJN',
                style: TextStyle(
                  letterSpacing: 4,
                  color: accent,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 32),
              ...items,
              const Spacer(),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  widget.tv ? 'TV' : 'LIVE',
                  style: TextStyle(fontSize: 10, color: palette.muted),
                ),
              ),
            ],
          );
  }

  Widget _heading() => Padding(
    padding: EdgeInsets.fromLTRB(widget.tv ? 28 : 20, 24, 16, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          s.demo ? 'DEMO COLLECTION' : 'YOUR TELEVISION',
          style: Theme.of(
            context,
          ).textTheme.labelSmall?.copyWith(color: accent, letterSpacing: 1.8),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                s.section,
                style: Theme.of(context).textTheme.headlineMedium,
              ),
            ),
            IconButton(
              tooltip: 'Refresh channels',
              onPressed: s.busy ? null : () => run(s.refresh),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        if (s.section == 'Channels' ||
            s.section == 'Favorites' ||
            s.section == 'Guide')
          SizedBox(
            height: 42,
            child: ListView.separated(
              primary: false,
              scrollDirection: Axis.horizontal,
              itemCount: s.categories.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) => ChoiceChip(
                label: Text(s.categories[i]),
                selected: s.category == s.categories[i],
                onSelected: (_) => s.filter(s.categories[i]),
              ),
            ),
          ),
        if (s.section != 'Settings' &&
            s.section != 'Lists' &&
            s.channelLists.isNotEmpty)
          DropdownButton<String>(
            isExpanded: true,
            value: s.selectedList ?? '',
            items: [
              const DropdownMenuItem(value: '', child: Text('All channels')),
              for (final id in s.channelLists.keys)
                DropdownMenuItem(
                  value: id,
                  child: Text(s.listName(id), overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (id) => s.selectList(id == '' ? null : id),
          ),
        if (s.section == 'Guide')
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              s.guideProgress,
              style: TextStyle(fontSize: 12, color: palette.muted),
            ),
          ),
        if (s.section == 'Search')
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Shortcuts(
              shortcuts: widget.tv
                  ? {
                      const SingleActivator(LogicalKeyboardKey.arrowDown):
                          VoidCallbackIntent(_tvSearchSubmitted),
                      const SingleActivator(LogicalKeyboardKey.arrowUp):
                          VoidCallbackIntent(_focusTvNavigation),
                    }
                  : {},
              child: TextField(
                controller: search,
                focusNode: _searchFocus,
                onChanged: s.search,
                textInputAction: TextInputAction.search,
                onSubmitted: widget.tv ? (_) => _tvSearchSubmitted() : null,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Channels, categories, programs',
                  helperText: widget.tv
                      ? 'OK to type · Down for results · Up for navigation'
                      : null,
                ),
              ),
            ),
          ),
      ],
    ),
  );
  Widget _content() {
    if (s.section == 'Settings') return _settings();
    if (s.section == 'Lists') return _lists();
    final visible = s.visible;
    if (visible.isEmpty)
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            s.searching
                ? 'Searching…'
                : s.busy
                ? 'Loading channels…'
                : s.section == 'Favorites'
                ? 'Your favorites will appear here. Use the star beside any channel.'
                : 'No matching channels. Try another category or search.',
          ),
        ),
      );
    final showPrograms =
        s.section == 'Guide' || s.section == 'Search' && s.query.isNotEmpty;
    final rowHeight =
        (widget.tv ? 100.0 : 84.0) *
        math.max(1, MediaQuery.textScalerOf(context).scale(14) / 14);
    final favorites = s.store.favorites;
    _channelExtent = rowHeight + 6 + (showPrograms ? 120 : 0);
    return StableChannelList(
      key: PageStorageKey(
        '${s.provider.accountId}:${s.section}:${s.category}:${s.selectedList}',
      ),
      extent: rowHeight + 6 + (showPrograms ? 120 : 0),
      count: visible.length,
      onController: (value) => _channelScroll = value,
      initialIndex: math.max(
        0,
        visible.indexWhere((c) => c.id == s.rememberedChannelId),
      ),
      itemBuilder: (context, i) {
        final c = visible[i];
        s.prioritizeGuide(c);
        final programs = s.guide(c);
        final current = programs
            .where((p) => p.current(s.clock().toUtc()))
            .firstOrNull;
        final playing = p.channel?.id == c.id;
        final selected = playing || s.rememberedChannelId == c.id;
        Widget tile(FocusNode? focus) => ListTile(
          focusNode: focus,
          onFocusChange: (focused) {
            if (focused) focusedChannel[s.section] = c.id;
          },
          autofocus:
              !widget.tv &&
              (focusedChannel[s.section] ?? s.rememberedChannelId) == c.id,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 6,
          ),
          minVerticalPadding: widget.tv ? 18 : 6,
          leading: ChannelLogo(
            channel: c,
            artwork: artwork,
            allowHttp:
                s.provider is XtreamProvider &&
                (s.provider as XtreamProvider).account.allowHttp,
          ),
          title: Text(
            c.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          subtitle: Text(
            '${playing ? '${playbackLabel(p.phase)} · ' : ''}${current?.title ?? s.guideLabel(c)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          // Documented explicit row activation is the only browsing tune path.
          onTap: () => run(() => s.watch(c)),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Add ${c.name} to lists',
                onPressed: () => _membership(c),
                icon: const Icon(Icons.playlist_add),
              ),
              IconButton(
                tooltip: favorites.contains(c.id)
                    ? 'Remove favorite ${c.name}'
                    : 'Favorite ${c.name}',
                onPressed: () => run(() => s.favorite(c)),
                icon: Icon(
                  favorites.contains(c.id) ? Icons.star : Icons.star_border,
                  color: accent,
                ),
              ),
            ],
          ),
        );
        Widget card(FocusNode? focus) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: playing ? accent.withValues(alpha: .10) : palette.row,
              borderRadius: BorderRadius.circular(palette.cornerRadius),
              border: Border.all(
                color: selected
                    ? accent.withValues(alpha: .5)
                    : Colors.transparent,
              ),
            ),
            child: Column(
              children: [
                SizedBox(height: rowHeight, child: tile(focus)),
                if (showPrograms) _programs(c, programs),
              ],
            ),
          ),
        );
        return widget.tv
            ? TvChannelFocus(
                key: ValueKey(c.id),
                id: c.id,
                color: accent,
                radius: palette.cornerRadius,
                register: _registerTvRow,
                move: (delta) => _moveTvChannel(c.id, delta),
                leave: _focusTvNavigation,
                builder: card,
              )
            : card(null);
      },
    );
  }

  Widget _programs(Channel c, List<Program> programs) {
    final now = s.clock().toUtc();
    final start = DateTime.utc(now.year, now.month, now.day, now.hour);
    final displayed = programs
        .where(
          (p) =>
              p.end.isAfter(start) &&
              p.start.isBefore(start.add(const Duration(hours: 6))),
        )
        .toList();
    if (displayed.isEmpty)
      return SizedBox(
        height: 120,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  s.guideLabel(c),
                  style: TextStyle(color: palette.muted),
                ),
              ),
              IconButton(
                tooltip: 'Retry guide ${c.name}',
                onPressed: () => run(() => s.retryGuide(c)),
                icon: const Icon(Icons.refresh),
              ),
              TextButton(
                onPressed: () => _mapping(c),
                child: const Text('Map guide'),
              ),
            ],
          ),
        ),
      );
    return SizedBox(
      height: 120,
      child: _GuideScroller(
        offset: guideOffset,
        child: SizedBox(
          width: 1080,
          child: Stack(
            children: [
              for (var i = 0; i < 6; i++)
                Positioned(
                  left: i * 180,
                  top: 0,
                  child: Text(
                    _time(start.add(Duration(hours: i))),
                    style: TextStyle(color: palette.muted, fontSize: 10),
                  ),
                ),
              for (final program in displayed)
                Positioned(
                  left: math.max(
                    0,
                    program.start.difference(start).inMinutes * 3.0,
                  ),
                  top: 22,
                  width: math.max(
                    30,
                    program.end
                                .difference(
                                  program.start.isBefore(start)
                                      ? start
                                      : program.start,
                                )
                                .inMinutes *
                            3.0 -
                        4,
                  ),
                  height: 74,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      backgroundColor: program.current(now)
                          ? accent.withValues(alpha: .15)
                          : Colors.transparent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    onPressed: () => _details(c, program),
                    child: Text(
                      program.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              Positioned(
                left: now.difference(start).inMinutes * 3.0,
                top: 16,
                bottom: 4,
                child: IgnorePointer(child: Container(width: 2, color: accent)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _controls(VoidCallback hide, FocusNode firstControl) => Theme(
    data: defaultTheme.definition.material(tv: widget.tv),
    child: Material(
      color: const Color(0xe6090e16),
      borderRadius: BorderRadius.circular(palette.cornerRadius),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              tooltip: 'Browse',
              focusNode: firstControl,
              onPressed: () => p.present(
                widget.tv ? Presentation.overlay : Presentation.split,
              ),
              icon: const Icon(Icons.grid_view),
            ),
            IconButton(
              tooltip: 'Full screen',
              onPressed: _toggleFull,
              icon: Icon(
                p.presentation == Presentation.full
                    ? Icons.fullscreen_exit
                    : Icons.fullscreen,
              ),
            ),
            IconButton(
              tooltip: 'Player info',
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => PlayerInfoDialog(playback: p),
              ),
              icon: const Icon(Icons.info_outline),
            ),
            if (p.channel != null)
              IconButton(
                tooltip: 'Add playing channel to lists',
                onPressed: () => _membership(p.channel!),
                icon: const Icon(Icons.playlist_add),
              ),
            IconButton(
              tooltip: p.muted ? 'Unmute' : 'Mute',
              onPressed: () => run(p.toggleMute),
              icon: Icon(p.muted ? Icons.volume_off : Icons.volume_up),
            ),
            if (widget.tv)
              TvValueStepper(
                label: 'Volume',
                value: p.volume,
                min: 0,
                max: 100,
                step: 5,
                suffix: '%',
                onChanged: (v) => run(() => p.setVolume(v)),
              )
            else
              SizedBox(
                width: 100,
                child: Slider(
                  semanticFormatterCallback: (v) =>
                      'Volume ${v.round()} percent',
                  value: p.volume,
                  max: 100,
                  onChanged: (v) => run(() => p.setVolume(v)),
                ),
              ),
            if (p.channel != null)
              IconButton(
                tooltip: s.store.favorites.contains(p.channel!.id)
                    ? 'Remove playing channel from favorites'
                    : 'Favorite playing channel',
                onPressed: () => run(() => s.favorite(p.channel!)),
                icon: Icon(
                  s.store.favorites.contains(p.channel!.id)
                      ? Icons.star
                      : Icons.star_border,
                ),
              ),
            IconButton(
              tooltip: 'Stop',
              onPressed: () => run(p.stop),
              icon: const Icon(Icons.stop),
            ),
            if (p.presentation == Presentation.full)
              IconButton(
                tooltip: 'Hide controls',
                onPressed: hide,
                icon: const Icon(Icons.expand_more),
              ),
          ],
        ),
      ),
    ),
  );
  Widget _nowPlaying() {
    final c = p.channel;
    final current = c == null
        ? null
        : s.guide(c).where((x) => x.current(s.clock().toUtc())).firstOrNull;
    final next = c == null
        ? null
        : s
              .guide(c)
              .where((x) => x.start.isAfter(s.clock().toUtc()))
              .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'ON NOW',
          style: Theme.of(
            context,
          ).textTheme.labelSmall?.copyWith(color: accent, letterSpacing: 1.8),
        ),
        const SizedBox(height: 12),
        Text(
          current?.title ??
              (s.demo ? 'A place for your live television' : 'Live television'),
          style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 12),
        if (current != null) ...[
          LinearProgressIndicator(value: current.progress(s.clock().toUtc())),
          const SizedBox(height: 12),
          Text(
            '${_time(current.start)} – ${_time(current.end)}',
            style: TextStyle(color: palette.muted),
          ),
        ],
        if (next != null) ...[
          const SizedBox(height: 10),
          Text(
            'Next · ${_time(next.start)} · ${next.title}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
        const SizedBox(height: 16),
        Text(
          current?.description ??
              (c == null
                  ? 'Browse freely. Select a channel to watch. Your stream stays with you.'
                  : s.guideLabel(c)),
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: palette.muted),
        ),
      ],
    );
  }

  String _time(DateTime date) {
    final t = date.toLocal();
    return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _details(Channel c, Program program) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(program.title),
      content: SizedBox(
        width: 420,
        child: Text(
          '${c.name}\n${_time(program.start)} – ${_time(program.end)}\n\n${program.description}\n\nSource: ${program.source == 'provider' ? 'Provider' : 'External guide'}',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        if (program.current(s.clock().toUtc()))
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              unawaited(run(() => s.watch(c)));
            },
            child: const Text('Watch channel'),
          ),
      ],
    ),
  );
  Widget _lists() => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      const Text(
        'Your channels, your order. Create a small collection for quick access.',
      ),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: () => _editList(),
        icon: const Icon(Icons.playlist_add),
        label: const Text('Create channel list'),
      ),
      for (final id in s.channelLists.keys)
        ListTile(
          title: Text(s.listName(id)),
          subtitle: Text(
            '${s.listMembers(id).length} channels · saved across refreshes',
          ),
          onTap: () {
            s.selectList(id);
            s.navigate('Channels');
          },
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Edit ${s.listName(id)}',
                onPressed: () => _editList(id),
                icon: const Icon(Icons.edit_outlined),
              ),
              IconButton(
                tooltip: 'Delete ${s.listName(id)}',
                onPressed: () async {
                  final remove = await showDialog<bool>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: Text('Delete ${s.listName(id)}?'),
                      content: const Text(
                        'This removes the list. Your channels and favorites remain available.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('Delete list'),
                        ),
                      ],
                    ),
                  );
                  if (remove == true) await run(() => s.deleteList(id));
                },
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
        ),
    ],
  );
  Future<void> _editList([String? id]) => showDialog<void>(
    context: context,
    builder: (_) => ChannelListEditor(state: s, id: id),
  );

  Future<void> _membership(Channel c) => showDialog<void>(
    context: context,
    builder: (_) => ChannelMembershipDialog(state: s, channel: c),
  );

  Widget _settings() => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      Text('Playback & guide', style: Theme.of(context).textTheme.titleLarge),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Play last channel on launch'),
        subtitle: const Text(
          'Your last list and selection are always remembered. Enable to start playback automatically.',
        ),
        value: s.playOnLaunch,
        onChanged: (v) => run(() => s.setPlayOnLaunch(v)),
      ),
      DropdownButtonFormField<int>(
        initialValue: s.providerGuideHours,
        decoration: const InputDecoration(labelText: 'Provider EPG refresh'),
        items: [
          for (final hours in AppState.guideIntervals)
            DropdownMenuItem(
              value: hours,
              child: Text(
                hours == 0
                    ? 'Manual only'
                    : 'Every $hours ${hours == 1 ? 'hour' : 'hours'}',
              ),
            ),
        ],
        onChanged: (v) {
          if (v != null) run(() => s.setProviderGuideHours(v));
        },
      ),
      const SizedBox(height: 10),
      Text(s.guideProgress, style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 8),
      const Text(
        'Saved listings are reused between launches. Your lists, favorites and last channel are checked first. XMLTV sources keep their own refresh schedules below.',
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => run(() => s.refreshProviderGuide(force: true)),
          icon: const Icon(Icons.refresh),
          label: const Text('Refresh provider guide now'),
        ),
      ),
      const SizedBox(height: 24),
      const Text(
        'Connection',
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 12),
      Text(
        s.demo
            ? 'Demo · synthetic channels and guide. No media is bundled.'
            : 'Xtream account connected. Credentials are held in secure storage.',
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 10,
        runSpacing: 8,
        children: [
          FilledButton.icon(
            onPressed: _account,
            icon: const Icon(Icons.add_link),
            label: const Text('Connect account'),
          ),
          if (!s.demo || s.store.data['account'] != null)
            OutlinedButton(
              onPressed: () => run(s.removeAccount),
              child: const Text('Remove account'),
            ),
          OutlinedButton(
            onPressed: () => p.present(
              widget.tv ? Presentation.overlay : Presentation.split,
            ),
            child: const Text('Browse layout'),
          ),
          TextButton(
            onPressed: () =>
                showLicensePage(context: context, applicationName: 'CJN Live'),
            child: const Text('Open-source licenses'),
          ),
        ],
      ),
      const SizedBox(height: 12),
      const Text(
        'Channel logos come from your provider. Missing or unsupported artwork uses initials. Programme guides are loaded separately from video; not every provider supplies listings.',
      ),
      const SizedBox(height: 30),
      ThemeSettings(controller: s.themes, tv: widget.tv),
      const SizedBox(height: 30),
      const Text(
        'Program guide sources',
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 8),
      const Text(
        'Explicit mapping → provider → one exact external EPG identifier. Names are suggestions only.',
      ),
      const SizedBox(height: 14),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton.tonal(
            onPressed: _sourceUrl,
            child: const Text('Add URL'),
          ),
          FilledButton.tonal(
            onPressed: () => run(() async {
              final selected = await openFile(
                acceptedTypeGroups: [
                  const XTypeGroup(
                    label: 'XMLTV',
                    extensions: ['xml', 'xmltv', 'gz'],
                  ),
                ],
              );
              if (selected != null)
                await s.addSource(selected.name, selected.path, file: true);
            }),
            child: const Text('Import file'),
          ),
          OutlinedButton(
            onPressed: _chooseMapping,
            child: const Text('Channel mapping'),
          ),
        ],
      ),
      for (final entry in s.sources.entries)
        _sourceCard(entry.key, Map<String, dynamic>.from(entry.value as Map)),
      const SizedBox(height: 30),
      const Text('Controls', style: TextStyle(fontSize: 20)),
      const SizedBox(height: 8),
      const Text(
        'Select / Enter activates a channel row and starts playback. Focusing, hovering and scrolling never tune. Guide entries open details. Escape / Back closes a presentation. Use Tab or directional keys to reach controls.',
      ),
      const SizedBox(height: 20),
      Text(
        s.store.warning ??
            'Viewing data stays on this device. Telemetry is off.',
      ),
    ],
  );
  String _updatedAt(Object? value) {
    final date = DateTime.tryParse('$value')?.toLocal();
    if (date == null) return 'Never';
    final localizations = MaterialLocalizations.of(context);
    return '${localizations.formatMediumDate(date)}, ${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(date), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context))}';
  }

  Widget _sourceCard(String id, Map<String, dynamic> config) => Card(
    margin: const EdgeInsets.only(top: 16),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${config['name']}'),
            subtitle: Text(
              'Last success: ${_updatedAt(config['updated'])}\nRefresh every ${config['hours']} hours while open',
            ),
            value: config['enabled'] != false,
            onChanged: (v) => run(() => s.configureSource(id, enabled: v)),
          ),
          if (s.refreshingSources.contains(id)) const LinearProgressIndicator(),
          if (s.sourceErrors[id] != null)
            Text(s.sourceErrors[id]!, style: TextStyle(color: palette.warning)),
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: s.refreshingSources.contains(id)
                    ? null
                    : () => run(() => s.refreshSource(id)),
                child: const Text('Refresh'),
              ),
              TextButton(
                onPressed: () => _editSource(id, config),
                child: const Text('Edit name / cadence'),
              ),
              TextButton(
                onPressed: () => run(() => s.removeSource(id)),
                child: const Text('Remove'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
  Future<void> _account() async {
    final url = TextEditingController(),
        username = TextEditingController(),
        password = TextEditingController();
    var http = false, saving = false;
    var format = 'ts';
    String? error;
    await showManagedDialog<void>(
      context: context,
      controllers: [url, username, password],
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Connect your provider'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: url,
                    autofocus: widget.tv,
                    decoration: const InputDecoration(
                      labelText: 'Server URL',
                      hintText: 'https://tv.example.invalid/prefix',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: username,
                    autocorrect: false,
                    decoration: const InputDecoration(labelText: 'Username'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: password,
                    obscureText: true,
                    enableSuggestions: false,
                    autocorrect: false,
                    decoration: const InputDecoration(labelText: 'Password'),
                  ),
                  DropdownButton<String>(
                    value: format,
                    items: const [
                      DropdownMenuItem(value: 'ts', child: Text('MPEG-TS')),
                      DropdownMenuItem(value: 'm3u8', child: Text('HLS')),
                    ],
                    onChanged: saving ? null : (v) => update(() => format = v!),
                  ),
                  CheckboxListTile(
                    value: http,
                    onChanged: saving ? null : (v) => update(() => http = v!),
                    title: const Text('Allow unencrypted HTTP'),
                    subtitle: const Text(
                      'Your credentials and stream can be read in transit.',
                    ),
                  ),
                  if (saving) const LinearProgressIndicator(),
                  if (error != null)
                    Text(error!, style: TextStyle(color: palette.warning)),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      update(() {
                        saving = true;
                        error = null;
                      });
                      try {
                        await s.connect(
                          XtreamAccount(
                            url.text,
                            username.text,
                            password.text,
                            allowHttp: http,
                            format: format,
                          ),
                        );
                        if (context.mounted) Navigator.pop(context);
                      } catch (e) {
                        if (context.mounted)
                          update(() {
                            saving = false;
                            error = e is AppFailure
                                ? e.message
                                : 'Connection could not be saved. Check network and secure storage.';
                          });
                      }
                    },
              child: Text(
                p.channel == null ? 'Connect' : 'Connect and stop playback',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _sourceUrl() async {
    final name = TextEditingController(), location = TextEditingController();
    var http = false;
    await showManagedDialog<void>(
      context: context,
      controllers: [name, location],
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Add XMLTV URL'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Source name'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: location,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    labelText: 'HTTPS XML or gzip URL',
                  ),
                ),
                CheckboxListTile(
                  title: const Text(
                    'Allow HTTP: source credentials are exposed in transit',
                  ),
                  value: http,
                  onChanged: (v) => update(() => http = v!),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                // Validate before closing. All further source status appears in its card.
                try {
                  safeUrl(location.text, allowHttp: http);
                } catch (_) {
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Enter a valid HTTPS URL, or explicitly allow HTTP.',
                      ),
                    ),
                  );
                  return;
                }
                final n = name.text, l = location.text;
                Navigator.pop(context);
                unawaited(run(() => s.addSource(n, l, allowHttp: http)));
              },
              child: const Text('Import'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editSource(String id, Map<String, dynamic> config) async {
    final name = TextEditingController(text: '${config['name']}');
    var hours = config['hours'] as int? ?? 24;
    await showManagedDialog<void>(
      context: context,
      controllers: [name],
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Guide settings'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'Name'),
              ),
              DropdownButton<int>(
                value: hours,
                items: {1, 6, 12, 24, 48, 168, hours}
                    .map(
                      (h) => DropdownMenuItem(
                        value: h,
                        child: Text('Every $h hours'),
                      ),
                    )
                    .toList(),
                onChanged: (h) => update(() => hours = h!),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final n = name.text;
                Navigator.pop(context);
                unawaited(
                  run(() => s.configureSource(id, name: n, hours: hours)),
                );
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _chooseMapping() => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Choose an IPTV channel'),
      content: SizedBox(
        width: 500,
        height: 450,
        child: ListView.builder(
          itemCount: s.channels.length,
          itemBuilder: (_, i) {
            final c = s.channels[i];
            return ListTile(
              title: Text(c.name),
              subtitle: Text(
                s.mappings[c.id] == null
                    ? 'Automatic precedence'
                    : 'Explicit mapping',
              ),
              onTap: () {
                Navigator.pop(context);
                unawaited(_mapping(c));
              },
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    ),
  );
  Future<void> _mapping(Channel c) async {
    var query = '';
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          final matches =
              <
                ({String value, String label, GuideData data, String channel})
              >[];
          for (final source in s.external.entries) {
            for (final channel in source.value.channels.entries) {
              if (!'${channel.value} ${channel.key}'.toLowerCase().contains(
                query.toLowerCase(),
              ))
                continue;
              matches.add((
                value: '${source.key}|${channel.key}',
                label:
                    '${channel.value} · ${(s.sources[source.key] as Map?)?['name'] ?? 'Guide'}',
                data: source.value,
                channel: channel.key,
              ));
            }
          }
          final current = s.mappings[c.id];
          final valid =
              current == null ||
              s.external.entries.any(
                (source) => source.value.channels.keys.any(
                  (key) => '${source.key}|$key' == current,
                ),
              );
          return AlertDialog(
            title: Text('Guide for ${c.name}'),
            content: SizedBox(
              width: 560,
              height: 480,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    current == null
                        ? 'Using automatic precedence'
                        : valid
                        ? 'An explicit mapping is active'
                        : 'Mapping unavailable: source disabled or identifier removed. Clear or reassign.',
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.pop(context);
                      unawaited(run(() => s.mapChannel(c, null)));
                    },
                    child: const Text('Clear explicit mapping'),
                  ),
                  TextField(
                    onChanged: (v) => update(() => query = v),
                    decoration: const InputDecoration(
                      labelText: 'Search XMLTV channels',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: matches.isEmpty
                        ? const Center(
                            child: Text(
                              'No matching XMLTV channels. Import or enable a source.',
                            ),
                          )
                        : ListView.builder(
                            itemCount: matches.length,
                            itemBuilder: (_, i) {
                              final m = matches[i];
                              final preview = m.data
                                  .forChannel(m.channel)
                                  .where(
                                    (p) => p.end.isAfter(s.clock().toUtc()),
                                  )
                                  .firstOrNull;
                              final suggestion =
                                  normalized(c.name) ==
                                  normalized(m.data.channels[m.channel] ?? '');
                              return ListTile(
                                title: Text(m.label),
                                subtitle: Text(
                                  '${suggestion ? 'Name suggestion · verify before assigning\n' : ''}${preview?.title ?? 'No upcoming programs'}',
                                ),
                                trailing: current == m.value
                                    ? Icon(Icons.check, color: accent)
                                    : null,
                                onTap: () {
                                  Navigator.pop(context);
                                  unawaited(
                                    run(() => s.mapChannel(c, m.value)),
                                  );
                                },
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _GuideScroller extends StatefulWidget {
  const _GuideScroller({required this.offset, required this.child});
  final ValueNotifier<double> offset;
  final Widget child;
  @override
  State<_GuideScroller> createState() => _GuideScrollerState();
}

class _GuideScrollerState extends State<_GuideScroller> {
  late final ScrollController controller;
  bool following = false;
  @override
  void initState() {
    super.initState();
    controller = ScrollController(
      initialScrollOffset: widget.offset.value,
      keepScrollOffset: false,
    )..addListener(publish);
    widget.offset.addListener(follow);
  }

  void publish() {
    if (!following &&
        controller.hasClients &&
        widget.offset.value != controller.offset) {
      widget.offset.value = controller.offset;
    }
  }

  void follow() {
    if (!controller.hasClients || !controller.position.hasContentDimensions)
      return;
    final target = widget.offset.value
        .clamp(0.0, controller.position.maxScrollExtent)
        .toDouble();
    if ((target - controller.offset).abs() < .5) return;
    following = true;
    controller.jumpTo(target);
    following = false;
  }

  @override
  void dispose() {
    widget.offset.removeListener(follow);
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    controller: controller,
    scrollDirection: Axis.horizontal,
    child: widget.child,
  );
}

String playbackLabel(PlaybackPhase phase) => switch (phase) {
  PlaybackPhase.idle => 'Ready',
  PlaybackPhase.connecting => 'Connecting',
  PlaybackPhase.playing => 'Playing',
  PlaybackPhase.buffering => 'Buffering',
  PlaybackPhase.recovering => 'Reconnecting',
  PlaybackPhase.stopped => 'Stopped',
  PlaybackPhase.failed => 'Unavailable',
};

class _LiveBadge extends StatelessWidget {
  const _LiveBadge({required this.phase});
  final PlaybackPhase phase;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
    decoration: BoxDecoration(
      color: phase == PlaybackPhase.playing
          ? themeTokens(context).accent
          : themeTokens(context).warning,
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text(
      phase == PlaybackPhase.playing
          ? 'LIVE'
          : playbackLabel(phase).toUpperCase(),
      key: const ValueKey('playback-status'),
      style: TextStyle(
        color: readableOn(
          phase == PlaybackPhase.playing
              ? themeTokens(context).accent
              : themeTokens(context).warning,
        ),
        fontSize: 9,
        fontWeight: FontWeight.bold,
        letterSpacing: 1,
      ),
    ),
  );
}
