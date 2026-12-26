import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../theme.dart';
import '../widgets.dart';

/// Short answers to common questions. The photo credit is needed by the licence of the sample photos, so it is at the bottom.
class HelpPage extends StatelessWidget {
  const HelpPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(backgroundColor: Colors.white, surfaceTintColor: Colors.transparent, title: Text('Help', style: context.text.headlineSmall)),
        body: PageList(width: 620, children: [
          _question(context, 'Buying', 'Open Shop, tap a parcel and press Order. You pay cash when it comes to your door.'),
          _question(context, 'Following an order', 'Open Orders to see each step. You can cancel only before the parcel is sent.'),
          _question(context, 'Selling', 'A refused parcel is sold from My parcels, after the admin checks a courier document. Your own stock can go on sale at once, after you tick that it is your own stock. A refused or returned parcel is never own stock. Each item is on sale for $holdDays days. Our fee is $feePercent% of each delivered order.'),
          _question(context, 'Your details', 'Open Account, then My profile. You can change your name, number, address and picture there.'),
          _question(context, 'Forgot password', 'On the login page, tap Forgot password. We send a code to your email. Type the code, then choose a new password.'),
          _question(context, 'Report a problem', 'Open the parcel and tap Report a problem. Choose the reason and send it. The admin checks every report.'),
          _question(context, 'Notifications', 'Open Account, then Notifications, to read news about orders, shop checks and reports.'),
          const SizedBox(height: 30),
          Text(photoCredit, textAlign: TextAlign.center, style: context.text.bodySmall?.copyWith(fontSize: 11)),
        ]),
      );

  Widget _question(BuildContext context, String title, String answer) => Padding(
        padding: const EdgeInsets.only(bottom: 22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: context.text.headlineSmall),
          const SizedBox(height: 6),
          Text(answer, style: context.text.bodyLarge?.copyWith(color: quiet)),
        ]),
      );
}
