import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../theme.dart';
import '../widgets.dart';
import 'member_form.dart';
import 'parcels.dart';

class AdminPage extends StatefulWidget {
  const AdminPage(this.store, {super.key});
  final Store store;
  @override
  State<AdminPage> createState() => _AdminPageState();
}

/// One report from a buyer. Removing the item needs a reason, which the seller reads in the parcel history.
class _ReportCard extends StatefulWidget {
  const _ReportCard(this.store, this.report, {super.key});
  final Store store;
  final Report report;
  @override
  State<_ReportCard> createState() => _ReportCardState();
}

class _ReportCardState extends State<_ReportCard> {
  final reason = TextEditingController();

  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  /// What removing this listing does to its parcel (the same rule as closeReport in the store).
  String get _consequence => switch (widget.store.removalKindFor(widget.report.itemId)) {
        RemovalKind.custody => 'The parcel needs a new courier document, and the admin must approve it, before it can be listed again.',
        RemovalKind.conduct || RemovalKind.listing => 'The parcel goes back to the seller. No new document is needed.',
      };

  @override
  Widget build(BuildContext context) {
    final s = widget.store, r = widget.report;
    final i = s.item(r.itemId);
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          SizedBox(width: 72, height: 72, child: ItemPicture(i.photo, radius: 13, pad: 4)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(i.title, style: context.text.titleMedium),
              const SizedBox(height: 6),
              Tag(r.reason, color: warn, soft: true),
            ]),
          ),
        ]),
        const SizedBox(height: 10),
        Fact('Seller', s.member(i.sellerId).shopName),
        Fact('From', s.member(r.memberId).name),
        const SizedBox(height: 10),
        Field('Reason for the seller', reason),
        Text(_consequence, style: context.text.bodySmall?.copyWith(color: quiet)),
        const SizedBox(height: 10),
        TwoButtons(
          main: 'Remove item',
          onMain: () => attempt(context, () => s.closeReport(r, removeItem: true, reason: reason.text), 'Item removed.'),
          other: 'Item is fine',
          onOther: () => attempt(context, () => s.closeReport(r, removeItem: false), 'Report closed.'),
        ),
      ]),
    );
  }
}

class _AdminPageState extends State<AdminPage> {
  int tab = 0;

