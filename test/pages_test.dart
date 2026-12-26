import 'dart:async';

import 'package:cityparcelpk/config.dart';
import 'package:cityparcelpk/data/database.dart';
import 'package:cityparcelpk/data/login.dart';
import 'package:cityparcelpk/data/models.dart';
import 'package:cityparcelpk/data/sample_data.dart';
import 'package:cityparcelpk/data/store.dart';
import 'package:cityparcelpk/main.dart';
import 'package:cityparcelpk/screens/about.dart';
import 'package:cityparcelpk/screens/account.dart';
import 'package:cityparcelpk/screens/help.dart';
import 'package:cityparcelpk/screens/notices.dart';
import 'package:cityparcelpk/screens/parcels.dart';
import 'package:cityparcelpk/screens/profile.dart';
import 'package:cityparcelpk/screens/settings.dart';
import 'package:cityparcelpk/theme.dart';
import 'package:cityparcelpk/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class MemoryDatabase implements Database {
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

/// Pretends that this person logged in with Facebook, and that Facebook has a picture.
class _FacebookLogin extends DemoLogin {
  @override
  String? socialPicture(SocialApp app) => app == SocialApp.facebook ? 'https://example.com/photo.jpg' : null;
}

Future<Store> openStore() async {
  final s = Store(MemoryDatabase(), DemoLogin());
  await s.start();
  return s;
}

/// The screens must fit at a small phone, a normal phone and a computer. Any overflow fails the test.
const widths = [340.0, 390.0, 1280.0];

Future<void> pumpAt(WidgetTester tester, double width, Widget page) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 800);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(theme: appTheme(), home: Scaffold(body: page)));
  await tester.pumpAndSettle();
}

