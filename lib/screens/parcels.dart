import 'dart:convert';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../theme.dart';
import '../widgets.dart';

/// The colour of a parcel status on its tag.
Color parcelColor(ParcelState s) => switch (s) {
      ParcelState.rejected || ParcelState.returnedToSeller => warn,
      ParcelState.authorized || ParcelState.listed || ParcelState.sold => good,
      _ => quiet,
    };

String shortDate(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${d.day}/${d.month}/${d.year}';
}

/// One line for the seller: what happens next with this parcel. The rules themselves are in Store.
String nextStepText(Parcel p) => switch (p.status) {
      ParcelState.registered => 'The parcel is saved.',
      ParcelState.awaitingEvidence => 'Next: send a courier release, a redirection letter, or a photo of the parcel with its label.',
      ParcelState.underReview => 'Next: the admin checks your document. You can not list the parcel until it is approved.',
      ParcelState.rejected => 'Next: send another document. The admin wrote why below.',
      ParcelState.authorized => 'Approved. Next: list it for sale.',
      ParcelState.listed => 'On sale now. It goes back to you if it is not sold in $holdDays days.',
      ParcelState.sold => 'Sold. Waiting for the order to be delivered.',
      ParcelState.returnedToSeller => 'Back with you. You can list it again.',
    };

/// The seller's parcels. The admin sees the parcels that wait for a decision.
class ParcelsPage extends StatelessWidget {
  const ParcelsPage(this.store, {super.key});
  final Store store;

  @override
  Widget build(BuildContext context) {
    final admin = store.can(Can.manage);
    return Scaffold(
      appBar: AppBar(backgroundColor: Colors.white, surfaceTintColor: Colors.transparent),
      floatingActionButton: admin
          ? null
          : FloatingActionButton.extended(
              onPressed: () => openPage(context, RegisterParcelPage(store)), backgroundColor: accent, foregroundColor: Colors.white, elevation: 2,
              icon: const Icon(Icons.add), label: const Text('Add a parcel', style: TextStyle(fontFamily: 'Manrope', fontSize: 16, fontWeight: FontWeight.w700)),
            ),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final list = admin ? store.parcelsToReview : store.myParcels;
          return PageList(children: [
            Text(admin ? 'Parcels to check' : 'My parcels', style: context.text.displaySmall),
            const SizedBox(height: 8),
            Text(
              admin ? 'Approve only if the document shows the seller has the parcel, or the courier released it. A refusal notice alone is not enough.' : 'A refused parcel can be sold only after the admin approves its courier proof.',
              style: context.text.bodyLarge?.copyWith(color: quiet),
            ),
            const SizedBox(height: 18),
            if (list.isEmpty)
              Empty(
                admin ? 'Nothing to check' : 'No parcels yet',
                admin ? 'Parcels with new documents come here.' : 'Add a refused parcel, or your own stock, to sell it in your city.',
                icon: Icons.inventory_2_outlined,
              ),
            for (final p in list) _ParcelRow(store, p),
          ]);
        },
      ),
    );
  }
}

class _ParcelRow extends StatelessWidget {
  const _ParcelRow(this.store, this.p);
  final Store store;
  final Parcel p;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Material(
          color: Colors.white, borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => openPage(context, ParcelDetailPage(store, p.id)),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: line)),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleMedium),
                    const SizedBox(height: 4),
                    Text('${p.source.label} · ${store.city(p.cityId).name}', style: context.text.bodySmall),
                    const SizedBox(height: 8),
                    StateTag(p.status.label, parcelColor(p.status)),
                  ]),
                ),
                const Icon(Icons.chevron_right, color: quiet),
              ]),
            ),
          ),
        ),
      );
}

/// Step 1: where the parcel is from, its name, and the courier details for a refused or returned parcel.
class RegisterParcelPage extends StatefulWidget {
  const RegisterParcelPage(this.store, {super.key});
  final Store store;
  @override
  State<RegisterParcelPage> createState() => _RegisterParcelPageState();
}

