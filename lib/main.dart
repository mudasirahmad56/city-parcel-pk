import 'dart:async';

import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import 'config.dart';
import 'data/database.dart';
import 'data/login.dart';
import 'data/online.dart';
import 'data/store.dart';
import 'logo.dart';
import 'screens/account.dart';
import 'screens/admin.dart';
import 'screens/opening.dart';
import 'screens/orders.dart';
import 'screens/sell.dart';
import 'screens/shop.dart';
import 'theme.dart';
import 'widgets.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  setUrlStrategy(null); // on the web, leave the page address alone
  runApp(CityParcelPkApp(_load()));
}

Future<Store> _load() async {
  final Store store;
  if (supabaseUrl.isEmpty) {
    store = Store(PhoneDatabase(), DemoLogin());
  } else {
    final client = (await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseKey)).client;
    store = Store(SupabaseDatabase(client), SupabaseLogin(client.auth));
  }
  // With a slow connection the app opens after some seconds anyway, and the items come later.
  await store.start().timeout(const Duration(seconds: 6), onTimeout: () {});
  return store;
}

/// Lets Home close the pages above it, for example a sign up page, when Google or Facebook login comes back.
final appNavigator = GlobalKey<NavigatorState>();

class CityParcelPkApp extends StatelessWidget {
  const CityParcelPkApp(this.load, {super.key});
  final Future<Store> load;

  @override
  Widget build(BuildContext context) => MaterialApp(
        navigatorKey: appNavigator,
        title: appName,
        debugShowCheckedModeBanner: false,
        theme: appTheme(),
        home: Opening(load: load, page: Home.new),
      );
}

/// news: how many things wait for the person on this page.
typedef Tab = ({String label, IconData icon, int news, Widget page});

class Home extends StatefulWidget {
  const Home(this.store, {super.key});
  final Store store;

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  late String open = widget.store.startPage;
  Timer? timer;
  late final AppLifecycleListener life;

  /// Online, new orders from other phones show up after half a minute, or when the person opens a tab.
  int _seenReturns = 0;

  @override
  void initState() {
    super.initState();
    life = AppLifecycleListener(onResume: widget.store.refresh);
    widget.store.addListener(_socialBack);
    if (widget.store.isOnline) {
      timer = Timer.periodic(const Duration(seconds: 30), (_) {
        if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) widget.store.refresh();
      });
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    life.dispose();
    widget.store.removeListener(_socialBack);
    super.dispose();
  }

  /// After Google or Facebook login came back: close the pages above Home, so the sign up form or the
  /// "Finish sign up" form shows, or the person's own start page after login.
  void _socialBack() {
    final s = widget.store;
    if (s.socialReturns == _seenReturns) return;
    _seenReturns = s.socialReturns;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      appNavigator.currentState?.popUntil((r) => r.isFirst);
      if (mounted && s.me != null) setState(() => open = s.startPage);
    });
  }

  Widget _icon(Tab t) => Badge.count(count: t.news, isLabelVisible: t.news > 0, backgroundColor: warn, child: Icon(t.icon));

  /// Warnings at the top of every page.
  List<Widget> _banners(Store s) => [
        if (s.saveFailed) const MaterialBanner(content: Text('Your changes cannot be saved on this device. They will be lost when you close the app.'), actions: [SizedBox()]),
        if (s.offline) MaterialBanner(content: const Text('No connection. Check your internet.'), actions: [TextButton(onPressed: s.refresh, child: const Text('Try again'))]),
      ];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.store,
        builder: (context, _) {
          final s = widget.store;
          // Not logged in: only the welcome page with login and sign up. No other tabs.
          if (s.me == null) {
            return Scaffold(body: Column(children: [
              ..._banners(s),
              Expanded(child: AccountPage(s, goTo: (tab) => setState(() => open = tab))),
            ]));
          }
          // Each member type sees only the tabs it can use.
          final tabs = <Tab>[
            (label: 'Shop', icon: Icons.storefront_outlined, news: 0, page: ShopPage(s, goToAccount: () => setState(() => open = 'Account'))),
            if (s.can(Can.buy)) (label: 'Orders', icon: Icons.local_shipping_outlined, news: 0, page: OrdersPage(s)),
            if (s.can(Can.sell)) (label: 'Sell', icon: Icons.sell_outlined, news: s.newSales, page: SellPage(s)),
            if (s.can(Can.manage)) (label: 'Admin', icon: Icons.verified_user_outlined, news: s.adminWork, page: AdminPage(s)),
            (label: 'Account', icon: Icons.person_outline, news: s.unreadNotices, page: AccountPage(s, goTo: (tab) => setState(() => open = tab))),
          ];
          final at = tabs.indexWhere((t) => t.label == open).clamp(0, tabs.length - 1);
          void go(int i) {
            setState(() => open = tabs[i].label);
            s.refresh();
          }
          final wide = MediaQuery.sizeOf(context).width >= 840;
          final page = Column(children: [
            ..._banners(s),
            Expanded(child: KeyedSubtree(key: ValueKey(tabs[at].label), child: tabs[at].page)),
          ]);
          return Scaffold(
            body: wide
                ? Row(children: [
                    NavigationRail(
                      backgroundColor: Colors.white, indicatorColor: Colors.transparent, minWidth: 92,
                      leading: const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: CustomPaint(size: Size.square(38), painter: LogoMark())),
                      selectedIconTheme: const IconThemeData(color: accent), unselectedIconTheme: const IconThemeData(color: quiet),
                      selectedLabelTextStyle: context.text.bodySmall?.copyWith(color: accent, fontWeight: FontWeight.w700), unselectedLabelTextStyle: context.text.bodySmall?.copyWith(fontWeight: FontWeight.w700),
                      selectedIndex: at, onDestinationSelected: go, labelType: NavigationRailLabelType.all,
                      destinations: [for (final t in tabs) NavigationRailDestination(icon: _icon(t), label: Text(t.label))],
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(child: page),
                  ])
                : page,
            bottomNavigationBar: wide
                ? null
                : DecoratedBox(
                    decoration: const BoxDecoration(border: Border(top: BorderSide(color: line))),
                    child: NavigationBar(
                    selectedIndex: at, onDestinationSelected: go,
                    destinations: [for (final t in tabs) NavigationDestination(icon: _icon(t), label: t.label)],
                    ),
                  ),
          );
        },
      );
}
