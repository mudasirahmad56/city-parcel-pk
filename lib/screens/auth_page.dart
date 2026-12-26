import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../logo.dart';
import '../theme.dart';
import '../widgets.dart';

/// The look of login, sign up and code: a green top and a white sheet with the form.
class AuthPage extends StatelessWidget {
  const AuthPage({super.key, required this.top, required this.topHeight, required this.children, this.action});

  /// Pages after login have a back arrow and a title on the green part.
  AuthPage.titled(BuildContext context, {super.key, required String title, String? note, required this.children})
      : topHeight = note == null ? 150 : 178,
        action = null,
        top = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Transform.translate(offset: const Offset(-12, 0), child: const BackButton(color: Colors.white)),
          const Spacer(),
          Text(title, style: context.text.headlineMedium?.copyWith(color: Colors.white)),
          if (note != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(note, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodyMedium?.copyWith(color: mint))),
        ]);

  final Widget top;
  final double topHeight;
  final Widget? action; // in the top right corner
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Material(
          color: deep,
          child: LayoutBuilder(builder: (context, box) {
            final notch = MediaQuery.paddingOf(context).top, height = topHeight + notch;
            final side = ((box.maxWidth - 420) / 2).clamp(24.0, 900.0);
            return SingleChildScrollView(
              child: Stack(children: [
                Positioned(
                  right: side - 110, top: notch - 40,
                  child: CustomPaint(size: Size.square(topHeight + 90), painter: LogoMark(box: Colors.white.withValues(alpha: .05), top: Colors.white.withValues(alpha: .09))),
                ),
                Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Container(height: height, padding: EdgeInsets.fromLTRB(side, notch + 12, side, 24), child: top),
                  Container(
                    constraints: BoxConstraints(minHeight: (box.maxHeight - height).clamp(0, double.infinity)),
                    padding: EdgeInsets.fromLTRB(side, 28, side, 28 + MediaQuery.viewInsetsOf(context).bottom),
                    decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
                  ),
                ]),
                if (action != null) Positioned(right: 16, top: notch + 12, child: action!),
              ]),
            );
          }),
        ),
      );
}
