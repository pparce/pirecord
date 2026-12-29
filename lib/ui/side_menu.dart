import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'icons.dart';
import 'theme.dart';

/// El menú lateral: una tarjeta flotante a la derecha, por encima de todo, con
/// margen y bordes redondeados.
abstract final class SideMenu {
  /// Abierto o cerrado. Lo abre el botón de la barra de abajo ([BurgerIcon]).
  static final open = ValueNotifier<bool>(false);

  /// El fondo de la tarjeta del menú: algo más claro que el de la app.
  static const backdrop = Color(0xFF1A1C22);

  static void toggle() => open.value = !open.value;
  static void close() => open.value = false;
}

/// Una entrada del panel. [selected]: la sección en la que se está (se marca
/// con una píldora clara).
class SideMenuItem {
  const SideMenuItem(
    this.icon,
    this.label,
    this.onTap, {
    this.selected = false,
  });
  final IconGlyph icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;
}

/// Un grupo de entradas; [title] vacío = sin título, solo una línea encima.
class SideMenuSection {
  const SideMenuSection(this.title, this.items);
  final String title;
  final List<SideMenuItem> items;
}

/// Envuelve la pantalla principal: [child] se queda donde está y el menú
/// ([sections] y, abajo del todo, [footer]) flota por encima, a la derecha.
class SideMenuFrame extends StatefulWidget {
  const SideMenuFrame({
    super.key,
    required this.child,
    required this.sections,
    this.footer,
  });
  final Widget child;
  final List<SideMenuSection> sections;
  final SideMenuItem? footer;

  /// Margen de la tarjeta del menú con los bordes de la pantalla.
  static const margin = 12.0;
  static const radius = 28.0;

  @override
  State<SideMenuFrame> createState() => _SideMenuFrameState();
}

class _SideMenuFrameState extends State<SideMenuFrame>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
    value: SideMenu.open.value ? 1 : 0,
  );
  late final _t = CurvedAnimation(
    parent: _c,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );

  @override
  void initState() {
    super.initState();
    SideMenu.open.addListener(_sync);
  }

  void _sync() => SideMenu.open.value ? _c.forward() : _c.reverse();

  @override
  void dispose() {
    SideMenu.open.removeListener(_sync);
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final width = math.min(320.0, box.maxWidth * 0.78);
      return Stack(
        children: [
          widget.child,
          // Encima de todo: un velo que oscurece y, al tocarlo, cierra.
          AnimatedBuilder(
            animation: _t,
            builder: (context, _) {
              final t = _t.value;
              if (t == 0) return const SizedBox.shrink();
              return Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: SideMenu.close,
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: 0.45 * t),
                  ),
                ),
              );
            },
          ),
          // La tarjeta del menú, a la derecha, con margen y bordes redondeados:
          // entra deslizándose desde fuera de la pantalla.
          Positioned(
            top: 0,
            bottom: 0,
            right: 0,
            width: width + SideMenuFrame.margin,
            child: AnimatedBuilder(
              animation: _t,
              builder: (context, child) {
                final t = _t.value;
                if (t == 0) return const SizedBox.shrink();
                return Transform.translate(
                  offset: Offset((width + 24) * (1 - t), 0),
                  child: child,
                );
              },
              child: SafeArea(
                left: false,
                minimum: const EdgeInsets.all(SideMenuFrame.margin),
                child: GestureDetector(
                  // Arrastrar la tarjeta a la derecha la cierra.
                  onHorizontalDragEnd: (d) {
                    if ((d.primaryVelocity ?? 0) > 0) SideMenu.close();
                  },
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(SideMenuFrame.radius),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x73000000),
                          blurRadius: 40,
                          offset: Offset(-8, 12),
                        ),
                      ],
                    ),
                    child: Material(
                      color: SideMenu.backdrop,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          SideMenuFrame.radius,
                        ),
                        side: BorderSide(color: C.border),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: _Panel(
                        sections: widget.sections,
                        footer: widget.footer,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.sections, this.footer});
  final List<SideMenuSection> sections;
  final SideMenuItem? footer;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 8, 0),
        child: Row(
          children: [
            SvgPicture.asset(
              'assets/brand/precord_orizzontale_scuro.svg',
              height: 20,
              semanticsLabel: 'Pirecord',
            ),
            const Spacer(),
            IconButton(
              tooltip: 'Chiudi',
              onPressed: SideMenu.close,
              icon: Ico(Ic.closeRounded, color: C.muted),
            ),
          ],
        ),
      ),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 12),
          children: [
            for (final (n, s) in sections.indexed) ...[
              if (n > 0) const _Rule(),
              if (s.title.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 4, 16, 6),
                  child: Text(
                    s.title.toUpperCase(),
                    style: TextStyle(
                      fontSize: 11,
                      letterSpacing: 1.2,
                      color: C.muted,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              for (final i in s.items) _Entry(i),
            ],
          ],
        ),
      ),
      if (footer != null) ...[
        const _Rule(),
        _Entry(footer!),
        const SizedBox(height: 10),
      ],
    ],
  );
}

class _Rule extends StatelessWidget {
  const _Rule();

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(24, 8, 24, 8),
    child: Divider(height: 1, color: C.border),
  );
}

/// Una entrada; la seleccionada, sobre una píldora clara.
class _Entry extends StatelessWidget {
  const _Entry(this.item);
  final SideMenuItem item;

  @override
  Widget build(BuildContext context) {
    final on = item.selected;
    final fg = on ? C.bg : C.text2;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
      child: Material(
        color: on ? C.text : Colors.transparent,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: () {
            SideMenu.close();
            item.onTap();
          },
          child: SizedBox(
            height: 44,
            child: Row(
              children: [
                const SizedBox(width: 14),
                Ico(item.icon, size: 20, color: fg),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      color: on ? C.bg : C.text,
                      fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// El icono del menú (en la barra de abajo): el de Hugeicons con tres líneas
/// de largos distintos.
class BurgerIcon extends StatelessWidget {
  const BurgerIcon({super.key, this.color});
  final Color? color;

  @override
  Widget build(BuildContext context) =>
      Ico(Ic.menu, size: 24, color: color ?? C.muted);
}
