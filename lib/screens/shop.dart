import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../logo.dart';
import '../theme.dart';
import '../widgets.dart';
import 'item.dart';

class ShopPage extends StatefulWidget {
  const ShopPage(this.store, {super.key, required this.goToAccount});
  final Store store;
  final VoidCallback goToAccount;
  @override
  State<ShopPage> createState() => _ShopPageState();
}

class _ShopPageState extends State<ShopPage> {
  String? cityId, category;
  String search = '';

  @override
  void initState() {
    super.initState();
    cityId = widget.store.me?.cityId ?? widget.store.openCities.firstOrNull?.id;
  }

  void _open(Item i) => openPage(context, ItemPage(widget.store, i, goToAccount: widget.goToAccount));

  @override
  Widget build(BuildContext context) {
    final s = widget.store;
    if (!s.openCities.any((c) => c.id == cityId)) cityId = null;
    final where = cityId == null ? 'all cities' : s.city(cityId!).name;
    var items = s.shop(cityId: cityId, category: category, search: search);
    // A city without items yet shows what is on sale in the other cities.
    final others = items.isEmpty && cityId != null ? s.elsewhere(cityId: cityId!, category: category, search: search) : <Item>[];
    if (others.isNotEmpty) items = others;
    // The biggest saving goes on top when the person is not searching.
    final best = search.isEmpty && category == null && items.isNotEmpty ? items.reduce((a, b) => b.saving > a.saving ? b : a) : null;
    final rest = items.where((i) => i != best).toList();
    final width = MediaQuery.sizeOf(context).width;
    final side = ((width - (width >= 840 ? 93 : 0) - 1120) / 2).clamp(20.0, 600.0);
    Widget box(Widget child, [double bottom = 0]) => SliverPadding(padding: EdgeInsets.fromLTRB(side, 0, side, bottom), sliver: SliverToBoxAdapter(child: child));

    return CustomScrollView(slivers: [
      SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).top + 14)),
      box(
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          const Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: LogoLine(size: 26))),
          const SizedBox(width: 8),
          TextButton.icon(
            style: TextButton.styleFrom(padding: EdgeInsets.zero), onPressed: _pickCity, iconAlignment: IconAlignment.end, icon: const Icon(Icons.keyboard_arrow_down, size: 22),
            label: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.place_outlined, size: 20, color: accent), const SizedBox(width: 4), Text(cityId == null ? 'All cities' : where)]),
          ),
        ]),
        10,
      ),
      box(
        Semantics(
          label: 'Search',
          child: TextField(
            onChanged: (v) => setState(() => search = v), style: context.text.bodyLarge,
            decoration: const InputDecoration(
              hintText: 'Search shoes, bags, lamps', prefixIcon: Icon(Icons.search, color: ink), fillColor: tile,
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)), borderSide: BorderSide.none),
            ),
          ),
        ),
        16,
      ),
      if (best != null) box(_BigDeal(best, s, onTap: () => _open(best)), 20),
      SliverToBoxAdapter(
        child: SizedBox(
          height: 78 + MediaQuery.textScalerOf(context).scale(26),
          child: ListView(scrollDirection: Axis.horizontal, padding: EdgeInsets.symmetric(horizontal: side - 6), children: [for (final c in categories) _category(c)]),
        ),
      ),
      box(Text('${category ?? 'On sale'} in ${others.isEmpty ? where : 'other cities'}', style: context.text.headlineSmall), others.isEmpty ? 12 : 2),
      if (others.isNotEmpty) box(Text('New parcels in $where will show here first.', style: context.text.bodyMedium?.copyWith(color: quiet)), 14),
      if (items.isEmpty)
        box(Empty(
          search.isNotEmpty ? 'No match for "$search"' : category == null ? 'The first parcels are coming' : 'No $category on sale now',
          search.isNotEmpty || category != null ? 'Try another word or another type of item.' : 'When a seller adds a parcel, you see it here.',
          icon: search.isNotEmpty || category != null ? Icons.search_off : Icons.inventory_2_outlined,
        )),
      SliverPadding(
        padding: EdgeInsets.fromLTRB(side, 0, side, 24),
        sliver: SliverLayoutBuilder(builder: (context, box) {
          final columns = (box.crossAxisExtent / 240).floor().clamp(2, 5);
          final cell = (box.crossAxisExtent - 14 * (columns - 1)) / columns;
          return SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns, crossAxisSpacing: 14, mainAxisSpacing: 22, mainAxisExtent: cell + 10 + MediaQuery.textScalerOf(context).scale(76),
            ),
            itemCount: rest.length,
            itemBuilder: (context, n) => _ItemCard(rest[n], s, onTap: () => _open(rest[n])),
          );
        }),
      ),
    ]);
  }

  Widget _category(String name) {
    final on = name == category;
    return Semantics(
      button: true, selected: on,
      child: InkWell(
        borderRadius: BorderRadius.circular(16), onTap: () => setState(() => category = on ? null : name),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Column(children: [
            Container(
              width: 70, height: 70, padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: on ? accent : Colors.transparent, width: 2)),
              child: ItemPicture('asset:${categoryPictures[name]}', radius: 40, pad: 8),
            ),
            const SizedBox(height: 4),
            Text(name, style: context.text.bodySmall?.copyWith(color: on ? accent : ink, fontWeight: FontWeight.w700)),
          ]),
        ),
      ),
    );
  }

  void _pickCity() => openSheet(context, (c) {
        final s = widget.store;
        Widget row(String name, String urdu, String? id) => InkWell(
              onTap: () {
                setState(() => cityId = id);
                Navigator.pop(c);
              },
              child: Container(
                constraints: const BoxConstraints(minHeight: 66),
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: line))),
                child: Row(children: [
                  Icon(id == cityId ? Icons.radio_button_checked : Icons.radio_button_off, color: id == cityId ? accent : const Color(0xFF89948C)),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(name, style: context.text.titleMedium),
                      if (s.shop(cityId: id).length case final n when n > 0) Text('$n ${n == 1 ? 'item' : 'items'} on sale', style: context.text.bodySmall),
                    ]),
                  ),
                  Text(urdu, style: urduStyle),
                ]),
              ),
            );
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Choose your city', style: context.text.headlineMedium),
          const SizedBox(height: 2),
          Text('You see parcels that are already there.', style: context.text.bodyMedium?.copyWith(color: quiet)),
          const SizedBox(height: 10),
          for (final c in s.openCities) row(c.name, c.urdu, c.id),
          row('All cities', '', null),
        ]);
      });
}

