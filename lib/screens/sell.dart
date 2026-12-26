import 'dart:convert';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../theme.dart';
import '../widgets.dart';
import 'member_form.dart';
import 'orders.dart';
import 'parcels.dart';

class SellPage extends StatefulWidget {
  const SellPage(this.store, {super.key});
  final Store store;
  @override
  State<SellPage> createState() => _SellPageState();
}

class _SellPageState extends State<SellPage> {
  int tab = 0;

  @override
  Widget build(BuildContext context) {
    final s = widget.store, me = s.me!;
    if (!me.canSellNow) return _NotVerified(s);
    final fresh = s.mySales.where((o) => o.status == OrderStatus.ordered).length;
    final live = s.myItems.where((i) => i.status == ItemStatus.live).length;
    final sold = s.mySales.where((o) => o.status == OrderStatus.delivered).length;
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => openPage(context, AddItemPage(s)), backgroundColor: accent, foregroundColor: Colors.white, elevation: 2,
        icon: const Icon(Icons.add), label: const Text('Own stock', style: TextStyle(fontFamily: 'Manrope', fontSize: 16, fontWeight: FontWeight.w700)),
      ),
      body: PageList(children: [
        Row(children: [
          Expanded(child: Text(me.shopName, style: context.text.displaySmall)),
          const Tag('Verified', color: good, soft: true, icon: Icons.verified),
        ]),
        const SizedBox(height: 14),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: () => openPage(context, ParcelsPage(s)), icon: const Icon(Icons.inventory_2_outlined), label: const Text('My parcels'),
        ),
        const SizedBox(height: 8),
        Text(
          'Refused or returned parcels are sold from My parcels. They need a courier document first.',
          style: context.text.bodySmall?.copyWith(color: quiet),
        ),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: deep, borderRadius: BorderRadius.circular(22)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('To be paid to you', style: context.text.bodyMedium?.copyWith(color: const Color(0xFFCFE0D6))),
            Text(rupees(s.owedToMe), style: context.text.displaySmall?.copyWith(color: Colors.white, fontSize: 38)),
            Text('From delivered orders, after our $feePercent% fee', style: context.text.bodySmall?.copyWith(color: const Color(0xFFCFE0D6))),
            const SizedBox(height: 18),
            Row(children: [_count(fresh, 'New orders'), _count(live, 'On sale'), _count(sold, 'Delivered')]),
          ]),
        ),
        const SizedBox(height: 18),
        Tabs(['Orders (${s.mySales.length})', 'My items (${s.myItems.length})'], tab, (n) => setState(() => tab = n)),
        if (tab == 0) ...[
          if (s.mySales.isEmpty) const Empty('No orders yet', 'New orders come here. You accept them, no admin is needed.', icon: Icons.receipt_long_outlined),
          for (final o in s.mySales) OrderCard(s, o, forSeller: true),
        ] else ...[
          if (s.myItems.isEmpty) const Empty('Nothing on sale', 'Add an item from your own stock, or sell a parcel from My parcels.'),
          for (final i in s.myItems) _item(i),
        ],
      ]),
    );
  }

  Widget _count(int n, String label) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$n', style: context.text.headlineSmall?.copyWith(color: Colors.white)),
          Text(label, style: context.text.bodySmall?.copyWith(color: const Color(0xFFCFE0D6))),
        ]),
      );

  Widget _item(Item i) => Container(
        padding: const EdgeInsets.symmetric(vertical: 12), decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: line))),
        child: Row(children: [
          SizedBox(width: 72, height: 72, child: ItemPicture(i.photo, radius: 13, pad: 4)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(i.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleMedium),
              Prices(i, size: 15),
              Text(widget.store.city(i.cityId).name, style: context.text.bodySmall),
            ]),
          ),
          const SizedBox(width: 8),
          if (i.status == ItemStatus.back)
            OutlinedButton(style: OutlinedButton.styleFrom(minimumSize: const Size(48, 46), padding: const EdgeInsets.symmetric(horizontal: 12)), onPressed: () => attempt(context, () => widget.store.sellAgain(i), 'Back on sale for $holdDays days.'), child: const Text('Sell again'))
          else
            Tag.item(i.status),
        ]),
      );
}

/// What a seller sees before the admin has verified the shop.
class _NotVerified extends StatelessWidget {
  const _NotVerified(this.store);
  final Store store;

