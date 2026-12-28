import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'audiobooks.dart';
import 'media_scanner.dart';

Future<int> openPart(Player player, LibraryMediaFile file) async {
  final content = file.path.startsWith('content://');
  if (!content && !await File(file.path).exists()) {
    throw FileSystemException('Missing audiobook file', file.path);
  }
  final source = Media(content ? file.path : File(file.path).uri.toString());
  final ready = Completer<int>();
  final duration = player.stream.duration.listen((value) {
    if (value.inMilliseconds > 0 && !ready.isCompleted) {
      ready.complete(value.inMilliseconds);
    }
  });
  final error = player.stream.error.listen((message) {
    if (!ready.isCompleted) ready.completeError(Exception(message));
  });
  try {
    await Future.wait([
      player.open(source, play: false),
      ready.future.timeout(
        const Duration(seconds: 15),
        onTimeout: () => throw Exception('Cannot read ${file.name}'),
      ),
    ], eagerError: true);
    return await ready.future;
  } finally {
    await duration.cancel();
    await error.cancel();
  }
}

Future<List<Chapter>> readChapters(Player player) async {
  final native = player.platform as NativePlayer;
  final count =
      int.tryParse(await native.getProperty('chapter-list/count')) ?? 0;
  final chapters = <Chapter>[];
  for (var i = 0; i < count; i++) {
    final seconds = double.tryParse(
      await native.getProperty('chapter-list/$i/time'),
    );
    if (seconds == null || !seconds.isFinite) continue;
    final title = (await native.getProperty('chapter-list/$i/title')).trim();
    chapters.add((
      start: (seconds * 1000).round(),
      title: title.isEmpty ? 'Chapter ${i + 1}' : title,
    ));
  }
  return chapters;
}

String clock(int ms) {
  final d = Duration(milliseconds: ms);
  String two(int n) => (n % 60).toString().padLeft(2, '0');
  return '${d.inHours}:${two(d.inMinutes)}:${two(d.inSeconds)}';
}

class AudiobookPlayer extends StatefulWidget {
  const AudiobookPlayer({super.key, required this.book, required this.store});
  final Recording book;
  final Audiobooks store;
  @override
  State<AudiobookPlayer> createState() => _AudiobookPlayerState();
}

