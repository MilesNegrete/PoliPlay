import 'package:flutter/material.dart';

import 'music_player.dart';

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key, required this.player});

  final MusicPlayer player;

  @override
  Widget build(BuildContext context) {
    if (!TickerMode.valuesOf(context).enabled) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final title = player.title;
        if (title == null) return const SizedBox.shrink();
        return Material(
          color: const Color(0xFF18201D),
          child: IconButtonTheme(
            data: IconButtonThemeData(
              style: IconButton.styleFrom(
                foregroundColor: Colors.white,
                disabledForegroundColor: Colors.white30,
                visualDensity: VisualDensity.compact,
              ),
            ),
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: const Color(0xFFB9EF6A),
                inactiveTrackColor: Colors.white24,
                thumbColor: const Color(0xFFB9EF6A),
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                trackHeight: 3,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final wide = constraints.maxWidth >= 740;
                    final track = Row(
                      children: [
                        const Icon(
                          Icons.equalizer_rounded,
                          color: Color(0xFFB9EF6A),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                'Track ${player.index + 1} of ${player.count}',
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Stop',
                          onPressed: player.stop,
                          icon: const Icon(Icons.stop_rounded),
                        ),
                      ],
                    );
                    final controls = Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Previous track',
                          onPressed: player.index > 0 ? player.previous : null,
                          icon: const Icon(Icons.skip_previous_rounded),
                        ),
                        IconButton.filled(
                          tooltip: player.playing ? 'Pause' : 'Play',
                          style: IconButton.styleFrom(
                            backgroundColor: const Color(0xFFB9EF6A),
                            foregroundColor: const Color(0xFF18201D),
                          ),
                          onPressed: player.toggle,
                          icon: Icon(
                            player.playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Next track',
                          onPressed: player.index + 1 < player.count
                              ? player.next
                              : null,
                          icon: const Icon(Icons.skip_next_rounded),
                        ),
                      ],
                    );
                    final volume = Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: player.volume == 0 ? 'Unmute' : 'Mute',
                          onPressed: player.mute,
                          icon: Icon(
                            player.volume == 0
                                ? Icons.volume_off_rounded
                                : Icons.volume_up_rounded,
                          ),
                        ),
                        SizedBox(
                          width: wide ? 120 : 96,
                          child: Slider(
                            value: player.volume.clamp(0, 100).toDouble(),
                            max: 100,
                            semanticFormatterCallback: (v) =>
                                'Volume ${v.round()}%',
                            onChanged: player.setVolume,
                          ),
                        ),
                      ],
                    );
                    final seek = _SeekBar(
                      key: ValueKey((player.index, title)),
                      player: player,
                    );
                    if (!wide) {
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          track,
                          seek,
                          Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [controls, volume],
                          ),
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: track),
                        Expanded(
                          flex: 2,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [controls, seek],
                          ),
                        ),
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: volume,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SeekBar extends StatefulWidget {
  const _SeekBar({super.key, required this.player});
  final MusicPlayer player;
  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  double? _drag;

  String _time(Duration d) {
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '${d.inMinutes}:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    final total = player.duration.inMilliseconds;
    return StreamBuilder<Duration>(
      stream: player.positions,
      builder: (context, _) {
        final max = total > 0 ? total.toDouble() : 1.0;
        final value = (_drag ?? player.position.inMilliseconds.toDouble())
            .clamp(0.0, max);
        return DefaultTextStyle(
          style: const TextStyle(
            fontSize: 12,
            color: Colors.white70,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
          child: Row(
            children: [
              Text(_time(Duration(milliseconds: value.round()))),
              Expanded(
                child: Slider(
                  value: value,
                  max: max,
                  semanticFormatterCallback: (v) =>
                      'Seek to ${_time(Duration(milliseconds: v.round()))}',
                  onChanged: total > 0
                      ? (v) => setState(() => _drag = v)
                      : null,
                  onChangeEnd: (v) {
                    player.seek(Duration(milliseconds: v.round()));
                    setState(() => _drag = null);
                  },
                ),
              ),
              Text(_time(player.duration)),
            ],
          ),
        );
      },
    );
  }
}
