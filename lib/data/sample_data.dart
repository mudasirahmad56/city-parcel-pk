import '../config.dart';
import 'models.dart';
import 'store.dart';

/// Accounts that open without a code on the Account page.
const sampleAccounts = {Role.buyer: '03005550104', Role.seller: '03005550102', Role.admin: '03005550101'};

/// Shown the first time the app opens. All people, items and prices are made up.
void addSampleData(Store s) {
  City city(String name) => s.cities.firstWhere((c) => c.name == name);

  Member member(String name, String phone, Role role, City c, [Business? business, Check check = Check.verified]) {
    final m = Member(id: s.newId(), name: name, phone: phone, role: role, cityId: c.id, business: business, check: check);
    s.members.add(m);
    s.put('members', m.toRow());
    return m;
  }

  final khi = city('Karachi'), lhr = city('Lahore'), isb = city('Islamabad'), pew = city('Peshawar');
  member('Sample Admin', '03005550101', Role.admin, khi);
  final rang = member('Sample Seller', '03005550102', Role.seller, lhr, const Business(name: 'Rang Store', about: 'Kurtas, shoes and bags', location: 'Sample shop 12, Lahore', link: 'rangstore.example.com'));
  final ghar = member('Sample Seller 2', '03005550103', Role.seller, khi, const Business(name: 'Ghar Gadgets', about: 'Lamps, headphones and home items', location: 'Sample shop 8, Karachi', link: 'ghargadgets.example.com'));
  final buyer = member('Sample Buyer', '03005550104', Role.buyer, khi);

  member('Sample Seller 3', '03005550105', Role.seller, khi, const Business(name: 'Chamak Shoes', about: 'Shoes for children and adults', location: 'Sample shop 3, Karachi', link: 'chamakshoes.example.com'), Check.waiting);

  // Every sample listing comes from its own parcel (own stock), as the real add_item makes it.
  Item item(Member seller, City c, String category, String photo, String title, int before, int after, int condition, [ItemStatus status = ItemStatus.live]) {
    final p = Parcel(
      id: s.newId(), sellerId: seller.id, source: ParcelSource.inventory, title: title, courier: '', trackingRef: '', cityId: c.id,
      status: status == ItemStatus.sold ? ParcelState.sold : ParcelState.listed, at: s.now, declaredAt: s.now, declaredTerms: ownStockTermsVersion,
    );
    s.parcels.add(p);
    s.put('parcels', p.toRow());
    final i = Item(
      id: s.newId(), sellerId: seller.id, cityId: c.id, category: category, title: title, oldPrice: before, newPrice: after,
      condition: conditions[condition], photo: 'asset:$photo', status: status, liveAt: s.now, parcelId: p.id,
    );
    s.items.add(i);
    s.put('items', i.toRow());
    return i;
  }

  Order order(Item i, OrderStatus status) {
    final o = Order(
      id: s.newId(), itemId: i.id, buyerId: buyer.id, buyerName: buyer.name, phone: buyer.phone, address: 'Sample address, Gulshan',
      price: i.newPrice, fee: (i.newPrice * feePercent / 100).round(), status: status,
    );
    s.orders.add(o);
    s.put('orders', o.toRow());
    return o;
  }

  item(rang, pew, 'Clothes', 'scarf', 'Warm winter scarf', 2600, 1700, 0);
  item(ghar, pew, 'Bags', 'suitcase', 'Travel suitcase, small', 10800, 7200, 1);
  item(rang, pew, 'Shoes', 'boots', 'Ankle boots, size 40', 7200, 4600, 0);
  item(rang, isb, 'Bags', 'yellow_bag', 'Yellow sling bag', 4200, 2700, 0);
  item(ghar, isb, 'Electronics', 'speaker', 'Round Bluetooth speaker', 4800, 3100, 1);
  item(rang, lhr, 'Shoes', 'boots', 'Suede ankle boots', 6900, 4400, 0);
  item(ghar, lhr, 'Home', 'copper_set', 'Copper jug and bottle', 5600, 3600, 0);
  item(rang, khi, 'Clothes', 'scarf', 'Black cable knit scarf', 2400, 1500, 0);
  item(ghar, khi, 'Bags', 'suitcase', 'Cabin suitcase, rose', 11500, 7900, 2);
  item(rang, khi, 'Bags', 'backpack', 'Blue day backpack', 4900, 3300, 0);
  item(ghar, khi, 'Home', 'lamp', 'Marble table lamp', 7800, 5200, 1);
  item(rang, khi, 'Watches', 'watch', 'Rose gold watch', 6500, 4100, 0);
  item(rang, khi, 'Shoes', 'running_shoes', 'Running shoes, size 42', 5200, 3400, 0);
  item(rang, khi, 'Bags', 'handbag', 'Blush handbag', 5400, 3500, 0);
  item(ghar, khi, 'Electronics', 'headphones', 'Wireless headphones', 8900, 4900, 1);
  order(item(rang, khi, 'Shoes', 'loafers', 'Brown leather loafers, size 42', 5900, 3800, 0, ItemStatus.sold), OrderStatus.ordered);
  order(item(rang, khi, 'Bags', 'clutch', 'Navy clutch wallet', 3600, 2300, 0, ItemStatus.sold), OrderStatus.delivered);
}