class _AudiobookPlayerState extends State<AudiobookPlayer>
    with WidgetsBindingObserver {
  final timeline = Timeline();
  Recording get book => widget.book;
  Audiobooks get store => widget.store;
  late final Player player;
  final subscriptions = <StreamSubscription<dynamic>>[];
  int part = -1, position = 0, lastSaved = 0;
  bool busy = true, initialized = false, ended = false;
  String? error;
  double? preview;
  Timer? sleep;
  bool sleepExpired = false;
  DateTime? deadline;
  int get chapter =>
      timeline.chapters.lastIndexWhere((c) => c.start <= position);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    guard(prepare);
  }

  Future<void> guard(Future<void> Function() work) async {
    try {
      await work();
    } catch (e) {
      if (mounted) fail(e.toString());
    }
  }

  void fail(String message) {
    setState(() => error = message);
    if (initialized) unawaited(player.pause());
  }

  Future<void> prepare() async {
    MediaKit.ensureInitialized();
    player = Player(
      configuration: const PlayerConfiguration(
        title: 'PoliPlay Audiobooks',
        protocolWhitelist: ['file', 'fd'],
      ),
    );
    initialized = true;
    for (final file in book.files) {
      final duration = await openPart(player, file);
      if (!mounted) return;
      final chapters = await readChapters(player);
      if (!mounted) return;
      setState(
        () => timeline.append(stem(file.displayName), duration, chapters),
      );
    }
    subscriptions.addAll([
      player.stream.position.listen((value) {
        if (!mounted || busy || ended || error != null) return;
        final limit = part + 1 < timeline.offsets.length
            ? timeline.offsets[part + 1]
            : timeline.total;
        final next = (timeline.offsets[part] + value.inMilliseconds).clamp(
          0,
          limit,
        );
        // Native position events can arrive much faster than the clock changes.
        if (next ~/ 200 == position ~/ 200) return;
        setState(() => position = next);
        if ((position - lastSaved).abs() >= 5000) checkpoint();
      }),
      player.stream.playing.listen((playing) {
        if (!mounted || busy) return;
        setState(() {});
        if (!playing) checkpoint();
      }),
      player.stream.error.listen((message) {
        if (mounted) fail(message);
      }),
      player.stream.completed.listen((done) {
        if (!mounted || busy || !done || ended || error != null) return;
        if (part + 1 < book.files.length) {
          jump(timeline.offsets[part + 1], play: true);
        } else {
          setState(() {
            ended = true;
            position = timeline.total;
          });
          checkpoint();
        }
      }),
    ]);
    final (index, ms) = store.resume(book);
    part = book.files.length - 1;
    final end = index == part ? timeline.total : timeline.offsets[index + 1];
    await move((timeline.offsets[index] + ms).clamp(0, end), false);
  }

  void checkpoint() {
    if (part < 0 || busy) return;
    lastSaved = position;
    store.remember(book, part, position - timeline.offsets[part]);
    unawaited(store.save());
  }

  void jump(int target, {bool? play}) {
    if (busy) return;
    final start = play ?? player.state.playing;
    setState(() => busy = true);
    guard(() => move(target.clamp(0, timeline.total), start));
  }

  Future<void> move(int target, bool play) async {
    final (index, ms) = timeline.locate(target);
    await player.pause();
    if (index != part || player.state.completed) {
      await openPart(player, book.files[index]);
    }
    if (!mounted) return;
    await player.setRate(store.rate);
    ended = target == timeline.total;
    await player.seek(Duration(milliseconds: ended ? 0 : ms));
    if (!mounted) return;
    setState(() {
      part = index;
      position = target;
      busy = false;
    });
    checkpoint();
    if (play && !ended && error == null && !sleepExpired) await player.play();
  }

  void setSleep(int minutes) {
    sleepExpired = false;
    sleep?.cancel();
    setState(
      () => deadline = minutes == 0
          ? null
          : DateTime.now().add(Duration(minutes: minutes)),
    );
    if (minutes > 0) {
      sleep = Timer(Duration(minutes: minutes), () {
        sleepExpired = true;
        setState(() => deadline = null);
        guard(player.pause);
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) checkpoint();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    checkpoint();
    sleep?.cancel();
    for (final sub in subscriptions) {
      sub.cancel();
    }
    if (initialized) unawaited(player.dispose());
    super.dispose();
  }

  Widget choice<T>(
    String label,
    T value,
    List<T> options,
    String unit,
    ValueChanged<T> change,
  ) {
    return PopupMenuButton<T>(
      initialValue: value,
      itemBuilder: (_) => [
        for (final v in options)
          PopupMenuItem(value: v, child: Text('$v$unit')),
      ],
      onSelected: (v) {
        setState(() => change(v));
        unawaited(store.save());
      },
      child: Chip(label: Text('$label $value$unit')),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(book.title)),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: error != null
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('Cannot play this recording. $error'),
                )
              : busy
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(),
                    Text(
                      'Loading audio · ${timeline.offsets.length} of ${book.files.length}',
                    ),
                  ],
                )
              : controls(),
        ),
      ),
    ),
  );

  Widget controls() {
    final chapters = timeline.chapters;
    final i = chapter;
    final c = chapters[i];
    final end = i + 1 < chapters.length
        ? chapters[i + 1].start
        : timeline.total;
    final playing = player.state.playing && !ended;
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Chapter ${i + 1} of ${chapters.length}',
          textAlign: TextAlign.center,
        ),
        Text(
          c.title,
          style: Theme.of(context).textTheme.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 16),
        Text(
          'Chapter   ${clock(position - c.start)} / ${clock(end - c.start)}',
        ),
        LinearProgressIndicator(value: (position - c.start) / (end - c.start)),
        const SizedBox(height: 20),
        Text(
          'Book   ${clock(preview?.round() ?? position)} / ${clock(timeline.total)}',
        ),
        Slider(
          value: preview ?? position.toDouble(),
          max: timeline.total.toDouble(),
          onChanged: (v) => setState(() => preview = v),
          onChangeEnd: (v) {
            preview = null;
            jump(v.round());
          },
        ),
        Text(
          '${clock(timeline.remaining(position, store.rate))} remaining at ${store.rate}×',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            IconButton(
              tooltip: 'Previous chapter',
              onPressed: () => jump(chapters[i > 0 ? i - 1 : 0].start),
              icon: const Icon(Icons.skip_previous),
            ),
            IconButton(
              tooltip: 'Back ${store.back} seconds',
              onPressed: () => jump(position - store.back * 1000),
              icon: const Icon(Icons.replay),
            ),
            IconButton.filled(
              iconSize: 36,
              tooltip: playing ? 'Pause' : 'Play',
              onPressed: () {
                sleepExpired = false;
                if (ended) {
                  jump(0, play: true);
                } else {
                  guard(player.playOrPause);
                }
              },
              icon: Icon(playing ? Icons.pause : Icons.play_arrow),
            ),
            IconButton(
              tooltip: 'Forward ${store.forward} seconds',
              onPressed: () => jump(position + store.forward * 1000),
              icon: const Icon(Icons.forward_rounded),
            ),
            IconButton(
              tooltip: 'Next chapter',
              onPressed: i + 1 < chapters.length ? () => jump(end) : null,
              icon: const Icon(Icons.skip_next),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          alignment: WrapAlignment.center,
          children: [
            choice(
              'Back',
              store.back,
              [5, 10, 15, 30, 60],
              's',
              (v) => store.back = v,
            ),
            choice(
              'Speed',
              store.rate,
              [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0],
              '×',
              (v) {
                store.rate = v;
                guard(() => player.setRate(v));
              },
            ),
            choice(
              'Forward',
              store.forward,
              [5, 10, 15, 30, 60],
              's',
              (v) => store.forward = v,
            ),
            PopupMenuButton<int>(
              onSelected: setSleep,
              itemBuilder: (_) => [
                for (final m in [0, 5, 10, 15, 30, 45, 60])
                  PopupMenuItem(
                    value: m,
                    child: Text(m == 0 ? 'Off' : '$m minutes'),
                  ),
              ],
              child: Chip(
                avatar: const Icon(Icons.bedtime_outlined),
                label: Text(
                  deadline == null
                      ? 'Sleep timer'
                      : 'Sleep at ${TimeOfDay.fromDateTime(deadline!).format(context)}',
                ),
              ),
            ),
          ],
        ),
        if (store.saveError != null) Text(store.saveError!),
        const Divider(),
      ],
    );
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: chapters.length + 1,
      itemBuilder: (_, index) {
        if (index == 0) return header;
        final n = index - 1;
        final ch = chapters[n];
        return ListTile(
          selected: n == i,
          leading: Text('${n + 1}'),
          title: Text(ch.title),
          trailing: Text(clock(ch.start)),
          onTap: () => jump(ch.start),
        );
      },
    );
  }
}
