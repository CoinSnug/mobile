import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:coinsnug_btc/wallet_material.dart';

/// B4 artwork. The fixed face and key are the two layers of the design,
/// exported at 4×. The underlying button owns the label and all actions.
class PearlKey extends StatelessWidget {
  const PearlKey(this.turn, {super.key});

  final Animation<double> turn;
  static const face = AssetImage('assets/entry/touch.png');
  static const keyArt = AssetImage('assets/entry/pearl-key.png');

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: ExcludeSemantics(
      child: SizedBox.square(
        dimension: 100,
        child: AnimatedBuilder(
          animation: turn,
          child: const Image(
            image: keyArt,
            filterQuality: FilterQuality.medium,
          ),
          builder: (context, keyImage) {
            final t = turn.value;
            final progress = t * t * (3 - 2 * t);
            final angle = t == 1 ? 0.0 : -.145 * math.sin(math.pi * progress);
            return CustomPaint(
              foregroundPainter: _PearlLight(progress),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const Image(image: face, filterQuality: FilterQuality.medium),
                  Transform.rotate(
                    key: const ValueKey('pearl-key-turn'),
                    angle: angle,
                    origin: const Offset(-.85, -.5),
                    child: keyImage,
                  ),
                ],
              ),
            );
          },
        ),
      ),
    ),
  );
}

class _PearlLight extends CustomPainter {
  const _PearlLight(this.progress);
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.save();
    canvas.rotate(2 * math.pi * progress);
    canvas.drawArc(
      Rect.fromCircle(center: Offset.zero, radius: 33.2),
      -2.69,
      1.88,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.73
        ..strokeCap = StrokeCap.round
        ..shader = ui.Gradient.linear(
          const Offset(-30, 0),
          const Offset(25, 0),
          const [
            Color(0xfff49a15),
            Color(0xffffce44),
            Color(0xffffd467),
            Color(0xffffad12),
          ],
          const [0, 1 / 3, 2 / 3, 1],
        ),
    );
    canvas.restore();
    if (progress > 0 && progress < 1) {
      canvas.rotate(.48);
      final x = (2 * progress - 1) * 60.2;
      final light = Colors.white.withValues(
        alpha: .33 * math.pow(math.sin(math.pi * progress), .6),
      );
      canvas.drawCircle(
        Offset.zero,
        35,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(x - 22, 0),
            Offset(x + 22, 0),
            [const Color(0x00ffffff), light, const Color(0x00ffffff)],
            const [0, .5, 1],
          ),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PearlLight old) => progress != old.progress;
}
