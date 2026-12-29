import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import 'theme.dart';

/// Lo que se está contando: que no hay nada, que se está haciendo algo o que se
/// está pensando (la IA).
enum StateMood { empty, working, thinking }

/// Los morados de la mascota, de lo más hondo a la luz.
abstract final class _P {
  static const deep = Color(0xFF140A26);
  static const mid = Color(0xFF3B1F73);
  static const body = Color(0xFF5B3BB8);
  static const glow = Color(0xFF7B5CE0);
  static const light = Color(0xFFB7A2FF);
  static const paper = Color(0xFFEDE7FF);
  static const cheek = Color(0xFFE08BD6);
}

/// La mascota de pnote: una notita morada con la esquina doblada, ojos, bracitos
/// y pies. Vacío: respira, parpadea, mira a los lados y saluda de vez en cuando.
/// Haciendo algo: escribe con un lápiz y saltan chispas. Pensando: mano en la
/// barbilla, ojos arriba y un bocadillo con puntos que laten.
///
/// Sin animación si el sistema la pide reducida, y en las pruebas (que esperan a
/// que todo se pare).
class Mascot extends StatefulWidget {
  const Mascot({
    super.key,
    this.mood = StateMood.empty,
    this.size = 128,
    this.at,
  });
  final StateMood mood;
  final double size;

  /// Un instante fijo del ciclo (0…6 s), sin animar: para capturas.
  final double? at;

  /// En `flutter test` no se anima: una animación sin fin no deja «asentarse» la
  /// pantalla.
  static final bool animate =
      kIsWeb || !Platform.environment.containsKey('FLUTTER_TEST');

  @override
  State<Mascot> createState() => _MascotState();
}

class _MascotState extends State<Mascot> with SingleTickerProviderStateMixin {
  // Un ciclo de 6 s: lo que pasa de vez en cuando (saludar, parpadear) cae en él.
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still =
        widget.at != null ||
        MediaQuery.disableAnimationsOf(context) ||
        !Mascot.animate;
    if (still) {
      _c.stop();
      // Una pose quieta con los ojos abiertos (o la pedida).
      _c.value = (widget.at ?? 1.8) / 6;
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) =>
              CustomPaint(painter: _MascotPainter(_c.value * 6, widget.mood)),
        ),
      ),
    );
  }
}

/// Lo que sube la mascota al respirar (en centésimas del tamaño).
double _bob(double sec) => 2.2 * math.sin(sec * 2 * math.pi / 3);

class _MascotPainter extends CustomPainter {
  _MascotPainter(this.sec, this.mood);
  final double sec; // 0…6
  final StateMood mood;

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.shortestSide / 100; // se dibuja en una caja de 100 × 100
    canvas.save();
    canvas.scale(u);

    final bob = _bob(sec) * (mood == StateMood.working ? 0.5 : 1);
    // Escribiendo se balancea un poco; pensando, se ladea.
    final tilt = switch (mood) {
      StateMood.working => 0.04 * math.sin(sec * 2 * math.pi * 1.5),
      StateMood.thinking => -0.06,
      StateMood.empty => 0.0,
    };

    // Halo morado detrás.
    canvas.drawCircle(
      const Offset(50, 56),
      40,
      Paint()
        ..shader =
            RadialGradient(
              colors: [
                _P.glow.withValues(alpha: 0.35),
                _P.deep.withValues(alpha: 0),
              ],
            ).createShader(
              Rect.fromCircle(center: const Offset(50, 56), radius: 40),
            )
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );

    // Sombra en el suelo: más pequeña cuando sube.
    canvas.drawOval(
      Rect.fromCenter(
        center: const Offset(50, 92),
        width: 38 - bob * 2,
        height: 5,
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.55),
    );

