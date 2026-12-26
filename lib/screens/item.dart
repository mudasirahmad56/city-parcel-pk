import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../theme.dart';
import '../widgets.dart';

class ItemPage extends StatelessWidget {
  const ItemPage(this.store, this.item, {super.key, required this.goToAccount});
  final Store store;
  final Item item;
  final VoidCallback goToAccount;

  @override
  Widget build(BuildContext context) {
    final city = store.city(item.cityId).name, seller = store.member(item.sellerId);
    final days = store.daysLeft(item), size = MediaQuery.sizeOf(context);
    final wide = size.width >= 840;
    final side = wide ? ((size.width - 1040) / 2).clamp(24.0, 600.0) : 20.0;
    final photo = SizedBox(
      height: wide ? 480 : (size.height * .43).clamp(220, 400),
      child: ItemPicture(item.photo, radius: wide ? 24 : 0, pad: 12),
    );
    final details = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(item.title, style: context.text.headlineMedium),
      const SizedBox(height: 8),
      Row(children: [
        Flexible(child: Prices(item, size: 25)),
        const SizedBox(width: 10),
        Tag('Save ${rupees(item.saving)}', color: accent, soft: true),
      ]),
      const SizedBox(height: 18),
      Row(children: [
        Initial(seller.shopName),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(seller.shopName, style: context.text.titleMedium),
            Row(children: [
              const Icon(Icons.verified, size: 17, color: good),
              const SizedBox(width: 4),
              Text('Verified seller', style: context.text.bodySmall?.copyWith(color: good, fontWeight: FontWeight.w700)),
            ]),
          ]),
        ),
      ]),
      const SizedBox(height: 14),
      const Divider(),
      const SizedBox(height: 8),
      Fact('Condition', item.condition),
      Fact('Parcel is in', city),
      Fact('On sale for', '$days more ${days == 1 ? 'day' : 'days'}, then it goes back'),
      const Fact('Payment', 'Cash on delivery'),
      const SizedBox(height: 4),
      if (store.can(Can.buy))
        TextButton.icon(
          style: TextButton.styleFrom(padding: EdgeInsets.zero, foregroundColor: quiet),
          onPressed: () => openSheet(context, (_) => _ReportForm(store, item)), icon: const Icon(Icons.flag_outlined, size: 20), label: const Text('Report a problem'),
        ),
    ]);

    return Scaffold(
      appBar: AppBar(backgroundColor: wide ? Colors.white : tile, surfaceTintColor: Colors.transparent, scrolledUnderElevation: 0),
      body: wide
          ? ListView(padding: EdgeInsets.fromLTRB(side, 8, side, 24), children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: photo), const SizedBox(width: 48), Expanded(child: details)]),
            ])
          : ListView(children: [photo, Padding(padding: const EdgeInsets.fromLTRB(20, 20, 20, 24), child: details)]),
      bottomNavigationBar: BottomBar(side: side, child: _button(context)),
    );
  }

  Widget _button(BuildContext context) {
    if (store.can(Can.buy)) return FilledButton(onPressed: () => openSheet(context, (_) => _OrderForm(store, item, page: context)), child: Text('Order for ${rupees(item.newPrice)}'));
    if (store.me != null) return Text('Use a buyer account to order.', textAlign: TextAlign.center, style: context.text.titleMedium);
    return FilledButton(
      onPressed: () {
        Navigator.pop(context);
        goToAccount();
      },
      child: const Text('Log in to order'),
    );
  }
}

class _OrderForm extends StatefulWidget {
  const _OrderForm(this.store, this.item, {required this.page});
  final Store store;
  final Item item;
  final BuildContext page;
  @override
  State<_OrderForm> createState() => _OrderFormState();
}

class _OrderFormState extends State<_OrderForm> with Busy {
  final address = TextEditingController(), phone = TextEditingController();
  late final needsPhone = widget.store.me!.phone.isEmpty; // joined with an email

  @override
  void dispose() {
    address.dispose();
    phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final i = widget.item, city = widget.store.city(i.cityId).name;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Where should it go?', style: context.text.headlineMedium),
      const SizedBox(height: 16),
      Row(children: [
        SizedBox(width: 64, height: 64, child: ItemPicture(i.photo, radius: 12, pad: 4)),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(i.title, style: context.text.titleMedium), Prices(i, size: 16)])),
      ]),
      const SizedBox(height: 20),
      if (needsPhone) Field('Mobile number for the delivery', phone, number: true),
      Field('Delivery address in $city', address, lines: 2),
      Panel(child: Column(children: [Fact('Pay', '${rupees(i.newPrice)} in cash'), const Fact('When', 'When the parcel reaches you')])),
      ErrorLine(error),
      FilledButton(onPressed: busy ? null : _order, child: const Text('Place order')),
    ]);
  }

  Future<void> _order() => run(() async {
        await widget.store.order(widget.item, address.text, phone: needsPhone ? phone.text : null);
        if (!mounted) return;
        say(context, 'Order placed. Follow it in Orders.');
        Navigator.pop(context);
        if (widget.page.mounted) Navigator.pop(widget.page);
      });
}

class _ReportForm extends StatefulWidget {
  const _ReportForm(this.store, this.item);
  final Store store;
  final Item item;
  @override
  State<_ReportForm> createState() => _ReportFormState();
}

class _ReportFormState extends State<_ReportForm> with Busy {
  static const reasons = ['Fake or wrong item', 'Photo does not match', 'Seller asked for money first', 'Not allowed to be sold'];
  String reason = reasons.first;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('What is wrong?', style: context.text.headlineMedium),
        Text(widget.item.title, style: context.text.bodyMedium?.copyWith(color: quiet)),
        const SizedBox(height: 10),
        for (final r in reasons)
          Semantics(
            button: true, selected: r == reason,
            child: InkWell(
              onTap: () => setState(() => reason = r),
              child: Container(
                height: 58, decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: line))),
                child: Row(children: [
                  Icon(r == reason ? Icons.radio_button_checked : Icons.radio_button_off, color: r == reason ? accent : const Color(0xFF89948C)),
                  const SizedBox(width: 14),
                  Expanded(child: Text(r, style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w600))),
                ]),
              ),
            ),
          ),
        const SizedBox(height: 20),
        ErrorLine(error),
        FilledButton(
          onPressed: busy
              ? null
              : () => run(() async {
                    await widget.store.report(widget.item, reason);
                    if (!context.mounted) return;
                    say(context, 'Thank you. The admin will look at it.');
                    Navigator.pop(context);
                  }),
          child: const Text('Send report'),
        ),
      ]);
}