void main() {
  for (final w in widths) {
    testWidgets('my parcels, and a parcel page, fit at $w', (tester) async {
      final s = await openStore();
      s.openSample(Role.seller);
      await s.registerParcel(source: ParcelSource.codReturn, title: 'Refused lawn shoes', courier: 'Leopards', trackingRef: 'LC998877', cityId: s.me!.cityId);
      await pumpAt(tester, w, ParcelsPage(s));
      expect(find.text('My parcels'), findsOneWidget);
      expect(find.text('Refused lawn shoes'), findsOneWidget);
      expect(find.text('Waiting for documents'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await pumpAt(tester, w, ParcelDetailPage(s, s.myParcels.first.id));
      expect(find.text('Send a document'), findsOneWidget);
      expect(find.text('LC998877'), findsOneWidget, reason: 'the seller sees the tracking number');
      expect(tester.takeException(), isNull);
    });

    testWidgets('the admin sees the parcels to check, at $w', (tester) async {
      final s = await openStore();
      s.openSample(Role.admin);
      await pumpAt(tester, w, ParcelsPage(s));
      expect(find.text('Parcels to check'), findsOneWidget);
      expect(find.text('Nothing to check'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the welcome page has email or mobile, Google and Facebook only, at $w', (tester) async {
      final s = await openStore();
      await pumpAt(tester, w, AccountPage(s, goTo: (_) {}));
      expect(find.text('Email or mobile number'), findsOneWidget);
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text('Continue with Facebook'), findsOneWidget);
      expect(find.text('Buy and sell parcels in your city.'), findsOneWidget);
      expect(find.byType(ItemPicture), findsNothing, reason: 'the product photos are gone from the login page');
      expect(find.text('or'), findsOneWidget);
      expect(find.textContaining('Apple'), findsNothing);
      expect(find.textContaining('Coming soon'), findsNothing);
      expect(find.textContaining('Look at the shop'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('my profile fits at $w', (tester) async {
      final s = await openStore();
      s.openSample(Role.seller);
      await pumpAt(tester, w, ProfilePage(s));
      expect(find.text('Full name'), findsOneWidget);
      // The page is a long list: scroll down to the shop part, then to the notification switch.
      await tester.scrollUntilVisible(find.text('Your shop'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.text('Your shop'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Notifications in the app'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.text('Notifications in the app'), findsOneWidget);
    });

    testWidgets('the account page has profile, notifications and settings, and no help or log out, at $w', (tester) async {
      final s = await openStore();
      s.openSample(Role.buyer);
      await pumpAt(tester, w, AccountPage(s, goTo: (_) {}));
      expect(find.text('My profile'), findsOneWidget);
      expect(find.text('Notifications'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Help'), findsNothing);
      expect(find.text('Log out'), findsNothing);
      expect(find.text('About'), findsNothing);
      expect(find.text('Photo credits and licences'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('settings has its sections and rows, and log out, at $w', (tester) async {
      final s = await openStore();
      s.openSample(Role.seller);
      await pumpAt(tester, w, SettingsPage(s));
      final scrollable = find.byType(Scrollable).first;
      expect(find.text('Account'), findsOneWidget);
      expect(find.text('My profile'), findsOneWidget);
      expect(find.text('Change password'), findsOneWidget);
      expect(find.text('Preferences'), findsOneWidget);
      expect(find.text('Notifications in the app'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Your Data'), 300, scrollable: scrollable);
      expect(find.text('Privacy and data information'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Help & Information'), 300, scrollable: scrollable);
      expect(find.text('Help and support'), findsOneWidget);
      expect(find.text('Privacy Policy'), findsOneWidget);
      expect(find.text('Terms and Conditions'), findsOneWidget);
      expect(find.text('About City Parcel PK'), findsOneWidget);
      expect(find.textContaining('Language'), findsNothing, reason: 'the app has no language switch');
      expect(find.textContaining('Export'), findsNothing, reason: 'no export is supported');
      await tester.scrollUntilVisible(find.text('Log out'), 300, scrollable: scrollable);
      expect(find.text('Log out'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('about and terms fit, and the about page shows the version and the credit, at $w', (tester) async {
      // The page is a lazy list: scroll down to each card before checking it.
      Future<void> see(String text) async {
        await tester.scrollUntilVisible(find.text(text), 300, scrollable: find.byType(Scrollable).first);
        expect(find.text(text), findsOneWidget);
      }
      await pumpAt(tester, w, const AboutPage());
      expect(find.text('Buy and sell refused parcels in your city.'), findsOneWidget);
      expect(find.text('Version $appVersion'), findsOneWidget);
      await see('How it works');
      await see('Cash on delivery');
      await see('Technology');
      expect(find.textContaining('Flutter'), findsWidgets);
      expect(find.textContaining('Mudasir'), findsNothing);
      expect(find.textContaining('Instructor'), findsNothing);
      expect(tester.takeException(), isNull);
      await pumpAt(tester, w, const TermsPage());
      await see('Accounts');
      await see('Fee');
      expect(tester.takeException(), isNull);
    });

    testWidgets('the privacy page and the change password page fit, at $w', (tester) async {
      final s = await openStore();
      s.openSample(Role.buyer);
      await pumpAt(tester, w, const PrivacyPage());
      expect(find.text('What we keep'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await pumpAt(tester, w, ChangePasswordPage(s));
      expect(find.text('Current password'), findsOneWidget);
      expect(find.text('New password'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a new Google person sees only role, city and shop, at $w', (tester) async {
      final s = Store(_OnlineMemory(), _OAuthLogin());
      await s.start();
      await s.startOAuth(SocialApp.google);
      (s.auth as _OAuthLogin).comeBack((app: SocialApp.google, name: 'New Person', email: 'new.person@example.com'));
      // The sign in runs in real time, so wait outside the fake clock of testWidgets.
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await pumpAt(tester, w, AccountPage(s, goTo: (_) {}));
      expect(find.text('Finish sign up'), findsOneWidget);
      expect(find.text('You are signed in as new.person@example.com'), findsOneWidget);
      expect(find.text('Create account'), findsOneWidget);
      expect(find.text('Email or mobile number'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('help has the new answers and the photo credit at the bottom, at $w', (tester) async {
      await pumpAt(tester, w, const HelpPage());
      expect(find.text('Help'), findsWidgets);
      // The help list is lazy and scrolls down only: check the answers from the top, in order.
      await tester.scrollUntilVisible(find.textContaining('10% of each delivered order'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('10% of each delivered order'), findsOneWidget);
      for (final title in ['Forgot password', 'Report a problem', 'Notifications']) {
        await tester.scrollUntilVisible(find.text(title), 300, scrollable: find.byType(Scrollable).first);
        expect(find.text(title), findsOneWidget);
      }
      expect(find.text('Notices'), findsNothing);
      await tester.scrollUntilVisible(find.text(photoCredit), 300, scrollable: find.byType(Scrollable).first);
      expect(find.text(photoCredit), findsOneWidget);
      expect(find.textContaining('Mudasir'), findsNothing);
      expect(find.textContaining('linkedin', findRichText: true), findsNothing);
    });
  }

  testWidgets('Google is off in the demo: the app says so and logs nobody in', (tester) async {
    final s = await openStore();
    await pumpAt(tester, 390, AccountPage(s, goTo: (_) {}));
    await tester.tap(find.text('Continue with Google'));
    await tester.pump();
    expect(find.text('Google login is not ready yet. Please use your email.'), findsOneWidget);
    expect(s.me, isNull);
  });

  testWidgets('not logged in there is no shop tab, and after login the tabs open', (tester) async {
    final s = await openStore();
    await pumpAt(tester, 340, Home(s));
    expect(find.text('Log in or sign up'), findsOneWidget);
    expect(find.text('Shop'), findsNothing);
    expect(find.text('Orders'), findsNothing);
    s.openSample(Role.buyer);
    await tester.pumpAndSettle();
    expect(find.text('Shop'), findsWidgets);
    expect(find.text('Orders'), findsWidgets);
    expect(find.text('Admin'), findsNothing);
  });

  testWidgets('the admin tabs open after an admin logs in', (tester) async {
    final s = await openStore();
    s.openSample(Role.admin);
    await pumpAt(tester, 1280, Home(s));
    expect(find.text('Admin'), findsWidgets);
    expect(find.text('Sell'), findsNothing);
  });

  testWidgets('notifications show the new ones first, and are read when the page opens', (tester) async {
    final s = await openStore();
    s.openSample(Role.buyer);
    // The sample seller of the shop, Rang Store, has this item.
    final item = s.shop().firstWhere((i) => s.member(i.sellerId).phone == sampleAccounts[Role.seller]);
    await s.order(item, 'House 1, Test Street');
    s.openSample(Role.seller);
    await pumpAt(tester, 340, NoticesPage(s));
    expect(find.text('Not read yet'), findsOneWidget);
    expect(find.textContaining('New order for'), findsOneWidget);
    expect(s.unreadNotices, 0, reason: 'read once the page is open');
  });

  testWidgets('saving again after an email change does not say it is already yours', (tester) async {
    final s = await openStore();
    s.openSample(Role.buyer);
    await pumpAt(tester, 390, ProfilePage(s));
    // Online, a reload makes a new member object with the new email. The page still holds the old one.
    final old = s.me!;
    s.me = Member(id: old.id, name: old.name, phone: old.phone, email: 'new.buyer@example.com', role: old.role, cityId: old.cityId);
    await tester.enterText(find.widgetWithText(TextField, 'Email'), 'new.buyer@example.com');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(find.text('This is already your email.'), findsNothing);
    expect(find.text('Your profile is saved.'), findsOneWidget);
  });

  testWidgets('the picture choices show Facebook or Google only when the person logged in with them', (tester) async {
    final s = Store(MemoryDatabase(), _FacebookLogin());
    await s.start();
    s.openSample(Role.buyer);
    await pumpAt(tester, 390, ProfilePage(s));
    await tester.tap(find.byIcon(Icons.edit));
    await tester.pumpAndSettle();
    expect(find.text('Take a photo'), findsOneWidget);
    expect(find.text('Choose from gallery'), findsOneWidget);
    expect(find.text('Use my Facebook photo'), findsOneWidget);
    expect(find.text('Use my Google photo'), findsNothing);
    expect(find.text('Remove picture'), findsNothing, reason: 'no picture yet');
  });

  testWidgets('a picture can be removed, and the choice shows only when there is one', (tester) async {
    final s = await openStore();
    s.openSample(Role.buyer);
    // A real 1 pixel PNG, so the picture can be drawn.
    await s.setPhoto('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');
    await pumpAt(tester, 390, ProfilePage(s));
    await tester.tap(find.byIcon(Icons.edit));
    await tester.pumpAndSettle();
    expect(find.text('Use my Facebook photo'), findsNothing, reason: 'demo has no real Facebook account');
    expect(find.text('Remove picture'), findsOneWidget);
  });

  testWidgets('notifications with nothing new say so', (tester) async {
    final s = await openStore();
    s.openSample(Role.buyer);
    await pumpAt(tester, 390, NoticesPage(s));
    expect(find.text('No notifications yet'), findsOneWidget);
  });

  /// Opens the app's Home with a page already on top, as after tapping "Create an account".
  Future<void> pumpHomeWithPageOnTop(WidgetTester tester, Store s) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(navigatorKey: appNavigator, theme: appTheme(), home: Home(s)));
    await tester.pumpAndSettle();
    appNavigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Sign up page'))));
    await tester.pumpAndSettle();
    expect(find.text('Sign up page'), findsOneWidget);
  }

  testWidgets('a new Google person: the sign up page closes and the Finish sign up form shows', (tester) async {
    final login = _OAuthLogin();
    final s = Store(_OnlineMemory(), login);
    await s.start();
    await pumpHomeWithPageOnTop(tester, s);
    await s.startOAuth(SocialApp.google);
    login.comeBack((app: SocialApp.google, name: 'New Person', email: 'new.person@example.com'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
    expect(find.text('Sign up page'), findsNothing);
    expect(find.text('Finish sign up'), findsOneWidget);
    await tester.pumpWidget(const SizedBox()); // stops the timer of Home
  });

  testWidgets('a known Google person: the sign up page closes and the own start page opens (Admin here)', (tester) async {
    final db = _OnlineMemory()
      ..data = {
        'cities': [
          {'id': 'c1', 'name': 'Karachi', 'urdu': '', 'open': true},
        ],
        'members': [
          {'id': 'm1', 'login_id': null, 'name': 'Sample Admin', 'email': 'admin@example.com', 'phone': '', 'role': 'admin', 'cityId': 'c1', 'active': true, 'business': null, 'check': 'verified'},
        ],
      };
    final login = _OAuthLogin();
    final s = Store(db, login);
    await s.start();
    await pumpHomeWithPageOnTop(tester, s);
    await s.startOAuth(SocialApp.google);
    login.comeBack((app: SocialApp.google, name: 'Sample Admin', email: 'admin@example.com'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
    expect(find.text('Sign up page'), findsNothing);
    expect(s.me!.role, Role.admin);
    expect(find.text('Admin'), findsWidgets, reason: 'the admin tabs are there');
    await tester.pumpWidget(const SizedBox()); // stops the timer of Home
  });
}

/// Pretends to be the online database with nothing in it, so the app acts as online.
class _OnlineMemory extends MemoryDatabase {
  @override
  bool get isOnline => true;
}

/// Pretends that Google or Facebook sent the person back to the app.
class _OAuthLogin extends DemoLogin {
  final _back = StreamController<Social>.broadcast();

  @override
  Future<void> startOAuth(SocialApp app) async {}

  @override
  Stream<Social> get signedIn => _back.stream;

  void comeBack(Social p) => _back.add(p);
}