    // Pies.
    final foot = Paint()..color = _P.mid;
    for (final x in [41.0, 59.0]) {
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, 88), width: 11, height: 6),
        foot,
      );
    }

    canvas.save();
    canvas.translate(50, 84 - bob);
    canvas.rotate(tilt);
    canvas.translate(-50, -84);

    _arms(canvas, behind: true);
    _body(canvas);
    _face(canvas);
    _arms(canvas, behind: false);

    canvas.restore();

    switch (mood) {
      case StateMood.working:
        _sparkles(canvas);
      case StateMood.thinking:
        _bubble(canvas, bob);
      case StateMood.empty:
        break;
    }
    canvas.restore();
  }

  // La nota: un cuadrado redondeado con la esquina de arriba a la derecha doblada.
  void _body(Canvas canvas) {
    const l = 24.0, t = 34.0, r = 76.0, b = 84.0, rad = 12.0, fold = 13.0;
    final path = Path()
      ..moveTo(l + rad, t)
      ..lineTo(r - fold, t)
      ..lineTo(r, t + fold)
      ..lineTo(r, b - rad)
      ..quadraticBezierTo(r, b, r - rad, b)
      ..lineTo(l + rad, b)
      ..quadraticBezierTo(l, b, l, b - rad)
      ..lineTo(l, t + rad)
      ..quadraticBezierTo(l, t, l + rad, t)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_P.glow, _P.body, _P.mid],
        ).createShader(const Rect.fromLTRB(l, t, r, b)),
    );
    // Brillo en el borde de arriba.
    canvas.drawLine(
      const Offset(l + rad, t + 1.2),
      const Offset(r - fold - 1, t + 1.2),
      Paint()
        ..color = _P.light.withValues(alpha: 0.45)
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round,
    );
    // La esquina doblada, más clara.
    canvas.drawPath(
      Path()
        ..moveTo(r - fold, t)
        ..lineTo(r - fold, t + fold - 2)
        ..quadraticBezierTo(r - fold, t + fold, r - fold + 2, t + fold)
        ..lineTo(r, t + fold)
        ..close(),
      Paint()..color = _P.light.withValues(alpha: 0.85),
    );
    // Renglones de nota en la tripa.
    final line = Paint()
      ..color = _P.deep.withValues(alpha: 0.28)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    for (final y in [70.0, 76.0]) {
      canvas.drawLine(Offset(l + 9, y), Offset(r - 9, y), line);
    }
  }

  void _face(Canvas canvas) {
    // Parpadea un instante dos veces por ciclo.
    final blink = _pulse(sec, 1.9, 0.14) + _pulse(sec, 4.6, 0.14);
    final open = 1 - blink.clamp(0.0, 1.0);
    // Hacia dónde mira.
    final look = switch (mood) {
      StateMood.thinking => const Offset(1.4, -1.8),
      StateMood.working => const Offset(1.2, 1.6), // al lápiz
      StateMood.empty => Offset(1.6 * math.sin(sec * 2 * math.pi / 6), 0),
    };
    for (final x in [41.0, 59.0]) {
      final eye = Rect.fromCenter(
        center: Offset(x, 52),
        width: 12,
        height: 13 * open + 1,
      );
      canvas.drawOval(eye, Paint()..color = _P.paper);
      if (open > 0.3) {
        canvas.drawCircle(
          Offset(x, 52) + look * 1.4,
          3.4,
          Paint()..color = _P.deep,
        );
        canvas.drawCircle(
          Offset(x, 52) + look * 1.4 + const Offset(-1.2, -1.3),
          1.1,
          Paint()..color = Colors.white,
        );
      }
    }
    // Mofletes.
    final cheek = Paint()..color = _P.cheek.withValues(alpha: 0.35);
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(33, 60), width: 7, height: 4),
      cheek,
    );
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(67, 60), width: 7, height: 4),
      cheek,
    );
    // Boca.
    final mouth = Paint()
      ..color = _P.deep
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    switch (mood) {
      case StateMood.empty:
        canvas.drawArc(
          Rect.fromCenter(center: const Offset(50, 60), width: 9, height: 6),
          0.2,
          math.pi - 0.4,
          false,
          mouth,
        );
      case StateMood.working:
        // Concentrada: la lengua asoma.
        canvas.drawLine(const Offset(46, 62), const Offset(54, 62), mouth);
        canvas.drawOval(
          Rect.fromCenter(
            center: const Offset(53, 63.6),
            width: 3.4,
            height: 3,
          ),
          Paint()..color = _P.cheek,
        );
      case StateMood.thinking:
        canvas.drawPath(
          Path()
            ..moveTo(46, 62.5)
            ..quadraticBezierTo(50, 60.5, 54, 62),
          mouth,
        );
    }
  }

  void _arms(Canvas canvas, {required bool behind}) {
    final arm = Paint()
      ..color = _P.body
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.2
      ..strokeCap = StrokeCap.round;
    final hand = Paint()..color = _P.glow;
    void limb(Offset from, Offset to) {
      canvas.drawLine(from, to, arm);
      canvas.drawCircle(to, 3, hand);
    }

    switch (mood) {
      case StateMood.empty:
        if (behind) return;
        limb(const Offset(25, 64), const Offset(17, 74));
        // Saluda en el segundo 3 del ciclo, durante 1,6 s.
        final w = _window(sec, 3, 1.6);
        if (w > 0) {
          final swing = math.sin(sec * 2 * math.pi * 2.5) * 0.45;
          final ang = -math.pi / 2.6 + swing;
          final up = Offset.lerp(
            const Offset(83, 74),
            const Offset(75, 64) + Offset(math.cos(ang), math.sin(ang)) * 15,
            w,
          )!;
          limb(const Offset(75, 64), up);
        } else {
          limb(const Offset(75, 64), const Offset(83, 74));
        }
      case StateMood.working:
        if (behind) return;
        limb(const Offset(25, 64), const Offset(18, 73));
        // Escribe: la mano va y viene delante de la tripa, con el lápiz.
        final x = 60 + 7 * math.sin(sec * 2 * math.pi * 2);
        final y = 77 + 1.5 * math.cos(sec * 2 * math.pi * 4);
        final h = Offset(x, y);
        limb(const Offset(75, 64), h);
        _pencil(canvas, h);
      case StateMood.thinking:
        if (behind) return;
        limb(const Offset(25, 64), const Offset(18, 74));
        // Mano a la barbilla, con un golpecito de vez en cuando.
        final tap = 1.2 * _pulse(sec, 2.2, 0.3) + 1.2 * _pulse(sec, 2.7, 0.3);
        limb(const Offset(75, 64), Offset(57, 67 - tap));
    }
  }

  void _pencil(Canvas canvas, Offset hand) {
    canvas.save();
    canvas.translate(hand.dx, hand.dy);
    canvas.rotate(0.6);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-1.8, -12, 3.6, 12),
        const Radius.circular(1),
      ),
      Paint()..color = _P.paper,
    );
    canvas.drawPath(
      Path()
        ..moveTo(-1.8, 0)
        ..lineTo(1.8, 0)
        ..lineTo(0, 3.6)
        ..close(),
      Paint()..color = _P.deep,
    );
    canvas.restore();
  }

  // Chispas que salen y se apagan alrededor mientras escribe.
  void _sparkles(Canvas canvas) {
    const spots = [Offset(84, 40), Offset(15, 46), Offset(88, 60)];
    for (var i = 0; i < spots.length; i++) {
      final p = ((sec / 1.2) + i / spots.length) % 1;
      final a = math.sin(p * math.pi);
      final c = spots[i] + Offset(0, -4 * p);
      final r = 1.5 + 2.5 * a;
      final paint = Paint()
        ..color = _P.light.withValues(alpha: a * 0.9)
        ..strokeWidth = 1.3
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(c - Offset(r, 0), c + Offset(r, 0), paint);
      canvas.drawLine(c - Offset(0, r), c + Offset(0, r), paint);
    }
  }

  // Bocadillo de pensamiento arriba a la derecha, con tres puntos que laten.
  void _bubble(Canvas canvas, double bob) {
    final fill = Paint()..color = _P.paper.withValues(alpha: 0.92);
    final lift = Offset(0, -bob * 0.6);
    canvas.drawCircle(const Offset(76, 30) + lift, 2, fill);
    canvas.drawCircle(const Offset(81, 23) + lift, 3, fill);
    final rect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: const Offset(84, 11) + lift,
        width: 28,
        height: 15,
      ),
      const Radius.circular(8),
    );
    canvas.drawRRect(rect, fill);
    for (var i = 0; i < 3; i++) {
      final p = (math.sin(sec * 2 * math.pi * 1.2 - i * 0.9) + 1) / 2;
      canvas.drawCircle(
        Offset(77 + i * 7.0, 11) + lift,
        1.6 + 0.9 * p,
        Paint()..color = _P.body.withValues(alpha: 0.45 + 0.55 * p),
      );
    }
  }

  @override
  bool shouldRepaint(_MascotPainter old) => old.sec != sec || old.mood != mood;
}

