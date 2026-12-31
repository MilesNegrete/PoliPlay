import 'eink.dart';
import 'diagnostics.dart';

import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

// media_kit_video's controls use the SDK Material widgets.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'book_notes.dart';
import 'linked_quote.dart';
import 'media_link.dart';
import 'media_note_controls.dart';
import 'media_notes.dart';
import 'media_scanner.dart';
import 'video_history.dart';
import 'video_playback.dart';

const videoLocalizations = DefaultMaterialLocalizations.delegate;

class VideoPage extends StatefulWidget {
  const VideoPage({
    super.key,
    required this.file,
    required this.history,
    this.audioOnly = false,
    this.startAt,
    this.notes,
    this.onQuote,
    this.onMediaLink,
  });
  final bool audioOnly;
  final LibraryMediaFile file;
  final VideoHistory history;
  final Duration? startAt;
  final BookNotes? notes;
  final Future<void> Function(LinkedQuote)? onQuote;
  final Future<void> Function(MediaLink)? onMediaLink;

  @override
  State<VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<VideoPage>
    with WidgetsBindingObserver, MediaNoteControls<VideoPage> {
  bool _native = false;
  MethodChannel? _nativeChannel;
  Duration? _nativePosition;
  Player? _player;
  VideoController? _controller;
  Timer? _timer;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  String? _error;
  bool _started = false;
  bool _failedSave = false;
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  bool _followedStart = false;

  String get _source => mediaSourceKey(widget.file.path);

  String get _kind => widget.file.kind == MediaKind.music ? 'music' : 'video';

  @override
  String get mediaBackLabel =>
      widget.audioOnly || widget.file.kind == MediaKind.music
      ? 'Back to audio'
      : 'Back to video';

  @override
  IconData get mediaBackIcon =>
      widget.audioOnly || widget.file.kind == MediaKind.music
      ? Icons.headphones
      : Icons.movie_outlined;

  @override
  Future<void> Function(LinkedQuote)? get followBookQuote => widget.onQuote;

  Duration get _resume =>
      widget.startAt ?? widget.history.resume(widget.file.path);

  int get _positionMs =>
      _nativePosition?.inMilliseconds ??
      _player?.state.position.inMilliseconds ??
      0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    notebook = widget.notes;
    if (notebook == null) {
      unawaited(
        loadMediaNotebook(
          () => openFileNotebook(
            kind: _kind,
            path: widget.file.path,
            title: widget.file.displayName,
          ),
        ),
      );
    }
    _open();
  }

  Future<void> seekTo(int milliseconds) async {
    final target = Duration(milliseconds: milliseconds.clamp(0, 1 << 30));
    if (_native) {
      await _nativeChannel?.invokeMethod<void>('seek', milliseconds);
      _nativePosition = target;
      return;
    }
    await _player?.seek(target);
  }

  @override
  Future<void> followMediaLink(MediaLink link) async {
    if (link.kind == _kind &&
        link.source == _source &&
        link.milliseconds != null) {
      await seekTo(link.milliseconds!);
      return;
    }
    if (widget.onMediaLink != null) {
      await widget.onMediaLink!(link);
      return;
    }
    mediaNoteMessage(missingMedia);
  }

  Future<MediaLink?> _currentMoment() async {
    return MediaLink.moment(
      kind: _kind,
      path: widget.file.path,
      milliseconds: _positionMs,
    );
  }

