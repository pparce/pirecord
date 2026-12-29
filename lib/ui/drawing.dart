import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/notes.dart';
import 'icons.dart';
import 'scope.dart';
import 'theme.dart';

/// Un trazo a mano. Las coordenadas y el grosor van en fracciones del ancho del
/// lienzo, así que el dibujo se ve igual (y nítido) a cualquier tamaño.
class Stroke {
  const Stroke(this.color, this.width, this.points);
  final Color color;
  final double width;
  final List<Offset> points;

  /// `{"c": color ARGB, "w": grosor, "p": [x0, y0, x1, y1, …]}`, con 4 decimales.
  Map<String, Object?> toJson() => {
    'c': color.toARGB32(),
    'w': _r(width),
    'p': [
      for (final p in points) ...[_r(p.dx), _r(p.dy)],
    ],
  };

  static double _r(double v) => (v * 10000).roundToDouble() / 10000;

  static Stroke? fromJson(Object? j) {
    if (j is! Map) return null;
    final p = (j['p'] as List?) ?? const [];
    return Stroke(
      Color((j['c'] as num?)?.toInt() ?? 0xFFF2F3F5),
      (j['w'] as num?)?.toDouble() ?? 0.01,
      [
        for (var i = 0; i + 1 < p.length; i += 2)
          Offset((p[i] as num).toDouble(), (p[i + 1] as num).toDouble()),
      ],
    );
  }

  static List<Stroke> listOf(Block b) => [
    for (final j in b.strokes) ?Stroke.fromJson(j),
  ];
}

/// Pinta [strokes] escalados al ancho del lienzo.
class DrawingPainter extends CustomPainter {
  const DrawingPainter(this.strokes);
  final List<Stroke> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    for (final s in strokes) {
      final paint = Paint()
        ..color = s.color
        ..strokeWidth = math.max(1, s.width * w)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      final pts = s.points;
      if (pts.isEmpty) continue;
      if (pts.length == 1) {
        canvas.drawCircle(
          pts.first * w,
          paint.strokeWidth / 2,
          paint..style = PaintingStyle.fill,
        );
        continue;
      }
      // Curvas suaves por los puntos medios: el trazo no sale a picos.
      final path = Path()..moveTo(pts.first.dx * w, pts.first.dy * w);
      for (var i = 1; i < pts.length - 1; i++) {
        final a = pts[i] * w;
        final m = (pts[i] + pts[i + 1]) / 2 * w;
        path.quadraticBezierTo(a.dx, a.dy, m.dx, m.dy);
      }
      path.lineTo(pts.last.dx * w, pts.last.dy * w);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(DrawingPainter old) => old.strokes != strokes;
}

/// El dibujo dentro de una nota (o de su tarjeta): tocarlo lo abre para dibujar.
class DrawingView extends StatelessWidget {
  const DrawingView({super.key, required this.block, this.onTap});
  final Block block;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final strokes = Stroke.listOf(block);
    return GestureDetector(
      onTap: onTap ?? () => openDrawing(context, block.id),
      child: AspectRatio(
        aspectRatio: 1 / (block.ratio ?? 0.75),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: C.surface2,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: C.border),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: strokes.isEmpty
                ? Center(child: Ico(Ic.drawing, size: 28, color: C.faint))
                : CustomPaint(painter: DrawingPainter(strokes)),
          ),
        ),
      ),
    );
  }
}

Future<void> openDrawing(BuildContext context, String blockId) =>
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => DrawingScreen(blockId: blockId),
      ),
    );

/// Dibujar a pantalla completa. Cada trazo se guarda al soltar el dedo.
class DrawingScreen extends StatefulWidget {
  const DrawingScreen({super.key, required this.blockId});
  final String blockId;

  static final colors = [
    C.text,
    C.accent,
    Color(0xFFFF8A80),
    Color(0xFFFFD166),
    Color(0xFF7BD389),
    Color(0xFFC39BFF),
  ];

  /// Grosores, en fracción del ancho (fino, medio, grueso).
  static const widths = [0.006, 0.014, 0.03];

  @override
  State<DrawingScreen> createState() => _DrawingScreenState();
}

class _DrawingScreenState extends State<DrawingScreen> {
  final _undo = <List<Stroke>>[];
  final _redo = <List<Stroke>>[];
  double? _ratio;
  Color _color = DrawingScreen.colors.first;
  double _width = DrawingScreen.widths[1];
  bool _eraser = false;
  Stroke? _current;

