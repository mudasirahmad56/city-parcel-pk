import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../logo.dart';
import '../theme.dart';
import '../widgets.dart';
import 'settings.dart';

/// What the app is, how it works, and who may do what. Opened from Settings.
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(backgroundColor: Colors.white, surfaceTintColor: Colors.transparent, title: Text('About $appName', style: context.text.headlineSmall)),
        body: PageList(width: 620, children: [
          Container(
            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
            decoration: BoxDecoration(color: deep, borderRadius: BorderRadius.circular(24)),
            child: Column(children: [
              const CustomPaint(size: Size.square(72), painter: LogoMark(box: Colors.white)),
              const SizedBox(height: 14),
              Text(appName, style: context.text.headlineMedium?.copyWith(color: Colors.white)),
              const SizedBox(height: 6),
              Text('Buy and sell refused parcels in your city.', textAlign: TextAlign.center, style: context.text.bodyLarge?.copyWith(color: mint)),
              const SizedBox(height: 10),
              Text('Version $appVersion', style: context.text.bodySmall?.copyWith(color: mint)),
            ]),
          ),
          const SizedBox(height: 18),
          _card(context, 'About the app',
              'When a customer refuses a cash on delivery parcel, sending it back costs the seller money. '
              'With $appName, the seller puts the parcel on sale at a lower price in the city where it already is. '
              'A buyer there orders it and pays cash on delivery.'),
          _card(context, 'How it works', null, steps: const [
            'The seller adds the parcel with a photo, the old price, the new price and its condition.',
            'A buyer in the same city orders it.',
            'The seller accepts the order and sends the parcel.',
            'The buyer pays cash when the parcel arrives.',
            'If nobody orders it in $holdDays days, it goes back to the seller.',
          ]),
          _card(context, 'Main features', null, steps: const [
            'Shop by city, with search and categories.',
            'Orders with clear steps, and cancel before the parcel is sent.',
            'Report a problem with an item.',
            'Notifications about orders, shop checks and reports.',
            'Profile with your address and picture.',
          ]),
          _card(context, 'Who uses the app', null, steps: const [
            'Buyer: orders parcels in the city and pays cash on delivery.',
            'Seller: sells refused parcels. A seller shop is checked once by the admin.',
            'Admin: checks sellers, adds members and cities, and looks at reports.',
          ]),
          _card(context, 'Cash on delivery', 'Payment is cash on delivery only. You pay when the parcel reaches you. '
              'Our fee is $feePercent% of the price of each delivered order.'),
          _card(context, 'City based', 'Parcels are sold only in the city where they are. More cities open one by one.'),
          _card(context, 'Technology', 'The app is built with Flutter. The database, login, email codes and photos run on Supabase.'),
          _card(context, 'Credits', photoCredit),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PrivacyPage())),
            icon: const Icon(Icons.shield_outlined, size: 22), label: const Text('Privacy Policy'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const TermsPage())),
            icon: const Icon(Icons.description_outlined, size: 22), label: const Text('Terms and Conditions'),
          ),
          const SizedBox(height: 24),
        ]),
      );

  /// A white card with a title, a short text or a list of steps.
  Widget _card(BuildContext context, String title, String? text, {List<String> steps = const []}) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: context.text.headlineSmall),
            const SizedBox(height: 8),
            if (text != null) Text(text, style: context.text.bodyLarge?.copyWith(color: quiet)),
            for (final (n, step) in steps.indexed)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 26, child: Text('${n + 1}.', style: context.text.bodyLarge?.copyWith(color: accent, fontWeight: FontWeight.w700))),
                  Expanded(child: Text(step, style: context.text.bodyLarge?.copyWith(color: quiet))),
                ]),
              ),
          ]),
        ),
      );
}

/// The rules people agree to when they use the app. Short and plain.
class TermsPage extends StatelessWidget {
  const TermsPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(backgroundColor: Colors.white, surfaceTintColor: Colors.transparent, title: Text('Terms and Conditions', style: context.text.headlineSmall)),
        body: PageList(width: 620, children: [
          _part(context, 'Accounts', 'One email or mobile number belongs to one account. Give your true name and details. Keep your password private.'),
          _part(context, 'Selling', 'Sell only items that you are allowed to sell. Give the true condition and prices. A new price must be lower than the old price. Fake or wrong items are removed. You can sell your own items or items you have permission to sell. Refused or returned parcels are not your own stock. You must provide correct information. We may remove listings or suspend accounts if sellers provide false information or break these rules.'),
          _part(context, 'Buying', 'Pay cash when the parcel is delivered. You can cancel an order only before the seller sends it.'),
          _part(context, 'Fee', 'Our fee is $feePercent% of the price of each delivered order.'),
          _part(context, 'Reports and blocking', 'Anyone can report an item. The admin can remove an item or block an account that breaks these rules. A blocked account cannot log in.'),
          _part(context, 'Changes', 'We may change these terms. We will show the new terms in the app.'),
        ]),
      );

  Widget _part(BuildContext context, String title, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: context.text.headlineSmall),
          const SizedBox(height: 6),
          Text(text, style: context.text.bodyLarge?.copyWith(color: quiet)),
        ]),
      );
}
