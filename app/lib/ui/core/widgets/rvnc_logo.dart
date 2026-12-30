import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Vector brand emblem matching the RVNC Viewer blue squircle app icon.
class RvncLogo extends StatelessWidget {
  const RvncLogo({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _RvncLogoPainter()),
    );
  }
}

class _RvncLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height);
    final rect = Rect.fromLTWH(0, 0, s, s);
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(s * 0.24));

    final bgPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[Color(0xFF289BFF), Color(0xFF177FE8)],
      ).createShader(rect);
    canvas.drawRRect(rrect, bgPaint);

    final stroke = s * 0.095;
    final rPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt
      ..strokeJoin = StrokeJoin.miter;

    final rx = s * 0.19;
    final topY = s * 0.275;
    final midY = s * 0.515;
    final bowlRight = s * 0.52;
    final bowlRadius = (midY - topY) / 2;

    // Stylized open-stem R bowl
    final rPath = Path()
      ..moveTo(rx, topY)
      ..lineTo(bowlRight - bowlRadius, topY)
      ..arcTo(
        Rect.fromCircle(
          center: Offset(bowlRight - bowlRadius, (topY + midY) / 2),
          radius: bowlRadius,
        ),
        -math.pi / 2,
        math.pi,
        false,
      )
      ..lineTo(rx, midY);
    canvas.drawPath(rPath, rPaint);

    // Diagonal R leg
    canvas.drawLine(
      Offset(s * 0.42, midY),
      Offset(s * 0.535, s * 0.76),
      rPaint,
    );

    // Vertical V - n - c lettering on right
    final vStroke = s * 0.04;
    final vPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = vStroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final vxL = s * 0.66;
    final vxR = s * 0.81;
    final vxM = (vxL + vxR) / 2;

    // V
    final vPath = Path()
      ..moveTo(vxL, s * 0.23)
      ..lineTo(vxM, s * 0.36)
      ..lineTo(vxR, s * 0.23);
    canvas.drawPath(vPath, vPaint);

    // n
    final nArchR = (vxR - vxL) / 2;
    final nPath = Path()
      ..moveTo(vxL, s * 0.56)
      ..lineTo(vxL, s * 0.49)
      ..arcTo(
        Rect.fromCircle(center: Offset(vxM, s * 0.49), radius: nArchR),
        math.pi,
        math.pi,
        false,
      )
      ..lineTo(vxR, s * 0.56);
    canvas.drawPath(nPath, vPaint);

    // c
    final cRect = Rect.fromLTRB(vxL, s * 0.63, vxR, s * 0.76);
    canvas.drawArc(cRect, 0.75, math.pi * 1.52, false, vPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
