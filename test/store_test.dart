import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:cityparcelpk/config.dart';
import 'package:cityparcelpk/data/database.dart';
import 'package:cityparcelpk/data/login.dart';
import 'package:cityparcelpk/data/models.dart';
import 'package:cityparcelpk/data/store.dart';

class TestDatabase implements Database {
  Map<String, List<Json>> data = {};
  @override
  Future<Map<String, List<Json>>> load() async => data;
  @override
  Future<void> save(String table, Json row) async => data.putIfAbsent(table, () => [])..removeWhere((r) => r['id'] == row['id'])..add(row);
  @override
  Future<void> clear() async => data = {};
  @override
  bool get isOnline => false;
  @override
  Future<void> run(String action, Json details) async => throw UnsupportedError(action);
  @override
  Future<String> evidenceFile(String file) async => file;
}

const password = 'test pass 1';
const admin = '03005550101', seller = '03005550102', buyer = '03005550104';
const shop = Business(name: 'Test Shop', about: 'Test shirts', location: 'Test bazaar 1', link: 'facebook.com/testshop');
final refused = throwsA(isA<Problem>());

void main() {
  late Store s;
  late DateTime time;
  setUp(() async {
    time = DateTime(2026, 1, 1);
    s = Store(TestDatabase(), DemoLogin(clock: () => time), clock: () => time);
    await s.start();
  });

  /// Proves the contact with a code, and sets the password again.
  Future<void> login(String contact) async {
    final m = await s.startReset(contact);
    await s.confirm(m, s.auth.demoCode!);
    await s.enter(m, password: password);
  }


  Future<void> signUp({required String name, required String contact, required Role role, required String cityId, Business? business}) async {
    final m = await s.startSignUp(name: name, contact: contact, role: role, cityId: cityId, password: password, business: business);
    await s.confirm(m, s.auth.demoCode!);
    await s.enter(m, password: password);
  }

  Future<void> addShirt(String cityId, {String oldPrice = '1000', String newPrice = '600'}) =>
      s.addItem(title: 'Test shirt', category: 'Clothes', condition: conditions[0], cityId: cityId, oldPrice: oldPrice, newPrice: newPrice, declared: true);

  test('a new city works at once for sellers and buyers', () async {
    await login(admin);
    await s.addCity('Multan', 'ملتان');
    await expectLater(() => s.addCity('multan', ''), refused);
    final multan = s.cities.last;
    await login(seller);
    await addShirt(multan.id);
    await login(buyer);
    expect(s.shop(cityId: multan.id).single.title, 'Test shirt');
  });

  test('a seller waits for one check, then sells without the admin', () async {
    await signUp(name: 'New Seller', contact: '+92 300 5550199', role: Role.seller, cityId: s.cities.first.id, business: shop);
    final m = s.me!;
    expect(m.phone, '03005550199');
    await expectLater(() => addShirt(m.cityId), refused);
    await login(admin);
    await s.checkSeller(m, verify: false);
    await login(m.phone);
    await s.sendBusinessAgain(shop);
    await expectLater(() => s.checkSeller(m, verify: true), refused, reason: 'a seller cannot verify themselves');
    await login(admin);
    await s.checkSeller(m, verify: true);
    await login(m.phone);
    await addShirt(m.cityId);
    expect(s.shop().first.sellerId, m.id);
    await login(admin);
    await s.setMemberActive(m, false);
    expect(s.shop().any((i) => i.sellerId == m.id), false);
    await expectLater(login(m.phone), refused);
  });

  test('a seller must give business details, a buyer starts at once', () async {
    final c = s.cities.first.id;
    await expectLater(signUp(name: 'No Shop', contact: '03005550198', role: Role.seller, cityId: c), refused);
    await expectLater(signUp(name: 'Bad', contact: '03005550197', role: Role.admin, cityId: c), refused);
    const noLink = Business(name: 'Test Shop', about: 'Test shirts', location: 'Test bazaar 1', link: 'no link');
    await expectLater(signUp(name: 'No Link', contact: '03005550198', role: Role.seller, cityId: c, business: noLink), refused);
    await signUp(name: 'New Buyer', contact: '03005550196', role: Role.buyer, cityId: c);
    await s.order(s.shop().first, 'House 1, Test Street');
    expect(s.myOrders.length, 1);
    await expectLater(() => addShirt(c), refused);
  });

  test('an order goes from buyer to seller without the admin', () async {
    await login(buyer);
    final item = s.shop().firstWhere((i) => s.member(i.sellerId).phone == seller);
    await s.order(item, 'House 1, Test Street');
    await expectLater(() => s.order(item, 'House 1, Test Street'), refused);
    final o = s.myOrders.first;
    await login(admin);
    expect(s.movesFor(o), isEmpty);
    await login(seller);
    for (final step in [OrderStatus.accepted, OrderStatus.sent]) {
      await s.moveOrder(o, step);
    }
    await login(buyer);
    await expectLater(() => s.moveOrder(o, OrderStatus.cancelled), refused);
    await login(seller);
    final before = s.owedToMe;
    await s.moveOrder(o, OrderStatus.delivered);
    expect(s.owedToMe - before, item.newPrice - (item.newPrice * feePercent / 100).round());
  });

  test('cancelled goes back on sale, returned goes back to the seller', () async {
    final o = s.orders.first, i = s.item(o.itemId);
    await login(buyer);
    await s.moveOrder(o, OrderStatus.cancelled);
    expect(i.status, ItemStatus.live);
    await s.order(i, 'House 1, Test Street');
    await login(seller);
    for (final step in [OrderStatus.accepted, OrderStatus.sent, OrderStatus.returned]) {
      await s.moveOrder(s.orders.last, step);
    }
    expect(i.status, ItemStatus.back);
    await s.sellAgain(i);
    expect(i.status, ItemStatus.live);
  });

  test('old items leave the shop', () async {
    expect(s.shop(), isNotEmpty);
    time = time.add(const Duration(days: holdDays, hours: 1));
    s.closeOldItems();
    expect(s.shop(), isEmpty);
  });

  test('regression: an item goes back at exactly 3 days, not 1 millisecond later', () async {
    await login(seller);
    final i = s.myItems.firstWhere((i) => i.status == ItemStatus.live);
    time = time.add(const Duration(days: holdDays) - const Duration(milliseconds: 1));
    s.closeOldItems();
    expect(i.status, ItemStatus.live, reason: '1 millisecond before 3 days: still on sale');
    time = time.add(const Duration(milliseconds: 1));
    s.closeOldItems();
    expect(i.status, ItemStatus.back, reason: 'exactly 3 days: over, same as SQL and Item.expiredAt');
  });

  test('the admin sees reported items and can remove them', () async {
    await login(buyer);
    final i = s.shop().first;
    await s.report(i, 'Fake or wrong item');
    await expectLater(() => s.report(i, 'Fake or wrong item'), refused);
    await expectLater(() => s.closeReport(s.openReports.first, removeItem: true), refused);
    await login(admin);
    await expectLater(() => s.closeReport(s.openReports.first, removeItem: true), refused, reason: 'removing needs a reason for the seller');
    await expectLater(() => s.closeReport(s.openReports.first, removeItem: true, reason: 'ab'), refused, reason: 'the reason needs 3 letters or more');
    await s.closeReport(s.openReports.first, removeItem: true, reason: 'Sold a fake shirt');
    expect(s.openReports, isEmpty);
    expect(i.status, ItemStatus.removed);
  });

  test('a report needs a reason from the list, in the app too', () async {
    await login(buyer);
    final i = s.shop().first;
    await expectLater(() => s.report(i, 'Something else entirely'), refused, reason: 'only reasons from reportReasons');
    expect(s.openReports, isEmpty);
  });

  test('a new item can be ordered at once', () async {
    await login(seller);
    await addShirt(s.cities.first.id);
    await login(buyer);
    await s.order(s.shop().first, 'House 1, Test Street');
    expect(s.item(s.myOrders.first.itemId).title, 'Test shirt');
    expect(s.myOrders.first.buyerName, s.me!.name);
  });

  test('each person starts on their own page, and the admin sees how much is waiting', () async {
    expect((s.startPage, s.adminWork), ('Account', 0));
    await login(buyer);
    expect(s.startPage, 'Shop');
    await s.report(s.shop().first, 'Fake or wrong item');
    expect((s.adminWork, s.newSales), (0, 0), reason: 'only for the admin and the seller');
    await login(seller);
    expect((s.startPage, s.newSales), ('Sell', 1));
    await login(admin);
    expect((s.startPage, s.adminWork), ('Admin', 2));
  });

  test('a city without items shows the items of other cities', () async {
    await login(admin);
    await s.addCity('Multan', '');
    final multan = s.cities.last.id;
    expect(s.shop(cityId: multan), isEmpty);
    expect(s.elsewhere(cityId: multan).length, s.shop().length);
    await login(seller);
    await addShirt(multan);
    expect(s.shop(cityId: multan).single.title, 'Test shirt');
    expect(s.elsewhere(cityId: multan).any((i) => i.cityId == multan), false);
  });

  test('wrong prices are refused', () async {
    await login(seller);
    for (final (a, b) in [('1000', '1000'), ('1000', '-5'), ('abc', '5')]) {
      await expectLater(() => addShirt(s.cities.first.id, oldPrice: a, newPrice: b), refused);
    }
  });

  test('data is still there after closing the app', () async {
    await login(admin);
    await s.addCity('Quetta', '');
    final again = Store(s.db, DemoLogin());
    await again.start();
    expect(again.cities.last.name, 'Quetta');
    expect(again.members.length, s.members.length);
    expect(again.sellersToCheck.single.business!.name, 'Chamak Shoes');
  });

  test('a new member needs the right code', () async {
    final c = s.cities.first.id;
    for (final bad in ['', 'name', 'name@', '0300123', 'a b@example.com']) {
      await expectLater(s.startReset(bad), refused, reason: bad);
      await expectLater(s.startSignUp(name: 'New Buyer', contact: bad, role: Role.buyer, cityId: c, password: password), refused, reason: bad);
    }
    await expectLater(s.startReset('new@example.com'), refused, reason: 'no account yet');
    await expectLater(s.startSignUp(name: '', contact: 'new@example.com', role: Role.buyer, cityId: c, password: password), refused, reason: 'full name is required');
    final m = await s.startSignUp(name: 'New Buyer', contact: ' New@Example.com ', role: Role.buyer, cityId: c, password: password);
    await expectLater(s.enter(m), refused, reason: 'not verified');
    await expectLater(s.confirm(m, '0'), refused);
    expect(s.members.any((x) => x.email == m), false);
    final code = s.auth.demoCode!;
    await s.confirm(m, code);
    await s.enter(m, password: password);
    expect(s.me!.email, 'new@example.com');
    await s.logout();
    await expectLater(s.confirm(m, code), refused, reason: 'a code works once');
    await expectLater(s.enter(m), refused);
    await expectLater(s.startSignUp(name: 'Again', contact: 'new@example.com', role: Role.buyer, cityId: c, password: password), refused);
    await login('new@example.com');
    expect(s.me!.name, 'New Buyer');
  });

  test('a code stops after some minutes or too many tries', () async {
    var m = await s.startReset(buyer);
    time = time.add(const Duration(minutes: codeMinutes, seconds: 1));
    await expectLater(s.confirm(m, s.auth.demoCode!), refused);
    m = await s.startReset(buyer);
    for (var n = 0; n < codeTries; n++) {
      await expectLater(s.confirm(m, 'wrong'), refused);
    }
    await expectLater(s.confirm(m, s.auth.demoCode!), refused);
    final other = await s.startReset(seller);
    await expectLater(s.confirm(m, s.auth.demoCode!), refused, reason: 'the code belongs to another account');
    await s.confirm(other, s.auth.demoCode!);
  });

  test('a Google account joins without a code and gives a number with the order', () async {
    final p = await s.startSocial(SocialApp.google);
    expect(s.knows(p), false);
    final m = await s.startSignUp(name: p.name, contact: p.email, role: Role.buyer, cityId: s.cities.first.id);
    await s.enter(m);
    final i = s.shop().first;
    await expectLater(() => s.order(i, 'House 1, Test Street'), refused);
    await s.order(i, 'House 1, Test Street', phone: '03005550188');
    expect(s.myOrders.single.phone, '03005550188');
    await s.logout();
    await s.enter((await s.startSocial(SocialApp.google)).email);
    expect(s.me!.email, m);
    await s.logout();
    await login(admin);
    await s.setMemberActive(s.members.singleWhere((x) => x.email == m), false);
    await s.startSocial(SocialApp.google);
    await expectLater(s.enter(m), refused, reason: 'blocked');
  });

  test('login needs the right password, and a forgotten one can be replaced', () async {
    final c = s.cities.first.id;
    await expectLater(s.startSignUp(name: 'New Buyer', contact: 'new@example.com', role: Role.buyer, cityId: c, password: 'short'), refused);
    await expectLater(s.startSignUp(name: 'New Buyer', contact: 'new@example.com', role: Role.buyer, cityId: c), refused, reason: 'no password');
    await signUp(name: 'New Buyer', contact: 'new@example.com', role: Role.buyer, cityId: c);
    final m = s.me;
    await s.logout();
    for (final (who, pass) in [('new@example.com', 'wrong pass'), ('new@example.com', ''), ('other@example.com', password), (buyer, password)]) {
      await expectLater(s.login(who, pass), refused, reason: '$who $pass');
    }
    expect(s.me, isNull);
    await s.login('New@Example.com', password);
    expect(s.me, m);
    expect((s.db as TestDatabase).data.toString(), isNot(contains(password)));

    await s.logout();
    final again = await s.startReset('new@example.com');
    await expectLater(s.enter(again, password: 'new pass 22'), refused, reason: 'no code yet');
    await s.confirm(again, s.auth.demoCode!);
    await expectLater(s.enter(again, password: 'short'), refused);
    await s.enter(again, password: 'new pass 22');
    await s.logout();
    await expectLater(s.login('new@example.com', password), refused, reason: 'the old password');

    final later = Store(s.db, DemoLogin());
    await later.start();
    await later.login('new@example.com', 'new pass 22');
    expect(later.me!.name, 'New Buyer');
  });

  test('a phone with old data gets the new starter city once', () async {
    final db = s.db as TestDatabase;
    db.data['cities']!.removeWhere((r) => r['name'] == 'Peshawar');
    final old = Store(db, DemoLogin());
    await old.start();
    final again = Store(db, DemoLogin());
    await again.start();
    expect(again.cities.where((c) => c.name == 'Peshawar').length, 1);
    expect(again.cities.length, starterCities.length);
    await s.reset();
    expect(s.shop(cityId: s.cities.singleWhere((c) => c.name == 'Peshawar').id).length, 3);
  });

  test('everyone changes only their own profile, and a number must be right and free', () async {
    await login(buyer);
    final role = s.me!.role;
    await s.updateProfile(name: 'Sample Buyer Two', phone: '0300 1234567', address: 'House 5, Test Street', cityId: s.cities.last.id);
    expect((s.me!.name, s.me!.phone, s.me!.address, s.me!.cityId), ('Sample Buyer Two', '03001234567', 'House 5, Test Street', s.cities.last.id));
    expect(s.me!.role, role, reason: 'the role never changes here');
    for (final (name, phone) in [('A', '03001234567'), ('Sample Buyer Two', '123'), ('Sample Buyer Two', admin)]) {
      await expectLater(s.updateProfile(name: name, phone: phone, address: '', cityId: s.cities.first.id), refused, reason: '$name $phone');
    }
    expect(s.me!.name, 'Sample Buyer Two', reason: 'nothing changed after the errors');
  });

  test('a picture is kept small, and can be removed', () async {
    await login(buyer);
    await s.setPhoto('AAAA');
    expect(s.me!.avatar, 'AAAA');
    await expectLater(() => s.setPhoto('A' * 200001), refused);
    await s.setPhoto('');
    expect(s.me!.avatar, '');
  });

  test('a new email counts only after its code, and the password follows it', () async {
    await login(buyer);
    await signUp(name: 'Other Person', contact: 'other@example.com', role: Role.buyer, cityId: s.cities.first.id);
    await s.logout();
    await login(buyer);
    await expectLater(s.startEmailChange('other@example.com'), refused, reason: 'already used');
    await expectLater(s.startEmailChange('03005550104'), refused, reason: 'a number is not an email');
    final e = await s.startEmailChange(' New.Buyer@Example.com ');
    expect(e, 'new.buyer@example.com');
    expect(s.me!.email, '', reason: 'not changed before the code');
    await expectLater(s.confirmEmailChange(e, 'wrong'), refused);
    await s.confirmEmailChange(e, s.auth.demoCode!);
    expect(s.me!.email, e);
    await s.logout();
    await expectLater(s.login(e, 'wrong pass'), refused);
    await s.login(e, password);
    expect(s.me!.name, 'Sample Buyer');
  });

  test('a seller changes the shop: a new name or link is checked again', () async {
    await login(seller);
    final old = s.me!.business!;
    await s.updateShop(Business(name: old.name, about: 'Kurtas, shoes and new bags', location: old.location, link: old.link));
    expect(s.me!.check, Check.verified, reason: 'the details only: no new check');
    await expectLater(() => s.updateShop(Business(name: old.name, about: old.about, location: old.location, link: 'no link')), refused);
    await s.updateShop(Business(name: 'Rang Store Two', about: old.about, location: old.location, link: old.link));
    expect(s.me!.check, Check.waiting);
    expect(s.shop().any((i) => i.sellerId == s.me!.id), false, reason: 'items wait until the admin checks again');
    await login(buyer);
    await expectLater(() => s.updateShop(old), refused, reason: 'only a seller can change a shop');
    await login(admin);
    expect(s.sellersToCheck.map((m) => m.shopName), contains('Rang Store Two'));
    await s.checkSeller(s.sellersToCheck.firstWhere((m) => m.shopName == 'Rang Store Two'), verify: true);
    await login(seller);
    expect(s.shop().any((i) => i.sellerId == s.me!.id), true);
  });

  test('people get a notice for each step, and can switch them off', () async {
    await login(buyer);
    final buyerName = s.me!.name, i = s.shop().first, title = i.title, sellerContact = s.member(i.sellerId).contact;
    await s.order(i, 'House 1, Test Street');
    await login(sellerContact);
    expect(s.myNotices.map((n) => n.text), ['New order for $title from $buyerName.']);
    await s.moveOrder(s.mySales.first, OrderStatus.accepted);
    await login(buyer);
    expect(s.myNotices.map((n) => n.text), ['Your order for $title is accepted.']);
    expect(s.unreadNotices, 1);
    await s.markNoticesRead();
    expect(s.unreadNotices, 0);
    await s.setNotify(false);
    await login(sellerContact);
    await s.moveOrder(s.mySales.first, OrderStatus.sent);
    await login(buyer);
    expect(s.myNotices.length, 1, reason: 'switched off: no new notice');
  });

  test('the admin gets a notice for a new seller and for a report, the seller for a check', () async {
    await signUp(name: 'New Seller', contact: '03005550197', role: Role.seller, cityId: s.cities.first.id, business: shop);
    await login(admin);
    expect(s.myNotices.map((n) => n.text), ['New seller to check: Test Shop.']);
    await s.checkSeller(s.sellersToCheck.firstWhere((m) => m.shopName == 'Test Shop'), verify: true);
    await login('03005550197');
    expect(s.myNotices.first.text, 'Your shop is verified. You can sell now.');
    await login(buyer);
    final i = s.shop().first;
    await s.report(i, 'Fake or wrong item');
    await login(admin);
    expect(s.myNotices.first.text, 'New report on "${i.title}".');
  });

  test('the password can be changed only with the current one', () async {
    await login(buyer);
    await expectLater(s.changePassword('wrong pass', 'new pass 22'), refused, reason: 'current password must be right');
    await expectLater(s.changePassword(password, 'short'), refused, reason: 'new password needs 8 or more');
    await expectLater(s.changePassword('', 'new pass 22'), refused, reason: 'current password is required');
    await s.changePassword(password, 'new pass 22');
    await s.logout();
    await expectLater(s.login(buyer, password), refused, reason: 'the old password stops working');
    await s.login(buyer, 'new pass 22');
    expect(s.me!.name, 'Sample Buyer');
  });

  test('the demo has no Google or Facebook login, so it says so', () async {
    await expectLater(s.startOAuth(SocialApp.google), throwsA(isA<Problem>().having((p) => p.message, 'message', 'Google login is not ready yet. Please use your email.')));
    await expectLater(s.startOAuth(SocialApp.facebook), throwsA(isA<Problem>()));
    expect(s.me, isNull);
  });

  test('regression: a member in a closed city can save the profile, but cannot choose another closed city or sign up in one', () async {
    await login(admin);
    final karachi = s.cities.firstWhere((c) => c.name == 'Karachi'), lahore = s.cities.firstWhere((c) => c.name == 'Lahore');
    await s.setCityOpen(karachi, false);
    await login(buyer);
    await s.updateProfile(name: 'Sample Buyer', phone: '03005550104', address: 'House 5, Test Street', cityId: karachi.id);
    expect((s.me!.address, s.me!.cityId), ('House 5, Test Street', karachi.id), reason: 'the own closed city is kept');

    await login(admin);
    await s.setCityOpen(lahore, false);
    await login(buyer);
    await expectLater(s.updateProfile(name: 'Sample Buyer', phone: '03005550104', address: 'House 5, Test Street', cityId: lahore.id), refused, reason: 'a closed city cannot be chosen');
    expect(s.me!.cityId, karachi.id, reason: 'nothing changed after the error');
    await expectLater(signUp(name: 'New Person', contact: '03005550190', role: Role.buyer, cityId: karachi.id), refused, reason: 'a new sign up still needs an open city');
  });

  test('pictures: the Store checks the size. A parcel photo may be up to 400,000 bytes', () async {
    await login(seller);
    final city = s.cities.first.id, before = s.myItems.length;
    final tooBig = base64Encode(List.filled(itemPhotoBytes + 1, 1)), fits = base64Encode(List.filled(itemPhotoBytes, 1));
    await expectLater(
      () => s.addItem(title: 'Test shirt', category: 'Clothes', condition: conditions[0], cityId: city, oldPrice: '1000', newPrice: '600', photo: tooBig, declared: true),
      throwsA(isA<Problem>().having((p) => p.message, 'message', 'This picture is too big. Try another one.')),
    );
    expect(s.myItems.length, before, reason: 'the item is not saved');
    await s.addItem(title: 'Test shirt', category: 'Clothes', condition: conditions[0], cityId: city, oldPrice: '1000', newPrice: '600', photo: fits, declared: true);
    expect(s.myItems.first.photo, fits);
  });

  test('pictures: the Store checks the profile size. Up to 100,000 bytes, the same limit as Facebook and Google photos', () async {
    await login(buyer);
    final fits = base64Encode(List.filled(profilePhotoBytes, 1));
    await s.setPhoto(fits);
    expect(s.me!.avatar, fits);
    await expectLater(() => s.setPhoto(base64Encode(List.filled(profilePhotoBytes + 1, 1))), refused);
    // Before this stage the Store allowed about 150,000 bytes, but the screens allowed 100,000. Now both use 100,000.
    await expectLater(() => s.setPhoto(base64Encode(List.filled(150000, 1))), refused);
    expect(s.me!.avatar, fits, reason: 'a refused picture changes nothing');
  });

  test('pictures: text that is not a picture is refused, and an empty text means no picture', () {
    expect(Store.checkPhoto('', itemPhotoBytes), '');
    expect(() => Store.checkPhoto('not a picture!', itemPhotoBytes), throwsA(isA<Problem>()));
  });

  group('putting an item on sale again (same rule as sell_again in supabase/setup.sql)', () {
    /// Moves the demo clock forward, so the 3 days can pass.
    void wait(Duration d) => time = time.add(d);

    test('regression: an item whose 3 days are over can be put on sale again', () async {
      await login(seller);
      final i = s.myItems.firstWhere((i) => i.status == ItemStatus.live);
      wait(const Duration(days: 4));
      await s.sellAgain(i);
      expect(i.status, ItemStatus.live);
      expect(i.liveAt, s.now, reason: 'the 3 days start again');
    });

    test('regression: an item that is still within its 3 days cannot be put on sale again', () async {
      await login(seller);
      final i = s.myItems.firstWhere((i) => i.status == ItemStatus.live);
      final before = i.liveAt;
      wait(const Duration(days: 2));
      expect(() => s.sellAgain(i), refused);
      expect(i.liveAt, before, reason: 'nothing changed');
    });

    test('regression: a returned item (back) can be put on sale again', () async {
      await login(seller);
      final i = s.myItems.firstWhere((i) => i.status == ItemStatus.live);
      wait(const Duration(days: 4));
      s.closeOldItems(); // the demo turns expired items back, as it does on start
      expect(i.status, ItemStatus.back);
      await s.sellAgain(i);
      expect(i.status, ItemStatus.live);
    });

    test('regression: an item in a closed city cannot be put on sale again, and nothing changes', () async {
      await login(seller);
      final i = s.myItems.firstWhere((i) => i.status == ItemStatus.live);
      final before = i.liveAt;
      wait(const Duration(days: 4));
      await login(admin);
      await s.setCityOpen(s.city(i.cityId), false);
      await login(seller);
      expect(() => s.sellAgain(i), refused);
      expect(i.liveAt, before, reason: 'nothing changed');
    });

    test('regression: another seller\'s item cannot be put on sale again', () async {
      await login(seller);
      final mineId = s.me!.id;
      final theirs = s.items.firstWhere((i) => i.sellerId != mineId && i.status == ItemStatus.live);
      wait(const Duration(days: 4));
      expect(() => s.sellAgain(theirs), refused);
    });

    test('regression: a sold item cannot be put on sale again, even when its days are over', () async {
      await login(seller);
      final sold = s.items.firstWhere((i) => i.sellerId == s.me!.id && i.status == ItemStatus.sold);
      wait(const Duration(days: 4));
      expect(() => s.sellAgain(sold), refused);
    });

    test('the rule itself: back, or live with the 3 days over (exactly 3 days counts as over)', () {
      const day = Duration.millisecondsPerDay;
      const nowMs = 10 * day;
      Item at(ItemStatus status, int liveAt) => Item(
            id: 'x', sellerId: 's', cityId: 'c', title: 'Shirt', category: 'Clothes', condition: 'Sealed, never opened',
            oldPrice: 100, newPrice: 50, status: status, liveAt: liveAt,
          );
      expect(at(ItemStatus.back, nowMs).canSellAgainAt(nowMs), isTrue);
      expect(at(ItemStatus.live, nowMs - 3 * day).canSellAgainAt(nowMs), isTrue, reason: 'exactly 3 days: over, as in SQL');
      expect(at(ItemStatus.live, nowMs - 3 * day + 1).canSellAgainAt(nowMs), isFalse, reason: 'one millisecond short');
      expect(at(ItemStatus.sold, 0).canSellAgainAt(nowMs), isFalse);
      expect(at(ItemStatus.removed, 0).canSellAgainAt(nowMs), isFalse);
    });
  });

  test('regression: the demo shop hides an item at exactly 3 days, without closeOldItems being called', () async {
    await login(seller);
    expect(s.shop(), isNotEmpty);
    time = time.add(const Duration(days: holdDays) - const Duration(milliseconds: 1));
    expect(s.shop(), isNotEmpty, reason: '1 millisecond before 3 days: still on sale');
    time = time.add(const Duration(milliseconds: 1));
    expect(s.shop(), isEmpty, reason: 'exactly 3 days: over, the same as SQL');
  });

  group('parcels (same rules as supabase/setup.sql part 7)', () {
    final picture = base64Encode(List.filled(1000, 7));

    /// The seller registers a refused COD parcel. It waits for a document.
    Future<Parcel> registerCod({String title = 'Refused lawn shoes'}) async {
      await login(seller);
      await s.registerParcel(source: ParcelSource.codReturn, title: title, courier: 'Leopards', trackingRef: 'LC998877', cityId: s.me!.cityId);
      return s.myParcels.first;
    }

    /// The seller sends a document for the parcel. It waits for the admin.
    Future<Parcel> sentParcel() async {
      final p = await registerCod();
      await s.addEvidence(p, EvidenceKind.courierRelease, picture);
      return p;
    }

    /// The admin approves the document of the parcel. The seller logs in again after this.
    Future<void> adminApproves(Parcel p) async {
      await login(admin);
      await s.reviewEvidence(s.documentsOf(p).first, approve: true, note: 'Courier letter is clear');
      await login(seller);
    }

    /// An approved parcel, listed for sale by the seller.
    Future<Parcel> listedParcel() async {
      final p = await sentParcel();
      await adminApproves(p);
      await s.listParcel(p, category: categories.first, condition: conditions.first, oldPrice: '1000', newPrice: '600');
      return p;
    }

    test('registering: a refused parcel waits for a document, own stock is ready at once, and the history is kept', () async {
      final p = await registerCod();
      expect(p.status, ParcelState.awaitingEvidence);
      expect(s.historyOf(p).map((e) => e.to), [ParcelState.registered, ParcelState.awaitingEvidence]);
      await expectLater(() => s.registerParcel(source: ParcelSource.codReturn, title: 'Ba', courier: 'TCS', trackingRef: 'T1234', cityId: s.me!.cityId), refused, reason: 'name too short');
      await expectLater(() => s.registerParcel(source: ParcelSource.codReturn, title: 'Shirts', courier: 'T', trackingRef: 'T1234', cityId: s.me!.cityId), refused, reason: 'courier too short');
      await expectLater(() => s.registerParcel(source: ParcelSource.codReturn, title: 'Shirts', courier: '', trackingRef: 'T1234', cityId: s.me!.cityId), refused);
      await s.registerParcel(source: ParcelSource.inventory, title: 'My own shirts', cityId: s.me!.cityId, declared: true);
      expect(s.myParcels.first.status, ParcelState.authorized);
      expect(s.myParcels.first.courier, '', reason: 'own stock has no courier or tracking number');
    });

    test('a parcel that waits for a document cannot be listed', () async {
      final p = await registerCod();
      await expectLater(() => s.listParcel(p, category: categories.first, condition: conditions.first, oldPrice: '1000', newPrice: '600'), refused);
      expect(s.listingOf(p), isNull);
    });

    test('a document makes the parcel wait for the admin, and a parcel under review cannot be listed', () async {
      final p = await sentParcel();
      expect(p.status, ParcelState.underReview);
      await expectLater(() => s.listParcel(p, category: categories.first, condition: conditions.first, oldPrice: '1000', newPrice: '600'), refused);
    });

    test('a rejected document cannot authorize resale, and it cannot be approved afterwards', () async {
      final p = await sentParcel();
      await login(admin);
      final doc = s.documentsOf(p).first;
      await s.reviewEvidence(doc, approve: false, note: 'Photo is not clear');
      expect(p.status, ParcelState.rejected);
      await expectLater(() => s.reviewEvidence(doc, approve: true), refused);
      await login(seller);
      await expectLater(() => s.listParcel(p, category: categories.first, condition: conditions.first, oldPrice: '1000', newPrice: '600'), refused);
      expect(s.listingOf(p), isNull);
    });

    test('a verified document authorizes resale, and the seller lists the parcel', () async {
      final p = await sentParcel();
      await adminApproves(p);
      expect(p.status, ParcelState.authorized);
      await s.listParcel(p, category: categories.first, condition: conditions.first, oldPrice: '1000', newPrice: '600');
      expect(p.status, ParcelState.listed);
      final i = s.listingOf(p)!;
      expect(i.parcelId, p.id);
      expect(i.title, p.title, reason: 'the listing takes the parcel name');
      expect(i.cityId, p.cityId, reason: 'the listing is in the city of the parcel');
    });

    test('one active listing per parcel: a second listing is refused, and a removed listing frees the parcel', () async {
      final p = await listedParcel();
      await expectLater(() => s.listParcel(p, category: categories.first, condition: conditions.first, oldPrice: '1000', newPrice: '600'), refused);
      await login(buyer);
      await s.report(s.listingOf(p)!, 'Fake or wrong item');
      await login(admin);
      await s.closeReport(s.openReports.first, removeItem: true, reason: 'Fake shirt, not the seller\'s');
      expect(p.status, ParcelState.rejected, reason: 'a custody removal needs a new document before the parcel can be listed again');
      await login(seller);
      await expectLater(() => s.listParcel(p, category: categories.first, condition: conditions.first, oldPrice: '1000', newPrice: '600'), refused);
      await s.addEvidence(p, EvidenceKind.parcelPhoto, base64Encode(List.filled(1000, 8)));
      await login(admin);
      await s.reviewEvidence(s.documentsOf(p).last, approve: true, note: 'Photo matches the parcel');
      await login(seller);
      await s.listParcel(p, category: categories.first, condition: conditions.first, oldPrice: '1000', newPrice: '600');
      expect(p.status, ParcelState.listed);
    });

    test('removal kinds: conduct and listing removals put an own-stock parcel back with the seller, with no new document', () async {
      await login(seller);
      await addShirt(s.me!.cityId);
      final conduct = s.myParcels.first;
      await addShirt(s.me!.cityId);
      final listing = s.myParcels.first;
      await login(buyer);
      await s.report(s.listingOf(conduct)!, 'Seller asked for money first');
      await s.report(s.listingOf(listing)!, 'Wrong price or description');
      await login(admin);
      await s.closeReport(s.openReports.firstWhere((r) => r.itemId == s.listingOf(conduct)!.id), removeItem: true, reason: 'Asked for money before sale');
      await s.closeReport(s.openReports.firstWhere((r) => r.itemId == s.listingOf(listing)!.id), removeItem: true, reason: 'Price in the text is wrong');
      expect(conduct.status, ParcelState.authorized, reason: 'conduct is not custody');
      expect(listing.status, ParcelState.authorized, reason: 'an ordinary listing problem is not custody');
      expect(s.historyOf(conduct).last.note, contains('Asked for money before sale'), reason: 'the seller sees the reason');
      expect(s.historyOf(conduct).last.note, isNot(contains('custody')));
      await login(seller);
      await s.listParcel(conduct, category: categories.first, condition: conditions.first, oldPrice: '1000', newPrice: '600');
      expect(conduct.status, ParcelState.listed, reason: 'relisting needs no new document');
    });

    test('a custody removal of an own-stock parcel rejects it, and the reason is in its history', () async {
      await login(seller);
      await addShirt(s.me!.cityId);
      final p = s.myParcels.first;
      await login(buyer);
      await s.report(s.listingOf(p)!, 'Photo does not match');
      await login(admin);
      await expectLater(() => s.closeReport(s.openReports.first, removeItem: true), refused, reason: 'a reason is required');
      expect(p.status, ParcelState.listed, reason: 'a refused removal changes nothing');
      expect(s.openReports, isNotEmpty, reason: 'and closes no report');
      await s.closeReport(s.openReports.first, removeItem: true, reason: 'Photo is not this item');
      expect(p.status, ParcelState.rejected);
      expect(s.historyOf(p).last.note, contains('Photo is not this item'));
      expect(s.historyOf(p).last.note, contains('custody'));
    });

    test('custody removal of a back listing: the parcel is rejected, the seller sees the reason, and the buyer does not', () async {
      await login(seller);
      await addShirt(s.me!.cityId);
      final p = s.myParcels.first;
      final i = s.listingOf(p)!;
      time = time.add(const Duration(days: holdDays, hours: 1));
      s.closeOldItems();
      expect(i.status, ItemStatus.back);
      expect(p.status, ParcelState.authorized, reason: 'days over: back with the seller, no document needed');
      await login(buyer);
      await s.report(i, 'Photo does not match');
      await login(admin);
      expect(s.removalKindFor(i.id), RemovalKind.custody, reason: 'a custody report makes the removal custody');
      await s.closeReport(s.openReports.first, removeItem: true, reason: 'Photo is of another shirt');
      expect(i.status, ItemStatus.removed);
      expect(p.status, ParcelState.rejected, reason: 'custody removal of a back listing: authorized to rejected');
      final last = s.historyOf(p).last;
      expect(last.from, 'authorized');
      expect(last.to, ParcelState.rejected);
      expect(last.note, contains('custody'));
      expect(last.note, contains('Photo is of another shirt'));
      await login(seller);
      expect(s.historyOf(p).last.note, contains('Photo is of another shirt'), reason: 'the seller sees the reason');
      await expectLater(() => s.listParcel(p, category: categories.first, condition: conditions.first, oldPrice: '1000', newPrice: '600'), refused, reason: 'a rejected parcel needs a new document first');
      await login(buyer);
      expect(() => s.historyOf(p), throwsA(isA<Problem>()), reason: 'the buyer cannot read the parcel history or its reason');
    });

    test('a listing with only a conduct report is not custody; no report at all is custody', () async {
      await login(seller);
      await addShirt(s.me!.cityId);
      final i = s.items.firstWhere((x) => x.parcelId == s.myParcels.first.id);
      await login(admin);
      expect(s.removalKindFor(i.id), RemovalKind.custody, reason: 'no open report is treated as custody');
      await login(buyer);
      await s.report(i, 'Seller asked for money first');
      await login(admin);
      expect(s.removalKindFor(i.id), RemovalKind.conduct);
    });

    test('another seller cannot see, list or change a parcel', () async {
      final p = await registerCod();
      final other = s.members.firstWhere((m) => m.role == Role.seller && m.id != p.sellerId);
      await login(other.contact);
      expect(s.myParcels.where((x) => x.id == p.id), isEmpty, reason: 'the other seller does not see this parcel');
      expect(s.myParcels.every((x) => x.sellerId == other.id), isTrue);
      expect(() => s.historyOf(p), refused);
      await expectLater(() => s.listParcel(p, category: categories.first, condition: conditions.first, oldPrice: '1000', newPrice: '600'), refused);
      await expectLater(() => s.updateParcel(p, title: 'Changed name'), refused);
      expect(p.title, 'Refused lawn shoes');
    });

    test('buyers cannot read the history, the documents or the parcels', () async {
      final p = await sentParcel();
      final doc = s.documentsOf(p).first;
      await login(buyer);
      expect(s.myParcels, isEmpty);
      expect(s.parcelsToReview, isEmpty);
      expect(() => s.historyOf(p), refused);
      expect(() => s.documentsOf(p), refused);
      expect(() => s.documentPicture(doc), refused);
    });

    test('invalid moves are refused: the table has no move from registered to sold, and a listed parcel cannot change', () async {
      expect(Store.parcelMoves.contains((ParcelState.registered, ParcelState.sold)), isFalse);
      expect(Store.parcelMoves.contains((ParcelState.rejected, ParcelState.authorized)), isFalse);
      final p = await listedParcel();
      await expectLater(() => s.updateParcel(p, title: 'Changed name'), refused);
      await expectLater(() => s.addEvidence(p, EvidenceKind.parcelPhoto, picture), refused);
    });

    test('ordinary stock is a parcel of its own: no document, no admin approval, and on sale at once', () async {
      await login(seller);
      await addShirt(s.me!.cityId);
      final i = s.myItems.first, p = s.parcel(i.parcelId!);
      expect(p.source, ParcelSource.inventory);
      expect(p.status, ParcelState.listed);
      expect(s.documentsOf(p), isEmpty);
      expect(i.status, ItemStatus.live);
      expect(s.shop().any((x) => x.id == i.id), isTrue);
    });

    test('every new listing has a parcel: ordinary stock creates one, and no listing is made without it', () async {
      await login(seller);
      await addShirt(s.me!.cityId);
      await addShirt(s.me!.cityId);
      expect(s.items, isNotEmpty);
      expect(s.items.every((i) => i.parcelId != null), isTrue);
      final mine = s.items.where((i) => i.title == 'Test shirt').toList();
      expect(mine, hasLength(2));
      expect(mine.map((i) => i.parcelId).toSet(), hasLength(2), reason: 'each listing has its own parcel');
    });

    test('a refused COD parcel is not re-listed by the ordinary stock route', () async {
      final p = await sentParcel();
      await login(admin);
      await s.reviewEvidence(s.documentsOf(p).first, approve: false, note: 'The courier label is not readable');
      await login(seller);
      await addShirt(s.me!.cityId);
      expect(p.status, ParcelState.rejected, reason: 'the rejected parcel is still rejected');
      expect(s.listingOf(p), isNull, reason: 'no listing for the rejected parcel');
      expect(s.items.where((i) => i.parcelId == p.id), isEmpty);
      await expectLater(() => s.listParcel(p, category: categories.first, condition: conditions.first, oldPrice: '1000', newPrice: '600'), refused);
    });

    test('only the admin approves or rejects evidence: a buyer cannot', () async {
      final p = await sentParcel();
      final doc = s.documentsOf(p).first;
      await login(buyer);
      await expectLater(() => s.reviewEvidence(doc, approve: true, note: 'Looks fine'), refused);
      expect(doc.review, ReviewStatus.pending);
    });

    test('an old listing without a parcel is not put on sale again; the seller adds it again as own stock', () async {
      await login(seller);
      final old = Item(
        id: 'old-listing-1', sellerId: s.me!.id, cityId: s.me!.cityId, title: 'Old shirt', category: categories.first, condition: conditions.first,
        oldPrice: 1000, newPrice: 600, status: ItemStatus.back, liveAt: 0,
      );
      s.items.add(old);
      await expectLater(() => s.sellAgain(old), refused);
      expect(old.status, ItemStatus.back, reason: 'nothing changed');
    });

    test('a refusal notice is not a document kind: only a courier release or a parcel photo can be sent', () {
      expect(EvidenceKind.values.map((k) => k.wire), ['courier_release', 'parcel_photo']);
    });

    test('a rejection needs a reason of 3 letters or more, and a refused check changes nothing', () async {
      final p = await sentParcel();
      await login(admin);
      final doc = s.documentsOf(p).first;
      await expectLater(() => s.reviewEvidence(doc, approve: false), refused, reason: 'no reason given');
      await expectLater(() => s.reviewEvidence(doc, approve: false, note: '  no '), refused, reason: 'reason too short after trimming');
      expect(doc.review, ReviewStatus.pending);
      expect(p.status, ParcelState.underReview);
      await s.reviewEvidence(doc, approve: false, note: 'The courier label is not readable');
      expect(doc.reviewNote, 'The courier label is not readable');
      expect(p.status, ParcelState.rejected);
    });

    test('a rejected parcel takes another document, the admin approves it, and only then can it be listed', () async {
      final p = await sentParcel();
      await login(admin);
      final first = s.documentsOf(p).first;
      await s.reviewEvidence(first, approve: false, note: 'The courier label is not readable');
      await login(seller);
      await s.addEvidence(p, EvidenceKind.parcelPhoto, base64Encode(List.filled(1000, 9)));
      expect(p.status, ParcelState.underReview, reason: 'the new document waits for the admin');
      expect(s.documentsOf(p), hasLength(2), reason: 'the rejected document stays in the history');
      await expectLater(() => s.listParcel(p, category: categories.first, condition: conditions.first, oldPrice: '1000', newPrice: '600'), refused);
      await login(admin);
      await s.reviewEvidence(s.documentsOf(p).where((d) => d.review == ReviewStatus.pending).single, approve: true, note: 'Parcel and label are clear');
      await login(seller);
      expect(p.status, ParcelState.authorized);
      await s.listParcel(p, category: categories.first, condition: conditions.first, oldPrice: '1000', newPrice: '600');
      expect(p.status, ParcelState.listed);
      expect([for (final e in s.historyOf(p)) e.to], [
        ParcelState.registered, ParcelState.awaitingEvidence, ParcelState.underReview, ParcelState.rejected,
        ParcelState.underReview, ParcelState.authorized, ParcelState.listed,
      ]);
    });

    test('own stock is listed with no document and no courier details', () async {
      await login(seller);
      await s.registerParcel(source: ParcelSource.inventory, title: 'My own shirts', cityId: s.me!.cityId, declared: true);
      final p = s.myParcels.first;
      expect(p.status, ParcelState.authorized);
      expect(s.documentsOf(p), isEmpty);
      await s.listParcel(p, category: categories.first, condition: conditions.first, oldPrice: '1000', newPrice: '600');
      expect(p.status, ParcelState.listed);
      expect(s.listingOf(p)!.parcelId, p.id);
    });

    test('the seller cannot approve their own document, so only the admin can let a parcel be listed', () async {
      final p = await sentParcel();
      await expectLater(() => s.reviewEvidence(s.documentsOf(p).first, approve: true, note: 'Looks fine'), refused, reason: 'the seller approves their own document');
      expect(p.status, ParcelState.underReview);
      expect(s.parcelsToReview, isEmpty, reason: 'the seller does not see the review queue');
    });

    test('another seller cannot send a document for a parcel, and the seller cannot review the document', () async {
      final p = await sentParcel();
      final doc = s.evidence.firstWhere((e) => e.parcelId == p.id);
      final other = s.members.firstWhere((m) => m.role == Role.seller && m.id != p.sellerId);
      await login(other.contact);
      await expectLater(() => s.addEvidence(p, EvidenceKind.courierRelease, picture), refused);
      await expectLater(() => s.reviewEvidence(doc, approve: true, note: 'Looks fine'), refused);
      expect(doc.review, ReviewStatus.pending);
    });

    test('a parcel listing follows its orders: sold, back to listed when cancelled, returned to the seller, and listed again', () async {
      final p = await listedParcel();
      final i = s.listingOf(p)!;
      await login(buyer);
      await s.order(i, 'House 1, Test Street');
      expect(p.status, ParcelState.sold);
      await login(seller);
      await s.moveOrder(s.mySales.first, OrderStatus.cancelled);
      expect(p.status, ParcelState.listed);
      await login(buyer);
      await s.order(i, 'House 1, Test Street');
      await login(seller);
      for (final step in [OrderStatus.accepted, OrderStatus.sent, OrderStatus.returned]) {
        await s.moveOrder(s.mySales.first, step);
      }
      expect(p.status, ParcelState.awaitingEvidence, reason: 'a returned COD parcel needs a new document before it can be sold again');
      await expectLater(() => s.sellAgain(i), refused);
      expect(i.status, ItemStatus.back, reason: 'nothing changed');
      await s.addEvidence(p, EvidenceKind.courierRelease, base64Encode(List.filled(1000, 8)));
      expect(p.status, ParcelState.underReview);
      await login(admin);
      await s.reviewEvidence(s.documentsOf(p).where((d) => d.review == ReviewStatus.pending).single, approve: true, note: 'New courier letter is clear');
      await login(seller);
      expect(p.status, ParcelState.authorized);
      await s.listParcel(p, category: categories.first, condition: conditions.first, oldPrice: '1000', newPrice: '600');
      expect(p.status, ParcelState.listed);
      expect(s.items.where((x) => x.parcelId == p.id && x.status != ItemStatus.removed), hasLength(1), reason: 'one listing on sale');
    });

    test('expiry: a listing whose 3 days are over goes back, and its parcel goes back to approved at once', () async {
      final p = await listedParcel();
      final i = s.listingOf(p)!;
      time = time.add(const Duration(days: holdDays) - const Duration(milliseconds: 1));
      s.closeOldItems();
      expect(i.status, ItemStatus.live, reason: '1 millisecond before 3 days: still on sale');
      expect(p.status, ParcelState.listed);
      time = time.add(const Duration(milliseconds: 1));
      s.closeOldItems();
      expect(i.status, ItemStatus.back, reason: 'exactly 3 days: over');
      expect(p.status, ParcelState.authorized, reason: 'the parcel moves with the listing');
      expect(s.historyOf(p).last.note, 'The days on sale are over. Back with the seller.');
    });

    test('expiry then relisting: the same parcel goes on sale again with no new document, and the history shows each step', () async {
      final p = await listedParcel();
      final i = s.listingOf(p)!;
      time = time.add(const Duration(days: 4));
      s.closeOldItems();
      expect(p.status, ParcelState.authorized);
      await s.sellAgain(i);
      expect(i.status, ItemStatus.live);
      expect(p.status, ParcelState.listed);
      expect([for (final e in s.historyOf(p)) e.to], [
        ParcelState.registered, ParcelState.awaitingEvidence, ParcelState.underReview, ParcelState.authorized,
        ParcelState.listed, ParcelState.authorized, ParcelState.listed,
      ], reason: 'expired, then listed again. No new document was asked for');
    });

    test('a COD listing that did not sell is not refused: it goes back with its one approved document, and is put on sale again', () async {
      final p = await listedParcel();
      final i = s.listingOf(p)!;
      time = time.add(const Duration(days: 4));
      s.closeOldItems();
      expect(p.status, ParcelState.authorized);
      expect(s.documentsOf(p), hasLength(1), reason: 'the approved document is still the only one');
      await s.sellAgain(i);
      expect(p.status, ParcelState.listed);
    });

    test('relisting an expired parcel closes its old listing: the parcel has one listing', () async {
      final p = await listedParcel();
      time = time.add(const Duration(days: 4));
      s.closeOldItems();
      await s.listParcel(p, category: categories.first, condition: conditions.first, oldPrice: '1000', newPrice: '700');
      expect(p.status, ParcelState.listed);
      final mine = s.items.where((x) => x.parcelId == p.id).toList();
      expect(mine.where((x) => x.status == ItemStatus.back), isEmpty, reason: 'the old listing is closed');
      expect(mine.where((x) => x.status != ItemStatus.removed), hasLength(1));
      expect(s.listingOf(p)!.newPrice, 700, reason: 'the new price is used');
    });

    test('a returned own-stock item goes back to approved, and is put on sale again with no document', () async {
      await login(seller);
      await addShirt(s.me!.cityId);
      final i = s.myItems.first, p = s.parcel(i.parcelId!);
      await login(buyer);
      await s.order(i, 'House 1, Test Street');
      await login(seller);
      for (final step in [OrderStatus.accepted, OrderStatus.sent, OrderStatus.returned]) {
        await s.moveOrder(s.mySales.first, step);
      }
      expect(p.status, ParcelState.authorized, reason: 'own stock needs no document after a return');
      await s.sellAgain(i);
      expect(p.status, ParcelState.listed);
      expect(i.status, ItemStatus.live);
    });

    test('a parcel with an order cannot be sold again or re-listed: the parcel is sold, not approved', () async {
      final p = await listedParcel();
      final i = s.listingOf(p)!;
      await login(buyer);
      await s.order(i, 'House 1, Test Street');
      await login(seller);
      expect(p.status, ParcelState.sold);
      await expectLater(() => s.sellAgain(i), refused);
      await expectLater(() => s.listParcel(p, category: categories.first, condition: conditions.first, oldPrice: '1000', newPrice: '600'), refused);
      expect(s.items.where((x) => x.parcelId == p.id && x.status != ItemStatus.removed), hasLength(1));
    });

    test('own stock needs the declaration: without it nothing is saved, in either route', () async {
      await login(seller);
      final items = s.items.length, parcels = s.parcels.length;
      await expectLater(
        () => s.addItem(title: 'Test shirt', category: 'Clothes', condition: conditions[0], cityId: s.me!.cityId, oldPrice: '1000', newPrice: '600'),
        refused,
      );
      await expectLater(() => s.registerParcel(source: ParcelSource.inventory, title: 'My own shirts', cityId: s.me!.cityId), refused);
      expect(s.items.length, items, reason: 'nothing saved');
      expect(s.parcels.length, parcels, reason: 'nothing saved');
    });

    test('both own-stock routes give the same result: a parcel with a declaration, on sale at once, no document', () async {
      await login(seller);
      await addShirt(s.me!.cityId);
      final fromShop = s.parcel(s.myItems.first.parcelId!);
      await s.registerParcel(source: ParcelSource.inventory, title: 'My own shirts', cityId: s.me!.cityId, declared: true);
      final fromParcels = s.myParcels.first;
      await s.listParcel(fromParcels, category: categories.first, condition: conditions.first, oldPrice: '1000', newPrice: '600');
      for (final p in [fromShop, fromParcels]) {
        expect(p.source, ParcelSource.inventory);
        expect(p.status, ParcelState.listed);
        expect(p.declaredAt, greaterThan(0), reason: 'the declaration is kept');
        expect(s.documentsOf(p), isEmpty);
      }
    });

    test('a COD parcel is never made own stock, and a declaration does not skip the document', () async {
      await login(seller);
      await s.registerParcel(source: ParcelSource.codReturn, title: 'Refused lawn shoes', courier: 'Leopards', trackingRef: 'LC998877', cityId: s.me!.cityId, declared: true);
      final p = s.myParcels.first;
      expect(p.status, ParcelState.awaitingEvidence);
      expect(p.declaredAt, 0, reason: 'a COD parcel has no own-stock declaration');
      await expectLater(() => s.listParcel(p, category: categories.first, condition: conditions.first, oldPrice: '1000', newPrice: '600'), refused);
    });

    test('the courier and tracking number cannot change after a document was sent, but the name can (regression)', () async {
      final p = await sentParcel();
      await expectLater(() => s.updateParcel(p, title: 'Refused lawn shoes', courier: 'TCS', trackingRef: 'TC000111'), refused);
      expect(p.trackingRef, 'LC998877', reason: 'the checked tracking number is unchanged');
      await s.updateParcel(p, title: 'Lawn shoes, checked', courier: 'Leopards', trackingRef: 'LC998877');
      expect(p.title, 'Lawn shoes, checked');
    });

    test('a rejected parcel may change its tracking number before it takes a new document', () async {
      final p = await sentParcel();
      await login(admin);
      await s.reviewEvidence(s.documentsOf(p).first, approve: false, note: 'Wrong tracking number on the letter');
      await login(seller);
      await s.updateParcel(p, title: 'Refused lawn shoes', courier: 'Leopards', trackingRef: 'LC111222');
      expect(p.trackingRef, 'LC111222');
    });

    test('the same picture cannot be used for a second document, so an approved document cannot be sent again', () async {
      final p = await sentParcel();
      final other = await registerCod(title: 'Other shoes');
      await expectLater(() => s.addEvidence(other, EvidenceKind.courierRelease, picture), refused);
      expect(other.status, ParcelState.awaitingEvidence);
      expect(s.documentsOf(p), hasLength(1));
    });

    test('existing orders and old listings: an old listing without a parcel can still be bought and cancelled, and no parcel is touched', () async {
      await login(seller);
      final old = Item(
        id: 'old-listing-2', sellerId: s.me!.id, cityId: s.me!.cityId, title: 'Old shoes', category: categories.first, condition: conditions.first,
        oldPrice: 1000, newPrice: 600, status: ItemStatus.live, liveAt: s.now,
      );
      s.items.add(old);
      final events = s.parcelEvents.length;
      await login(buyer);
      await s.order(old, 'House 1, Test Street');
      expect(old.status, ItemStatus.sold);
      final order = s.orders.firstWhere((o) => o.itemId == old.id);
      await s.moveOrder(order, OrderStatus.cancelled);
      expect(old.status, ItemStatus.live, reason: 'cancelled: back on sale, as before');
      expect(old.parcelId, isNull);
      expect(s.parcelEvents.length, events, reason: 'no parcel history was written for an old listing');
    });

    test('the listing moves are the ones the database allows: no sale of a removed item, and no removal of a sold one', () {
      expect(Store.listingMoves.contains((ItemStatus.sold, ItemStatus.removed)), isFalse);
      expect(Store.listingMoves.contains((ItemStatus.removed, ItemStatus.live)), isFalse);
      expect(Store.listingMoves.contains((ItemStatus.back, ItemStatus.sold)), isFalse);
    });
  });
}
