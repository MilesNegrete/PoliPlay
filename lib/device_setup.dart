import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'device.dart';
import 'eink.dart';

enum SetupResult { done, add, manage }

class DeviceSetup extends StatefulWidget {
  const DeviceSetup({
    super.key,
    required this.sections,
    required this.hidden,
    required this.saveSections,
    this.settings = false,
    this.persist,
  });
  final Map<String, String> sections;
  final Set<String> hidden;
  final VoidCallback saveSections;
  final bool settings;
  final Future<void> Function()? persist;
  @override
  State<DeviceSetup> createState() => _DeviceSetupState();
}

class _DeviceSetupState extends State<DeviceSetup> {
  final d = display.device;
  late bool settings = widget.settings;
  bool busy = false;
  String? error;
  final scroll = ScrollController();
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (!settings && d.step == 0 && !d.complete) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) (widget.persist ?? display.update)().catchError(report);
      });
    }
  }

  void report(Object e) {
    if (mounted) {
      setState(
        () => error = 'Could not save device preferences. Check available storage and try again.',
      );
    }
  }

  void change(VoidCallback action) {
    setState(() {
      error = null;
      action();
    });
    (widget.persist ?? display.update)().catchError(report);
  }

  Future<void> finish(SetupResult result) async {
    if (busy) return;
    setState(() => busy = true);
    final previous = d.complete;
    d.complete = true;
    try {
      await (widget.persist ?? display.update)();
      if (mounted) Navigator.pop(context, result);
    } catch (e) {
      d.complete = previous;
      report(e);
      if (mounted) setState(() => busy = false);
    }
  }

  void go(int step) {
    change(() {
      settings = false;
      d.step = step;
      d.complete = false;
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Widget toggle(DeviceOption key, String title, {String? help}) {
    final detected = d.detected.contains(key);
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: detected || help != null
          ? Text([if (detected) 'Detected', ?help].join(' · '))
          : null,
      value: d.has(key),
      onChanged: (v) => change(() {
        d.set(key, v);
        if (key == DeviceOption.audioPlayer &&
            v &&
            !widget.hidden.contains('music')) {
          d.start = 'music';
        }
        if (key == DeviceOption.pageKeys) display.volume = v;
      }),
    );
  }

  Widget menu<T>(
    String label,
    T selected,
    Map<T, String> values,
    ValueChanged<T> set,
  ) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelLarge),
        DropdownButton<T>(
          isExpanded: true,
          value: selected,
          items: [
            for (final v in values.entries)
              DropdownMenuItem(
                value: v.key,
                child: Text(v.value, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) {
            if (v != null) change(() => set(v));
          },
        ),
      ],
    ),
  );
  List<Widget> device() => [
    menu(
      'Display',
      !display.enabled
          ? 0
          : d.colorInk
          ? 2
          : 1,
      {0: 'Standard', 1: 'E Ink', 2: 'Color E Ink'},
      (v) {
        display.enabled = v != 0;
        d.colorInk = v == 2;
        if (v == 2) display.covers = CoverStyle.original;
      },
    ),
    if (display.enabled)
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('E Ink & video preferences'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () async {
          await showDisplaySettings(context);
          if (mounted) setState(() {});
        },
      ),
    if (Platform.isAndroid || !settings) ...[
      toggle(
        DeviceOption.folding,
        'Foldable or dual screen',
        help: 'Use separate panes when space allows.',
      ),
      toggle(
        DeviceOption.laptop,
        'Android laptop or Chromebook',
        help: 'Prefer desktop navigation in wide windows.',
      ),
      toggle(
        DeviceOption.audioPlayer,
        'Dedicated audio player',
        help: 'Start in Music when available.',
      ),
      toggle(
        DeviceOption.pageKeys,
        'Physical page-turn buttons',
        help: 'Use volume keys while reading.',
      ),
    ],
    toggle(
      DeviceOption.lowMemory,
      'Low-powered device',
      help: 'Cache fewer covers and reduce motion.',
    ),
    menu('Interface layout', d.layout, {
      InterfaceLayout.automatic: 'Automatic',
      InterfaceLayout.mobile: 'Mobile',
      InterfaceLayout.tablet: 'Tablet',
      InterfaceLayout.desktop: 'Desktop',
    }, (v) => d.layout = v),
    TextButton.icon(
      onPressed: () => change(() {
        d.automatic();
        display.volume = d.has(DeviceOption.pageKeys);
      }),
      icon: const Icon(Icons.refresh),
      label: const Text('Restore automatic device detection'),
    ),
  ];
  List<Widget> preferences() => [
    toggle(DeviceOption.largeText, 'Larger text'),
    toggle(DeviceOption.largeControls, 'Larger touch targets'),
    if (display.enabled)
      const ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(Icons.check),
        title: Text('High contrast and reduced motion are on for E Ink.'),
      )
    else ...[
      menu('Color mode', display.colorMode, {
        for (final mode in ColorMode.values) mode: mode.label,
      }, (v) => display.colorMode = v),
      toggle(DeviceOption.contrast, 'High contrast'),
      toggle(DeviceOption.motion, 'Reduce motion'),
    ],
    toggle(
      DeviceOption.leftHanded,
      'Left-handed reading',
      help: 'Tap the left edge to advance.',
    ),
    toggle(
      DeviceOption.battery,
      'Battery conservation',
      help: 'Reduce motion and playback updates.',
    ),
  ];
  List<Widget> sections() {
    final visible = Map.of(widget.sections)
      ..removeWhere((key, _) => widget.hidden.contains(key));
    return [
      menu(
        'Starting section',
        visible.containsKey(d.start) ? d.start : 'home',
        visible,
        (v) => d.start = v,
      ),
      for (final item in widget.sections.entries.where((v) => v.key != 'home'))
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(item.value),
          value: !widget.hidden.contains(item.key),
          onChanged: (v) => change(() {
            if (v == true) {
              widget.hidden.remove(item.key);
            } else {
              widget.hidden.add(item.key);
              if (d.start == item.key) d.start = 'home';
            }
            widget.saveSections();
          }),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final step = d.step;
    final theme = Theme.of(context);
    final title = settings
        ? 'Device & Appearance'
        : [
            'Welcome to PoliPlay',
            'Your device',
            'Reading & controls',
            'Your library',
            'Add your media',
          ][step];
    Widget heading(String s) => Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 8),
      child: Text(s, style: theme.textTheme.titleLarge),
    );
    return PopScope(
      canPop: settings,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !settings && step > 0) go(step - 1);
      },
      child: DisplayFeatureSubScreen(
        child: Scaffold(
          appBar: AppBar(
            automaticallyImplyLeading: settings,
            leading: !settings && step > 0
                ? BackButton(onPressed: () => go(step - 1))
                : null,
            title: settings
                ? const Text('Settings')
                : Text('Step ${step + 1} of 5'),
            actions: [
              if (!settings)
                TextButton(
                  onPressed: busy ? null : () => finish(SetupResult.done),
                  child: const Text('Skip setup'),
                ),
            ],
          ),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: ListView(
                  controller: scroll,
                  padding: const EdgeInsets.fromLTRB(24, 18, 24, 36),
                  children: [
                    if (!settings && step == 0) ...[
                      const SizedBox(height: 30),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: BrandMark(size: 96, ink: display.monochrome),
                      ),
                      const SizedBox(height: 24),
                    ],
                    Text(
                      title,
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (settings) ...[
                      ...device(),
                      heading('Reading & controls'),
                      ...preferences(),
                      heading('Library sections'),
                      ...sections(),
                      if (Platform.isAndroid)
                        OutlinedButton(
                          onPressed: () => go(0),
                          child: const Text('Run setup again'),
                        ),
                    ] else if (step == 0)
                      const Text(
                        'Bring your books, music, videos and notes together. Choose how PoliPlay looks and works on this device. You can change these settings anytime.',
                      )
                    else if (step == 1)
                      ...device()
                    else if (step == 2)
                      ...preferences()
                    else if (step == 3)
                      ...sections()
                    else ...[
                      const Text(
                        'Choose a folder to scan for local media. You can add more folders later.',
                      ),
                      const SizedBox(height: 24),
                      FilledButton.icon(
                        onPressed: busy ? null : () => finish(SetupResult.add),
                        icon: const Icon(Icons.create_new_folder_outlined),
                        label: const Text('Add a media folder'),
                      ),
                      OutlinedButton(
                        onPressed: busy
                            ? null
                            : () => finish(SetupResult.manage),
                        child: const Text('Manage library folders'),
                      ),
                    ],
                    if (error != null)
                      Text(
                        error!,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    const SizedBox(height: 24),
                    if (!settings && step < 4)
                      FilledButton(
                        onPressed: () => go(step + 1),
                        child: Text(step == 0 ? 'Get started' : 'Continue'),
                      )
                    else
                      TextButton(
                        onPressed: busy ? null : () => finish(SetupResult.done),
                        child: Text(settings ? 'Done' : 'Set up later'),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