  @override
  Widget build(BuildContext context) {
    final s = widget.store;
    final boxes = [
      (s.sellersToCheck.length, 'Sellers to verify', Icons.verified_user_outlined),
      (s.openReports.length, 'Reports', Icons.flag_outlined),
      (s.members.length, 'Members', Icons.people_outline),
      (s.cities.length, 'Cities', Icons.location_city_outlined),
    ];
    Widget box(int n) => Expanded(child: _box(n, boxes[n].$1, boxes[n].$2, boxes[n].$3));
    return PageList(children: [
      Text('Admin', style: context.text.displaySmall),
      Text('${rupees(s.feesEarned)} earned in fees', style: context.text.bodyLarge?.copyWith(color: quiet)),
      const SizedBox(height: 14),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
        onPressed: () => openPage(context, ParcelsPage(s)), icon: const Icon(Icons.inventory_2_outlined),
        label: Text('Parcels to check (${s.parcelsToReview.length})'),
      ),
      const SizedBox(height: 18),
      if (MediaQuery.sizeOf(context).width >= 700)
        Row(children: [box(0), const SizedBox(width: 12), box(1), const SizedBox(width: 12), box(2), const SizedBox(width: 12), box(3)])
      else ...[
        Row(children: [box(0), const SizedBox(width: 12), box(1)]),
        const SizedBox(height: 12),
        Row(children: [box(2), const SizedBox(width: 12), box(3)]),
      ],
      const SizedBox(height: 26),
      ...switch (tab) { 0 => _sellers(s), 1 => _reports(s), 2 => _members(s), _ => _cities(s) },
    ]);
  }

  Widget _box(int n, int count, String label, IconData icon) {
    final on = n == tab, front = on ? Colors.white : ink;
    return Semantics(
      button: true, selected: on,
      child: Material(
        color: on ? deep : tile, borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18), onTap: () => setState(() => tab = n),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text('$count', style: context.text.headlineMedium?.copyWith(color: front)),
                Icon(icon, color: n < 2 && count > 0 && !on ? warn : front),
              ]),
              const SizedBox(height: 4),
              Text(label, style: context.text.bodyMedium?.copyWith(color: front, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _head(String title, [String? button, VoidCallback? onTap]) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [
          Expanded(child: Text(title, style: context.text.headlineSmall)),
          if (button != null)
            FilledButton.icon(style: FilledButton.styleFrom(minimumSize: const Size(48, 46), padding: const EdgeInsets.symmetric(horizontal: 14)), onPressed: onTap, icon: const Icon(Icons.add, size: 20), label: Text(button)),
        ]),
      );

  List<Widget> _sellers(Store s) => [
        _head('Sellers to verify'),
        if (s.sellersToCheck.isEmpty) const Empty('All sellers are checked', 'New shops come here once, when they sign up.', icon: Icons.verified_outlined),
        for (final m in s.sellersToCheck)
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Initial(m.shopName, size: 52),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(m.shopName, style: context.text.headlineSmall),
                    Text('Owner: ${m.name}', style: context.text.bodySmall),
                  ]),
                ),
              ]),
              const SizedBox(height: 12),
              Fact('Sells', m.business!.about),
              Fact('Location', m.business!.location),
              Fact('City', s.city(m.cityId).name),
              Fact('Link', m.business!.link),
              Fact('Contact', m.contact),
              const SizedBox(height: 12),
              TwoButtons(
                main: 'Verify seller', onMain: () => attempt(context, () => s.checkSeller(m, verify: true), '${m.shopName} is verified and can sell.'),
                other: 'Refuse', onOther: () => attempt(context, () => s.checkSeller(m, verify: false), '${m.shopName} was asked to correct the details.'),
              ),
            ]),
          ),
      ];

  List<Widget> _reports(Store s) => [
        _head('Reports from buyers'),
        if (s.openReports.isEmpty) const Empty('No reports', 'You only need to look at an item when a buyer complains.', icon: Icons.flag_outlined),
        for (final r in s.openReports) _ReportCard(s, r, key: ValueKey(r.id)),
      ];

  Widget _row({required Widget lead, required String title, required String note, required bool on, required ValueChanged<bool> onChanged}) => MergeSemantics(
        child: Container(
          constraints: const BoxConstraints(minHeight: 76), decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: line))),
          child: Row(children: [
            lead,
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(title, style: context.text.titleMedium),
                Text(note, style: context.text.bodySmall),
              ]),
            ),
            Switch(value: on, onChanged: onChanged),
          ]),
        ),
      );

  List<Widget> _members(Store s) => [
        _head('Members', 'Add member', () => openPage(context, MemberForm(s, byAdmin: true))),
        for (final m in s.members)
          _row(
            lead: Initial(m.shopName), title: m.shopName, note: '${m.role.label}${_check(m)}, ${s.city(m.cityId).name}\n${m.active ? m.contact : 'Blocked'}', on: m.active,
            onChanged: (v) => attempt(context, () => s.setMemberActive(m, v), v ? '${m.shopName} can log in again.' : '${m.shopName} is blocked.'),
          ),
      ];

  List<Widget> _cities(Store s) => [
        _head('Cities', 'Add city', () => openPage(context, AddCityPage(s))),
        for (final c in s.cities)
          _row(
            lead: SizedBox(width: 92, child: c.urdu.isEmpty ? const Icon(Icons.location_city_outlined, color: quiet) : Text(c.urdu, textAlign: TextAlign.center, style: urduStyle.copyWith(fontSize: 15))),
            title: c.name, note: c.open ? '${s.shop(cityId: c.id).length} items on sale' : 'Closed', on: c.open,
            onChanged: (v) => attempt(context, () => s.setCityOpen(c, v), '${c.name} is ${v ? 'open' : 'closed'}.'),
          ),
      ];

  String _check(Member m) => switch (m.check) { Check.waiting => ' (waiting)', Check.refused => ' (refused)', _ => m.role.needsCheck ? ' (verified)' : '' };
}

class AddCityPage extends StatefulWidget {
  const AddCityPage(this.store, {super.key});
  final Store store;
  @override
  State<AddCityPage> createState() => _AddCityPageState();
}

class _AddCityPageState extends State<AddCityPage> with Busy {
  final name = TextEditingController(), urdu = TextEditingController();

  @override
  void dispose() {
    name.dispose();
    urdu.dispose();
    super.dispose();
  }

  Future<void> _save() => run(() async {
        await widget.store.addCity(name.text, urdu.text);
        if (!mounted) return;
        say(context, '${name.text.trim()} is open.');
        Navigator.pop(context);
      });

  @override
  Widget build(BuildContext context) => FormPage(
        title: 'Add a city', note: 'Buyers and sellers can use it at once.', button: 'Add city', onSave: busy ? null : _save, error: error,
        children: [Field('City name', name), Field('Name in Urdu (optional)', urdu)],
      );
}
