import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../data/store.dart';
import '../theme.dart';
import '../widgets.dart';
import 'member_form.dart';

/// Shown on the welcome page after a new person signs in with Google or Facebook.
/// They choose only role, city and shop. Name and email come from Google or Facebook.
class SocialJoinForm extends StatefulWidget {
  const SocialJoinForm(this.store, {super.key});
  final Store store;

  @override
  State<SocialJoinForm> createState() => _SocialJoinFormState();
}

class _SocialJoinFormState extends State<SocialJoinForm> with Busy {
  late final roles = [for (final r in Role.values) if (r.selfJoin) r];
  Role role = Role.buyer;
  String? cityId;
  final business = BusinessFields();

  @override
  void dispose() {
    business.dispose();
    super.dispose();
  }

  Future<void> _save() => run(() async {
        final s = widget.store;
        await s.finishSocialJoin(role: role, cityId: cityId ?? '', business: role.needsCheck ? business.value : null);
      });

  @override
  Widget build(BuildContext context) {
    final p = widget.store.newSocial!;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Finish sign up', style: context.text.headlineSmall),
      const SizedBox(height: 6),
      Text('You are signed in as ${p.email}', style: context.text.bodyMedium?.copyWith(color: quiet)),
      const SizedBox(height: 20),
      Tabs([for (final r in roles) r.label], roles.indexOf(role), (n) => setState(() => role = roles[n])),
      const SizedBox(height: 16),
      Choice('City', cityId, [for (final c in widget.store.openCities) c.id], (id) => widget.store.city(id).name, (v) => setState(() => cityId = v)),
      if (role.needsCheck) ...[
        const SizedBox(height: 6),
        Text('Your shop', style: context.text.headlineSmall),
        Text('Only the admin sees the location and link.', style: context.text.bodyMedium?.copyWith(color: quiet)),
        const SizedBox(height: 16),
        ...business.fields(),
      ],
      ErrorLine(error),
      FilledButton(onPressed: busy ? null : _save, child: const Text('Create account')),
      const SizedBox(height: 6),
      TextButton(onPressed: busy ? null : () => attempt(context, widget.store.cancelSocialJoin), child: const Text('Cancel')),
    ]);
  }
}
