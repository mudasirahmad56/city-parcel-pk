import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../data/store.dart';
import '../theme.dart';
import '../widgets.dart';
import 'about.dart';
import 'auth_page.dart';
import 'help.dart';
import 'profile.dart';

/// Settings for buyers, sellers and admins. Groups have a title and thin lines between the rows.
class SettingsPage extends StatelessWidget {
  const SettingsPage(this.store, {super.key});
  final Store store;

  @override
  Widget build(BuildContext context) {
    final s = store;
    return Scaffold(
      appBar: AppBar(backgroundColor: Colors.white, surfaceTintColor: Colors.transparent, title: Text('Settings', style: context.text.headlineSmall)),
      body: ListenableBuilder(
        listenable: s,
        builder: (context, _) => PageList(width: 620, children: [
          _group(context, 'Account', [
            _row(context, Icons.edit_outlined, 'My profile', 'Your name, mobile number, address and picture', () => openPage(context, ProfilePage(s))),
            _row(context, Icons.lock_outline, 'Change password', 'Type your current password, then a new one', () => openPage(context, ChangePasswordPage(s))),
          ]),
          _group(context, 'Preferences', [
            _switchRow(
              context, Icons.notifications_outlined, 'Notifications in the app', 'News about orders, shop checks and reports',
              s.me?.notify ?? true, (on) => attempt(context, () => s.setNotify(on)),
            ),
          ]),
          _group(context, 'Your Data', [
            _row(context, Icons.shield_outlined, 'Privacy and data information', 'What we keep and who can see it', () => openPage(context, const PrivacyPage())),
          ]),
          _group(context, 'Help & Information', [
            _row(context, Icons.help_outline, 'Help and support', 'Short answers to common questions', () => openPage(context, const HelpPage())),
            _row(context, Icons.privacy_tip_outlined, 'Privacy Policy', 'How we protect your details', () => openPage(context, const PrivacyPage())),
            _row(context, Icons.description_outlined, 'Terms and Conditions', 'The rules for buying and selling', () => openPage(context, const TermsPage())),
            _row(context, Icons.info_outline, 'About $appName', 'What the app is, and how it works', () => openPage(context, const AboutPage())),
          ]),
          const SizedBox(height: 4),
          if (s.me != null)
            OutlinedButton.icon(
              onPressed: () => attempt(context, () async {
                await s.logout();
                if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
              }),
              icon: const Icon(Icons.logout, size: 22),
              label: const Text('Log out'),
            ),
        ]),
      ),
    );
  }

  Widget _group(BuildContext context, String title, List<Widget> rows) => Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.only(left: 16, bottom: 6), child: Text(title, style: context.text.labelLarge?.copyWith(color: accent))),
          const Divider(height: 1),
          for (final r in rows) ...[r, const Divider(height: 1)],
        ]),
      );

  Widget _row(BuildContext context, IconData icon, String name, String about, VoidCallback onTap) => ListTile(
        onTap: onTap,
        leading: Icon(icon, color: accent),
        title: Text(name, style: context.text.titleMedium),
        subtitle: Text(about, style: context.text.bodyMedium?.copyWith(color: quiet)),
        trailing: const Icon(Icons.chevron_right),
      );

  Widget _switchRow(BuildContext context, IconData icon, String name, String about, bool on, ValueChanged<bool> onChanged) => SwitchListTile(
        value: on,
        onChanged: onChanged,
        secondary: Icon(icon, color: accent),
        title: Text(name, style: context.text.titleMedium),
        subtitle: Text(about, style: context.text.bodyMedium?.copyWith(color: quiet)),
      );
}

/// Step 1 is the current password. Step 2 is the new one, which must have 8 or more characters.
class ChangePasswordPage extends StatefulWidget {
  const ChangePasswordPage(this.store, {super.key});
  final Store store;
  @override
  State<ChangePasswordPage> createState() => _ChangePasswordPageState();
}

class _ChangePasswordPageState extends State<ChangePasswordPage> with Busy {
  final current = TextEditingController(), next = TextEditingController();

  @override
  void dispose() {
    current.dispose();
    next.dispose();
    super.dispose();
  }

  Future<void> _save() => run(() async {
        await widget.store.changePassword(current.text, next.text);
        if (!mounted) return;
        say(context, 'Your new password is saved.');
        Navigator.pop(context);
      });

  @override
  Widget build(BuildContext context) => AuthPage.titled(context, title: 'Change password', note: 'Current password first', children: [
        PasswordField('Current password', current),
        const SizedBox(height: 4),
        PasswordField('New password', next, isNew: true, onDone: busy ? null : _save),
        const SizedBox(height: 4),
        Text('Joined with Google or Facebook? Log out and use Forgot password to make one.', style: context.text.bodyMedium?.copyWith(color: quiet)),
        ErrorLine(error),
        FilledButton(onPressed: busy ? null : _save, child: const Text('Save new password')),
      ]);
}

/// What the app keeps, and who can see it. Short and plain.
class PrivacyPage extends StatelessWidget {
  const PrivacyPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(backgroundColor: Colors.white, surfaceTintColor: Colors.transparent, title: Text('Privacy policy', style: context.text.headlineSmall)),
        body: PageList(width: 620, children: [
          _part(context, 'What we keep', 'Your name, email, mobile number (if you gave one), address, city and picture. '
              'Sellers also keep their shop name, details, location and link. '
              'We keep your orders, your reports and your notifications. '
              'Passwords are never kept as normal text. Online, your login is kept by Supabase, which runs our database.'),
          _part(context, 'Who can see it', 'Everyone can see shop names and the parcels on sale. '
              'A seller can see the name, address and mobile number of the buyer of their own orders. '
              'A buyer can see only the shop name of the seller of their own orders. '
              'Only you and the admin can see your shop location and link. '
              'The admin can see member details to check sellers and to handle reports.'),
          _part(context, 'What we never ask for', 'We never ask for your CNIC, your bank details or a photo of your shop.'),
          _part(context, 'Questions', 'To ask what we keep about you, contact the admin.'),
        ]),
      );

  Widget _part(BuildContext context, String title, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: context.text.headlineSmall),
          const SizedBox(height: 6),
          Text(text, style: context.text.bodyLarge?.copyWith(color: quiet)),
        ]),
      );
}
