import 'eink.dart';
import 'audiobooks.dart';
import 'device.dart';
import 'diagnostics.dart';
import 'artwork.dart';

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show mapEquals, listEquals;

import 'media_scanner.dart';
import 'music_queue.dart';
import 'linux_music_player.dart';
import 'book_notes.dart';
import 'linked_quote.dart';
import 'media_link.dart';
import 'media_note_controls.dart';
import 'media_notes.dart';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;

Future<bool?> chooseResume(BuildContext context, String title, String detail) =>
    showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text('Continue from $detail?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Start over'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Resume'),
          ),
        ],
      ),
    );

// Keep playback outside the navigator so changing routes never reopens a song.
class MusicShell extends StatefulWidget {
  const MusicShell({super.key, required this.builder});

  final Widget Function(MusicQueue) builder;

  @override
  State<MusicShell> createState() => _MusicShellState();
}

class _MusicShellState extends State<MusicShell> {
  final queue = MusicQueue();

  @override
  void dispose() {
    queue.dispose();
    super.dispose();
  }

  final navigator = GlobalKey<NavigatorState>();
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: queue,
    child: Navigator(
      key: navigator,
      onGenerateRoute: (settings) => MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => widget.builder(queue),
      ),
    ),
    builder: (_, child) {
      final bookPlayer = queue.bookPlayer;
      final hasPlayer = queue.current != null || bookPlayer != null;
      final full = queue.fullScreen && hasPlayer;
      context.dependOnInheritedWidgetOfExactType<DisplayScope>();
      final media = MediaQuery.of(context);
      final w = media.size.width, h = media.size.height;
      final hinge = dividingHinge(context);
      final vertical = hinge != null && hinge.height > hinge.width;
      final side =
          full &&
          !queue.reading &&
          (vertical && hinge.left >= 320 && w - hinge.right >= 320 ||
              hinge == null &&
                  w >= 1000 &&
                  display.device.resolve(w) == InterfaceLayout.desktop);
      final stacked =
          full &&
          !queue.reading &&
          hinge != null &&
          !vertical &&
          hinge.top >= 240 &&
          h - hinge.bottom >= 240;
      final split = side || stacked;
      final hidden = full && !split;
      final playerWidth = side
          ? (hinge == null ? w * .40 : w - hinge.right)
          : w;
      final playerHeight = stacked ? h - hinge.bottom : h;
      final librarySize = Size(
        side ? (hinge?.left ?? w - playerWidth) : w,
        stacked ? hinge.top : h,
      );
      return PopScope(
        canPop: !full,
        onPopInvokedWithResult: (popped, _) {
          if (!popped && full) queue.toggleFullScreen();
        },
        child: Flex(
          direction: side ? Axis.horizontal : Axis.vertical,
          children: [
            Expanded(
              child: OverflowBox(
                minHeight: hidden ? h : null,
                maxHeight: hidden ? h : null,
                child: Offstage(
                  offstage: hidden,
                  child: NavigatorPopHandler<Object?>(
                    enabled: !full,
                    onPopWithResult: (_) {
                      if (!full) navigator.currentState?.maybePop();
                    },
                    child: MediaQuery(
                      data: split
                          ? media.copyWith(
                              size: librarySize,
                              displayFeatures: [],
                            )
                          : media,
                      child: child!,
                    ),
                  ),
                ),
              ),
            ),
            if (split && hinge != null)
              SizedBox(
                width: side ? hinge.width : null,
                height: stacked ? hinge.height : null,
              ),
            if (hasPlayer)
              SizedBox(
                key: const ValueKey('player-pane'),
                width: playerWidth,
                height: full ? playerHeight : null,
                child: MediaQuery(
                  data: split
                      ? media.copyWith(
                          size: Size(playerWidth, playerHeight),
                          displayFeatures: [],
                        )
                      : media,
                  child: ColoredBox(
                    color: display.playerColor,
                    child: SafeArea(
                      top: full,
                      child: RepaintBoundary(
                        child: bookPlayer != null
                            ? ListenableBuilder(
                                listenable: bookPlayer,
                                builder: (_, _) => bookPlayer.book == null
                                    ? const SizedBox.shrink()
                                    : MusicPlayerPage.book(
                                        queue: queue,
                                        player: bookPlayer,
                                      ),
                              )
                            : MusicPlayerPage.banner(queue: queue),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}

class MusicPlayerPage extends StatefulWidget {
  const MusicPlayerPage({super.key, required this.track, this.notes})
    : queue = null,
      player = null;

  MusicPlayerPage.banner({required MusicQueue this.queue, this.notes})
    : player = null,
      track = queue.current!,
      super(key: ValueKey(queue.current!.path));

  final BookPlayer? player;
  final BookNotes? notes;
  MusicPlayerPage.book({
    required MusicQueue this.queue,
    required BookPlayer this.player,
    this.notes,
  }) : track = player.book!.files[player.index],
       super(key: ObjectKey(player));

  static void togglePlayback() {
    final owner = _MusicPlayerPageState._owner;
    if (owner != null && owner.mounted) {
      unawaited(
        owner._command(owner._state['playing'] == true ? 'pause' : 'play'),
      );
    }
  }

  static Future<void> pauseForVideo({bool releaseSoundtrack = false}) async {
    final owner = _MusicPlayerPageState._owner;
    if (owner == null) return;
    await owner._command('pause');
    if (releaseSoundtrack &&
        owner.mounted &&
        owner.widget.track.kind == MediaKind.video) {
      await owner._command('stop');
    }
  }

  final MusicQueue? queue;
  final LibraryMediaFile track;

  @override
  State<MusicPlayerPage> createState() => _MusicPlayerPageState();
}

class _MusicPlayerPageState extends State<MusicPlayerPage>
    with MediaNoteControls<MusicPlayerPage> {
  @override
  String get mediaBackLabel =>
      widget.player != null ? 'Back to audiobook' : 'Back to music';
  @override
  IconData get mediaBackIcon =>
      widget.player != null ? Icons.headphones : Icons.music_note_outlined;
  @override
  Future<void> Function(LinkedQuote)? get followBookQuote =>
      widget.queue?.openQuote;
  late final _linux =
      widget.player == null && defaultTargetPlatform == TargetPlatform.linux
      ? LinuxMusicPlayer()
      : null;
  static final _channel = playbackChannel;

  ({double volume, bool muted, bool loop, MusicRepeatMode repeat})?
  _lastSettings;

  List<String> _paths = [];
  Map<String, Object> _playlist() {
    final order = widget.queue!.order;
    _paths = order.map((f) => f.path).toList();
    return {
      'paths': _paths,
      'titles': order.map((f) => f.displayName).toList(),
    };
  }

  Map<String, Object> _settings() {
    final queue = widget.queue!;
    _lastSettings = (
      volume: queue.volume,
      muted: queue.muted,
      loop: queue.replayOnEnd,
      repeat: queue.repeat,
    );
    return {
      'volume': queue.volume,
      'muted': queue.muted,
      'loop': queue.replayOnEnd,
      'repeatAll': queue.repeat == MusicRepeatMode.all,
    };
  }

  Future<void> _open() => _command('open', {
    if (Platform.isAndroid && widget.queue != null) ..._playlist(),
    if (widget.queue?.startOffset case final offset?) 'offset': offset,
    'path': widget.track.path,
    'title': widget.track.displayName,
    if (widget.track.artist != null) 'artist': widget.track.artist!,
    if (widget.track.album != null) 'album': widget.track.album!,
    if (widget.queue != null) 'restore': widget.queue!.restorePaused,
    if (widget.queue != null) ..._settings(),
    'speed': widget.queue?.speed ?? 1.0,
  });

  @override
  void didUpdateWidget(MusicPlayerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.player != null) {
      final q = widget.queue!;
      if (_bookVolume != (q.volume, q.muted)) {
        _bookVolume = (q.volume, q.muted);
        unawaited(
          widget.player!.command('settings', {
            'volume': q.volume,
            'muted': q.muted,
            'loop': false,
            'repeatAll': false,
          }),
        );
      }
      return;
    }
    _syncPolling();
    final queue = widget.queue;
    if (Platform.isAndroid &&
        queue != null &&
        !listEquals(_paths, queue.order.map((f) => f.path).toList())) {
      unawaited(_command('playlist', _playlist()));
    }
    if (queue != null && queue.playRequest != _lastPlayRequest) {
      _lastPlayRequest = queue.playRequest;
      final offset = queue.startOffset;
      if (offset != null) {
        unawaited(() async {
          if (Platform.isAndroid) await _open();
          await _command('seek', {'position': offset});
          await _command('play');
        }());
      } else if (Platform.isAndroid) {
        unawaited(_open());
      } else {
        unawaited(_command('play'));
      }
    }
    if (queue != null &&
        _lastSettings !=
            (
              volume: queue.volume,
              muted: queue.muted,
              loop: queue.replayOnEnd,
              repeat: queue.repeat,
            )) {
      unawaited(_command('settings', _settings()));
    }
  }

  (double, bool)? _bookVolume;
  int? _lastPlayRequest;
  Timer? _timer;
  static _MusicPlayerPageState? _owner;

  Future<void> _handleEvent(MethodCall event) async {
    if (!mounted || widget.queue?.current?.path != widget.track.path) return;
    switch (event.method) {
      case 'next':
        widget.queue!.next();
      case 'previous':
        widget.queue!.previous();
      case 'play':
        await _command('play');
      case 'pause':
      case 'interrupt':
        await _command('pause');
      case 'refresh':
        await _command('state');
    }
  }

  Map<Object?, Object?> _state = const {};
  int _checkpoint = -1;
  bool _pending = false;
  bool _opened = false;
  bool _started = false;
  String? _commandError;
  double? _seekPreview;

  @override
  void initState() {
    super.initState();
    unawaited(_loadNotes());
    if (widget.player != null) {
      _bookVolume = (widget.queue!.volume, widget.queue!.muted);
      return;
    }
    if (widget.queue != null) {
      _lastPlayRequest = widget.queue!.playRequest;
      _owner = this;
      _channel.setMethodCallHandler(_handleEvent);
    }
    unawaited(_open());
    _syncPolling();
  }

  Future<void> _loadNotes() async {
    if (widget.notes != null) {
      notebook = widget.notes;
      return;
    }
    final book = widget.player?.book;
    await loadMediaNotebook(() {
      if (book != null) return openAudiobookNotebook(book);
      final kind = widget.track.kind == MediaKind.video ? 'video' : 'music';
      return openFileNotebook(
        kind: kind,
        path: widget.track.path,
        title: widget.track.displayName,
      );
    });
  }

  int get _notePosition {
    final book = widget.player;
    if (book != null) return book.position;
    return (_state['position'] as num?)?.round() ?? 0;
  }

  Future<MediaLink?> _currentMoment() async {
    final book = widget.player?.book;
    if (book != null) {
      final file = book.files[widget.player!.index];
      final chapter = widget.player!.chapters[widget.player!.chapter].title;
      return MediaLink(
        kind: 'audiobook',
        source: LinkedQuote.sourceKey(book.id),
        file: mediaSourceKey(file.path),
        milliseconds: widget.player!.position,
        label: '$chapter · ${formatMediaTime(widget.player!.position)}',
      );
    }
    return MediaLink.moment(
      kind: widget.track.kind == MediaKind.video ? 'video' : 'music',
      path: widget.track.path,
      milliseconds: _notePosition,
    );
  }

  Future<void> seekTo(int milliseconds) async {
    final book = widget.player;
    if (book != null) {
      await book.seek(book.index, milliseconds);
      return;
    }
    await _command('seek', {'position': milliseconds});
  }

  Future<void> _openNotes() async {
    final queue = widget.queue;
    if (queue != null && !queue.fullScreen) {
      queue.toggleFullScreen();
      await WidgetsBinding.instance.endOfFrame;
    }
    await mediaPane.currentState?.toggle();
  }

  @override
  Future<void> followMediaLink(MediaLink link) async {
    final book = widget.player?.book;
    if (book != null &&
        link.kind == 'audiobook' &&
        link.source == LinkedQuote.sourceKey(book.id) &&
        link.file != null &&
        link.milliseconds != null) {
      final index = book.files.indexWhere(
        (file) => mediaSourceKey(file.path) == link.file,
      );
      if (index >= 0) {
        await widget.player!.seek(index, link.milliseconds!);
        return;
      }
    }
    final kind = widget.track.kind == MediaKind.video ? 'video' : 'music';
    if (book == null &&
        link.kind == kind &&
        link.source == mediaSourceKey(widget.track.path) &&
        link.milliseconds != null) {
      await seekTo(link.milliseconds!);
      return;
    }
    final open = widget.queue?.openMediaLink;
    if (open != null) {
      await open(link);
      return;
    }
    mediaNoteMessage(missingMedia);
  }

  List<Widget> _noteActions({Color color = Colors.white}) => [
    insertLinkButton(
      tooltip: 'Insert timestamp',
      color: color,
      link: _currentMoment,
    ),
    IconButton(
      tooltip: 'Toggle Markdown editor',
      color: color,
      icon: const Icon(Icons.edit_note),
      onPressed: notebook == null ? null : _openNotes,
    ),
  ];

  void _syncPolling() {
    if (_linux == null &&
        widget.track.kind != MediaKind.video &&
        widget.queue?.fullScreen != true &&
        (widget.queue?.reading == true || widget.queue?.collapsed == true)) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    if (_timer != null) return;
    final interval = _linux != null || Platform.isWindows
        ? const Duration(milliseconds: 500)
        : const Duration(seconds: 2);
    _timer = Timer.periodic(interval, (_) {
      if (_opened && !_pending && _seekPreview == null) {
        unawaited(_command('state'));
      }
    });
  }

  @override
  void dispose() {
    if (_owner == this) {
      _owner = null;
      if (widget.queue?.suspended != true) _channel.setMethodCallHandler(null);
    }
    _timer?.cancel();
    unawaited(_linux?.dispose());
    super.dispose();
  }

  Future<void> _command(String name, [Map<String, Object>? args]) async {
    if (widget.queue?.suspended == true) return;
    _pending = true;
    try {
      final state = _linux != null
          ? await _linux.command(name, args)
          : await _channel.invokeMapMethod<Object?, Object?>(name, args);
      if (!mounted ||
          widget.queue?.suspended == true ||
          (widget.queue != null &&
              widget.queue!.current?.path != widget.track.path)) {
        return;
      }
      if (Platform.isAndroid &&
          (name == 'state' || name == 'open') &&
          widget.queue?.followPlayback(state?['path'] as String?) == true) {
        return;
      }
      if (name == 'state' &&
          _commandError == null &&
          mapEquals(_state, state)) {
        return;
      }
      if (state?['error'] != null && _state['error'] != state?['error']) {
        diagnosticLog.record(DiagnosticEvent.music);
      }
      final finished =
          name != 'stop' &&
          state?['path'] == widget.track.path &&
          state?['ended'] == true &&
          _state['ended'] != true;
      final positionMs = (state?['position'] as int?) ?? 0;
      if (widget.track.kind == MediaKind.video &&
          state?['path'] == widget.track.path &&
          (name != 'state' ||
              finished ||
              _checkpoint != positionMs ~/ 5000 ||
              state?['playing'] != _state['playing'])) {
        _checkpoint = positionMs ~/ 5000;
        await widget.queue?.videoHistory
            ?.save(
              widget.track.path,
              Duration(
                milliseconds: state?['ended'] == true
                    ? 0
                    : (state?['position'] as int?) ?? 0,
              ),
            )
            .catchError((Object e) {
              debugPrint('Video position unavailable: $e');
            });
        if (!mounted) return;
      }
      if (name == 'state' &&
          _commandError == null &&
          state != null &&
          display.defer(
            (_state['position'] as int?) ?? 0,
            (state['position'] as int?) ?? 0,
          ) &&
          mapEquals(
            {..._state}..remove('position'),
            {...state}..remove('position'),
          )) {
        return;
      }
      setState(() {
        if (state?['playing'] == true || name == 'seek') _started = true;
        _state = state ?? const {};
        _opened = true;
        _commandError = null;
      });
      if (finished) {
        if (widget.queue?.replayOnEnd == true) {
          await _command('play');
        } else {
          widget.queue?.next();
        }
      } else if (name == 'stop') {
        _timer?.cancel();
        if (widget.queue != null) {
          widget.queue!.stop();
        } else {
          Navigator.of(context).pop();
        }
      }
    } on PlatformException catch (error) {
      if (_commandError == null) {
        diagnosticLog.record(DiagnosticEvent.audioCommand);
      }
      if (mounted) {
        setState(() => _commandError = error.message ?? 'Playback failed.');
      }
    } finally {
      _pending = false;
    }
  }

  String _time(num milliseconds) {
    final seconds = (milliseconds ~/ 1000).clamp(0, 8640000);
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  LibraryMediaFile? _nextSong(MusicQueue queue) {
    if (!queue.hasNext) return null;
    final index = queue.order.indexWhere(
      (song) => song.path == widget.track.path,
    );
    if (index < 0) return null;
    return queue.order[(index + 1) % queue.order.length];
  }

  Future<void> _showQueue(MusicQueue queue) {
    final background = display.playerColor;
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: background,
      showDragHandle: true,
      builder: (sheetContext) => ListenableBuilder(
        listenable: queue,
        builder: (_, _) {
          final songs = queue.order;
          return SafeArea(
            child: SizedBox(
              height: MediaQuery.sizeOf(sheetContext).height * .55,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: Text(
                      'Queue',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: songs.length,
                      itemBuilder: (_, index) {
                        final song = songs[index];
                        final current = song.path == queue.current?.path;
                        return ListTile(
                          leading: Artwork(song.path, 'music', size: 40),
                          title: Text(
                            song.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: current
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                          subtitle: Text(
                            [?song.artist, ?song.album].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white70),
                          ),
                          trailing: current
                              ? Icon(
                                  Icons.equalizer,
                                  color: display.palette.accent,
                                )
                              : null,
                          onTap: () {
                            if (!current) queue.jump(index);
                            Navigator.pop(sheetContext);
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.player;
    final name = p?.book?.title ?? widget.track.displayName;
    final current = _state['path'] == widget.track.path;
    final ended = p != null
        ? !p.playing &&
              p.position > 0 &&
              p.index == p.durations.length - 1 &&
              p.position >= p.durations.last
        : current && _state['ended'] == true;
    final playing =
        p?.playing ?? (current && !ended && _state['playing'] == true);
    final loading =
        p?.busy ??
        (!_opened || (current && !ended && _state['loading'] == true));
    final error =
        p?.error ??
        _commandError ??
        (current ? _state['error'] as String? : null);
    final start = p == null ? 0 : p.chapters[p.chapter].start;
    final duration = p != null
        ? (p.chapterEnd - start).toDouble()
        : (_state['duration'] as num?)?.toDouble() ?? 0;
    final position =
        (_seekPreview ??
                (p == null ? null : (p.position - start).toDouble()) ??
                (_state['position'] as num?)?.toDouble() ??
                0)
            .clamp(0.0, duration > 0 ? duration : 0.0)
            .toDouble();
    final canSeek = p != null
        ? duration > 0 && !loading && error == null
        : current &&
              duration > 0 &&
              _state['seekable'] == true &&
              error == null;

    final slider = Slider(
      value: position,
      max: duration > 0 ? duration : 1,
      onChanged: canSeek
          ? (value) => setState(() => _seekPreview = value)
          : null,
      onChangeEnd: canSeek
          ? (value) {
              setState(() => _seekPreview = null);
              if (p != null) {
                p.seek(p.index, start + value.round());
              } else {
                unawaited(_command('seek', {'position': value.round()}));
              }
            }
          : null,
    );
    final VoidCallback? toggle = loading && error == null
        ? null
        : () async {
            if (p != null) {
              if (error != null) {
                await p.start(p.book!);
              } else if (ended) {
                await p.startFromBeginning();
              } else {
                await p.command(playing ? 'pause' : 'play');
              }
              return;
            }
            if (!current || error != null) {
              unawaited(_open());
            } else {
              if (Platform.isAndroid &&
                  !_started &&
                  !playing &&
                  !ended &&
                  position >= 1000 &&
                  widget.queue?.restorePaused == true) {
                final resume = await chooseResume(
                  context,
                  widget.track.displayName,
                  _time(position),
                );
                if (!mounted || resume == null) return;
                if (!resume) await _command('seek', {'position': 0});
                if (!mounted) return;
              }
              unawaited(_command(playing ? 'pause' : 'play'));
            }
          };

    final queue = widget.queue;
    if (queue != null) {
      MediaQuery.disableAnimationsOf(context);
      void stop() {
        if (p == null) {
          unawaited(_command('stop'));
        } else {
          p.close();
          queue.resumeMusic();
        }
      }

      final green = (display.enabled ? Colors.white : display.palette.accent);
      final width = MediaQuery.sizeOf(context).width;
      final compact = width < 790;
      final narrow = width < 530;
      final mobile = display.device.resolve(width) == InterfaceLayout.mobile;
      final percent = '${(queue.volume * 100).round()}%';
      final volumeControls = Row(
        children: [
          IconButton(
            tooltip: queue.muted ? 'Unmute' : 'Mute',
            color: queue.muted ? green : Colors.white,
            onPressed: queue.toggleMute,
            icon: Icon(
              queue.muted || queue.volume == 0
                  ? Icons.volume_off_rounded
                  : queue.volume < 0.5
                  ? Icons.volume_down_rounded
                  : Icons.volume_up_rounded,
            ),
          ),
          Expanded(
            child: Tooltip(
              message: 'Volume $percent',
              child: Slider(
                key: const ValueKey('volume'),
                value: queue.volume,
                activeColor: queue.muted ? Colors.white38 : green,
                inactiveColor: Colors.white24,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                semanticFormatterCallback: (value) =>
                    '${(value * 100).round()}%',
                onChanged: queue.setVolume,
              ),
            ),
          ),
        ],
      );
      final volume = SizedBox(width: narrow ? 140 : 152, child: volumeControls);
      final title = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            error != null
                ? 'Playback failed'
                : ended
                ? 'Finished'
                : loading
                ? 'Loading...'
                : playing
                ? 'Now playing'
                : 'Paused',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: error == null ? green : Colors.red.shade200,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 3),
          Tooltip(
            message: widget.track.path,
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      );
      final timeline = error != null
          ? Tooltip(
              message: error,
              child: Text(error, maxLines: 2, overflow: TextOverflow.ellipsis),
            )
          : Row(
              children: [
                Text(_time(position)),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: green,
                      inactiveTrackColor: display.enabled
                          ? Colors.white54
                          : Colors.white24,
                      thumbColor: green,
                      trackHeight: display.enabled ? 6 : 3,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 6,
                      ),
                    ),
                    child: slider,
                  ),
                ),
                Text(_time(duration)),
              ],
            );
      final collapse = IconButton(
        tooltip: queue.collapsed ? 'Expand player' : 'Collapse player',
        color: Colors.white70,
        onPressed: queue.toggleCollapsed,
        icon: Icon(
          queue.collapsed ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
        ),
      );
      if (queue.collapsed && !queue.fullScreen) {
        return Material(
          color: display.playerColor,
          child: Row(
            children: [
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white),
                ),
              ),
              IconButton(
                tooltip: playing ? 'Pause' : 'Play',
                color: green,
                onPressed: toggle,
                icon: Icon(playing ? Icons.pause : Icons.play_arrow),
              ),
              IconButton(
                tooltip: p == null ? 'Next track' : 'Next chapter',
                color: Colors.white,
                disabledColor: Colors.white30,
                onPressed: p != null
                    ? (loading ||
                              error != null ||
                              (p.chapter + 1 == p.chapters.length &&
                                  p.index + 1 == p.markers.length)
                          ? null
                          : () => p.navigate(1))
                    : queue.hasNext
                    ? queue.next
                    : null,
                icon: const Icon(Icons.skip_next_rounded),
              ),
              ..._noteActions(),
              collapse,
            ],
          ),
        );
      }
      final controls = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (p == null && widget.track.kind == MediaKind.video)
            IconButton(
              tooltip: 'Play video',
              color: Colors.white,
              onPressed: queue.showVideo,
              icon: const Icon(Icons.movie_outlined),
            )
          else if (p == null)
            IconButton(
              tooltip: queue.shuffle ? 'Shuffle: on' : 'Shuffle: off',
              color: queue.shuffle ? green : Colors.white70,
              onPressed: queue.toggleShuffle,
              icon: const Icon(Icons.shuffle_rounded),
            ),
          IconButton(
            tooltip: p == null ? 'Previous track' : 'Previous chapter',
            color: Colors.white,
            disabledColor: Colors.white30,
            onPressed: p != null
                ? (loading || error != null ? null : () => p.navigate(-1))
                : queue.hasPrevious
                ? queue.previous
                : null,
            icon: const Icon(Icons.skip_previous_rounded),
          ),
          if (p != null)
            IconButton(
              color: Colors.white,
              tooltip: 'Back ${p.shelf.back} seconds',
              onPressed: loading || error != null
                  ? null
                  : () => p.skip(-1000 * p.shelf.back),
              icon: const Icon(Icons.replay),
            ),
          IconButton.filled(
            tooltip: error != null
                ? 'Retry'
                : playing
                ? 'Pause'
                : 'Play',
            style: IconButton.styleFrom(
              backgroundColor: green,
              foregroundColor: Colors.black,
            ),
            onPressed: toggle,
            icon: Icon(
              error != null
                  ? Icons.refresh
                  : playing
                  ? Icons.pause
                  : Icons.play_arrow,
            ),
          ),
          if (p != null)
            IconButton(
              color: Colors.white,
              tooltip: 'Forward ${p.shelf.forward} seconds',
              onPressed: loading || error != null
                  ? null
                  : () => p.skip(1000 * p.shelf.forward),
              icon: const Icon(Icons.forward),
            ),
          IconButton(
            tooltip: p == null ? 'Next track' : 'Next chapter',
            color: Colors.white,
            disabledColor: Colors.white30,
            onPressed: p != null
                ? (loading ||
                          error != null ||
                          (p.chapter + 1 == p.chapters.length &&
                              p.index + 1 == p.markers.length)
                      ? null
                      : () => p.navigate(1))
                : queue.hasNext
                ? queue.next
                : null,
            icon: const Icon(Icons.skip_next_rounded),
          ),
          if (p == null)
            IconButton(
              tooltip: switch (queue.repeat) {
                MusicRepeatMode.off => 'Repeat: off',
                MusicRepeatMode.all => 'Repeat: all',
                MusicRepeatMode.one => 'Repeat: one',
              },
              color: queue.repeat == MusicRepeatMode.off
                  ? Colors.white70
                  : green,
              onPressed: queue.cycleRepeat,
              icon: Icon(
                queue.repeat == MusicRepeatMode.one
                    ? Icons.repeat_one_rounded
                    : Icons.repeat_rounded,
              ),
            ),
          if (!queue.fullScreen && !mobile) ...[
            const SizedBox(width: 4),
            IconButton(
              tooltip: 'Stop',
              color: Colors.white,
              onPressed: stop,
              icon: const Icon(Icons.stop_rounded),
            ),
          ],
          if (!queue.fullScreen)
            IconButton(
              tooltip: 'Full screen',
              color: Colors.white,
              onPressed: queue.toggleFullScreen,
              icon: const Icon(Icons.fullscreen),
            ),
          if (!queue.fullScreen) collapse,
        ],
      );
      final speed = PopupMenuButton<double>(
        tooltip: 'Playback speed',
        initialValue: (p?.shelf.speed ?? queue.speed),
        onSelected: (v) async {
          if (p != null) {
            p.shelf.speed = v;
            p.shelf.save();
            await p.command('speed', {'speed': v});
            return;
          }
          await _command('speed', {'speed': v});
          if (mounted && _commandError == null) queue.speed = v;
        },
        itemBuilder: (_) => [
          for (final v in [
            0.5,
            0.75,
            1.0,
            1.25,
            1.5,
            1.75,
            2.0,
            if (p != null) ...[2.5, 3.0],
          ])
            PopupMenuItem(value: v, child: Text('$v×')),
        ],
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            '${(p?.shelf.speed ?? queue.speed)}×',
            style: TextStyle(color: green),
          ),
        ),
      );
      if (queue.fullScreen) {
        final nextSong = p == null ? _nextSong(queue) : null;
        return withMediaMarkdown(
          Material(
            color: display.playerColor,
            child: DefaultTextStyle(
              style: const TextStyle(color: Colors.white70),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 0),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'Stop',
                          color: Colors.white,
                          onPressed: stop,
                          icon: const Icon(Icons.close),
                        ),
                        const Spacer(),
                        ..._noteActions(),
                        speed,
                        IconButton(
                          tooltip: 'Minimize player',
                          onPressed: queue.toggleFullScreen,
                          icon: const Icon(
                            Icons.keyboard_arrow_down,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 12, 16, 0),
                    child: volumeControls,
                  ),
                  if (p == null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: Material(
                        color: Colors.white10,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          key: const ValueKey('play-next'),
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => unawaited(_showQueue(queue)),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                            child: Row(
                              children: [
                                if (nextSong != null) ...[
                                  Artwork(nextSong.path, 'music', size: 40),
                                  const SizedBox(width: 12),
                                ],
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Play next',
                                        style: TextStyle(
                                          color: green,
                                          fontSize: 12,
                                        ),
                                      ),
                                      Text(
                                        nextSong?.displayName ?? 'End of queue',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(
                                  Icons.queue_music,
                                  color: Colors.white70,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  Expanded(
                    child: Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(24),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 540),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Artwork(
                                widget.track.path,
                                'music',
                                size: width.clamp(180, 420) * .65,
                              ),
                              const SizedBox(height: 24),
                              Text(
                                name,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                              Text(
                                p != null
                                    ? p.chapters[p.chapter].title
                                    : [
                                        ?widget.track.artist,
                                        ?widget.track.album,
                                      ].join(' · '),
                              ),
                              const SizedBox(height: 24),
                              timeline,
                              FittedBox(fit: BoxFit.scaleDown, child: controls),
                              if (p != null && !loading && error == null)
                                _BookDetails(player: p),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }
      return Material(
        color: display.playerColor,
        child: DefaultTextStyle(
          style: const TextStyle(color: Colors.white70, fontSize: 13),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 12 : 24,
              vertical: 10,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    if (width >= 960) ...[
                      Icon(Icons.music_note_rounded, color: green, size: 28),
                      const SizedBox(width: 12),
                    ],
                    Expanded(child: title),
                    speed,
                    ..._noteActions(),
                    const SizedBox(width: 12),
                    if (!compact && !queue.reading) ...[
                      Expanded(flex: 2, child: timeline),
                      const SizedBox(width: 24),
                    ],
                    if (!narrow)
                      Flexible(
                        flex: 3,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: controls,
                        ),
                      ),
                    if (!compact || narrow) volume,
                  ],
                ),
                if (compact && !narrow)
                  Row(
                    children: [
                      if (!queue.reading)
                        Expanded(child: timeline)
                      else
                        const Spacer(),
                      volume,
                    ],
                  ),
                if (narrow && !queue.reading) timeline,
                if (narrow) FittedBox(fit: BoxFit.scaleDown, child: controls),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Now playing'),
        actions: [
          insertLinkButton(tooltip: 'Insert timestamp', link: _currentMoment),
          markdownButton(),
        ],
      ),
      body: withMediaMarkdown(
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(24),
              children: [
                Icon(
                  Icons.music_note_outlined,
                  size: 72,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(height: 24),
                Text(
                  name,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 24),
                if (error != null)
                  Text(
                    'Could not play this track. $error',
                    textAlign: TextAlign.center,
                  )
                else if (loading)
                  const Center(child: DisplayLoading())
                else ...[
                  slider,
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _time(position),
                        semanticsLabel: 'Elapsed ${_time(position)}',
                      ),
                      Text(_time(duration)),
                    ],
                  ),
                ],
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: toggle,
                      icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                      label: Text(playing ? 'Pause' : 'Play'),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton.icon(
                      onPressed: current
                          ? () => unawaited(_command('stop'))
                          : null,
                      icon: const Icon(Icons.stop),
                      label: const Text('Stop'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _bookTime(int ms) {
  final d = Duration(milliseconds: ms);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.inHours > 0 ? '${d.inHours}:' : ''}${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
}

class _BookDetails extends StatelessWidget {
  const _BookDetails({required this.player});
  final BookPlayer player;

  Widget _menu<T>(
    String label,
    List<T> options,
    String Function(T) text,
    ValueChanged<T> choose,
  ) => PopupMenuButton<T>(
    onSelected: choose,
    itemBuilder: (_) => [
      for (final value in options)
        PopupMenuItem(value: value, child: Text(text(value))),
    ],
    child: Chip(label: Text(label)),
  );

  @override
  Widget build(BuildContext context) {
    final p = player, s = p.shelf;
    final c = p.chapters[p.chapter];
    final span = p.chapterEnd - c.start;
    final left = p.deadline?.difference(DateTime.now()).inMilliseconds;
    return Theme(
      data: ThemeData.dark(),
      child: Column(
        children: [
          if (p.total > 0) ...[
            Text(
              'Book  ${_bookTime(p.elapsed)} / ${_bookTime(p.total)}  ·  ${_bookTime(p.remaining)} left',
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: (p.elapsed / p.total).clamp(0, 1)),
          ] else
            Text('File ${p.index + 1} of ${p.markers.length}'),
          if (span > 0)
            Text(
              'Chapter  ${_bookTime(p.position - c.start)} / ${_bookTime(span)}',
            ),
          Wrap(
            spacing: 8,
            alignment: WrapAlignment.center,
            children: [
              for (final back in [true, false])
                _menu<int>(
                  '${back ? '−' : '+'}${back ? s.back : s.forward}s',
                  [5, 10, 15, 20, 30, 45, 60],
                  (v) => '$v seconds',
                  (v) {
                    p.configureSkip(back, v);
                  },
                ),
              _menu<int>(
                left == null
                    ? 'Sleep timer'
                    : display.enabled
                    ? 'Sleep ${(left.clamp(0, 86400000) / 60000).ceil()} min'
                    : 'Sleep ${_bookTime(left.clamp(0, 86400000))}',
                [0, 5, 10, 15, 30, 45, 60, 90],
                (v) => v == 0 ? 'Off' : '$v minutes',
                (v) => v == 0 ? p.cancelSleep() : p.sleep(Duration(minutes: v)),
              ),
            ],
          ),
          ExpansionTile(
            key: PageStorageKey('chapters:${p.book!.id}'),
            title: const Text('Chapters'),
            children: [
              for (int i = 0; i < p.markers.length; i++)
                for (final marker in p.markers[i])
                  ListTile(
                    selected: i == p.index && marker == c,
                    title: Text(marker.title),
                    trailing: Text(_bookTime(marker.start)),
                    onTap: () => p.seek(i, marker.start),
                  ),
            ],
          ),
        ],
      ),
    );
  }
}
