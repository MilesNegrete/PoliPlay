import 'eink.dart';
import 'device.dart';
import 'markdown_controller.dart';

import 'dart:async';
import 'dart:ui' show DisplayFeatureType;

import 'live_markdown.dart';

import 'package:url_launcher/url_launcher.dart';
import 'package:material_ui/material_ui.dart';

import 'book_notes.dart';
import 'note_location.dart';
import 'linked_quote.dart';
import 'media_link.dart';

class MarkdownPane extends StatefulWidget {
  const MarkdownPane({
    super.key,
    required this.book,
    required this.reader,
    required this.onMarksChanged,
    this.onQuote,
    this.onMediaLink,
    this.backLabel = 'Back to book',
    this.backIcon = Icons.menu_book,
    this.linksLabel = 'Linked quotes',
    this.emptyLinksMessage =
        'Select a passage in a book and choose Insert linked quote.',
  });
  const MarkdownPane.standalone({
    super.key,
    required BookNotes notes,
    this.onQuote,
    this.onMediaLink,
    this.linksLabel = 'Linked quotes',
    this.emptyLinksMessage =
        'Select a passage in a book and choose Insert linked quote.',
  }) : book = notes,
       reader = null,
       onMarksChanged = null,
       backLabel = 'Back to book',
       backIcon = Icons.menu_book;

  final Future<void> Function(LinkedQuote)? onQuote;
  final Future<void> Function(MediaLink)? onMediaLink;
  final BookNotes? book;
  final Widget? reader;
  final VoidCallback? onMarksChanged;
  final String backLabel, linksLabel, emptyLinksMessage;
  final IconData backIcon;

  @override
  State<MarkdownPane> createState() => MarkdownPaneState();
}

class MarkdownPaneState extends State<MarkdownPane> {
  final _text = MarkdownController();
  final _scroll = ScrollController();
  final _focus = FocusNode();
  late final AppLifecycleListener _life;
  final _status = ValueNotifier<String>('Saved');
  Timer? _timer;
  Future<bool>? _saving;
  bool _preview = false;
  bool _visible = false;
  bool _dirty = false;
  double _share = .55;
  double? _dragShare;
  bool _split = false;
  double _offset = 0;

  @override
  void initState() {
    super.initState();
    if (widget.reader == null) {
      _preview = true;
      sync();
    }
    _life = AppLifecycleListener(onInactive: flush, onPause: flush);
  }

  @override
  void dispose() {
    if (_dirty && _saving == null) unawaited(flush());
    _life.dispose();
    _timer?.cancel();
    _text.dispose();
    _scroll.dispose();
    _focus.dispose();
    _status.dispose();
    super.dispose();
  }

  void sync() {
    if (_dirty || widget.book == null) return;
    final source = widget.book!.markdown;
    if (source != _text.text) {
      final cursor = _text.selection.isValid
          ? _text.selection.extentOffset.clamp(0, source.length)
          : source.length;
      _text.value = TextEditingValue(
        text: source,
        selection: TextSelection.collapsed(offset: cursor),
      );
    }
    _status.value = widget.book!.warning ?? 'Saved';
  }

