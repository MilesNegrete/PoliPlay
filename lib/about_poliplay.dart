import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

const privacyAsset = 'docs/privacy.md';

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, required this.size, required this.ink});
  final double size;
  final bool ink;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * .22),
    child: Image.asset(
      ink ? 'Assets/poliplay_ink.png' : 'Assets/poliplay.png',
      width: size,
      height: size,
    ),
  );
}

class AboutPoliPlay extends StatelessWidget {
  const AboutPoliPlay({super.key, required this.mark});
  final Widget mark;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('About PoliPlay')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Center(child: mark),
        FutureBuilder(
          future: PackageInfo.fromPlatform(),
          builder: (_, snapshot) {
            final info = snapshot.data;
            return ListTile(
              title: const Text('PoliPlay'),
              subtitle: Text(
                info == null
                    ? 'Version unavailable'
                    : 'Version ${info.version} (build ${info.buildNumber})',
              ),
            );
          },
        ),
        const ListTile(title: SelectableText('milesnegrete@gmail.com')),
        ListTile(
          title: const Text('Privacy policy'),
          onTap: () async {
            final source = await rootBundle.loadString(privacyAsset);
            if (context.mounted) {
              Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    appBar: AppBar(title: const Text('Privacy policy')),
                    body: Markdown(data: source),
                  ),
                ),
              );
            }
          },
        ),
        ListTile(
          title: const Text('Open-source licenses'),
          onTap: () =>
              showLicensePage(context: context, applicationName: 'PoliPlay'),
        ),
      ],
    ),
  );
}
