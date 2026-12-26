import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../data/store.dart';
import '../theme.dart';
import '../widgets.dart';

/// For showing the project: opens a sample account without a code. Remove it before real use.
Future<void> openDemoAccounts(BuildContext page, Store s, VoidCallback onDone) => openSheet(
      page,
      (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Demo accounts', style: c.text.headlineMedium),
        Text('All names, shops and prices here are made up.', style: c.text.bodyMedium?.copyWith(color: quiet)),
        const SizedBox(height: 8),
        for (final (role, icon, note) in const [
          (Role.buyer, Icons.shopping_bag_outlined, 'Shop and follow orders'),
          (Role.seller, Icons.storefront_outlined, 'Add items and accept orders'),
          (Role.admin, Icons.verified_user_outlined, 'Verify sellers, add members and cities'),
        ])
          InkWell(
            onTap: () async {
              Navigator.pop(c);
              if (await attempt(page, () async => s.openSample(role))) onDone();
            },
            child: Container(
              constraints: const BoxConstraints(minHeight: 72), decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: line))),
              child: Row(children: [
                Icon(icon, size: 26),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Open as ${role.label.toLowerCase()}', style: c.text.titleMedium),
                    Text(note, style: c.text.bodySmall),
                  ]),
                ),
                const Icon(Icons.chevron_right, color: quiet),
              ]),
            ),
          ),
        const SizedBox(height: 10),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: quiet),
          onPressed: () {
            Navigator.pop(c);
            _askReset(page, s);
          },
          child: const Text('Start again with fresh sample data'),
        ),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: quiet),
          onPressed: () => showLicensePage(context: c, applicationName: appName, applicationLegalese: photoCredit),
          child: const Text('Photo credits and licences'),
        ),
      ]),
    );

void _askReset(BuildContext context, Store s) => showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: Colors.white, title: Text('Start again?', style: context.text.headlineSmall),
        content: const Text('This deletes everything you added on this device.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Keep my data')),
          FilledButton(
            onPressed: () {
              s.reset();
              Navigator.pop(c);
            },
            child: const Text('Start again'),
          ),
        ],
      ),
    );