  Future<void> toggle() async {
    final book = widget.book;
    if (book == null) return;
    if (_visible) {
      _focus.unfocus();
      if (!await flush() || !mounted) return;
      if (_scroll.hasClients) _offset = _scroll.offset;
      setState(() => _visible = false);
      return;
    }
    try {
      await book.reload();
      if (!mounted) return;
      sync();
      widget.onMarksChanged?.call();
      setState(() => _visible = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) {
          _scroll.jumpTo(_offset.clamp(0, _scroll.position.maxScrollExtent));
        }
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not open Markdown. $e')));
      }
    }
  }

  Future<void> insertMediaLink(MediaLink link) async {
    await insertBlock(link.markdown);
  }

  Future<void> insertQuote(LinkedQuote quote) async {
    if (widget.reader != null && !_visible) await toggle();
    if (!mounted || (widget.reader != null && !_visible)) return;
    // Saving a comment may already have written this link inside a highlight.
    final source = _text.text;
    final target = '](${quote.href})';
    final index = source.indexOf(target);
    if (index < 0 ||
        !LinkedQuote.parse(source).any((q) => q.href == quote.href)) {
      await insertBlock(quote.markdown);
      return;
    }
    if (_preview) setState(() => _preview = false);
    _text.selection = TextSelection.collapsed(offset: index + target.length);
    _focus.requestFocus();
  }

  Future<void> insertBlock(String block) async {
    if (widget.reader != null && !_visible) await toggle();
    if (!mounted || (widget.reader != null && !_visible)) return;
    if (_preview) setState(() => _preview = false);
    final old = _text.text;
    var at = _text.selection.isValid ? _text.selection.end : old.length;
    // Never split a managed highlight block when inserting into raw Markdown.
    for (final match in RegExp(
      r'<!-- poliplay [\s\S]*?<!-- /poliplay -->',
    ).allMatches(old)) {
      if (at > match.start && at < match.end) at = match.end;
    }
    final insert = '${at == 0 ? '' : '\n\n'}$block\n\n';
    _text.value = TextEditingValue(
      text: old.replaceRange(at, at, insert),
      selection: TextSelection.collapsed(offset: at + insert.length),
    );
    _changed(_text.text);
    _focus.requestFocus();
  }

  Future<void> _links() async {
    final quotes = LinkedQuote.parse(_text.text);
    final media = MediaLink.parse(_text.text);
    final choice = await showDialog<Object>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(widget.linksLabel),
        content: SizedBox(
          width: 440,
          child: ListView(
            shrinkWrap: true,
            children: [
              if (quotes.isEmpty && media.isEmpty)
                Text(widget.emptyLinksMessage),
              for (final link in quotes)
                ListTile(
                  title: Text(link.label),
                  subtitle: Text(
                    link.text,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(Icons.open_in_new),
                  onTap: () => Navigator.pop(ctx, link),
                ),
              for (final link in media)
                ListTile(
                  title: Text(link.label),
                  subtitle: Text(
                    link.isPhoto
                        ? 'Photo'
                        : formatMediaTime(link.milliseconds ?? 0),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(Icons.open_in_new),
                  onTap: () => Navigator.pop(ctx, link),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    if (choice is LinkedQuote && mounted) await _follow(choice);
    if (choice is MediaLink && mounted) await _followMedia(choice);
  }

  void _tapLink() {
    final cursor = _text.selection.extentOffset;
    if (cursor <= 0) return;
    final start = _text.text.lastIndexOf('\n', cursor - 1) + 1;
    final end = _text.text.indexOf('\n', cursor);
    final line = _text.text.substring(start, end < 0 ? _text.text.length : end);
    final quoteEnd = line.indexOf('](poliplay://quote/');
    if (line.startsWith('> [') &&
        quoteEnd >= 0 &&
        cursor >= start + 2 &&
        cursor <= start + quoteEnd + 1) {
      final prefix = _text.text.substring(0, start + line.length);
      final boundary = prefix.lastIndexOf(RegExp(r'\r?\n\r?\n'));
      final links = LinkedQuote.parse(
        prefix.substring(boundary < 0 ? 0 : boundary),
      );
      if (links.isNotEmpty && links.last.label == line.substring(3, quoteEnd)) {
        unawaited(_follow(links.last));
      } else {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text(missingPassage)));
      }
      return;
    }
    final media = MediaLink.parse(line);
    if (media.isEmpty) return;
    final hrefStart = line.indexOf('](');
    if (hrefStart < 0 || cursor < start || cursor > start + hrefStart + 1) {
      return;
    }
    unawaited(_followMedia(media.last));
  }

  Future<void> _follow(LinkedQuote link) async {
    if (!await flush() || !mounted) return;
    if (!link.validAnchor) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text(missingPassage)));
      return;
    }
    if (widget.onQuote == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text(missingEdition)));
      return;
    }
    _focus.unfocus();
    if (widget.reader != null && !_split) {
      await toggle();
    }
    if (!mounted) return;
    await widget.onQuote!(link);
    if (widget.reader == null && mounted && !_dirty) {
      try {
        await widget.book!.reload();
        if (mounted) sync();
      } catch (e) {
        if (mounted) _status.value = 'Could not reload notes. $e';
      }
    }
  }

  Future<void> _followMedia(MediaLink link) async {
    if (!await flush() || !mounted) return;
    if (!link.valid) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text(missingMedia)));
      return;
    }
    if (widget.onMediaLink == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text(missingMedia)));
      return;
    }
    _focus.unfocus();
    if (widget.reader != null && !_split) {
      await toggle();
    }
    if (!mounted) return;
    await widget.onMediaLink!(link);
    if (widget.reader == null && mounted && !_dirty) {
      try {
        await widget.book!.reload();
        if (mounted) sync();
      } catch (e) {
        if (mounted) _status.value = 'Could not reload notes. $e';
      }
    }
  }

  void _changed(String value) {
    _dirty = true;
    _status.value = 'Editing…';
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 600), flush);
  }

  Future<bool> flush() {
    _timer?.cancel();
    if (!_dirty) return Future.value(true);
    return _saving ??= _write().whenComplete(() => _saving = null);
  }

  Future<bool> _write() async {
    final book = widget.book!;
    try {
      while (mounted && _dirty) {
        final draft = _text.text;
        final marks = book.notes.map((n) => n.id).join();
        _status.value = 'Saving…';
        await book.saveMarkdown(draft);
        if (!mounted) return true;
        _dirty = draft != _text.text;
        if (marks != book.notes.map((n) => n.id).join()) {
          widget.onMarksChanged?.call();
        }
        _status.value = book.warning ?? 'Saved';
      }
      return true;
    } catch (e) {
      if (mounted) {
        _status.value = e is NotesConflict
            ? 'Unsaved. File changed on disk.'
            : 'Unsaved. $e';
      }
      return false;
    }
  }

  Future<void> _reload() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reload Markdown?'),
        content: const Text(
          'This discards your unsaved edits and opens the file on disk.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Discard and reload'),
          ),
        ],
      ),
    );
    if (discard != true || !mounted) return;
    try {
      await widget.book!.reload();
      if (!mounted) return;
      _dirty = false;
      sync();
      widget.onMarksChanged?.call();
    } catch (e) {
      if (mounted) _status.value = 'Unsaved. $e';
    }
  }

  Future<void> _openLink(String? href) async {
    if (href == null) return;
    if (href.startsWith('poliplay://quote/')) {
      final quote = LinkedQuote.parse(_text.text)
          .where((q) => q.href == href)
          .firstOrNull;
      if (quote != null) {
        await _follow(quote);
      } else {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text(missingPassage)));
      }
      return;
    }
    if (href.startsWith('poliplay://time/') ||
        href.startsWith('poliplay://photo/')) {
      final link =
          MediaLink.parse(_text.text)
              .where((q) => q.href == href)
              .firstOrNull ??
          MediaLink.fromHref(href);
      if (link != null) {
        await _followMedia(link);
      } else {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text(missingMedia)));
      }
      return;
    }
    final uri = Uri.tryParse(href);
    if (uri != null && {'http', 'https', 'mailto'}.contains(uri.scheme)) {
      try {
        if (await launchUrl(uri)) return;
      } catch (_) {
        // The device may not have a handler for this link.
      }
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open this link.')),
      );
    }
  }

  Widget _rendered() => ValueListenableBuilder<TextEditingValue>(
    valueListenable: _text,
    builder: (context, value, _) => LiveMarkdown(
      source: value.text,
      onLink: _openLink,
      onEdit: (draft) {
        _text.value = draft;
        _changed(draft.text);
      },
    ),
  );

  Widget _editor(bool split) => ListenableBuilder(
    listenable: display,
    builder: (context, _) {
      final palette = display.palette;
      return Material(
        color: palette.paper,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Row(
                children: [
                  const SizedBox(width: 12),
                  Text(
                    'Markdown',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: palette.ink,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ValueListenableBuilder<String>(
                      valueListenable: _status,
                      builder: (_, message, _) => Tooltip(
                        message: message,
                        child: Text(
                          message,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(
                            context,
                          ).textTheme.bodySmall?.copyWith(color: palette.muted),
                        ),
                      ),
                    ),
                  ),
                  ValueListenableBuilder<String>(
                    valueListenable: _status,
                    builder: (_, message, _) => message.startsWith('Unsaved')
                        ? IconButton(
                            tooltip: 'Reload from disk',
                            onPressed: _reload,
                            icon: const Icon(Icons.refresh),
                          )
                        : const SizedBox.shrink(),
                  ),
                  if (NoteLocation.supported && widget.book != null)
                    NoteLocation(book: widget.book, beforeReveal: flush),
                  if (widget.reader != null)
                    IconButton(
                      tooltip: split ? 'Close Markdown' : widget.backLabel,
                      onPressed: toggle,
                      icon: Icon(split ? Icons.close : widget.backIcon),
                    ),
                ],
              ),
              Row(
                children: [
                  IconButton(
                    tooltip: _preview ? 'Edit Markdown' : 'Preview Markdown',
                    icon: Icon(
                      _preview
                          ? Icons.edit_outlined
                          : Icons.visibility_outlined,
                    ),
                    onPressed: () {
                      _focus.unfocus();
                      setState(() => _preview = !_preview);
                    },
                  ),
                  PopupMenuButton<NoteTemplate>(
                    tooltip: 'Insert template',
                    onSelected: (template) => insertBlock(template.markdown),
                    itemBuilder: (_) => [
                      for (final t in NoteTemplate.values)
                        PopupMenuItem(value: t, child: Text(t.label)),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        'Templates ▾',
                        style: TextStyle(color: palette.ink),
                      ),
                    ),
                  ),
                  Flexible(
                    child: TextButton.icon(
                      onPressed: _links,
                      icon: const Icon(Icons.link),
                      label: Text(widget.linksLabel),
                    ),
                  ),
                ],
              ),
              const Divider(height: 1),
              Expanded(
                child: _preview
                    ? _rendered()
                    : Scrollbar(
                        controller: _scroll,
                        child: TextField(
                          controller: _text,
                          scrollController: _scroll,
                          focusNode: _focus,
                          expands: true,
                          minLines: null,
                          maxLines: null,
                          textAlignVertical: TextAlignVertical.top,
                          keyboardType: TextInputType.multiline,
                          smartQuotesType: SmartQuotesType.disabled,
                          smartDashesType: SmartDashesType.disabled,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 15,
                            height: 1.5,
                            color: palette.ink,
                          ),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            contentPadding: const EdgeInsets.all(16),
                            hintText: 'Write your notes…',
                            hintStyle: TextStyle(color: palette.muted),
                          ),
                          onChanged: _changed,
                          onTap: _tapLink,
                        ),
                      ),
              ),
            ],
          ),
        ),
      );
    },
  );

  bool _leaving = false;

  Future<void> _leaveEditor() async {
    if (_leaving) return;
    _leaving = true;
    _focus.unfocus();
    if (await flush() && mounted) Navigator.of(context).pop();
    _leaving = false;
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: widget.reader != null && !_visible,
    onPopInvokedWithResult: (popped, _) {
      if (popped) return;
      if (widget.reader == null) {
        _leaveEditor();
      } else if (_visible) {
        toggle();
      }
    },
    child: widget.reader == null
        ? _editor(false)
        : LayoutBuilder(
            builder: (context, limits) => ValueListenableBuilder<bool>(
              valueListenable: hingePose,
              builder: (context, partial, _) {
                final width = limits.maxWidth;
                final height = limits.maxHeight;
                final crease = dividingHinge(context);
                final horizontal =
                    crease != null && crease.width > crease.height;
                final stacked =
                    height >= 500 &&
                    (horizontal || (partial && height > width));
                final seam = horizontal ? crease.top : height / 2;
                final lower = horizontal ? crease.bottom : seam;
                // The reader fills the window horizontally. Keep both panes
                // clear of a physical hinge, including a zero-width crease.
                final hinge = MediaQuery.displayFeaturesOf(context)
                    .where(
                      (feature) =>
                          (feature.type == DisplayFeatureType.hinge ||
                              feature.type == DisplayFeatureType.fold) &&
                          feature.bounds.height > feature.bounds.width &&
                          feature.bounds.left >= 330 &&
                          width - feature.bounds.right >= 310,
                    )
                    .firstOrNull
                    ?.bounds;
                final split =
                    _visible &&
                    (stacked ||
                        width >= 720 ||
                        hinge != null ||
                        display.device.has(DeviceOption.folding) &&
                            width >= 660);
                _split = split;
                final available = width - 20;
                final share = _dragShare ?? _share;
                final committed = !split || stacked
                    ? hinge?.left ?? width
                    : hinge != null
                    ? hinge.left - 10
                    : (available * _share).clamp(320.0, available - 300);
                final left = !split || stacked
                    ? hinge?.left ?? width
                    : hinge != null
                    ? hinge.left - 10
                    : (available * share).clamp(320.0, available - 300);
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: stacked ? height - seam : 0,
                      width: committed,
                      child: Offstage(
                        offstage: _visible && !split,
                        child: RepaintBoundary(child: widget.reader),
                      ),
                    ),
                    if (split && !stacked && hinge == null)
                      Positioned(
                        left: left,
                        width: 20,
                        top: 0,
                        bottom: 0,
                        child: MouseRegion(
                          cursor: SystemMouseCursors.resizeColumn,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onHorizontalDragStart: (_) =>
                                setState(() => _dragShare = _share),
                            onHorizontalDragUpdate: (d) => setState(
                              () => _dragShare =
                                  (((_dragShare ?? _share) * available +
                                          d.delta.dx)
                                      .clamp(320.0, available - 300)) /
                                  available,
                            ),
                            onHorizontalDragEnd: (_) => setState(() {
                              _share = _dragShare ?? _share;
                              _dragShare = null;
                            }),
                            onHorizontalDragCancel: () =>
                                setState(() => _dragShare = null),
                            child: const Center(
                              child: Icon(Icons.drag_indicator, size: 18),
                            ),
                          ),
                        ),
                      ),
                    if (_visible)
                      Positioned(
                        key: const ValueKey('markdown'),
                        left: split && !stacked
                            ? (hinge?.right ?? (committed + 10)) + 10
                            : 0,
                        right: 0,
                        top: stacked ? lower : 0,
                        bottom: 0,
                        child: _editor(split),
                      ),
                  ],
                );
              },
            ),
          ),
  );
}
