import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../config.dart';
import 'database.dart';
import 'login.dart';
import 'models.dart';
import 'sample_data.dart';

/// A message that is safe to show to the person using the app.
class Problem implements Exception {
  Problem(this.message);
  final String message;
}

/// The password is right, but the code from sign up is still missing.
class NotVerified implements Exception {
  NotVerified(this.contact);
  final String contact;
}

/// All the rules of the app. Screens read lists from here and call its methods.
/// Online, supabase/setup.sql checks the same rules again. Change both together.
class Store extends ChangeNotifier {
  Store(this.db, this.auth, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final Database db;
  final LoginService auth;
  final DateTime Function() _clock;

  List<City> cities = [];
  List<Member> members = [];
  List<Item> items = [];
  List<Order> orders = [];
  List<Report> reports = [];
  List<Notice> notices = []; // demo: everyone's notices on this device. Online: only the person's own
  List<Parcel> parcels = []; // demo: all parcels on this device. Screens show only the seller's own, or all for the admin
  List<ParcelEvent> parcelEvents = [];
  List<ParcelEvidence> evidence = [];
  Member? me;
  bool saveFailed = false; // demo: this device cannot keep the data
  bool offline = false; // online: the last try to load did not work
  int? _fees; // online: only the server can add up all orders
  int _lastId = 0, _loads = 0;
  Future<void>? _newest;

  bool get isOnline => db.isOnline;
  String get contactLabel => auth.usesPhone ? 'Email or mobile number' : 'Email';

  StreamSubscription<Social>? _signedIn;
  bool _oauthWaiting = false; // true from "Continue with Google" until the browser comes back
  Social? _newSocial; // a Google or Facebook person who has no account yet: the form asks role, city and shop
  /// A short message for the welcome page after a Google or Facebook sign in. Null when there is none.
  String? socialNote;

  /// The Google or Facebook person who still has to choose role, city and shop. Null when there is none.
  Social? get newSocial => _newSocial;

  Future<void> start() async {
    _signedIn ??= auth.signedIn.listen((p) => unawaited(_socialIn(p)), onError: (Object _) => _socialFailed());
    if (isOnline) return refresh();
    Map<String, List<Json>> data;
    try {
      data = await db.load();
    } catch (_) {
      saveFailed = true;
      data = {};
    }
    _read(data);
    auth.open(db, data['logins'] ?? []);
    final isNew = cities.isEmpty;
    _addStarterCities();
    if (isNew) addSampleData(this);
    closeOldItems();
    notifyListeners();
  }

  void _read(Map<String, List<Json>> data) {
    cities = [for (final r in data['cities'] ?? []) City.fromRow(r)];
    members = [for (final r in data['members'] ?? []) Member.fromRow(r)];
    items = [for (final r in data['items'] ?? []) Item.fromRow(r)];
    orders = [for (final r in data['orders'] ?? []) Order.fromRow(r)];
    reports = [for (final r in data['reports'] ?? []) Report.fromRow(r)];
    notices = [for (final r in data['notices'] ?? []) Notice.fromRow(r)];
    parcels = [for (final r in data['parcels'] ?? []) Parcel.fromRow(r)];
    parcelEvents = [for (final r in data['parcel_events'] ?? []) ParcelEvent.fromRow(r)];
    evidence = [for (final r in data['parcel_evidence'] ?? []) ParcelEvidence.fromRow(r)];
    _fees = data['fees']?.firstOrNull?['total'];
  }

  /// Gets the newest data from the server. If two run at the same time, the later one counts.
  Future<void> _load() {
    final n = ++_loads;
    return _newest = () async {
      final data = await db.load();
      if (n != _loads) return _newest!;
      _read(data);
      offline = false;
      me = members.where((m) => m.id == me?.id && m.active).firstOrNull;
      notifyListeners();
    }();
  }

  /// Online: shows what other people did. Quiet when there is no internet, the page shows a line then.
  Future<void> refresh() async {
    if (!isOnline) return;
    try {
      await _load();
      if (me == null) _comeBack();
    } catch (_) {
      offline = true;
      notifyListeners();
    }
  }

  /// Opens the account of the person who did not log out the last time.
  void _comeBack() {
    if (_loggingIn || auth.remembered == null) return;
    me = members.where((m) => m.email == auth.remembered && m.active).firstOrNull;
    if (me != null) notifyListeners();
  }

  /// Does one action: online the server does it, in the demo [here] changes the lists.
  Future<void> _do(String action, Json details, void Function() here) async {
    if (isOnline) {
      await db.run(action, details);
      try {
        await _load();
      } catch (_) {
        offline = true; // the action itself worked
      }
    } else {
      here();
    }
    notifyListeners();
  }

  Future<void> reset() async {
    try {
      await db.clear();
    } catch (_) {
      saveFailed = true;
    }
    me = null;
    cities = [];
    members = [];
    items = [];
    orders = [];
    reports = [];
    notices = [];
    parcels = [];
    parcelEvents = [];
    evidence = [];
    auth.open(db, []);
    _addStarterCities();
    addSampleData(this);
    notifyListeners();
  }

  void _addStarterCities() {
    for (final MapEntry(key: name, value: urdu) in starterCities.entries) {
      if (cities.any((c) => c.name.toLowerCase() == name.toLowerCase())) continue;
      final c = City(id: newId(), name: name, urdu: urdu);
      cities.add(c);
      put('cities', c.toRow());
    }
  }

  // ---- Looking things up ----
  int get now => _clock().millisecondsSinceEpoch;
  City city(String id) => cities.firstWhere((c) => c.id == id);
  Member member(String id) => members.firstWhere((m) => m.id == id);
  Item item(String id) => items.firstWhere((i) => i.id == id);
  List<City> get openCities => cities.where((c) => c.open).toList();
  bool can(Can what) => me?.role.can.contains(what) ?? false;

  /// On sale: live, not past its 3 days (the same test as over() in SQL), city open, seller active and verified.
  bool _onSale(Item i) =>
      i.status == ItemStatus.live && !i.expiredAt(now) && city(i.cityId).open && member(i.sellerId).canSellNow && _parcelListed(i);

  /// A listing with a parcel is on sale only while its parcel is listed (same check as place_order in SQL).
  bool _parcelListed(Item i) => i.parcelId == null || parcels.where((p) => p.id == i.parcelId).firstOrNull?.status == ParcelState.listed;

  List<Item> shop({String? cityId, String? category, String search = ''}) {
    final words = search.trim().toLowerCase();
    return items.reversed
        .where(_onSale)
        .where((i) => cityId == null || i.cityId == cityId)
        .where((i) => category == null || i.category == category)
        .where((i) => '${i.title} ${i.category}'.toLowerCase().contains(words))
        .toList();
  }

  List<Item> get myItems => items.reversed.where((i) => i.sellerId == me?.id).toList();
  List<Member> get sellersToCheck => members.where((m) => m.role.needsCheck && m.check == Check.waiting).toList();
  List<Report> get openReports => reports.where((r) => !r.done).toList();
  List<Order> get myOrders => orders.reversed.where((o) => o.buyerId == me?.id).toList();
  List<Order> get mySales => orders.reversed.where((o) => item(o.itemId).sellerId == me?.id).toList();
  List<Notice> get myNotices => notices.reversed.where((n) => n.memberId == me?.id).toList();
  int get unreadNotices => myNotices.where((n) => !n.read).length;
  int get newSales => can(Can.sell) ? mySales.where((o) => o.status == OrderStatus.ordered).length : 0;
  int get adminWork => can(Can.manage) ? sellersToCheck.length + openReports.length : 0;

  /// The page that this person uses most. The app opens there, also after login.
  String get startPage => me == null ? 'Account' : can(Can.manage) ? 'Admin' : can(Can.sell) ? 'Sell' : 'Shop';

  /// Items in other cities, for a city that has nothing on sale yet.
  List<Item> elsewhere({required String cityId, String? category, String search = ''}) => shop(category: category, search: search).where((i) => i.cityId != cityId).toList();
  int daysLeft(Item i) => ((i.liveAt + holdDays * Duration.millisecondsPerDay - now) / Duration.millisecondsPerDay).ceil().clamp(1, holdDays);
  int get owedToMe => mySales.where((o) => o.status == OrderStatus.delivered).fold(0, (sum, o) => sum + o.price - o.fee);
  int get feesEarned => _fees ?? orders.where((o) => o.status == OrderStatus.delivered).fold(0, (sum, o) => sum + o.fee);

  // ---- Members ----
  Member? _find(String contact) => members.where((m) => m.phone == contact || m.email == contact).firstOrNull;


  /// Emails and numbers that were just proved, by a code or by Google or Facebook.
  final _proved = <String>{};
  Member? _joining; // filled in the sign up form, but the account is not made yet
  bool _loggingIn = false; // between the code and the end of login

  /// Throws [NotVerified] if the person signed up before but never typed the code. A new code is on its way then.
  Future<void> login(String contact, String password) async {
    final c = _contact(contact);
    if (password.isEmpty) throw Problem('Write your password.');
    _loggingIn = true;
    if (!await auth.checkPassword(_key(c), password)) throw Problem('The ${auth.usesPhone ? 'email, number' : 'email'} or password is not right.');
    _proved.add(c);
    await enter(c);
  }

  /// Step 1 of "Forgot password". Sends a code, and gives back the email or number in its clean form.
  Future<String> startReset(String contact) async {
    final c = _contact(contact), m = _find(c);
    // Online the app cannot know if the account exists. That is private.
    if (m == null && !isOnline) throw Problem('No account found. Please sign up.');
    if (m != null) _needActive(m);
    await auth.startReset(c);
    return c;
  }

  /// Step 1 of sign up. Checks the form first. A code is sent, unless a social account already proved the email.
  /// Buyers can start at once. Sellers wait until the admin verifies their business.
  Future<String> startSignUp({required String name, required String contact, required Role role, required String cityId, String? password, Business? business}) async {
    if (!role.selfJoin) throw Problem('Only an admin can add this type of member.');
    final m = _newMember(name, contact, role, cityId, business, role.needsCheck ? Check.waiting : Check.verified);
    if (!_proved.contains(m.contact) || password != null) _needPassword(password ?? '');
    if (!_proved.contains(m.contact)) await auth.startSignUp(m.contact, password!, _joinDetails(m));
    _joining = m;
    return m.contact;
  }

  static Json _joinDetails(Member m) => {'full_name': m.name, 'wanted_role': m.role.name, 'city': m.cityId, 'shop': m.business?.toRow()};

  /// Step 2 of sign up and "Forgot password": the code proves the email or number. After this call [enter].
  Future<void> confirm(String contact, String code) async {
    _loggingIn = true;
    await auth.checkCode(contact, code);
    _proved.add(contact);
  }

  Future<Social> startSocial(SocialApp app) async {
    final p = await auth.social(app);
    _proved.add(p.email);
    return p;
  }

  /// Step 1 of Google or Facebook login. The browser opens; [_socialIn] runs when the app gets the person back.
  Future<void> startOAuth(SocialApp app) async {
    if (!isOnline) throw Problem('${app.label} login is not ready yet. Please use your email.');
    socialNote = null;
    _oauthWaiting = true;
    try {
      await auth.startOAuth(app);
    } catch (_) {
      _oauthWaiting = false;
      rethrow;
    }
  }

  /// Counts each time a Google or Facebook login came back, so the Home page can close the pages above it.
  int socialReturns = 0;

  /// A known person goes straight in. A new person fills in role, city and shop first ([finishSocialJoin]).
  Future<void> _socialIn(Social p) async {
    if (!_oauthWaiting) return; // only for a login that this app started
    _oauthWaiting = false;
    try {
      await _load();
      if (_find(p.email) != null) {
        _proved.add(p.email);
        await enter(p.email);
      } else {
        _newSocial = p;
        notifyListeners();
      }
    } catch (e) {
      _newSocial = null;
      socialNote = e is Problem ? e.message : 'Could not sign in. Try again.';
      await auth.logout();
      notifyListeners();
    } finally {
      socialReturns++;
      notifyListeners();
    }
  }

  /// The login stream failed (no internet, or the person cancelled). Only matters if the app was waiting for it.
  void _socialFailed() {
    if (!_oauthWaiting) return;
    _oauthWaiting = false;
    socialNote = 'Login did not finish. Try again, or use your email.';
    socialReturns++;
    notifyListeners();
  }

  /// Step 2 for a new Google or Facebook person: the account is made with the chosen role, city and shop.
  Future<void> finishSocialJoin({required Role role, required String cityId, Business? business}) async {
    final p = _newSocial;
    if (p == null) throw Problem('Please log in with Google or Facebook again.');
    if (!role.selfJoin) throw Problem('Only an admin can add this type of member.');
    _joining = _newMember(p.name, p.email, role, cityId, business, role.needsCheck ? Check.waiting : Check.verified);
    _proved.add(p.email);
    await enter(p.email);
    _newSocial = null;
  }

  /// The person stops before the account is made. Nothing is saved, and they are logged out.
  Future<void> cancelSocialJoin() async {
    _newSocial = null;
    socialNote = 'Sign up cancelled. Nothing was saved.';
    notifyListeners();
    await auth.logout();
  }

  /// True if this social account is already a member.
  bool knows(Social p) => _find(p.email) != null;
  bool isProved(String contact) => _proved.contains(contact);

  /// Opens the account, and saves the new password if there is one. After sign up it makes the account first.
  /// Only works after the email or number was proved.
  Future<void> enter(String contact, {String? password}) async {
    if (!_proved.contains(contact)) throw Problem('Please verify your email or mobile number first.');
    if (password != null) _needPassword(password);
    if (isOnline) await _load();
    var m = _find(contact);
    if (m != null && !m.active) await auth.logout();
    if (m != null) _needActive(m);
    if (password != null) await auth.setPassword(_key(contact), password);
    if (m == null) {
      final mine = _joining?.contact == contact ? _joining : null;
      if (isOnline) {
        final details = mine == null ? auth.unfinished : _joinDetails(mine);
        if (details == null) throw Problem('No account found. Please sign up.');
        await db.run('join_app', details);
        await _load();
        m = _find(contact);
        // The code was right, but the new email was never copied into the members table (the internet stopped).
        if (m == null) {
          await db.run('sync_my_email', {});
          await _load();
          m = _find(contact);
        }
      } else {
        m = mine;
        if (m != null) {
          _add(m);
          if (m.role.needsCheck) _notifyAdmins('New seller to check: ${m.shopName}.');
        }
      }
      if (m == null) throw Problem('No account found. Please sign up.');
    }
    _proved.clear();
    _joining = null;
    _loggingIn = false;
    me = m;
    notifyListeners();
  }

  static void _needPassword(String password) {
    if (password.length < passwordLength) throw Problem('The password needs $passwordLength letters or numbers, or more.');
    if (password.length > 70) throw Problem('The password is too long.');
  }

  /// Opens a sample account without a code, to show the project. Remove it before real use.
  void openSample(Role role) {
    final m = _find(sampleAccounts[role]!)!;
    _needActive(m);
    me = m;
    notifyListeners();
  }

  static void _needActive(Member m) {
    if (!m.active) throw Problem('This account is blocked. Please contact the admin.');
  }

  Future<void> logout() async {
    _proved.clear();
    _loggingIn = true; // do not come back by itself while the server logs out
    me = null;
    notifyListeners();
    await auth.logout();
    await refresh();
    _loggingIn = false;
  }

  /// A seller added by the admin is verified from the start.
  Future<void> addMember({required String name, required String contact, required Role role, required String cityId, Business? business}) {
    _need(Can.manage);
    final m = _newMember(name, contact, role, cityId, business, Check.verified);
    return _do('add_member', {'full_name': m.name, 'member_email': m.email, 'member_role': role.name, 'city': cityId, 'shop': m.business?.toRow()}, () => _add(m));
  }

  /// Checks the details, but does not save the member yet.
  Member _newMember(String name, String contact, Role role, String cityId, Business? business, Check check) {
    final fullName = _text(name, 'Full name', 2, 60), c = _contact(contact), email = c.contains('@');
    _needNew(c);
    return Member(
      id: newId(), name: fullName, phone: email ? '' : c, email: email ? c : '', role: role, cityId: _openCity(cityId),
      business: role.needsCheck ? _business(business) : null, check: check,
    );
  }

  void _needNew(String contact) {
    if (_find(contact) != null) throw Problem('This ${contact.contains('@') ? 'email' : 'mobile number'} already has an account. Please log in.');
  }

  void _add(Member m) {
    _needNew(m.contact);
    members.add(m);
    put('members', m.toRow());
  }

  Future<void> checkSeller(Member m, {required bool verify}) {
    _need(Can.manage);
    if (!m.role.needsCheck || m.check != Check.waiting) throw Problem('This seller was already checked.');
    return _do('check_seller', {'member': m.id, 'verify': verify}, () {
      m.check = verify ? Check.verified : Check.refused;
      if (verify) _notify(m, 'Your shop is verified. You can sell now.');
      put('members', m.toRow());
    });
  }

  /// A refused seller can correct the details and ask again.
  Future<void> sendBusinessAgain(Business business) {
    _need(Can.sell);
    final m = me!, b = _business(business);
    if (m.check != Check.refused) throw Problem('Your details were already sent.');
    return _do('send_shop_again', {'shop': b.toRow()}, () {
      m.business = b;
      m.check = Check.waiting;
      _notifyAdmins('New seller to check: ${b.name}.');
      put('members', m.toRow());
    });
  }

  static Business _business(Business? b) {
    final link = _text(b?.link ?? '', 'Website or social media link', 5, 200);
    if (!RegExp(r'^(https?://)?[\w-]+(\.[\w-]+)+(/\S*)?$').hasMatch(link)) throw Problem('Write the link like facebook.com/yourshop.');
    return Business(
      name: _text(b!.name, 'Shop name', 2, 60), about: _text(b.about, 'Shop details', 5, 300),
      location: _text(b.location, 'Shop location', 5, 200), link: link,
    );
  }

  Future<void> setMemberActive(Member m, bool active) {
    _need(Can.manage);
    if (m.id == me!.id) throw Problem('You cannot block yourself.');
    return _do('set_member_active', {'member': m.id, 'is_active': active}, () {
      m.active = active;
      put('members', m.toRow());
    });
  }

  // ---- Cities ----
  Future<void> addCity(String name, String urdu) {
    _need(Can.manage);
    final n = _text(name, 'City name', 2, 40), u = _text(urdu, 'Urdu name', 0, 40);
    if (cities.any((c) => c.name.toLowerCase() == n.toLowerCase())) throw Problem('$n is already in the list.');
    return _do('add_city', {'city_name': n, 'city_urdu': u}, () {
      final c = City(id: newId(), name: n, urdu: u);
      cities.add(c);
      put('cities', c.toRow());
    });
  }

  Future<void> setCityOpen(City c, bool open) {
    _need(Can.manage);
    return _do('set_city_open', {'city': c.id, 'is_open': open}, () {
      c.open = open;
      put('cities', c.toRow());
    });
  }

  // ---- Items ----
  /// Ordinary stock. Every listing comes from a parcel, so this makes the seller's own stock parcel
  /// (source inventory, no courier evidence, no admin approval) and puts it on sale at once.
  /// Same as add_item in supabase/setup.sql. A refused or returned COD parcel never goes through here.
  /// The seller must confirm [declared] (see [ownStockDeclaration]). This records the promise. It does not prove ownership.
  Future<void> addItem({
    required String title, required String category, required String condition, required String cityId,
    required String oldPrice, required String newPrice, String photo = '', bool declared = false,
  }) {
    _need(Can.sell);
    _needVerified();
    _needDeclared(declared);
    final before = _price(oldPrice, 'Old price'), after = _price(newPrice, 'New price');
    if (after >= before) throw Problem('The new price must be lower than the old price.');
    final checked = checkPhoto(photo, itemPhotoBytes);
    final city = _openCity(cityId), name = _text(title, 'Item name', 3, 80);
    final p = Parcel(
      id: newId(), sellerId: me!.id, source: ParcelSource.inventory, title: name, courier: '', trackingRef: '', cityId: city,
      status: ParcelState.registered, at: now, declaredAt: now, declaredTerms: ownStockTermsVersion,
    );
    final i = Item(
      id: newId(), sellerId: me!.id, cityId: city, title: name, parcelId: p.id,
      category: category, condition: condition, oldPrice: before, newPrice: after, photo: checked, liveAt: now,
    );
    return _do('add_item', {
      'item_title': name, 'item_category': category, 'item_condition': condition, 'city': city,
      'price_before': before, 'price_now': after, 'item_photo': checked, 'item_terms_version': ownStockTermsVersion,
    }, () {
      parcels.add(p);
      _record(p, 'none', ParcelState.registered, 'Registered by the seller.');
      _move(p, ParcelState.authorized, 'Own stock of the seller. No document needed.');
      items.add(i);
      put('items', i.toRow());
      _move(p, ParcelState.listed, 'Listed for sale.');
    });
  }

  /// Own stock needs the seller's confirmation first. A refused or returned COD parcel never uses this.
  static void _needDeclared(bool declared) {
    if (!declared) throw Problem('Please confirm that this is your own stock. Refused or returned parcels go in My parcels.');
  }

  /// A buyer reports a listing. The reason must be one of reportReasons (the same check as report_item in SQL).
  Future<void> report(Item i, String reason) {
    _need(Can.buy);
    if (!reportReasons.contains(reason)) throw Problem('Choose a reason from the list.');
    if (reports.any((r) => !r.done && r.itemId == i.id && r.memberId == me!.id)) throw Problem('You already reported this item.');
    final r = Report(id: newId(), itemId: i.id, memberId: me!.id, reason: reason);
    return _do('report_item', {'item': i.id, 'why': r.reason}, () {
      reports.add(r);
      put('reports', r.toRow());
      _notifyAdmins('New report on "${i.title}".');
    });
  }

  /// Closes every open report on the same item. Removing the listing needs a reason for the seller (3 to 200 letters).
  /// The kind is worked out first, from the open reports, and the listing changes in the same step (same as close_report in SQL).
  Future<void> closeReport(Report report, {required bool removeItem, String reason = ''}) {
    _need(Can.manage);
    final why = removeItem ? _text(reason, 'Reason for the seller', 3, 200) : '';
    return _do('close_report', {'report': report.id, 'remove_item': removeItem, 'seller_reason': why}, () {
      final i = item(report.itemId);
      final kind = removeItem ? removalKindFor(i.id) : null;
      for (final r in openReports.where((r) => r.itemId == i.id)) {
        r.done = true;
        put('reports', r.toRow());
      }
      if (removeItem && (i.status == ItemStatus.live || i.status == ItemStatus.back)) {
        _setItem(i, ItemStatus.removed, kind: kind, reason: why);
      }
    });
  }

  /// The kind of an admin removal, from the open reports of the item. Any custody (or unknown) reason makes it custody.
  /// Conduct beats listing. With no open report at all, it is custody. The same rule as private.removal_kind in SQL.
  RemovalKind removalKindFor(String itemId) {
    final kinds = openReports.where((r) => r.itemId == itemId).map((r) => RemovalKind.ofReason(r.reason)).toList();
    if (kinds.any((k) => k == null || k == RemovalKind.custody)) return RemovalKind.custody;
    if (kinds.contains(RemovalKind.conduct)) return RemovalKind.conduct;
    if (kinds.contains(RemovalKind.listing)) return RemovalKind.listing;
    return RemovalKind.custody;
  }

  /// Same rule as sell_again in supabase/setup.sql: own item, open city, and back or past its days on sale.
  /// A returned COD parcel waits for a new document, so it cannot be put on sale until an admin approves one.
  Future<void> sellAgain(Item i) {
    _need(Can.sell);
    _needVerified();
    closeOldItems(); // the same first step as the SQL
    final cityOpen = cities.any((c) => c.id == i.cityId && c.open);
    if (i.sellerId == me!.id && i.parcelId == null) throw Problem('This old listing has no parcel. Add the item again as your own stock.');
    if (i.sellerId != me!.id || !cityOpen || !i.canSellAgainAt(now)) throw Problem('This item cannot be put on sale again.');
    if (i.status == ItemStatus.back && parcel(i.parcelId!).status == ParcelState.awaitingEvidence) {
      throw Problem('This parcel needs a new document first. Send one from My parcels.');
    }
    return _do('sell_again', {'item': i.id}, () => _setItem(i, ItemStatus.live));
  }

  /// A listing whose days on sale are over goes back to the seller. Exactly 3 days counts as over (same as Item.expiredAt and SQL).
  /// Its parcel goes back to 'authorized' at once (same as the expiry in SQL). Online, the server does this on each load.
  void closeOldItems() {
    if (isOnline) return; // the server does this
    for (final i in items) {
      if (i.status == ItemStatus.live && i.expiredAt(now)) _setItem(i, ItemStatus.back);
    }
  }

  /// Changes the status of a listing. The parcel moves first, so a refused move leaves the listing unchanged.
  /// [kind] and [reason] are set only by an admin removal (closeReport). Any other change clears them.
  void _setItem(Item i, ItemStatus status, {bool follow = true, RemovalKind? kind, String reason = ''}) {
    final from = i.status;
    if (follow && i.parcelId != null && from != status) _followParcel(i, from, status, kind: kind, reason: reason);
    i.status = status;
    if (status == ItemStatus.live) i.liveAt = now;
    put('items', i.toRow());
  }

  /// The listing moves allowed for a listing with a parcel. The same as the trigger follow_listing in supabase/setup.sql.
  static const listingMoves = <(ItemStatus, ItemStatus)>{
    (ItemStatus.live, ItemStatus.sold), (ItemStatus.sold, ItemStatus.live), (ItemStatus.sold, ItemStatus.back),
    (ItemStatus.back, ItemStatus.live), (ItemStatus.live, ItemStatus.back), (ItemStatus.live, ItemStatus.removed),
    (ItemStatus.back, ItemStatus.removed),
  };

  /// A listing's status moves its parcel. The same moves as the trigger follow_listing in supabase/setup.sql.
  /// Only an admin removal of kind custody rejects the parcel. Any other removal does not reject it (see the table in SQL).
  void _followParcel(Item i, ItemStatus from, ItemStatus to, {RemovalKind? kind, String reason = ''}) {
    if (!listingMoves.contains((from, to))) throw Problem('This listing cannot go from ${from.name} to ${to.name}.');
    final p = parcel(i.parcelId!);
    // Same test as the trigger: a removal with no kind, or with custody, is treated as custody.
    final custody = kind != RemovalKind.conduct && kind != RemovalKind.listing;
    switch ((from, to)) {
      case (ItemStatus.live, ItemStatus.sold):
        _move(p, ParcelState.sold, 'Order placed.');
      case (ItemStatus.sold, ItemStatus.live):
        _move(p, ParcelState.listed, 'Order cancelled. Back on sale.');
      case (ItemStatus.sold, ItemStatus.back):
        _move(p, ParcelState.returnedToSeller, 'Order returned to the seller.');
        if (p.source == ParcelSource.codReturn) {
          _move(p, ParcelState.awaitingEvidence, 'Returned. A new courier release or photo is needed before it can be sold again.');
        } else {
          _move(p, ParcelState.authorized, 'Own stock back with the seller. No document needed.');
        }
      case (ItemStatus.back, ItemStatus.live):
        _move(p, ParcelState.listed, 'Listed again.');
      case (ItemStatus.live, ItemStatus.back):
        _move(p, ParcelState.authorized, 'The days on sale are over. Back with the seller.');
      case (ItemStatus.live, ItemStatus.removed):
        if (custody) {
          _move(p, ParcelState.rejected, 'Removed by the admin for a custody concern. Reason: $reason');
        } else {
          _move(p, ParcelState.authorized, 'Removed by the admin. Reason: $reason');
        }
      case (ItemStatus.back, ItemStatus.removed):
        // Only an admin custody removal moves an authorized parcel. An old listing closed when the seller lists again has no kind, so nothing moves.
        if (kind == RemovalKind.custody && p.status == ParcelState.authorized) {
          _move(p, ParcelState.rejected, 'Removed by the admin for a custody concern. Reason: $reason');
        }
      default:
        break; // not reached: listingMoves allows nothing else
    }
  }

  // ---- Parcels ----
  // The rules here are the same as in supabase/setup.sql (parts 7a to 7e). Change both together.

  /// The allowed moves of a parcel. Any other move is refused.
  static const parcelMoves = <(ParcelState, ParcelState)>{
    (ParcelState.registered, ParcelState.awaitingEvidence), (ParcelState.registered, ParcelState.authorized),
    (ParcelState.awaitingEvidence, ParcelState.underReview),
    (ParcelState.underReview, ParcelState.authorized), (ParcelState.underReview, ParcelState.rejected),
    (ParcelState.rejected, ParcelState.underReview),
    (ParcelState.authorized, ParcelState.listed),
    (ParcelState.listed, ParcelState.sold), (ParcelState.listed, ParcelState.authorized), (ParcelState.listed, ParcelState.rejected),
    (ParcelState.authorized, ParcelState.rejected),
    (ParcelState.sold, ParcelState.listed), (ParcelState.sold, ParcelState.returnedToSeller),
    (ParcelState.returnedToSeller, ParcelState.awaitingEvidence), (ParcelState.returnedToSeller, ParcelState.authorized),
  };

  /// A parcel the person may see: its own seller's parcel, or any parcel for the admin. Buyers get a Problem.
  Parcel _visible(String id) {
    final p = parcels.where((x) => x.id == id).firstOrNull;
    if (p == null || !(p.sellerId == me?.id || can(Can.manage))) throw Problem('This parcel is not yours.');
    return p;
  }

  /// A parcel that this seller registered. Nobody else can change it.
  Parcel _mineParcel(String id) {
    _need(Can.sell);
    final p = parcels.where((x) => x.id == id).firstOrNull;
    if (p == null || p.sellerId != me!.id) throw Problem('This parcel is not yours.');
    return p;
  }

  Parcel parcel(String id) => parcels.firstWhere((p) => p.id == id);

  /// The parcels of this seller, newest first. Empty for everyone else.
  List<Parcel> get myParcels => parcels.reversed.where((p) => p.sellerId == me?.id).toList();

  /// The parcels that wait for the admin's decision. Only the admin sees them.
  List<Parcel> get parcelsToReview => can(Can.manage) ? parcels.where((p) => p.status == ParcelState.underReview).toList() : [];

  /// The listing of a parcel that is on sale (not removed), or null.
  Item? listingOf(Parcel p) => items.where((i) => i.parcelId == p.id && i.status != ItemStatus.removed).firstOrNull;

  /// The history of a parcel, oldest first. Only its seller and the admin.
  List<ParcelEvent> historyOf(Parcel p) {
    final v = _visible(p.id);
    return parcelEvents.where((e) => e.parcelId == v.id).toList();
  }

  /// The documents of a parcel. Only its seller and the admin.
  List<ParcelEvidence> documentsOf(Parcel p) {
    final v = _visible(p.id);
    return evidence.where((e) => e.parcelId == v.id).toList();
  }

  /// The picture of a document, as base64 text. Only its seller and the admin.
  Future<String> documentPicture(ParcelEvidence e) {
    _visible(e.parcelId);
    return db.evidenceFile(e.file);
  }

  /// Writes one history event and saves the parcel. The only place where a parcel's status changes.
  void _record(Parcel p, String from, ParcelState to, String why) {
    p.status = to;
    final e = ParcelEvent(id: newId(), parcelId: p.id, from: from, to: to, note: why, at: now);
    parcelEvents.add(e);
    put('parcels', p.toRow());
    put('parcel_events', e.toRow());
  }

  /// Checks the move, then records it.
  void _move(Parcel p, ParcelState to, String why) {
    if (!parcelMoves.contains((p.status, to))) throw Problem('This parcel cannot go from ${p.status.label} to ${to.label}.');
    // Only a COD parcel waits for a document. Only ordinary stock is ready without one. (Same as parcel_go in SQL.)
    if (to == ParcelState.awaitingEvidence && p.source != ParcelSource.codReturn) throw Problem('Only a COD parcel waits for a document.');
    final fromNew = p.status == ParcelState.registered || p.status == ParcelState.returnedToSeller;
    if (to == ParcelState.authorized && fromNew && p.source != ParcelSource.inventory) {
      throw Problem('A COD parcel needs an approved document before it can be sold.');
    }
    if (p.status == ParcelState.underReview && to == ParcelState.authorized && !evidence.any((e) => e.parcelId == p.id && e.review == ReviewStatus.approved)) {
      throw Problem('A document must be approved before this parcel can be sold.');
    }
    _record(p, p.status.wire, to, why);
  }

  /// Step 1: the seller registers a parcel. A refused or returned COD parcel waits for a document.
  /// The seller's own stock is ready at once. Courier and tracking are only for a COD parcel.
  Future<void> registerParcel({
    required ParcelSource source, required String title, String courier = '', String trackingRef = '', required String cityId, bool declared = false,
  }) {
    _need(Can.sell);
    _needVerified();
    if (source == ParcelSource.inventory) _needDeclared(declared);
    final city = _openCity(cityId), name = _text(title, 'Parcel name', 3, 80);
    final c = source == ParcelSource.codReturn ? _text(courier, 'Courier name', 2, 60) : '';
    final t = source == ParcelSource.codReturn ? _text(trackingRef, 'Tracking number', 3, 60) : '';
    final p = Parcel(
      id: newId(), sellerId: me!.id, source: source, title: name, courier: c, trackingRef: t, cityId: city, status: ParcelState.registered, at: now,
      declaredAt: source == ParcelSource.inventory ? now : 0,
      declaredTerms: source == ParcelSource.inventory ? ownStockTermsVersion : '',
    );
    return _do('register_parcel', {
      'parcel_source': source.wire, 'parcel_courier': c, 'parcel_tracking': t, 'parcel_title': name, 'parcel_city': city,
      'parcel_terms_version': source == ParcelSource.inventory ? ownStockTermsVersion : '',
    }, () {
      parcels.add(p);
      _record(p, 'none', ParcelState.registered, 'Registered by the seller.');
      if (source == ParcelSource.codReturn) {
        _move(p, ParcelState.awaitingEvidence, 'Waiting for a courier release or a photo.');
      } else {
        _move(p, ParcelState.authorized, 'Own stock of the seller. No document needed.');
      }
    });
  }

  /// The seller corrects the details of a parcel. Not while it is on sale or sold.
  Future<void> updateParcel(Parcel p0, {required String title, String courier = '', String trackingRef = ''}) {
    final p = _mineParcel(p0.id);
    if (p.status == ParcelState.listed || p.status == ParcelState.sold || p.status == ParcelState.returnedToSeller) {
      throw Problem('This parcel is on sale or sold. Its details cannot change now.');
    }
    final name = _text(title, 'Parcel name', 3, 80);
    final c = p.source == ParcelSource.codReturn ? _text(courier, 'Courier name', 2, 60) : '';
    final t = p.source == ParcelSource.codReturn ? _text(trackingRef, 'Tracking number', 3, 60) : '';
    // Once a document is sent, the courier and tracking number are what the admin checks. They cannot change then.
    final checkedBefore = p.status != ParcelState.registered && p.status != ParcelState.awaitingEvidence && p.status != ParcelState.rejected;
    if (checkedBefore && (c != p.courier || t != p.trackingRef)) {
      throw Problem('The courier and tracking number were checked with the document. They cannot change now.');
    }
    return _do('update_parcel_details', {'parcel': p.id, 'parcel_courier': c, 'parcel_tracking': t, 'parcel_title': name}, () {
      p
        ..title = name
        ..courier = c
        ..trackingRef = t;
      put('parcels', p.toRow());
    });
  }

  /// Step 2: the seller sends a courier release or a photo of the parcel. The parcel then waits for the admin.
  /// A rejected parcel takes a new document the same way (resubmission).
  Future<void> addEvidence(Parcel p0, EvidenceKind kind, String photo) {
    final p = _mineParcel(p0.id);
    _needVerified();
    if (p.status != ParcelState.awaitingEvidence && p.status != ParcelState.rejected) throw Problem('No document is needed for this parcel now.');
    if (photo.isEmpty) throw Problem('Choose a picture of the document.');
    final checked = checkPhoto(photo, parcelEvidenceBytes);
    if (evidence.any((x) => x.file == checked)) throw Problem('This picture was already sent. Choose a new one.');
    final e = ParcelEvidence(id: newId(), parcelId: p.id, uploaderId: me!.id, kind: kind, file: checked, at: now);
    return _do('add_parcel_evidence', {'parcel': p.id, 'evidence_kind': kind.wire, 'evidence_file': checked}, () {
      evidence.add(e);
      put('parcel_evidence', e.toRow());
      _move(p, ParcelState.underReview, 'The seller sent a document.');
    });
  }

  /// The admin approves or rejects a document. An approved document lets the parcel be listed.
  /// The admin never reviews a document from their own account. A rejection must say why, so the seller knows what to send.
  Future<void> reviewEvidence(ParcelEvidence e, {required bool approve, String note = ''}) {
    _need(Can.manage);
    if (e.uploaderId == me!.id) throw Problem('Your account cannot do this.');
    if (e.review != ReviewStatus.pending) throw Problem('This document was already checked.');
    final p = parcel(e.parcelId), to = approve ? ParcelState.authorized : ParcelState.rejected;
    if (!parcelMoves.contains((p.status, to))) throw Problem('This parcel cannot go from ${p.status.label} to ${to.label}.');
    final comment = _text(note, 'Note', 0, 300);
    if (!approve && comment.trim().length < 3) throw Problem('Write a short reason for the seller, 3 letters or more.');
    return _do('review_parcel_evidence', {'evidence': e.id, 'approve': approve, 'review_comment': comment}, () {
      e
        ..review = approve ? ReviewStatus.approved : ReviewStatus.rejected
        ..reviewNote = comment;
      put('parcel_evidence', e.toRow());
      _move(p, to, approve ? 'The admin approved a document.' : 'The admin rejected a document.');
    });
  }

  /// Step 3: the seller lists an approved parcel for sale. The listing takes the parcel's name and city.
  /// One parcel has one listing on sale at a time.
  Future<void> listParcel(Parcel p0, {required String category, required String condition, required String oldPrice, required String newPrice, String photo = ''}) {
    final p = _mineParcel(p0.id);
    _needVerified();
    if (p.status != ParcelState.authorized) throw Problem('This parcel cannot be listed yet. Its document must be approved first.');
    final before = _price(oldPrice, 'Old price'), after = _price(newPrice, 'New price');
    if (after >= before) throw Problem('The new price must be lower than the old price.');
    final checked = checkPhoto(photo, itemPhotoBytes);
    _openCity(p.cityId);
    if (items.any((x) => x.parcelId == p.id && (x.status == ItemStatus.live || x.status == ItemStatus.sold))) {
      throw Problem('This parcel is already on sale.');
    }
    final i = Item(
      id: newId(), sellerId: me!.id, cityId: p.cityId, title: p.title, category: _text(category, 'Type', 1, 40),
      condition: _text(condition, 'Condition', 1, 40), oldPrice: before, newPrice: after, photo: checked, liveAt: now, parcelId: p.id,
    );
    return _do('add_parcel_listing', {
      'parcel': p.id, 'item_category': category, 'item_condition': condition, 'price_before': before, 'price_now': after, 'item_photo': checked,
    }, () {
      // An old listing of this parcel that ran out is closed first, so the parcel has one listing at a time (same as SQL).
      for (final old in items.where((x) => x.parcelId == p.id && x.status == ItemStatus.back).toList()) {
        _setItem(old, ItemStatus.removed);
      }
      items.add(i);
      put('items', i.toRow());
      _move(p, ParcelState.listed, 'Listed for sale.');
    });
  }

  // ---- Orders ----
  /// The seller needs a mobile number to call, so a buyer who joined with an email gives one here.
  Future<void> order(Item i, String address, {String? phone}) {
    _need(Can.buy);
    closeOldItems();
    if (!_onSale(i)) throw Problem('Sorry, this item is no longer on sale.');
    final o = Order(
      id: newId(), itemId: i.id, buyerId: me!.id, buyerName: me!.name, address: _text(address, 'Address', 8, 200), phone: _phone(phone ?? me!.phone),
      price: i.newPrice, fee: (i.newPrice * feePercent / 100).round(),
    );
    return _do('place_order', {'item': i.id, 'delivery_address': o.address, 'delivery_phone': o.phone}, () {
      orders.add(o);
      put('orders', o.toRow());
      _setItem(i, ItemStatus.sold);
      _notify(member(i.sellerId), 'New order for ${i.title} from ${me!.name}.');
    });
  }

  /// The order goes straight to the seller, who accepts and sends it. No admin is needed.
  /// The buyer can only cancel before it is sent.
  List<OrderStatus> movesFor(Order o) {
    if (can(Can.sell) && item(o.itemId).sellerId == me!.id) return o.status.next;
    if (can(Can.buy) && o.buyerId == me!.id) return o.status.next.where((s) => s == OrderStatus.cancelled).toList();
    return [];
  }

  Future<void> moveOrder(Order o, OrderStatus status) {
    if (!movesFor(o).contains(status)) throw Problem('You cannot change this order.');
    return _do('move_order', {'order_id': o.id, 'new_status': status.name}, () {
      o.status = status;
      put('orders', o.toRow());
      if (status == OrderStatus.cancelled) _setItem(item(o.itemId), ItemStatus.live);
      if (status == OrderStatus.returned) _setItem(item(o.itemId), ItemStatus.back);
      _tellOrder(o, status);
    });
  }

  /// The other person in the order gets a notice about each step.
  void _tellOrder(Order o, OrderStatus status) {
    final i = item(o.itemId), seller = member(i.sellerId), buyer = member(o.buyerId);
    if (status == OrderStatus.cancelled) {
      if (me!.id == o.buyerId) {
        _notify(seller, 'The buyer cancelled the order for ${i.title}.');
      } else {
        _notify(buyer, 'The seller cancelled your order for ${i.title}.');
      }
    } else if (const {OrderStatus.accepted, OrderStatus.sent, OrderStatus.delivered}.contains(status)) {
      _notify(buyer, 'Your order for ${i.title} is ${status.label.toLowerCase()}.');
    }
  }

  // ---- Own profile: name, mobile, address, city, picture, shop and notices ----
  // Each person changes only their own data. Nobody can change their own role.

  Member _mine() {
    final m = me;
    if (m == null) throw Problem('Please log in first.');
    return m;
  }

  /// Name, mobile number, address and city. The email changes only with a code, see [startEmailChange].
  /// A member may keep their own city even when the admin has closed it. Any other city must be open.
  Future<void> updateProfile({required String name, required String phone, required String address, required String cityId}) async {
    final m = _mine();
    final n = _text(name, 'Full name', 2, 60), a = _text(address, 'Address', 0, 200), c = cityId == m.cityId ? cityId : _openCity(cityId);
    final p = phone.trim().isEmpty ? '' : _phone(phone);
    if (p.isNotEmpty && members.any((x) => x.id != m.id && x.phone == p)) throw Problem('This mobile number already has an account. Please log in.');
    final old = m.contact;
    await _do('update_my_profile', {'full_name': n, 'member_phone': p, 'member_address': a, 'city': c}, () {
      m.name = n;
      m.phone = p;
      m.address = a;
      m.cityId = c;
      put('members', m.toRow());
    });
    if (!isOnline && old != m.contact) await auth.moveLogin(old, m.contact);
  }

  /// Step 1 of a new email: a code is sent to it. The email changes only after [confirmEmailChange].
  Future<String> startEmailChange(String value) async {
    final m = _mine(), e = _contact(value);
    if (!e.contains('@')) throw Problem('Write the email like name@example.com.');
    if (e == m.email) throw Problem('This is already your email.');
    if (_find(e) != null) throw Problem('This email already has an account. Please log in.');
    await auth.startChange(e);
    _changeTo = e;
    return e;
  }

  /// The new email while the second code is still needed (online only).
  String? _changeTo;

  /// Step 2: the code proves the new email. Online, Supabase also needs a code for the old email (see [confirmOldEmail]).
  /// Returns false if that second code is still needed. Returns true when the new email is saved.
  Future<bool> confirmEmailChange(String email, String code) async {
    final m = _mine();
    await auth.checkCode(email, code);
    if (isOnline && auth.remembered != email) return false;
    await _saveNewEmail(m, email);
    return true;
  }

  /// Step 3 (online only): the code sent to the old email. Then the new email is saved.
  Future<void> confirmOldEmail(String code) async {
    final m = _mine(), to = _changeTo;
    if (to == null) throw Problem('Please start the email change again.');
    await auth.checkCode(m.email, code);
    await _saveNewEmail(m, to);
  }

  Future<void> _saveNewEmail(Member m, String email) async {
    if (isOnline && auth.remembered != email) throw Problem('The new email is not saved yet. Please try again.');
    final old = m.contact;
    await _do('sync_my_email', {}, () {
      m.email = email;
      put('members', m.toRow());
    });
    _changeTo = null;
    if (!isOnline) await auth.moveLogin(old, email);
  }

  /// Checks the current password, then saves the new one. Works online and in the demo.
  Future<void> changePassword(String current, String next) async {
    final m = _mine();
    if (current.isEmpty) throw Problem('Write your current password.');
    if (!await auth.checkPassword(_key(m.contact), current)) throw Problem('Your current password is not right.');
    _needPassword(next);
    await auth.setPassword(_key(m.contact), next);
  }

  /// A small picture as base64 text. Pass '' to remove it.
  Future<void> setPhoto(String photo) {
    final m = _mine();
    final checked = checkPhoto(photo, profilePhotoBytes);
    return _do('set_my_photo', {'photo': checked}, () {
      m.avatar = checked;
      put('members', m.toRow());
    });
  }

  /// A picture made into text (base64). Gives back the same text when it is a picture of at most [maxBytes].
  /// '' means no picture. Anything else is a Problem, so every screen shows the same message.
  static String checkPhoto(String photo, int maxBytes) {
    if (photo.isEmpty) return '';
    final List<int> bytes;
    try {
      bytes = base64Decode(photo);
    } on FormatException {
      throw Problem('The picture could not be used. Try another one.');
    }
    if (bytes.length > maxBytes) throw Problem('This picture is too big. Try another one.');
    return photo;
  }

  /// Turns the notices of this person on or off. Off means no new notices.
  Future<void> setNotify(bool on) {
    final m = _mine();
    return _do('set_notifications', {'notify_on': on}, () {
      m.notify = on;
      put('members', m.toRow());
    });
  }

  /// Shop name, details, location and link. A new name or link makes the admin check the shop again.
  Future<void> updateShop(Business business) {
    _need(Can.sell);
    final m = me!, b = _business(business);
    final again = b.name != m.business?.name || b.link != m.business?.link;
    return _do('update_my_shop', {'shop': b.toRow()}, () {
      m.business = b;
      if (again) {
        m.check = Check.waiting;
        _notifyAdmins('New seller to check: ${b.name}.');
      }
      put('members', m.toRow());
    });
  }

  Future<void> markNoticesRead() {
    final m = _mine();
    if (unreadNotices == 0) return Future.value();
    return _do('mark_notices_read', {}, () {
      for (final n in notices) {
        if (n.memberId == m.id && !n.read) {
          n.read = true;
          put('notices', n.toRow());
        }
      }
    });
  }

  /// Demo only: online the database writes the notices. Nothing is sent to the phone.
  void _notify(Member to, String text) {
    if (!to.notify) return;
    final n = Notice(id: newId(), memberId: to.id, text: text, at: now);
    notices.add(n);
    put('notices', n.toRow());
  }

  void _notifyAdmins(String text) {
    for (final a in members.where((m) => m.role == Role.admin && m.active)) {
      _notify(a, text);
    }
  }

  /// The login name of the member who has this email or number, so that the password is found.
  String _key(String contact) => _find(contact)?.contact ?? contact;

  // ---- Small helpers ----
  String newId() {
    final t = _clock().microsecondsSinceEpoch;
    _lastId = t > _lastId ? t : _lastId + 1;
    return _lastId.toRadixString(36);
  }

  void put(String table, Json row) => unawaited(db.save(table, row).catchError((_) {
        if (!saveFailed) {
          saveFailed = true;
          notifyListeners();
        }
      }));

  void _need(Can what) {
    if (!can(what)) throw Problem(me == null ? 'Please log in first.' : 'Your account cannot do this.');
  }

  void _needVerified() {
    if (!me!.canSellNow) throw Problem('You can sell after the admin verifies your business.');
  }

  String _openCity(String id) {
    if (!openCities.any((c) => c.id == id)) throw Problem('Choose a city that is open.');
    return id;
  }

  static String _text(String value, String label, int min, int max) {
    final t = value.trim();
    if (t.length < min) throw Problem('$label is too short.');
    if (t.length > max) throw Problem('$label is too long.');
    return t;
  }

  static int _price(String value, String label) {
    final n = int.tryParse(value.trim().replaceAll(',', ''));
    if (n == null || n < 1 || n > 1000000) throw Problem('$label must be a number from 1 to 1,000,000.');
    return n;
  }

  /// An email or a mobile number, always written the same way.
  String _contact(String value) {
    final v = value.trim().toLowerCase();
    if (v.isEmpty) throw Problem(auth.usesPhone ? 'Write your email or mobile number.' : 'Write your email.');
    if (!v.contains('@') && !auth.usesPhone) {
      throw Problem(RegExp(r'\d').hasMatch(v) ? 'Mobile number is not available yet. Please use your email.' : 'Write the email like name@example.com.');
    }
    if (!v.contains('@') && RegExp('[a-z]').hasMatch(v)) throw Problem('Write the email like name@example.com.');
    if (!v.contains('@')) return _phone(v);
    if (v.length > 200 || !RegExp(r'^[^\s@]+@[\w-]+(\.[\w-]+)+$').hasMatch(v)) throw Problem('Write the email like name@example.com.');
    return v;
  }

  static String _phone(String value) {
    final p = value.replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp(r'^(00)?92'), '0');
    if (!RegExp(r'^03\d{9}$').hasMatch(p)) throw Problem('Write the mobile number like 03001234567.');
    return p;
  }
}
