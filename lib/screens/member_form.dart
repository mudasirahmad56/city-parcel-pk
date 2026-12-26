import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../data/login.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../theme.dart';
import '../widgets.dart';
import 'auth_page.dart';
import 'login.dart';

/// Used for sign up, and with [byAdmin] for the admin's "Add member".
class MemberForm extends StatefulWidget {
  const MemberForm(this.store, {super.key, this.byAdmin = false, this.onDone, this.social});
  final Store store;
  final bool byAdmin;
  final VoidCallback? onDone;
  final Social? social; // the person comes from Google, Facebook or Apple
  @override
  State<MemberForm> createState() => _MemberFormState();
}

class _MemberFormState extends State<MemberForm> with Busy {
  final name = TextEditingController(), contact = TextEditingController(), password = TextEditingController();
  final business = BusinessFields();
  late final roles = [for (final r in Role.values) if (widget.byAdmin || r.selfJoin) r];
  late Role role = roles.first;
  Social? social;
  String? cityId;

  @override
  void initState() {
    super.initState();
    if (widget.social case final p?) _use(p);
  }

  void _use(Social p) {
    social = p;
    name.text = p.name;
    contact.text = p.email;
  }

  static const _about = {
    Role.buyer: 'Order items. You can start at once.',
    Role.seller: 'Sell refused parcels. We verify your shop once.',
    Role.admin: 'Verify sellers, add members and cities.',
  };

  @override
  void dispose() {
    name.dispose();
    contact.dispose();
    password.dispose();
    business.dispose();
    super.dispose();
  }

  Future<void> _save() => run(() async {
        final s = widget.store, shop = role.needsCheck ? business.value : null;
        if (widget.byAdmin) {
          await s.addMember(name: name.text, contact: contact.text, role: role, cityId: cityId ?? '', business: shop);
          if (!mounted) return;
          say(context, 'Member added.');
          return Navigator.pop(context);
        }
        final pass = social == null ? password.text : null;
        final sentTo = await s.startSignUp(name: name.text, contact: contact.text, role: role, cityId: cityId ?? '', password: pass, business: shop);
        Future<void> enter(BuildContext page) async {
          await s.enter(sentTo, password: pass);
          if (page.mounted) finishLogin(page, widget.onDone!);
        }

        if (!mounted) return;
        s.isProved(sentTo) ? await enter(context) : openPage(context, CodePage(s, sentTo, onDone: enter));
      });

  @override
  Widget build(BuildContext context) => widget.byAdmin
      ? FormPage(title: 'Add a member', note: widget.store.isOnline ? 'They sign up in the app with this same email.' : 'They choose a password with "Forgot password?" on the login page.', button: 'Add member', onSave: busy ? null : _save, error: error, children: _fields(context))
      : AuthPage.titled(context, title: 'Create your account', children: [
          ..._fields(context),
          ErrorLine(error),
          FilledButton(onPressed: busy ? null : _save, child: Text(social == null ? 'Continue' : 'Create account')),
          if (social == null) ...[const OrLine('or continue with'), SocialButtons(widget.store)],
        ]);

  List<Widget> _fields(BuildContext context) => [
        Tabs([for (final r in roles) r.label], roles.indexOf(role), (n) => setState(() => role = roles[n])),
        if (_about[role] case final note?) Padding(padding: const EdgeInsets.only(bottom: 18), child: Text(note, style: context.text.bodyMedium?.copyWith(color: quiet))),
        Field('Full name', name),
        if (social case final p?) _socialCard(p) else Field(widget.store.contactLabel, contact, contact: true),
        if (!widget.byAdmin && social == null) PasswordField('Password', password, isNew: true),
        Choice('City', cityId, [for (final c in widget.store.openCities) c.id], (id) => widget.store.city(id).name, (v) => setState(() => cityId = v)),
        if (role.needsCheck) ...[
          const SizedBox(height: 6),
          Text('Your shop', style: context.text.headlineSmall),
          Text('Only the admin sees the location and link.', style: context.text.bodyMedium?.copyWith(color: quiet)),
          const SizedBox(height: 16),
          ...business.fields(),
        ],
      ];

  /// The email that Google, Facebook or Apple already checked.
  Widget _socialCard(Social p) => Panel(
        child: Row(children: [
          Image.asset('assets/brands/${p.app.name}.png', width: 26, height: 26, semanticLabel: p.app.label),
          const SizedBox(width: 14),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
              child: Text(p.email, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
            ),
          ),
          TextButton(
            onPressed: () => setState(() {
              social = null;
              contact.clear();
            }),
            child: const Text('Change'),
          ),
        ]),
      );

}

/// The shop details that a seller gives.
class BusinessFields {
  BusinessFields([Business? b])
      : name = TextEditingController(text: b?.name), about = TextEditingController(text: b?.about),
        location = TextEditingController(text: b?.location), link = TextEditingController(text: b?.link);
  final TextEditingController name, about, location, link;

  Business get value => Business(name: name.text, about: about.text, location: location.text, link: link.text);

  List<Widget> fields() => [
        Field('Shop name', name),
        Field('Shop details', about, lines: 2),
        Field('Shop location', location),
        Field('Website or social media link', link),
      ];

  void dispose() {
    for (final c in [name, about, location, link]) {
      c.dispose();
    }
  }
}

class BusinessAgainForm extends StatefulWidget {
  const BusinessAgainForm(this.store, {super.key});
  final Store store;
  @override
  State<BusinessAgainForm> createState() => _BusinessAgainFormState();
}

class _BusinessAgainFormState extends State<BusinessAgainForm> {
  late final business = BusinessFields(widget.store.me!.business);

  @override
  void dispose() {
    business.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ...business.fields(),
        FilledButton(onPressed: () => attempt(context, () => widget.store.sendBusinessAgain(business.value), 'Sent to the admin.'), child: const Text('Send again')),
      ]);
}
