part of 'entry_screen.dart';

// The two plumes start at the outer letters. Coordinates are measured in the
// 393-point illustration, using the same Manrope weight and tracking as _Heading.
// The real Text widgets own the layout, copy and accessibility label throughout.
const _letterX = <double>[
  42.29,
  66.64,
  86.31,
  112.98,
  136.95,
  166.03,
  187.83,
  211.85,
  231.31,
  262.37,
  287.95,
  303.92,
  313.75,
  330.26,
  349.94,
];

double _scatter(double seed) {
  final n = math.sin(seed * 13.8245 + 43.37) * 5421.651;
  return n - n.floor();
}

double _inward(double x) => 1 - _unit((x - 196).abs(), 0, 155);

final _settleTimes = List<double>.generate(
  _letterX.length,
  (i) => 1.277 + .287 * _inward(_letterX[i]) + .022 * _scatter(38.0 + i),
  growable: false,
);

double _resolved(int i, double t) =>
    _smooth(t, _settleTimes[i] - .033, _settleTimes[i] + .048);

Widget _infinityReveal(double t, Widget words) {
  if (t >= 1.61) return words;
  if (t < 1.24) return Opacity(opacity: 0, child: words);
  return ShaderMask(
    blendMode: BlendMode.dstIn,
    shaderCallback: (bounds) => LinearGradient(
      stops: [for (final x in _letterX) (x - 28) / 329],
      colors: [
        for (var i = 0; i < _letterX.length; i++)
          Colors.white.withValues(alpha: _resolved(i, t)),
      ],
    ).createShader(bounds),
    child: words,
  );
}

// One cropped texture supplies the transparent fluid simulation and dust.
// It mounts on a confirmed empty entry only. Its first tile is clear, giving
// the decoder almost a second before the ribbons reach the title. All motion
// follows the entry clock, with no second ticker or delayed callbacks.
class _InfinityMist extends StatefulWidget {
  const _InfinityMist(this.seconds);

  final double seconds;

  @override
  State<_InfinityMist> createState() => _InfinityMistState();
}

class _InfinityMistState extends State<_InfinityMist> {
  final _letters = <(String, Color), TextPainter>{};

  @override
  void dispose() {
    for (final glyph in _letters.values) {
      glyph.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.seconds;
    final tile = ((t * 60).round() - 57).clamp(0, 47).toInt();
    return SizedBox(
      key: const ValueKey('infinity-mist'),
      width: 393,
      height: 144,
      child: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.hardEdge,
        children: [
          Positioned(
            left: -393.0 * (tile % 6),
            top: -144.0 * (tile ~/ 6),
            width: 2358,
            height: 1152,
            child: Image.asset(
              'assets/entry/infinity-vapor.png',
              fit: BoxFit.fill,
              filterQuality: FilterQuality.low,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
          if (t >= 1 && t < 1.62)
            CustomPaint(
              key: const ValueKey('infinity-symbols'),
              painter: _InfinitySymbols(t, _letters),
            ),
        ],
      ),
    );
  }
}

// Characters are deterministic decoration. Their source contains no input,
// wallet state or recovery material. Cache only the few glyphs being reused.
class _InfinitySymbols extends CustomPainter {
  const _InfinitySymbols(this.t, this.cache);

  final double t;
  final Map<(String, Color), TextPainter> cache;
  static const _symbols = '01<>+{}[]:;0x7*#~/%=F13B01<>4|07';

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(0, -104);
    for (var i = 0; i < _letterX.length; i++) {
      final x = _letterX[i];
      final start = 1.004 + .22 * _inward(x);
      final time = _unit(t, start, _settleTimes[i]);
      final alpha = .94 * _smooth(time, 0, .28) * (1 - _resolved(i, t));
      if (alpha < .006) continue;
      final seed = 3.0 * i;
      final step = (t * 18 + _scatter(seed * 6) * .96).floor();
      final sample = _scatter(129 + seed * 4.03 + step * 23.7);
      final slim = i == 11 || i == 12;
      final symbol = slim && time > .38
          ? '1!|[]'[(i + (t * 16).floor()) % 5]
          : _symbols[(sample * _symbols.length).floor()];
      final base = time < .38
          ? (x > 196 ? const Color(0xff087fb8) : const Color(0xff3465fb))
          : (i < 9 ? const Color(0xff102f6e) : _cobalt);
      // Quantise opacity for cache reuse. The glyphs draw directly into the
      // scene so the renderer never needs an offscreen layer per character.
      final ink = base.withValues(alpha: (alpha * 32).round() / 32);
      final painter = cache.putIfAbsent(
        (symbol, ink),
        () => TextPainter(
          text: TextSpan(
            text: symbol,
            style: TextStyle(fontFamily: 'DMMono', fontSize: 36, color: ink),
          ),
          textDirection: TextDirection.ltr,
        )..layout(),
      );
      final k = _scatter(311.0 + i);
      final theta = 2 * math.pi * (.907 * time + k);
      final orbit = 1 - _smooth(time, .15, .948);
      final left = 1 - _unit(time, 0, .94);
      final travel = left * left * left;
      final dx =
          x +
          ((x < 196 ? 41 : 351) - x) * travel +
          math.cos(theta) * orbit * 13;
      final dy =
          168.5 +
          (i.isOdd ? -1 : 1) *
              (8 + 8 * _scatter(8.0 * i + 7)) *
              orbit *
              math.sin(theta) +
          10 * travel;
      final scale =
          .875 *
          (1 - .32 * travel) *
          (1 + .076 * math.sin((t - start) * 23 + i));
      canvas.save();
      canvas.translate(dx, dy);
      canvas.rotate((.45 * math.sin(theta) + (k - .5) * .733) * orbit);
      canvas.scale(scale * (slim ? .82 : 1.0), scale);
      final offset = Offset(-painter.width / 2, -painter.height / 2);
      painter.paint(canvas, offset);
      canvas.restore();
    }
    // The final glint lands on the live gold full stop.
    final glow = _smooth(t, 1.436, 1.498) * (1 - _smooth(t, 1.498, 1.618));
    if (glow > 0) {
      canvas.translate(360.65, 179.7);
      canvas.rotate(-.71 + (t - 1.498) * 3.8);
      final light = Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: glow),
            const Color(0xffffcf4b).withValues(alpha: .44 * glow),
            const Color(0x00ffcf4b),
          ],
        ).createShader(const Rect.fromLTRB(-17, -17, 17, 17));
      canvas.drawCircle(Offset.zero, 17, light);
      for (var i = 0; i < 2; i++) {
        canvas.save();
        canvas.scale(1, .075);
        canvas.drawCircle(Offset.zero, 13, light);
        canvas.restore();
        canvas.rotate(math.pi / 2);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_InfinitySymbols old) => old.t != t;
}