  List<Stroke> _strokes = const [];
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final b = context.store.blockOf(widget.blockId);
    _strokes = b == null ? [] : Stroke.listOf(b);
    _ratio = b?.ratio;
  }

  void _save() => context.store.updateBlock(widget.blockId, {
    'strokes': [for (final s in _strokes) s.toJson()],
    'ratio': _ratio,
  });

  void _commit(List<Stroke> next) {
    _undo.add(_strokes);
    _redo.clear();
    setState(() => _strokes = next);
    _save();
  }

  void _start(Offset p) {
    if (_eraser) {
      _eraseAt(p, push: true);
      return;
    }
    setState(() => _current = Stroke(_color, _width, [p]));
  }

  void _move(Offset p) {
    if (_eraser) {
      _eraseAt(p, push: false);
      return;
    }
    final c = _current;
    if (c == null) return;
    // Sin puntos casi repetidos: menos datos, mismo trazo.
    if ((c.points.last - p).distance < 0.002) return;
    setState(() => c.points.add(p));
  }

  void _end() {
    if (_eraser) {
      _erasing = false;
      return;
    }
    final c = _current;
    _current = null;
    if (c != null) _commit([..._strokes, c]);
  }

  bool _erasing = false;

  /// La goma borra trazos enteros: los que pasan cerca de [p].
  void _eraseAt(Offset p, {required bool push}) {
    final keep = [
      for (final s in _strokes)
        if (!s.points.any((q) => (q - p).distance < 0.03 + s.width / 2)) s,
    ];
    if (keep.length == _strokes.length) return;
    if (push || !_erasing) {
      _undo.add(_strokes);
      _redo.clear();
      _erasing = true;
    }
    setState(() => _strokes = keep);
    _save();
  }

  void _doUndo() {
    if (_undo.isEmpty) return;
    _redo.add(_strokes);
    setState(() => _strokes = _undo.removeLast());
    _save();
  }

  void _doRedo() {
    if (_redo.isEmpty) return;
    _undo.add(_strokes);
    setState(() => _strokes = _redo.removeLast());
    _save();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: C.bg,
    appBar: AppBar(
      backgroundColor: C.bg,
      leading: IconButton(
        tooltip: 'Fatto',
        icon: const Ico(Ic.check),
        onPressed: () => Navigator.of(context).pop(),
      ),
      title: const Text('Disegno', style: TextStyle(fontSize: 16)),
      actions: [
        IconButton(
          tooltip: 'Annulla',
          icon: const Ico(Ic.undo),
          onPressed: _undo.isEmpty ? null : _doUndo,
        ),
        IconButton(
          tooltip: 'Ripeti',
          icon: const Ico(Ic.redo),
          onPressed: _redo.isEmpty ? null : _doRedo,
        ),
        IconButton(
          tooltip: 'Cancella tutto',
          icon: const Ico(Ic.deleteOutline),
          onPressed: _strokes.isEmpty ? null : () => _commit(const []),
        ),
        const SizedBox(width: 4),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              child: LayoutBuilder(
                builder: (context, box) {
                  // El lienzo guarda su forma la primera vez; luego, en otra
                  // pantalla, se ve con esa misma forma, lo más grande posible.
                  final ratio = _ratio ??= box.maxHeight / box.maxWidth;
                  final w = math.min(box.maxWidth, box.maxHeight / ratio);
                  Offset norm(Offset local) => local / w;
                  return Center(
                    child: SizedBox(
                      width: w,
                      height: w * ratio,
                      child: GestureDetector(
                        key: const ValueKey('drawing-canvas'),
                        onPanStart: (d) => _start(norm(d.localPosition)),
                        onPanUpdate: (d) => _move(norm(d.localPosition)),
                        onPanEnd: (_) => _end(),
                        onTapUp: (d) {
                          _start(norm(d.localPosition));
                          _end();
                        },
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: C.surface2,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: C.border),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: CustomPaint(
                              size: Size.infinite,
                              painter: DrawingPainter([..._strokes, ?_current]),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          _Tools(
            color: _color,
            width: _width,
            eraser: _eraser,
            onColor: (c) => setState(() {
              _color = c;
              _eraser = false;
            }),
            onWidth: (w) => setState(() {
              _width = w;
              _eraser = false;
            }),
            onEraser: () => setState(() => _eraser = !_eraser),
          ),
        ],
      ),
    ),
  );
}

class _Tools extends StatelessWidget {
  const _Tools({
    required this.color,
    required this.width,
    required this.eraser,
    required this.onColor,
    required this.onWidth,
    required this.onEraser,
  });
  final Color color;
  final double width;
  final bool eraser;
  final ValueChanged<Color> onColor;
  final ValueChanged<double> onWidth;
  final VoidCallback onEraser;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final c in DrawingScreen.colors)
            _Round(
              selected: !eraser && c == color,
              label: 'Colore',
              onTap: () => onColor(c),
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(color: c, shape: BoxShape.circle),
              ),
            ),
          const SizedBox(width: 8),
          for (final w in DrawingScreen.widths)
            _Round(
              selected: !eraser && w == width,
              label: 'Spessore',
              onTap: () => onWidth(w),
              child: Container(
                width: 6 + w * 500,
                height: 6 + w * 500,
                decoration: BoxDecoration(
                  color: C.text2,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          const SizedBox(width: 8),
          _Round(
            selected: eraser,
            label: 'Gomma',
            onTap: onEraser,
            child: Ico(Ic.eraser, size: 20, color: eraser ? C.text : C.text2),
          ),
        ],
      ),
    ),
  );
}

class _Round extends StatelessWidget {
  const _Round({
    required this.selected,
    required this.label,
    required this.onTap,
    required this.child,
  });
  final bool selected;
  final String label;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 6),
    child: Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected ? C.surface3 : C.surface2,
        shape: CircleBorder(
          side: selected
              ? BorderSide(color: C.accent, width: 2)
              : BorderSide(color: C.border),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox.square(dimension: 44, child: Center(child: child)),
        ),
      ),
    ),
  );
}
