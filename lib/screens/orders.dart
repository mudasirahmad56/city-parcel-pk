import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../theme.dart';
import '../widgets.dart';

class OrdersPage extends StatelessWidget {
  const OrdersPage(this.store, {super.key});
  final Store store;
  @override
  Widget build(BuildContext context) => PageList(children: [
        Text('Your orders', style: context.text.displaySmall),
        const SizedBox(height: 18),
        if (store.myOrders.isEmpty) const Empty('No orders yet', 'When you order something, you can follow it here.', icon: Icons.local_shipping_outlined),
        for (final o in store.myOrders) OrderCard(store, o, forSeller: false),
      ]);
}

/// One order. The buyer and the seller see the same card with different buttons.
class OrderCard extends StatelessWidget {
  const OrderCard(this.store, this.order, {super.key, required this.forSeller});
  final Store store;
  final Order order;
  final bool forSeller;

  @override
  Widget build(BuildContext context) {
    final item = store.item(order.itemId);
    final moves = store.movesFor(order);
    final next = moves.where((m) => m != OrderStatus.cancelled && m != OrderStatus.returned).firstOrNull;
    final back = moves.where((m) => m == OrderStatus.cancelled || m == OrderStatus.returned).firstOrNull;
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 78, height: 78, child: ItemPicture(item.photo, radius: 13, pad: 4)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(item.title, style: context.text.titleMedium),
              Text('${rupees(order.price)}, cash on delivery', style: context.text.bodySmall),
              const SizedBox(height: 7),
              if (order.status == OrderStatus.ordered && !forSeller) const Tag('Ordered', color: accent, soft: true) else Tag.order(order.status),
            ]),
          ),
        ]),
        if (order.status != OrderStatus.cancelled && order.status != OrderStatus.returned) _Steps(order.status),
        const SizedBox(height: 8),
        if (forSeller) Fact('Buyer', '${order.buyerName}\n${order.phone}') else Fact('Seller', store.member(item.sellerId).shopName),
        Fact('Address', '${order.address}, ${store.city(item.cityId).name}'),
        if (moves.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: TwoButtons(
              main: next == null ? null : (next == OrderStatus.accepted ? 'Accept order' : 'Mark ${next.label.toLowerCase()}'),
              onMain: () => _move(context, next!),
              other: back == null ? null : (back == OrderStatus.cancelled ? 'Cancel order' : 'Mark returned'),
              onOther: () => _move(context, back!),
            ),
          ),
      ]),
    );
  }

  void _move(BuildContext context, OrderStatus to) => attempt(context, () => store.moveOrder(order, to), 'Order is now ${to.label.toLowerCase()}.');
}

/// Shows how far the order is.
class _Steps extends StatelessWidget {
  const _Steps(this.status);
  final OrderStatus status;
  static const steps = [OrderStatus.ordered, OrderStatus.accepted, OrderStatus.sent, OrderStatus.delivered];

  @override
  Widget build(BuildContext context) {
    final at = steps.indexOf(status);
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 4),
      child: Row(children: [
        for (final (n, step) in steps.indexed)
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                height: 5, margin: EdgeInsets.only(right: n == steps.length - 1 ? 0 : 5),
                decoration: BoxDecoration(color: n <= at ? (at == 3 ? good : accent) : line, borderRadius: BorderRadius.circular(3)),
              ),
              const SizedBox(height: 6),
              Text(n == 0 ? 'Ordered' : step.label, style: context.text.bodySmall?.copyWith(fontSize: 13, fontWeight: n == at ? FontWeight.w800 : FontWeight.w500, color: n <= at ? ink : quiet)),
            ]),
          ),
      ]),
    );
  }
}
