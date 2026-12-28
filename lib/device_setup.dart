import 'package:material_ui/material_ui.dart';

import 'device.dart';
import 'eink.dart';

enum SetupResult { add, manage, done }

class DeviceSetup extends StatelessWidget {
  const DeviceSetup({
    super.key,
    required this.settings,
    required this.sections,
    required this.hidden,
    required this.saveSections,
  });
  final bool settings;
  final Map<String, String> sections;
  final Set<String> hidden;
  final VoidCallback saveSections;
  @override
  Widget build(BuildContext context) {
    final device = display.device;
    void finish(SetupResult result) {
      device.complete = true;
      Navigator.pop(context, result);
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(settings ? 'Device and Appearance' : 'Welcome to PoliPlay'),
      ),
      body: ListenableBuilder(
        listenable: display,
        builder: (_, _) => ListView(
          children: [
            const ListTile(
              title: Text('Display settings apply to this session.'),
            ),
            SwitchListTile(
              title: const Text('E-ink mode'),
              value: display.enabled,
              onChanged: display.update,
            ),
            for (final entry in const {
              DeviceOption.largeText: 'Large text',
              DeviceOption.largeControls: 'Large controls',
              DeviceOption.leftHanded: 'Left-handed reading',
              DeviceOption.lowMemory: 'Reduce memory use',
              DeviceOption.pageKeys: 'Page keys',
            }.entries)
              SwitchListTile(
                title: Text(entry.value),
                value: device.has(entry.key),
                onChanged: (value) {
                  if (value) {
                    device.options.add(entry.key);
                  } else {
                    device.options.remove(entry.key);
                  }
                  device.customized = true;
                  display.update(display.enabled);
                },
              ),
            ListTile(
              title: const Text('Library folders'),
              onTap: () =>
                  finish(settings ? SetupResult.manage : SetupResult.add),
            ),
            ListTile(
              title: const Text('Done'),
              onTap: () => finish(SetupResult.done),
            ),
          ],
        ),
      ),
    );
  }
}
