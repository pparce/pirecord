import 'package:flutter/material.dart';

import 'icons.dart';
import 'theme.dart';

/// Botón redondo de 44 px con borde (atrás, ajustes, más…).
class RoundButton extends StatelessWidget {
  const RoundButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
  });
  final IconGlyph icon;
  final VoidCallback? onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final b = Material(
      color: C.bg,
      shape: CircleBorder(side: BorderSide(color: C.border)),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Ico(icon, size: 20, color: C.text),
        ),
      ),
    );
    return tooltip == null ? b : Tooltip(message: tooltip!, child: b);
  }
}

/// El botón blanco del micrófono.
class MicButton extends StatelessWidget {
  const MicButton({
    super.key,
    required this.onTap,
    this.size = 56,
    this.label = 'Parla',
  });
  final VoidCallback onTap;
  final double size;
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: Material(
      color: C.text,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Ico(Ic.micNoneRounded, color: C.bg, size: size * 0.45),
        ),
      ),
    ),
  );
}

/// Pastilla con borde (filtros, valores de propiedades).
class Pill extends StatelessWidget {
  const Pill(
    this.text, {
    super.key,
    this.selected = false,
    this.onTap,
    this.onLongPress,
    this.icon,
    this.height = 32,
    this.fontSize = 13,
  });
  final String text;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Icono delante del texto (o solo el icono, con texto vacío).
  final IconGlyph? icon;
  final double height;
  final double fontSize;

  @override
  Widget build(BuildContext context) => Material(
    color: selected ? C.text : Colors.transparent,
    shape: StadiumBorder(
      side: BorderSide(color: selected ? C.text : C.borderAccent),
    ),
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: onTap,
      onLongPress: onLongPress,
      child: SizedBox(
        height: height,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: text.isEmpty ? 9 : 14),
          // widthFactor 1: tan ancha como el texto, también dentro de un Wrap.
          child: Center(
            widthFactor: 1,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null)
                  Ico(icon!, size: 16, color: selected ? C.bg : C.text3),
                if (icon != null && text.isNotEmpty) const SizedBox(width: 6),
                if (text.isNotEmpty)
                  Text(
                    text,
                    style: TextStyle(
                      fontSize: fontSize,
                      color: selected ? C.bg : C.text3,
                      fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Casilla cuadrada del diseño (vacía con borde gris, llena en blanco).
class CheckSquare extends StatelessWidget {
  const CheckSquare({
    super.key,
    required this.checked,
    this.size = 14,
    this.onTap,
  });
  final bool checked;
  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final box = AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: checked ? C.text : Colors.transparent,
        borderRadius: BorderRadius.circular(size * 0.28),
        border: checked ? null : Border.all(color: C.check, width: 1.5),
      ),
      child: checked ? Ico(Ic.check, size: size * 0.8, color: C.bg) : null,
    );
    if (onTap == null) return box;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(padding: const EdgeInsets.all(6), child: box),
    );
  }
}

/// Tarjeta con borde y fondo casi negro.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.radius = 16,
    this.borderColor,
    this.onTap,
    this.onLongPress,
  });
  final Widget child;
  final EdgeInsets padding;
  final double radius;

  /// Sin dar: el borde del tema.
  final Color? borderColor;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) => Material(
    color: C.surface,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(color: borderColor ?? C.border),
    ),
    child: InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(padding: padding, child: child),
    ),
  );
}

/// Botón principal (blanco) o secundario (con borde) a lo ancho.
class WideButton extends StatelessWidget {
  const WideButton(
    this.label, {
    super.key,
    required this.onTap,
    this.primary = true,
  });
  final String label;
  final VoidCallback? onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 48,
    child: Material(
      color: primary ? (onTap == null ? C.faint : C.text) : C.bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: primary ? BorderSide.none : BorderSide(color: C.borderStrong),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              color: primary ? C.bg : C.text,
              fontSize: 14,
              fontWeight: primary ? FontWeight.w500 : FontWeight.w400,
            ),
          ),
        ),
      ),
    ),
  );
}

/// Si las pantallas ocupan todo el ancho disponible. De momento sí, en todas,
/// para que el escritorio sea coherente; con `false` vuelve a valer el ancho
/// máximo de cada pantalla ([Constrained.maxWidth]).
const fullWidthScreens = true;

/// El contenido de una pantalla. Con [fullWidthScreens] ocupa todo el ancho;
/// si no, como mucho [maxWidth], centrado (el diseño es de móvil).
class Constrained extends StatelessWidget {
  const Constrained({super.key, required this.child, this.maxWidth = 720});
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => fullWidthScreens
      ? child
      : Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: child,
          ),
        );
}

String formatDate(DateTime d) {
  const months = [
    'gen',
    'feb',
    'mar',
    'apr',
    'mag',
    'giu',
    'lug',
    'ago',
    'set',
    'ott',
    'nov',
    'dic',
  ];
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}

String formatDue(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final diff = DateTime(d.year, d.month, d.day).difference(today).inDays;
  return switch (diff) {
    0 => 'Oggi',
    1 => 'Domani',
    -1 => 'Ieri',
    _ => formatDate(d),
  };
}

const priorityLabels = ['Bassa', 'Media', 'Alta'];

String isoDay(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';