  Future<void> _open() async {
    try {
      if (Platform.isIOS) {
        final native = await playbackChannel.invokeMethod<bool>('prepareVideo');
        if (!mounted) return;
        if (native == true) {
          setState(() => _native = true);
          return;
        }
      }
      MediaKit.ensureInitialized();
      final player = _player = Player();
      if (!widget.audioOnly) {
        _controller = VideoController(
          player,
          configuration: const VideoControllerConfiguration(
            enableHardwareAcceleration: true,
          ),
        );
      }
      if (Platform.isIOS) setState(() {});
      await configureLocalPlayback(player, widget.file.path);
      _subscriptions.addAll([
        player.stream.position.listen((p) {
          if (p > Duration.zero) _started = true;
        }),
        player.stream.playing.listen((playing) {
          _timer?.cancel();
          if (playing) {
            _timer = Timer.periodic(
              const Duration(seconds: 10),
              (_) => _save(flush: false),
            );
          } else {
            _save();
          }
        }),
        player.stream.completed.listen((done) {
          if (done) _save();
        }),
        player.stream.error.listen(_fail),
      ]);
      final path = widget.file.path;
      await player.open(Media(path, start: _resume), play: !widget.audioOnly);
      if (widget.audioOnly && mounted) {
        await player.setVideoTrack(VideoTrack.no());
        if (mounted) await player.play();
      }
      if (widget.startAt != null && mounted) {
        await seekTo(_resume.inMilliseconds);
      }
    } catch (error) {
      _fail(error.toString());
    }
  }

  void _fail(String message) {
    if (!mounted || _error != null) return;
    diagnosticLog.record(
      widget.file.kind == MediaKind.video
          ? DiagnosticEvent.video
          : DiagnosticEvent.music,
    );
    setState(() => _error = message);
    _release();
  }

  Future<void> _save({bool flush = true}) async {
    final state = _player?.state;
    if (_nativePosition == null &&
        (state == null || (!_started && !state.completed))) {
      return;
    }
    try {
      await widget.history.save(
        widget.file.path,
        _nativePosition ?? (state!.completed ? Duration.zero : state.position),
        flush: flush,
      );
    } catch (_) {
      if (mounted && !_failedSave) {
        _failedSave = true;
        _messenger.currentState?.showSnackBar(
          const SnackBar(content: Text('Could not save video progress.')),
        );
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _save();
      if (!widget.audioOnly) _player?.pause();
    }
  }

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    await _save();
    return AppExitResponse.exit;
  }

  void _release() {
    _nativeChannel?.setMethodCallHandler(null);
    _save();
    _timer?.cancel();
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _subscriptions.clear();
    _player?.dispose();
    _player = null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _release();
    super.dispose();
  }

  List<Widget> _noteActions({Color? color}) => [
    insertLinkButton(
      tooltip: 'Insert timestamp',
      color: color,
      link: _currentMoment,
    ),
    markdownButton(color: color),
  ];

  Widget _withNotes(Widget child) => withMediaMarkdown(child);