class _RegisterParcelPageState extends State<RegisterParcelPage> with Busy {
  final title = TextEditingController(), courier = TextEditingController(), tracking = TextEditingController();
  ParcelSource source = ParcelSource.codReturn;
  bool declared = false; // own stock only: the seller confirms it is their own (see ownStockDeclaration)
  late String? cityId = widget.store.openCities.where((c) => c.id == widget.store.me!.cityId).firstOrNull?.id;

  @override
  void dispose() {
    for (final c in [title, courier, tracking]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() => run(() async {
        await widget.store.registerParcel(
          source: source, title: title.text, courier: courier.text, trackingRef: tracking.text, cityId: cityId ?? '', declared: declared,
        );
        if (!mounted) return;
        say(context, source == ParcelSource.codReturn ? 'Parcel saved. Now send a courier document.' : 'Parcel saved. You can list it now.');
        Navigator.pop(context);
      });

  @override
  Widget build(BuildContext context) => FormPage(
        title: 'Add a parcel', note: 'First tell us where the parcel is from.', button: 'Save parcel', onSave: busy ? null : _save, error: error,
        children: [
          Pills('Where is it from', source.label, [for (final s in ParcelSource.values) s.label], (v) => setState(() => source = ParcelSource.values.firstWhere((s) => s.label == v))),
          Field('Parcel name', title),
          if (source == ParcelSource.codReturn) ...[
            Field('Courier company', courier),
            Field('Tracking number', tracking),
            Text('A courier release or a photo of the parcel is needed before you can sell it. Only the admin sees it.', style: context.text.bodyMedium?.copyWith(color: quiet)),
            const SizedBox(height: 14),
          ] else ...[
            Text('Your own stock is ready at once. No courier document is needed.', style: context.text.bodyMedium?.copyWith(color: quiet)),
            const SizedBox(height: 8),
            Text(ownStockNote, style: context.text.bodySmall?.copyWith(color: quiet)),
            Agree(value: declared, onChanged: (v) => setState(() => declared = v), text: ownStockDeclaration),
            const SizedBox(height: 8),
          ],
          Choice('City where the parcel is now', cityId, [for (final c in widget.store.openCities) c.id], (id) => widget.store.city(id).name, (v) => setState(() => cityId = v)),
        ],
      );
}

/// Changes the name, courier or tracking number, until the parcel is on sale.
class EditParcelPage extends StatefulWidget {
  const EditParcelPage(this.store, this.parcel, {super.key});
  final Store store;
  final Parcel parcel;
  @override
  State<EditParcelPage> createState() => _EditParcelPageState();
}

class _EditParcelPageState extends State<EditParcelPage> with Busy {
  late final title = TextEditingController(text: widget.parcel.title);
  late final courier = TextEditingController(text: widget.parcel.courier);
  late final tracking = TextEditingController(text: widget.parcel.trackingRef);

  @override
  void dispose() {
    for (final c in [title, courier, tracking]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() => run(() async {
        await widget.store.updateParcel(widget.parcel, title: title.text, courier: courier.text, trackingRef: tracking.text);
        if (!mounted) return;
        say(context, 'Saved.');
        Navigator.pop(context);
      });

  @override
  Widget build(BuildContext context) {
    final cod = widget.parcel.source == ParcelSource.codReturn;
    return FormPage(
      title: 'Change the details', button: 'Save changes', onSave: busy ? null : _save, error: error,
      children: [
        Field('Parcel name', title),
        if (cod) ...[Field('Courier company', courier), Field('Tracking number', tracking)],
      ],
    );
  }
}

/// The parcel's page: its status, the documents, the history, and the next step for this person.
class ParcelDetailPage extends StatefulWidget {
  const ParcelDetailPage(this.store, this.parcelId, {super.key});
  final Store store;
  final String parcelId;
  @override
  State<ParcelDetailPage> createState() => _ParcelDetailPageState();
}

class _ParcelDetailPageState extends State<ParcelDetailPage> {
  final note = TextEditingController();

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.store;
    return Scaffold(
      appBar: AppBar(backgroundColor: Colors.white, surfaceTintColor: Colors.transparent),
      body: ListenableBuilder(
        listenable: s,
        builder: (context, _) {
          final p = s.parcels.where((x) => x.id == widget.parcelId).firstOrNull;
          if (p == null || !(p.sellerId == s.me?.id || s.can(Can.manage))) {
            return const Empty('Not here any more', 'This parcel is not in your list.');
          }
          final admin = s.can(Can.manage);
          final docs = s.documentsOf(p), history = s.historyOf(p), listing = s.listingOf(p);
          final reviewing = admin && p.status == ParcelState.underReview;
          return PageList(children: [
            Text(p.title, style: context.text.displaySmall),
            const SizedBox(height: 10),
            StateTag(p.status.label, parcelColor(p.status)),
            const SizedBox(height: 10),
            Text(nextStepText(p), style: context.text.bodyLarge?.copyWith(color: quiet)),
            const SizedBox(height: 18),
            Panel(
              child: Column(children: [
                Fact('From', p.source.label),
                Fact('City', s.city(p.cityId).name),
                if (p.source == ParcelSource.codReturn) ...[Fact('Courier', p.courier), Fact('Tracking', p.trackingRef)],
                Fact('Added', shortDate(p.at)),
              ]),
            ),
            if (listing != null)
              Panel(
                child: Row(children: [
                  Expanded(
                    child: Text(
                      listing.status == ItemStatus.back ? 'Back with you. Not on sale now.' : 'On sale for ${rupees(listing.newPrice)}',
                      style: context.text.titleMedium,
                    ),
                  ),
                  Tag.item(listing.status),
                ]),
              ),
            if (!admin) ..._sellerActions(p),
            if (reviewing) ...[
              Text(
                'Approve only if the document shows the seller has the parcel, or the courier released or redirected it. '
                'A refusal or failed delivery notice alone is not enough. A rejection needs a short reason.',
                style: context.text.bodyMedium?.copyWith(color: quiet),
              ),
              const SizedBox(height: 12),
              Field('Reason for the seller', note),
            ],
            Text('Documents', style: context.text.headlineSmall),
            const SizedBox(height: 10),
            if (docs.isEmpty) Text('No document yet.', style: context.text.bodyMedium?.copyWith(color: quiet)),
            for (final d in docs)
              _DocumentCard(s, d, reviewing: reviewing && d.review == ReviewStatus.pending, note: note),
            const SizedBox(height: 18),
            Text('History', style: context.text.headlineSmall),
            const SizedBox(height: 10),
            for (final e in history.reversed) _EventRow(e),
          ]);
        },
      ),
    );
  }

  /// The steps the seller can take now. Each one is checked again by the Store and by the database.
  List<Widget> _sellerActions(Parcel p) {
    final s = widget.store;
    return [
      if (p.status == ParcelState.awaitingEvidence || p.status == ParcelState.rejected)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: FilledButton(
            onPressed: () => openPage(context, SendDocumentPage(s, p)),
            child: Text(p.status == ParcelState.rejected ? 'Send another document' : 'Send a document'),
          ),
        ),
      if (p.status == ParcelState.authorized)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: FilledButton(onPressed: () => openPage(context, ListParcelPage(s, p)), child: const Text('List for sale')),
        ),
      if (p.status != ParcelState.listed && p.status != ParcelState.sold && p.status != ParcelState.returnedToSeller)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: OutlinedButton(onPressed: () => openPage(context, EditParcelPage(s, p)), child: const Text('Change the details')),
        ),
    ];
  }
}

