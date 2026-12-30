import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Brand blues that do not change with the theme.
abstract final class BrandColors {
  static const Color sky = Color(0xFF56C8F8);
  static const Color cyan = Color(0xFF15A0E8);
  static const Color blue = Color(0xFF1159ED);
  static const Color deep = Color(0xFF0225B3);
  static const Color night = Color(0xFF081634);
}

/// The Hopphat logo on white, for places with room to read it.
class CompanyLogo extends StatelessWidget {
  const CompanyLogo({super.key, this.height = 72});

  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: EdgeInsets.symmetric(
        horizontal: height * 0.2,
        vertical: height * 0.14,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(height * 0.24),
      ),
      child: Image.asset(
        'assets/images/hopphat_logo.png',
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        semanticLabel: 'Hopphat Technologies',
      ),
    );
  }
}

/// The H and swoosh of the logo, legible at icon size.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 36});

  final double size;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _BrandMarkPainter(
        letter: Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF6E9EFF)
            : BrandColors.blue,
      ),
    );
  }
}

/// The swoosh as a closed shape inside a 100 by 100 square.
Path _swoosh() => Path()
  ..moveTo(60, 5)
  ..cubicTo(18, -9, -7, 20, 5, 50)
  ..cubicTo(16, 78, 52, 105, 82, 94)
  ..cubicTo(96, 88, 100, 74, 95, 61)
  ..cubicTo(93, 77, 79, 84, 62, 78)
  ..cubicTo(38, 69, 17, 46, 19, 27)
  ..cubicTo(21, 11, 38, 1, 60, 5)
  ..close();

class _BrandMarkPainter extends CustomPainter {
  _BrandMarkPainter({required this.letter});

  final Color letter;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100);
    final stroke = Paint()
      ..color = letter
      ..style = PaintingStyle.stroke
      ..strokeWidth = 11
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawLine(const Offset(43, 24), const Offset(43, 58), stroke)
      ..drawLine(const Offset(77, 20), const Offset(77, 62), stroke)
      ..drawLine(const Offset(43, 42), const Offset(77, 42), stroke)
      ..drawPath(
        _swoosh(),
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[
              BrandColors.sky,
              BrandColors.cyan,
              Color(0xFF1547D8),
            ],
          ).createShader(const Rect.fromLTWH(0, 0, 100, 100)),
      );
  }

  @override
  bool shouldRepaint(_BrandMarkPainter old) => old.letter != letter;
}

/// Stands in for a remote screen we have no picture of yet: a desktop
/// wallpaper made from the swoosh, turned differently for every computer.
class ScreenWallpaper extends StatelessWidget {
  const ScreenWallpaper({super.key, required this.seed, this.child});

  final String seed;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    // String.hashCode may change between runs. This must not.
    final hash = seed.codeUnits.fold(7, (h, c) => (h * 31 + c) & 0xFFFFFF);
    return CustomPaint(
      painter: _WallpaperPainter(turn: hash * 137 % 360 * math.pi / 180),
      child: child,
    );
  }
}

class _WallpaperPainter extends CustomPainter {
  _WallpaperPainter({required this.turn});

  final double turn;

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    canvas
      ..save()
      ..clipRect(area)
      ..drawRect(area, Paint()..color = BrandColors.night)
      ..translate(size.width * 0.5, size.height * 0.5)
      ..rotate(turn);
    final reach = size.longestSide * 1.35;
    for (final (scale, color) in const <(double, Color)>[
      (1.0, Color(0xFF0B2766)),
      (0.72, Color(0xFF0F3FA8)),
      (0.46, Color(0xFF1A7FD6)),
    ]) {
      canvas
        ..save()
        ..scale(reach * scale / 100)
        ..translate(-50, -50)
        ..drawPath(_swoosh(), Paint()..color = color)
        ..restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WallpaperPainter old) => old.turn != turn;
}

/// The swoosh circling its [child] while something is on its way. Stands
/// still when the system asks for less motion or [active] is off.
class OrbitIndicator extends StatefulWidget {
  const OrbitIndicator({
    super.key,
    required this.child,
    this.size = 116,
    this.active = true,
    this.color,
  });

  final Widget child;
  final double size;
  final bool active;

  /// Overrides the brand colours, for example for an error.
  final Color? color;

  @override
  State<OrbitIndicator> createState() => _OrbitIndicatorState();
}

class _OrbitIndicatorState extends State<OrbitIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _turn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  void _sync() {
    if (widget.active && !MediaQuery.disableAnimationsOf(context)) {
      if (!_turn.isAnimating) _turn.repeat();
    } else {
      _turn.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(OrbitIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: widget.size,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          Positioned.fill(
            child: RotationTransition(
              turns: _turn,
              child: CustomPaint(
                painter: _OrbitPainter(
                  color: widget.color,
                  track: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
            ),
          ),
          widget.child,
        ],
      ),
    );
  }
}

class _OrbitPainter extends CustomPainter {
  _OrbitPainter({required this.color, required this.track});

  final Color? color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 5;
    canvas.drawCircle(
      centre,
      radius,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    if (color case final Color solid) {
      canvas.drawCircle(
        centre,
        radius,
        Paint()
          ..color = solid
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
      return;
    }

    // A crescent: thick in the middle and pointed at both ends.
    const sweep = math.pi * 1.15;
    const steps = 40;
    final outer = <Offset>[];
    final inner = <Offset>[];
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      final direction = Offset.fromDirection(t * sweep);
      final half = 0.4 + 4.2 * math.sin(math.pi * t);
      outer.add(centre + direction * (radius + half));
      inner.add(centre + direction * (radius - half));
    }
    canvas.drawPath(
      Path()..addPolygon(<Offset>[...outer, ...inner.reversed], true),
      Paint()
        ..shader = const SweepGradient(
          colors: <Color>[
            BrandColors.sky,
            BrandColors.cyan,
            BrandColors.blue,
            BrandColors.blue,
          ],
          stops: <double>[0, 0.25, 0.58, 1],
        ).createShader(Rect.fromCircle(center: centre, radius: radius)),
    );
  }

  @override
  bool shouldRepaint(_OrbitPainter old) =>
      old.color != color || old.track != track;
}