  @override
  Widget build(BuildContext context) {
    final player = _player;
    if (_native && _error == null) {
      return ScaffoldMessenger(
        key: _messenger,
        child: Scaffold(
          appBar: AppBar(
            title: Text(widget.file.displayName),
            actions: _noteActions(),
          ),
          body: _withNotes(
            UiKitView(
              viewType: 'poliplay/video',
              creationParamsCodec: const StandardMessageCodec(),
              creationParams: {
                'path': widget.file.path,
                'offset': _resume.inMilliseconds,
                'audioOnly': widget.audioOnly,
              },
              onPlatformViewCreated: (id) {
                if (!mounted) return;
                _nativeChannel = MethodChannel('poliplay/video/$id')
                  ..setMethodCallHandler((call) async {
                    if (call.method == 'error') {
                      _fail(call.arguments as String);
                    } else if (call.method == 'position') {
                      _nativePosition = Duration(
                        milliseconds: call.arguments as int,
                      );
                      if (_nativePosition == Duration.zero) await _save();
                    }
                  });
                _timer = Timer.periodic(
                  const Duration(seconds: 10),
                  (_) => _save(flush: false),
                );
                if (widget.startAt != null && !_followedStart) {
                  _followedStart = true;
                  unawaited(seekTo(widget.startAt!.inMilliseconds));
                }
              },
            ),
          ),
        ),
      );
    }
    if (player == null && _error == null) {
      return Scaffold(
        appBar: AppBar(
          title: Text(widget.file.displayName),
          actions: _noteActions(),
        ),
        body: _withNotes(const Center(child: CircularProgressIndicator())),
      );
    }
    if (player == null) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.file.name), actions: _noteActions()),
        body: _withNotes(
          Center(child: Text('Unable to play this file.\n$_error')),
        ),
      );
    }
    if (widget.audioOnly || widget.file.kind == MediaKind.music) {
      return Scaffold(
        appBar: AppBar(
          title: Text(widget.file.displayName),
          actions: [
            ..._noteActions(),
            if (widget.audioOnly)
              IconButton(
                tooltip: 'Play video',
                icon: const Icon(Icons.movie_outlined),
                onPressed: () async {
                  await player.pause();
                  await _save();
                  if (!context.mounted) return;
                  _started = false;
                  Navigator.of(context).pushReplacement(
                    MaterialPageRoute<void>(
                      builder: (_) => VideoPage(
                        file: widget.file,
                        history: widget.history,
                        onQuote: widget.onQuote,
                        onMediaLink: widget.onMediaLink,
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
        body: _withNotes(
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.headphones, size: 80),
                StreamBuilder<Duration>(
                  stream: player.stream.position.distinct(
                    (a, b) => display.defer(a.inMilliseconds, b.inMilliseconds),
                  ),
                  builder: (_, snapshot) {
                    final duration = player.state.duration.inMilliseconds;
                    final position = player.state.position;
                    return Column(
                      children: [
                        Slider(
                          value: position.inMilliseconds
                              .clamp(0, duration)
                              .toDouble(),
                          max: duration.toDouble(),
                          onChanged: duration > 0
                              ? (v) => player.seek(
                                  Duration(milliseconds: v.round()),
                                )
                              : null,
                        ),
                        Text(
                          '${position.toString().split(".").first} / ${player.state.duration.toString().split(".").first}',
                        ),
                      ],
                    );
                  },
                ),
                StreamBuilder<bool>(
                  stream: player.stream.playing,
                  builder: (_, snapshot) => IconButton(
                    iconSize: 48,
                    onPressed: player.playOrPause,
                    icon: Icon(
                      player.state.playing ? Icons.pause : Icons.play_arrow,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final bar = <Widget>[
      const BackButton(color: Colors.white),
      Expanded(
        child: Text(
          widget.file.name,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white),
        ),
      ),
      ..._noteActions(color: Colors.white),
      PopupMenuButton<Object>(
        tooltip: 'Audio, subtitles and speed',
        icon: const Icon(Icons.tune, color: Colors.white),
        itemBuilder: (_) {
          // The controls can fade out and dispose the button while its
          // menu is open. Run actions on the menu route itself.
          final state = player.state;
          return [
            const PopupMenuItem(enabled: false, child: Text('Playback speed')),
            for (final rate in [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0])
              CheckedPopupMenuItem(
                value: rate,
                checked: state.rate == rate,
                onTap: () => player.setRate(rate),
                child: Text('$rate×'),
              ),
            const PopupMenuItem(enabled: false, child: Text('Audio')),
            for (final track in state.tracks.audio)
              if (track.id != 'no')
                CheckedPopupMenuItem(
                  value: track,
                  checked: state.track.audio == track,
                  onTap: () => player.setAudioTrack(track),
                  child: Text(
                    track.title ?? track.language ?? 'Audio ${track.id}',
                  ),
                ),
            const PopupMenuItem(enabled: false, child: Text('Subtitles')),
            for (final track in state.tracks.subtitle)
              CheckedPopupMenuItem(
                value: track,
                checked: state.track.subtitle == track,
                onTap: () => player.setSubtitleTrack(track),
                child: Text(
                  track.id == 'no'
                      ? 'Off'
                      : track.title ??
                            track.language ??
                            'Subtitles ${track.id}',
                ),
              ),
          ];
        },
      ),
    ];
    final mobile = MaterialVideoControlsThemeData(topButtonBar: bar);
    final desktop = MaterialDesktopVideoControlsThemeData(topButtonBar: bar);
    return ScaffoldMessenger(
      key: _messenger,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: _withNotes(
            MaterialVideoControlsTheme(
              normal: mobile,
              fullscreen: mobile,
              child: MaterialDesktopVideoControlsTheme(
                normal: desktop,
                fullscreen: desktop,
                child: Video(controller: _controller!),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
