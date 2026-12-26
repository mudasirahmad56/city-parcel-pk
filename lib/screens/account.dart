import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../data/store.dart';
import '../theme.dart';
import '../widgets.dart';
import 'auth_page.dart';
import 'demo_accounts.dart';
import 'login.dart';
import 'member_form.dart';
import 'notices.dart';
import 'opening.dart';
import 'profile.dart';
import 'settings.dart';
import 'social_join.dart';

/// The welcome page for people who are not logged in, and the own account for the others.
class AccountPage extends StatelessWidget {
  const AccountPage(this.store, {super.key, required this.goTo});
  final Store store;
  final ValueChanged<String> goTo;

  void _start() => goTo(store.startPage);

  @override
  Widget build(BuildContext context) => store.me == null ? _welcome(context) : _account(context);

  Widget _welcome(BuildContext context) {
    final s = store, auth = s.auth;
    void login() => openPage(context, LoginPage(s, onDone: _start));
    return AuthPage(
      topHeight: welcomeTop,
      action: !auth.isDemo ? null : TextButton(
        style: TextButton.styleFrom(foregroundColor: Colors.white, backgroundColor: Colors.white.withValues(alpha: .12), padding: const EdgeInsets.symmetric(horizontal: 16)),
        onPressed: () => openDemoAccounts(context, s, _start),
        child: const Text('Demo'),
      ),
      top: const Align(alignment: Alignment.bottomCenter, child: LogoBlock()),
      children: [
        if (s.newSocial != null)
          SocialJoinForm(s)
        else ...[
          Text('Log in or sign up', style: context.text.headlineMedium),
          const SizedBox(height: 6),
          Text('Buy and sell parcels in your city.', style: context.text.bodyLarge?.copyWith(color: quiet)),
          const SizedBox(height: 24),
          FilledButton.icon(onPressed: login, icon: const Icon(Icons.mail_outline, size: 22), label: const Text('Email or mobile number')),
          const OrLine('or'),
          SocialButtons(s),
        ],
        if (s.socialNote != null) ErrorLine(s.socialNote),
      ],
    );
  }

  Widget _account(BuildContext context) {
    final s = store, me = s.me!;
    return PageList(width: 480, children: [
      Text('Account', style: context.text.displaySmall),
      const SizedBox(height: 18),
      Panel(
        child: Row(children: [
          Avatar(me, size: 58),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(me.shopName, style: context.text.headlineSmall),
              Text('${me.role.label}, ${s.city(me.cityId).name}', style: context.text.bodyMedium),
              Text(me.contact, style: context.text.bodySmall),
            ]),
          ),
        ]),
      ),
      OutlinedButton.icon(onPressed: () => openPage(context, ProfilePage(s)), icon: const Icon(Icons.edit_outlined, size: 22), label: const Text('My profile')),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        onPressed: () => openPage(context, NoticesPage(s)), icon: const Icon(Icons.notifications_outlined, size: 22),
        label: Text(s.unreadNotices == 0 ? 'Notifications' : 'Notifications (${s.unreadNotices} new)'),
      ),
      const SizedBox(height: 12),
      if (s.can(Can.manage)) ...[
        FilledButton.icon(
          onPressed: () => goTo('Admin'), icon: const Icon(Icons.verified_user_outlined, size: 22),
          label: Text(s.adminWork == 0 ? 'Open the admin page' : 'Open the admin page (${s.adminWork} waiting)'),
        ),
        const SizedBox(height: 12),
      ],
      OutlinedButton.icon(onPressed: () => openPage(context, SettingsPage(s)), icon: const Icon(Icons.settings_outlined, size: 22), label: const Text('Settings')),
      const SizedBox(height: 10),
      if (s.auth.isDemo) TextButton(style: TextButton.styleFrom(foregroundColor: quiet), onPressed: () => openDemoAccounts(context, s, _start), child: const Text('Demo accounts')),
    ]);
  }
}

/// Email (or mobile number) and password.
class LoginPage extends StatefulWidget {
  const LoginPage(this.store, {super.key, required this.onDone});
  final Store store;
  final VoidCallback onDone;
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> with Busy {
  final contact = TextEditingController(), password = TextEditingController();

  @override
  void dispose() {
    contact.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> _login() => run(() async {
        final s = widget.store;
        try {
          await s.login(contact.text, password.text);
        } on NotVerified catch (n) {
          // The person left the code page before. They finish the sign up now.
          if (!mounted) return;
          return openPage(context, CodePage(s, n.contact, onDone: (page) async {
            await s.enter(n.contact);
            if (page.mounted) finishLogin(page, widget.onDone);
          }));
        }
        if (mounted) finishLogin(context, widget.onDone);
      });

  @override
  Widget build(BuildContext context) => AuthPage.titled(context, title: 'Log in', note: 'Welcome to $appName', children: [
        Field(widget.store.contactLabel, contact, contact: true),
        PasswordField('Password', password, onDone: busy ? null : _login),
        ErrorLine(error),
        FilledButton(onPressed: busy ? null : _login, child: const Text('Log in')),
        const SizedBox(height: 4),
        TextButton(style: TextButton.styleFrom(foregroundColor: accent), onPressed: () => openPage(context, ForgotPage(widget.store, contact.text, onDone: widget.onDone)), child: const Text('Forgot password?')),
        const SizedBox(height: 14),
        const Divider(),
        const SizedBox(height: 18),
        Text('New here?', textAlign: TextAlign.center, style: context.text.bodyMedium?.copyWith(color: quiet)),
        const SizedBox(height: 10),
        OutlinedButton(onPressed: () => openPage(context, MemberForm(widget.store, onDone: widget.onDone)), child: const Text('Create an account')),
      ]);
}