class _BigDeal extends StatelessWidget {
  const _BigDeal(this.item, this.store, {required this.onTap});
  final Item item;
  final Store store;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: Material(
          color: mint, borderRadius: BorderRadius.circular(22), clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: 218,
              child: Row(children: [
                Expanded(
                  flex: 10,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 0, 18),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      // FittedBox: on a 340 pixel phone the text gets a little smaller instead of overflowing.
                      FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('Save ${rupees(item.saving)}', style: context.text.headlineMedium?.copyWith(fontSize: 25))),
                      const SizedBox(height: 4),
                      Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                      const Spacer(),
                      Text(rupees(item.oldPrice), style: context.text.bodyMedium?.copyWith(decoration: TextDecoration.lineThrough)),
                      FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(rupees(item.newPrice), style: context.text.headlineMedium?.copyWith(fontSize: 23))),
                    ]),
                  ),
                ),
                Expanded(flex: 11, child: ItemPicture(item.photo, ground: mint, radius: 0)),
              ]),
            ),
          ),
        ),
      );
}

class _ItemCard extends StatelessWidget {
  const _ItemCard(this.item, this.store, {required this.onTap});
  final Item item;
  final Store store;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final days = store.daysLeft(item);
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap, borderRadius: BorderRadius.circular(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Stack(children: [
              ItemPicture(item.photo, pad: 6),
              Positioned(left: 10, top: 10, child: Tag('${item.percentOff}% off', color: sun)),
            ]),
          ),
          const SizedBox(height: 10),
          Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
          Prices(item),
          Text('${store.city(item.cityId).name}, $days ${days == 1 ? 'day' : 'days'} left', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
        ]),
      ),
    );
  }
}
