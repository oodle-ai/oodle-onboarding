// Static illustrations, drawn with a CustomPainter. They are the same
// drawings as the SVGs of the React Native demo. Replay records them as
// images, so they hold no data.
import 'package:material_ui/material_ui.dart';

Paint _fill(int color) => Paint()..color = Color(color);
Paint _stroke(int color, double width) => Paint()
  ..color = Color(color)
  ..style = PaintingStyle.stroke
  ..strokeWidth = width;

Path _poly(List<double> xy) {
  final path = Path()..moveTo(xy[0], xy[1]);
  for (var i = 2; i < xy.length; i += 2) {
    path.lineTo(xy[i], xy[i + 1]);
  }
  return path..close();
}

void _lines(Canvas canvas, List<List<double>> segments, Paint paint) {
  for (final s in segments) {
    canvas.drawLine(Offset(s[0], s[1]), Offset(s[2], s[3]), paint);
  }
}

class _TruckPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 200, size.height / 140);
    canvas.drawCircle(const Offset(103, 70), 61, _fill(0xff30634e));
    _lines(canvas, [
      [15, 113, 188, 113],
      [30, 124, 164, 124],
    ], _stroke(0xff62856a, 2));
    canvas.drawPath(
      _poly([31, 52, 120, 52, 110, 94, 40, 94]),
      _fill(0xffd4ef91),
    );
    _lines(canvas, [
      [44, 58, 50, 87],
      [62, 58, 67, 87],
      [80, 58, 84, 87],
      [98, 58, 101, 87],
    ], _stroke(0xff92b86e, 3));
    canvas.drawPath(
      _poly([117, 70, 150, 70, 172, 88, 172, 106, 111, 106]),
      _fill(0xfff5f7ed),
    );
    canvas.drawPath(
      _poly([130, 76, 147, 76, 160, 88, 130, 88]),
      _fill(0xff2e6752),
    );
    canvas.drawRect(const Rect.fromLTRB(30, 98, 174, 107), _fill(0xff9cba82));
    for (final x in [60.0, 149.0]) {
      canvas.drawCircle(Offset(x, 108), 13, _fill(0xff153f32));
      canvas.drawCircle(Offset(x, 108), 6, _fill(0xffe4ebd4));
    }
    _lines(canvas, [
      [157, 38, 157, 22],
      [149, 30, 165, 30],
      [34, 33, 34, 23],
      [29, 28, 39, 28],
    ], _stroke(0xffd4ef91, 2));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class TruckArt extends StatelessWidget {
  const TruckArt({super.key});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(size: const Size(166, 116), painter: _TruckPainter()),
  );
}

class _RoutePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 340;
    final sy = size.height / 145;
    canvas.save();
    canvas.scale(sx, sy);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 340, 145),
        const Radius.circular(15),
      ),
      _fill(0xffe9eedf),
    );
    _lines(canvas, [
      [0, 40, 340, 40],
      [0, 90, 340, 90],
      [65, 0, 65, 145],
      [160, 0, 160, 145],
      [265, 0, 265, 145],
    ], _stroke(0xfffafbf6, 14));
    _lines(canvas, [
      [0, 128, 340, 12],
    ], _stroke(0xffc9dcd4, 22));
    final route = [
      [40.0, 113.0, 65.0, 113.0],
      [65.0, 113.0, 65.0, 40.0],
      [65.0, 40.0, 160.0, 40.0],
      [160.0, 40.0, 160.0, 90.0],
      [160.0, 90.0, 266.0, 90.0],
      [266.0, 90.0, 266.0, 34.0],
    ];
    final dash = _stroke(0xff51836b, 4);
    for (final s in route) {
      final start = Offset(s[0], s[1]);
      final end = Offset(s[2], s[3]);
      final length = (end - start).distance;
      final unit = (end - start) / length;
      for (var d = 0.0; d < length; d += 10) {
        final to = d + 6 > length ? length : d + 6;
        canvas.drawLine(start + unit * d, start + unit * to, dash);
      }
    }
    canvas.restore();
    // The stop numbers keep their size when the width changes.
    final stops = [(65.0, 40.0, '1'), (160.0, 90.0, '2'), (266.0, 34.0, '3')];
    for (final (x, y, number) in stops) {
      final center = Offset(x * sx, y * sy);
      canvas.drawCircle(center, 14, _fill(0xff205b46));
      canvas.drawCircle(center, 14, _stroke(0xffffffff, 3));
      final text = TextPainter(
        text: TextSpan(
          text: number,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(canvas, center - Offset(text.width / 2, text.height / 2));
    }
    final start = Offset(40 * sx, 113 * sy);
    canvas.drawCircle(start, 7, _fill(0xffcfeb93));
    canvas.drawCircle(start, 7, _stroke(0xff205b46, 3));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class RouteArt extends StatelessWidget {
  const RouteArt({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    label:
        'Illustrated route overview. Use the stop list for actual locations.',
    child: SizedBox(
      height: 145,
      width: double.infinity,
      child: CustomPaint(painter: _RoutePainter()),
    ),
  );
}
