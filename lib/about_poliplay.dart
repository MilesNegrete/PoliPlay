import 'eink.dart';
import 'live_markdown.dart';

import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, rootBundle;
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

const _email = 'milesnegrete@gmail.com';
const privacyAsset = 'docs/privacy.md';

Future<void> _contact(BuildContext context) async {
  try {
    if (await launchUrl(Uri(scheme: 'mailto', path: _email))) return;
  } catch (_) {
    // A device without a mail handler can still copy the address.
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Contact PoliPlay'),
      content: const SelectableText(_email),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Close'),
        ),
        FilledButton(
          onPressed: () async {
            await Clipboard.setData(const ClipboardData(text: _email));
            if (ctx.mounted) Navigator.pop(ctx);
          },
          child: const Text('Copy email'),
        ),
      ],
    ),
  );
}

class AboutPoliPlay extends StatefulWidget {
  const AboutPoliPlay({super.key, required this.mark});
  final Widget mark;
  @override
  State<AboutPoliPlay> createState() => _AboutPoliPlayState();
}

class _AboutPoliPlayState extends State<AboutPoliPlay> {
  late final _info = PackageInfo.fromPlatform();
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('About PoliPlay')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: FutureBuilder<PackageInfo>(
            future: _info,
            builder: (context, state) {
              final info = state.data;
              final version = info == null
                  ? null
                  : '${info.version} (build ${info.buildNumber})';
              return ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  const SizedBox(height: 12),
                  Center(child: widget.mark),
                  const SizedBox(height: 14),
                  const Text(
                    'PoliPlay',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 28),
                  ),
                  Text(
                    version != null
                        ? 'Version $version'
                        : state.hasError
                        ? 'Version unavailable'
                        : 'Loading version…',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Read, listen, watch and take notes with your own files. No account required.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  Card(
                    child: Column(
                      children: [
                        ListTile(
                          leading: const Icon(Icons.privacy_tip_outlined),
                          title: const Text('Privacy policy'),
                          subtitle: const Text('Available offline'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const PrivacyPolicyPage(),
                            ),
                          ),
                        ),
                        const Divider(height: 1),
                        ListTile(
                          leading: const Icon(Icons.mail_outline),
                          title: const Text('Contact Miles Negrete'),
                          subtitle: const Text(_email),
                          onTap: () => _contact(context),
                        ),
                        const Divider(height: 1),
                        ListTile(
                          leading: const Icon(Icons.description_outlined),
                          title: const Text('Open-source licenses'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => showLicensePage(
                            context: context,
                            applicationName: 'PoliPlay',
                            applicationVersion: version,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Reporting a problem? Include the steps to reproduce it. You can review a report under More options → Diagnostics before sharing it.',
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
}

class PrivacyPolicyPage extends StatefulWidget {
  const PrivacyPolicyPage({super.key});
  @override
  State<PrivacyPolicyPage> createState() => _PrivacyPolicyPageState();
}

class _PrivacyPolicyPageState extends State<PrivacyPolicyPage> {
  late final _policy = rootBundle.loadString(privacyAsset);
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Privacy policy')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: FutureBuilder<String>(
            future: _policy,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: SelectableText(
                    'Could not load the privacy policy. Contact $_email for a copy.',
                  ),
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: DisplayLoading());
              }
              return ListenableBuilder(
                listenable: display,
                builder: (context, _) {
                  final base = markdownStyleSheet(context);
                  return Markdown(
                    data: snapshot.data!,
                    selectable: true,
                    padding: const EdgeInsets.fromLTRB(22, 12, 22, 36),
                    styleSheet: base.copyWith(
                      h1: base.h1?.copyWith(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                      ),
                      h2: base.h2?.copyWith(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                      p: base.p?.copyWith(fontSize: 16, height: 1.5),
                      blockSpacing: 16,
                    ),
                    onTapLink: (_, href, _) {
                      if (href == 'mailto:$_email') _contact(context);
                    },
                  );
                },
              );
            },
          ),
        ),
      ),
    ),
  );
}
