import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'media_scanner.dart';

class MusicPlayerPage extends StatefulWidget {
  const MusicPlayerPage({super.key, required this.track});

  final LibraryMediaFile track;

  @override
  State<MusicPlayerPage> createState() => _MusicPlayerPageState();
}

class _MusicPlayerPageState extends State<MusicPlayerPage> {
  static final _channel = MethodChannel(
    Platform.isWindows ? 'poliplay/windows_music' : 'poliplay/android_music',
  );

  Future<void> _open() => _command('open', {
    'path': widget.track.path,
    'title': widget.track.name,
  });

  late final Timer _timer;
  Map<Object?, Object?> _state = const {};
  bool _pending = false;
  bool _opened = false;
  String? _commandError;
  double? _seekPreview;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
    final interval = Platform.isWindows ? const Duration(milliseconds: 500) : const Duration(seconds: 2);
    _timer = Timer.periodic(interval, (_) {
      if (_opened && _seekPreview == null) unawaited(_command('state'));
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  Future<void> _command(String name, [Map<String, Object>? args]) async {
    if (_pending && name == 'state') return;
    _pending = true;
    try {
      final state = await _channel.invokeMapMethod<Object?, Object?>(name, args);
      if (!mounted) return;
      setState(() {
        _state = state ?? const {};
        _opened = true;
        _commandError = null;
      });
      if (name == 'stop') Navigator.of(context).pop();
    } on PlatformException catch (error) {
      if (mounted) setState(() => _commandError = error.message ?? 'Playback failed.');
    } finally {
      _pending = false;
    }
  }

  String _time(num milliseconds) {
    final seconds = (milliseconds ~/ 1000).clamp(0, 8640000);
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final current = _state['path'] == widget.track.path;
    final playing = current && _state['playing'] == true;
    final loading = !_opened || (current && _state['loading'] == true);
    final error = _commandError ?? (current ? _state['error'] as String? : null);
    final duration = (_state['duration'] as num?)?.toDouble() ?? 0;
    final position = (_seekPreview ?? (_state['position'] as num?)?.toDouble() ?? 0)
        .clamp(0.0, duration > 0 ? duration : 0.0)
        .toDouble();
    final canSeek = current && duration > 0 && _state['seekable'] == true && error == null;

    return Scaffold(
      appBar: AppBar(title: const Text('Now playing')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(24),
            children: [
              Icon(Icons.music_note_outlined, size: 72, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 24),
              Text(widget.track.name, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 24),
              if (error != null)
                Text('Could not play this track. $error', textAlign: TextAlign.center)
              else if (loading)
                const Center(child: CircularProgressIndicator())
              else ...[
                Slider(
                  value: position,
                  max: duration > 0 ? duration : 1,
                  onChanged: canSeek ? (value) => setState(() => _seekPreview = value) : null,
                  onChangeEnd: canSeek ? (value) {
                    setState(() => _seekPreview = null);
                    unawaited(_command('seek', {'position': value.round()}));
                  } : null,
                ),
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  Text(_time(position), semanticsLabel: 'Elapsed ${_time(position)}'),
                  Text(_time(duration)),
                ]),
              ],
              const SizedBox(height: 20),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                FilledButton.icon(
                  onPressed: loading && error == null ? null : () {
                    if (!current || error != null) {
                      unawaited(_open());
                    } else {
                      unawaited(_command(playing ? 'pause' : 'play'));
                    }
                  },
                  icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                  label: Text(playing ? 'Pause' : 'Play'),
                ),
                const SizedBox(width: 12),
                OutlinedButton.icon(
                  onPressed: current ? () => unawaited(_command('stop')) : null,
                  icon: const Icon(Icons.stop),
                  label: const Text('Stop'),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
