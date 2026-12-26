import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../theme.dart';
import '../widgets.dart';

/// Messages in the app. Each person sees only their own. Nothing is sent to the phone.
class NoticesPage extends StatefulWidget {
  const NoticesPage(this.store, {super.key});
  final Store store;
  @override
  State<NoticesPage> createState() => _NoticesPageState();
}

class _NoticesPageState extends State<NoticesPage> {
  /// The notices that were not read when the page opened. They stay under "Not read yet" for this visit.
  late final Set<String> _fresh;

  @override
  void initState() {
    super.initState();
    _fresh = {for (final n in widget.store.myNotices) if (!n.read) n.id};
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await widget.store.markNoticesRead();
      } catch (_) {
        // Without internet they stay unread. The next visit tries again.
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.store;
    return Scaffold(
      appBar: AppBar(backgroundColor: Colors.white, surfaceTintColor: Colors.transparent, title: Text('Notifications', style: context.text.headlineSmall)),
      body: ListenableBuilder(
        listenable: s,
        builder: (context, _) {
          final all = s.myNotices;
          if (all.isEmpty) return const Empty('No notifications yet', 'Orders, shop checks and reports show here.', icon: Icons.notifications_none);
          final fresh = all.where((n) => _fresh.contains(n.id)).toList(), before = all.where((n) => !_fresh.contains(n.id)).toList();
          return PageList(width: 620, children: [
            if (fresh.isNotEmpty) ..._section(context, 'Not read yet', fresh, isNew: true),
            if (before.isNotEmpty) ..._section(context, 'Read', before, isNew: false),
          ]);
        },
      ),
    );
  }

  List<Widget> _section(BuildContext context, String title, List<Notice> list, {required bool isNew}) => [
        Padding(padding: const EdgeInsets.only(top: 8, bottom: 10), child: Text(title, style: context.text.headlineSmall)),
        for (final n in list)
          Container(
            margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: isNew ? mint : Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: line)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(n.text, style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(_when(n.at), style: context.text.bodySmall),
            ]),
          ),
      ];
}

/// For example 07.01.2026, 14:05
String _when(int ms) {
  String two(int n) => n.toString().padLeft(2, '0');
  final d = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
  return '${two(d.day)}.${two(d.month)}.${d.year}, ${two(d.hour)}:${two(d.minute)}';
}