/// 0→1→0 en un instante de [length] segundos que empieza en [at].
double _pulse(double sec, double at, double length) {
  final x = (sec - at) / length;
  if (x < 0 || x > 1) return 0;
  return math.sin(x * math.pi);
}

/// 0→1 al empezar, 1 en medio y 1→0 al acabar: una ventana de [length] s.
double _window(double sec, double at, double length) {
  final x = (sec - at) / length;
  if (x < 0 || x > 1) return 0;
  return (math.min(x, 1 - x) * 5).clamp(0.0, 1.0);
}

/// Un estado a pantalla (vacío, cargando, pensando): la mascota y el mensaje,
/// centrados y con una entrada suave. Ocupa lo que le den: para centrarlo en el
/// hueco que queda, va dentro de un `SliverFillRemaining` o un `Expanded`, o con
/// [minHeight].
class StateView extends StatelessWidget {
  const StateView({
    super.key,
    required this.title,
    this.subtitle,
    this.mood = StateMood.empty,
    this.minHeight = 0,
  });
  final String title;
  final String? subtitle;
  final StateMood mood;
  final double minHeight;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(minHeight: minHeight),
    child: Center(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Mascot.animate
            ? const Duration(milliseconds: 600)
            : Duration.zero,
        curve: Curves.easeOutBack,
        builder: (context, v, child) => Opacity(
          opacity: v.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, 16 * (1 - v)),
            child: child,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Mascot(mood: mood),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  color: C.text2,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: Text(
                    subtitle!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      color: C.muted,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}
