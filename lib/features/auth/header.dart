import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';

class SportHeader extends StatelessWidget {
  const SportHeader({super.key});
  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light,
    child: ColoredBox(
      color: navy,
      child: SafeArea(
        bottom: false,
        child: ClipRect(
          child: Stack(
            children: [
              Positioned(
                right: -88,
                top: 53,
                child: Transform.rotate(
                  angle: -.42,
                  child: CustomPaint(
                    size: const Size(235, 166),
                    painter: _FieldPainter(),
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(24, 20, 20, 60),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Brand(dark: true),
                    SizedBox(height: 24),
                    Text(
                      'Canchas y',
                      style: TextStyle(
                        fontSize: 35,
                        height: 1.06,
                        letterSpacing: -1.4,
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'convocatorias',
                      style: TextStyle(
                        fontSize: 35,
                        height: 1.06,
                        letterSpacing: -1.5,
                        color: lime,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _FieldPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(15)),
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xff287b70), Color(0xff104a54)],
        ).createShader(rect),
    );
    final lines = Paint()
      ..color = const Color(0x75bcf6da)
      ..style = PaintingStyle.stroke;
    canvas.drawRect(rect.deflate(14), lines);
    canvas.drawLine(
      Offset(rect.center.dx, 14),
      Offset(rect.center.dx, rect.bottom - 14),
      lines,
    );
    canvas.drawCircle(rect.center, 26, lines);
    canvas.drawRect(const Rect.fromLTWH(14, 47, 29, 72), lines);
  }

  @override
  bool shouldRepaint(_FieldPainter oldDelegate) => false;
}
