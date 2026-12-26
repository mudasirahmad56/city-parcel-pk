import 'package:material_ui/material_ui.dart';

import 'config.dart';
import 'theme.dart';

/// A parcel box that is also a building with windows: a city and a parcel.
/// Drawn on a 100 x 100 grid.
class LogoMark extends CustomPainter {
  const LogoMark({this.box = accent, this.top = sun});
  final Color box, top;

  /// A point on the right side of the box. x and y go from 0 to 1.
  static Offset _right(double x, double y) => Offset(53 + 33 * x, 52.5 - 17.5 * x + 39.5 * y);
  static List<Offset> _part(double x, double y, double w, double h) => [_right(x, y), _right(x + w, y), _right(x + w, y + h), _right(x, y + h)];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.shortestSide / 100);
    canvas.drawPath(Path()..addPolygon(const [Offset(50, 9), Offset(86, 28), Offset(50, 47), Offset(14, 28)], true), Paint()..color = top);
    canvas.drawPath(Path()..addPolygon(const [Offset(14, 35), Offset(47, 52.5), Offset(47, 92), Offset(14, 74.5)], true), Paint()..color = box);
    final side = Path()..fillType = PathFillType.evenOdd..addPolygon(_part(0, 0, 1, 1), true);
    for (final x in [.2, .58]) {
      for (final y in [.2, .56]) {
        side.addPolygon(_part(x, y, .24, .22), true);
      }
    }
    canvas.drawPath(side, Paint()..color = box);
  }

  @override
  bool shouldRepaint(LogoMark old) => old.box != box || old.top != top;
}

class LogoLine extends StatelessWidget {
  const LogoLine({super.key, this.size = 28});
  final double size;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        CustomPaint(size: Size.square(size), painter: const LogoMark()),
        SizedBox(width: size * .3),
        Text(appName, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontSize: size * .8, letterSpacing: -.6)),
      ]);
}
