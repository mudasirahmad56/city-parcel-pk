import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../data/store.dart';
import '../logo.dart';
import '../theme.dart';
import '../widgets.dart';

/// The space that the green top of the welcome page takes. The opening ends exactly there.
const welcomeTop = 232.0;

/// The big logo with the name below it, for dark green.
/// [intro] goes from 0 to 1 while the app opens: the parcel jumps once and the name appears.
class LogoBlock extends StatelessWidget {
  const LogoBlock({super.key, this.intro = 1});
  final double intro;
  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        Transform.translate(offset: Offset(0, -20 * sin(pi * intro)), child: const CustomPaint(size: Size.square(84), painter: LogoMark(box: Colors.white))),
        const SizedBox(height: 12),
        Opacity(
          opacity: intro,
          child: Transform.translate(offset: Offset(0, 10 * (1 - intro)), child: Text(appName, style: context.text.headlineMedium?.copyWith(color: Colors.white))),
        ),
        const SizedBox(height: 12),
      ]);
}

/// Shows the logo while the app loads. Then the logo moves up and [page] appears below it.
class Opening extends StatefulWidget {
  const Opening({super.key, required this.load, required this.page});
  final Future<Store> load;
  final Widget Function(Store) page;
  @override
  State<Opening> createState() => _OpeningState();
}

class _OpeningState extends State<Opening> with TickerProviderStateMixin {
  late final logoIn = AnimationController(vsync: this, duration: const Duration(milliseconds: 650));
  late final moveUp = AnimationController(vsync: this, duration: const Duration(milliseconds: 750));
  Store? store;
  bool slow = false, done = false;
  Timer? slowTimer;

  @override
  void initState() {
    super.initState();
    slowTimer = Timer(const Duration(seconds: 2), () => setState(() => slow = true));
    _open();
  }

  Future<void> _open() async {
    // The logo shows at least until its own animation is over, also when loading is faster.
    final (s, _) = await (widget.load, logoIn.forward().orCancel.catchError((_) {})).wait;
    slowTimer?.cancel();
    if (!mounted) return;
    setState(() {
      store = s;
      slow = false;
    });
    await WidgetsBinding.instance.endOfFrame; // first draw the page, then move
    if (!mounted) return;
    if (!MediaQuery.disableAnimationsOf(context)) await moveUp.forward().orCancel.catchError((_) {});
    if (mounted) setState(() => done = true);
  }

  @override
  void dispose() {
    slowTimer?.cancel();
    logoIn.dispose();
    moveUp.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        if (store case final s?) KeyedSubtree(key: const ValueKey('page'), child: widget.page(s)),
        if (!done)
          Positioned.fill(
            key: const ValueKey('green'),
            child: AnnotatedRegion<SystemUiOverlayStyle>(value: SystemUiOverlayStyle.light, child: Material(type: MaterialType.transparency, child: LayoutBuilder(builder: _green))),
          ),
      ]);

  Widget _green(BuildContext context, BoxConstraints box) => AnimatedBuilder(
        animation: Listenable.merge([logoIn, moveUp]),
        builder: (context, _) {
          final up = Curves.easeInOutCubic.transform(moveUp.value);
          // Someone who is logged in goes straight to their page, so the green leaves the screen completely.
          final toLogin = store?.me == null;
          final end = toLogin ? welcomeTop + MediaQuery.paddingOf(context).top : 0.0;
          final rail = toLogin && box.maxWidth >= 840 ? 93.0 * up : 0.0; // the menu on the left on a wide screen
          return Stack(children: [
            // Nobody can tap the page before the green is away.
            const Positioned.fill(child: AbsorbPointer(child: SizedBox.expand())),
            Positioned(
              left: rail, right: 0, top: 0, height: box.maxHeight + (end - box.maxHeight) * up,
              child: ClipRect(
                child: ColoredBox(
                  color: deep,
                  child: OverflowBox(
                    minHeight: 0, maxHeight: double.infinity, alignment: Alignment.lerp(Alignment.center, Alignment.bottomCenter, up)!,
                    child: Padding(
                      padding: EdgeInsets.only(bottom: 24 * up),
                      child: LogoBlock(intro: Curves.easeOut.transform(logoIn.value)),
                    ),
                  ),
                ),
              ),
            ),
            if (slow)
              const Positioned(
                left: 0, right: 0, bottom: 72,
                child: Center(child: SizedBox.square(dimension: 26, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))),
              ),
          ]);
        },
      );
}