/// Step 2: the seller sends a courier release, or a photo of the parcel with its courier label.
class SendDocumentPage extends StatefulWidget {
  const SendDocumentPage(this.store, this.parcel, {super.key});
  final Store store;
  final Parcel parcel;
  @override
  State<SendDocumentPage> createState() => _SendDocumentPageState();
}

class _SendDocumentPageState extends State<SendDocumentPage> with Busy {
  EvidenceKind kind = EvidenceKind.courierRelease;
  String photo = '';

  Future<void> _pick() async {
    final String text;
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1200, maxHeight: 1200, imageQuality: 70);
      if (file == null) return;
      text = base64Encode(await file.readAsBytes());
    } catch (_) {
      if (mounted) setState(() => error = 'The picture could not be opened. Try another one.');
      return;
    }
    if (!mounted) return;
    try {
      Store.checkPhoto(text, parcelEvidenceBytes); // the same limit the Store uses
      setState(() {
        photo = text;
        error = null;
      });
    } on Problem catch (p) {
      setState(() => error = p.message);
    }
  }

  Future<void> _save() => run(() async {
        await widget.store.addEvidence(widget.parcel, kind, photo);
        if (!mounted) return;
        say(context, 'Sent. The admin will check it.');
        Navigator.pop(context);
      });

  @override
  Widget build(BuildContext context) => FormPage(
        title: widget.parcel.status == ParcelState.rejected ? 'Send another document' : 'Send a document',
        note: 'A refusal or failed delivery notice alone is not enough. Send a courier release or redirection letter, or a clear photo of the parcel with its label. Only the admin sees it.',
        button: 'Send', onSave: busy || photo.isEmpty ? null : _save, error: error,
        children: [
          Pills('What does it show', kind.label, [for (final k in EvidenceKind.values) k.label], (v) => setState(() => kind = EvidenceKind.values.firstWhere((k) => k.label == v))),
          Semantics(
            button: true, label: 'Add picture',
            child: InkWell(
              onTap: _pick, borderRadius: BorderRadius.circular(18),
              child: SizedBox(
                height: 200,
                child: photo.isNotEmpty
                    ? ClipRRect(borderRadius: BorderRadius.circular(18), child: Image.memory(base64Decode(photo), fit: BoxFit.cover, width: double.infinity))
                    : Container(
                        decoration: BoxDecoration(color: tile, borderRadius: BorderRadius.circular(18)),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          const Icon(Icons.add_a_photo_outlined, size: 34, color: ink),
                          const SizedBox(height: 10),
                          Text('Add a clear picture', style: context.text.titleMedium),
                        ]),
                      ),
              ),
            ),
          ),
        ],
      );
}