  @override
  Widget build(BuildContext context) {
    final refused = store.me!.check == Check.refused, b = store.me!.business!;
    return PageList(width: 520, children: [
      Container(
        height: 170, decoration: BoxDecoration(color: refused ? tile : mint, borderRadius: BorderRadius.circular(22)),
        child: Icon(refused ? Icons.edit_note : Icons.hourglass_top_rounded, size: 72, color: ink),
      ),
      const SizedBox(height: 22),
      Text(refused ? 'Please correct your details' : 'We are checking your shop', style: context.text.headlineMedium),
      const SizedBox(height: 6),
      Text(
        refused ? 'The admin could not verify your shop. Correct the details and send them again.' : 'The admin checks each shop once. After that you add items and accept orders without waiting.',
        style: context.text.bodyLarge?.copyWith(color: quiet),
      ),
      const SizedBox(height: 22),
      if (refused) BusinessAgainForm(store) else ...[
        Text('What you sent', style: context.text.headlineSmall),
        const SizedBox(height: 10),
        Panel(child: Column(children: [Fact('Shop', b.name), Fact('Details', b.about), Fact('Location', b.location), Fact('Link', b.link)])),
      ],
    ]);
  }
}

class AddItemPage extends StatefulWidget {
  const AddItemPage(this.store, {super.key});
  final Store store;
  @override
  State<AddItemPage> createState() => _AddItemPageState();
}

class _AddItemPageState extends State<AddItemPage> with Busy {
  final title = TextEditingController(), oldPrice = TextEditingController(), newPrice = TextEditingController();
  String category = categories.first, condition = conditions.first, photo = '';
  bool declared = false; // the seller ticks this: the item is their own stock, not a refused or returned parcel
  late String? cityId = widget.store.openCities.where((c) => c.id == widget.store.me!.cityId).firstOrNull?.id;

  @override
  void dispose() {
    for (final c in [title, oldPrice, newPrice]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _photo() async {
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
      Store.checkPhoto(text, itemPhotoBytes); // the same limit the Store uses when the item is saved
      setState(() {
        photo = text;
        error = null;
      });
    } on Problem catch (p) {
      setState(() => error = p.message);
    }
  }

  Future<void> _save() => run(() async {
        await widget.store.addItem(
          title: title.text, category: category, condition: condition, cityId: cityId ?? '',
          oldPrice: oldPrice.text, newPrice: newPrice.text, photo: photo, declared: declared,
        );
        if (!mounted) return;
        say(context, 'Your item is on sale now.');
        Navigator.pop(context);
      });

  @override
  Widget build(BuildContext context) => FormPage(
        title: 'Add your own stock', note: 'Not for refused parcels. Those go in My parcels. It goes on sale at once, for $holdDays days.',
        button: 'Put on sale', onSave: busy ? null : _save, error: error,
        children: [
          Semantics(
            button: true, label: 'Add photo',
            child: InkWell(
              onTap: _photo, borderRadius: BorderRadius.circular(18),
              child: SizedBox(
                height: 170,
                child: photo.isNotEmpty
                    ? ItemPicture(photo)
                    : Container(
                        decoration: BoxDecoration(color: tile, borderRadius: BorderRadius.circular(18)),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          const Icon(Icons.add_a_photo_outlined, size: 34, color: ink),
                          const SizedBox(height: 10),
                          Text('Add a clear photo', style: context.text.titleMedium),
                          Text('A plain background works best', style: context.text.bodySmall),
                        ]),
                      ),
              ),
            ),
          ),
          const SizedBox(height: 22),
          Field('Item name', title),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Field('Old price (Rs)', oldPrice, number: true)),
            const SizedBox(width: 12),
            Expanded(child: Field('New price (Rs)', newPrice, number: true)),
          ]),
          Choice('City where the item is now', cityId, [for (final c in widget.store.openCities) c.id], (id) => widget.store.city(id).name, (v) => setState(() => cityId = v)),
          Pills('Type', category, categories, (v) => setState(() => category = v)),
          Pills('Condition', condition, conditions, (v) => setState(() => condition = v)),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.privacy_tip_outlined, size: 20, color: quiet),
            const SizedBox(width: 10),
            Expanded(child: Text("Remove any buyer's name, phone and address from the photo.", style: context.text.bodyMedium?.copyWith(color: quiet))),
          ]),
          const SizedBox(height: 18),
          Text(ownStockNote, style: context.text.bodySmall?.copyWith(color: quiet)),
          Agree(value: declared, onChanged: (v) => setState(() => declared = v), text: ownStockDeclaration),
        ],
      );
}