/// Step 3: the seller lists an approved parcel. The name and city come from the parcel.
class ListParcelPage extends StatefulWidget {
  const ListParcelPage(this.store, this.parcel, {super.key});
  final Store store;
  final Parcel parcel;
  @override
  State<ListParcelPage> createState() => _ListParcelPageState();
}

class _ListParcelPageState extends State<ListParcelPage> with Busy {
  final oldPrice = TextEditingController(), newPrice = TextEditingController();
  String category = categories.first, condition = conditions.first, photo = '';

  @override
  void dispose() {
    for (final c in [oldPrice, newPrice]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pick() async {
    final String text;
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 640, maxHeight: 640, imageQuality: 70);
      if (file == null) return;
      text = base64Encode(await file.readAsBytes());
    } catch (_) {
      if (mounted) setState(() => error = 'The photo could not be opened. Try another one.');
      return;
    }
    if (!mounted) return;
    try {
      Store.checkPhoto(text, itemPhotoBytes);
      setState(() {
        photo = text;
        error = null;
      });
    } on Problem catch (p) {
      setState(() => error = p.message);
    }
  }

  Future<void> _save() => run(() async {
        await widget.store.listParcel(
          widget.parcel, category: category, condition: condition, oldPrice: oldPrice.text, newPrice: newPrice.text, photo: photo,
        );
        if (!mounted) return;
        say(context, 'Your parcel is on sale now.');
        Navigator.pop(context);
      });

  @override
  Widget build(BuildContext context) => FormPage(
        title: 'List for sale', note: 'It goes on sale at once, for $holdDays days.', button: 'Put on sale', onSave: busy ? null : _save, error: error,
        children: [
          Semantics(
            button: true, label: 'Add photo',
            child: InkWell(
              onTap: _pick, borderRadius: BorderRadius.circular(18),
              child: SizedBox(
                height: 170,
                child: photo.isNotEmpty
                    ? ItemPicture(photo)
                    : Container(
                        decoration: BoxDecoration(color: tile, borderRadius: BorderRadius.circular(18)),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          const Icon(Icons.add_a_photo_outlined, size: 34, color: ink),
                          const SizedBox(height: 10),
                          Text('Add a clear photo (optional)', style: context.text.titleMedium),
                        ]),
                      ),
              ),
            ),
          ),
          const SizedBox(height: 22),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Field('Old price (Rs)', oldPrice, number: true)),
            const SizedBox(width: 12),
            Expanded(child: Field('New price (Rs)', newPrice, number: true)),
          ]),
          Pills('Type', category, categories, (v) => setState(() => category = v)),
          Pills('Condition', condition, conditions, (v) => setState(() => condition = v)),
        ],
      );
}

/// One document: its kind, its review, its picture and the admin's buttons when it waits for a decision.
class _DocumentCard extends StatelessWidget {
  const _DocumentCard(this.store, this.doc, {required this.reviewing, required this.note});
  final Store store;
  final ParcelEvidence doc;
  final bool reviewing;
  final TextEditingController note;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (doc.review) {
      ReviewStatus.pending => ('Waiting for the admin', quiet),
      ReviewStatus.approved => ('Approved', good),
      ReviewStatus.rejected => ('Rejected', warn),
    };
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(doc.kind.label, style: context.text.titleMedium)),
          StateTag(label, color),
        ]),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            height: 200,
            child: FutureBuilder<String>(
              future: store.documentPicture(doc),
              builder: (context, snap) {
                if (snap.hasData) return Image.memory(base64Decode(snap.data!), fit: BoxFit.cover, width: double.infinity, height: 200);
                if (snap.hasError) return const Center(child: Text('The document could not be opened.'));
                return const Center(child: CircularProgressIndicator());
              },
            ),
          ),
        ),
        if (doc.reviewNote.isNotEmpty)
          Padding(padding: const EdgeInsets.only(top: 10), child: Text('Note: ${doc.reviewNote}', style: context.text.bodyMedium)),
        if (reviewing) ...[
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => attempt(context, () => store.reviewEvidence(doc, approve: false, note: note.text), 'Rejected. The seller can send another document.'),
                child: const Text('Reject'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                onPressed: () => attempt(context, () => store.reviewEvidence(doc, approve: true, note: note.text), 'Approved. The parcel can be listed now.'),
                child: const Text('Approve'),
              ),
            ),
          ]),
        ],
      ]),
    );
  }
}

class _EventRow extends StatelessWidget {
  const _EventRow(this.e);
  final ParcelEvent e;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: line))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(e.to.label, style: context.text.titleMedium?.copyWith(fontSize: 16)),
          Text(e.note.isEmpty ? shortDate(e.at) : '${shortDate(e.at)} · ${e.note}', style: context.text.bodySmall),
        ]),
      );
}

/// A status label. It can wrap onto two lines, unlike Tag, so a long status fits on a 340 pixel phone.
class StateTag extends StatelessWidget {
  const StateTag(this.label, this.color, {super.key});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(color: color.withValues(alpha: .1), borderRadius: BorderRadius.circular(8)),
        child: Text(label, style: context.text.bodySmall?.copyWith(fontSize: 13, fontWeight: FontWeight.w700, color: color)),
      );
}
