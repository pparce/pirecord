import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'icons.dart';
import 'theme.dart';

/// El tema elegido (de este dispositivo; no se sincroniza).
abstract final class AppTheme {
  static const _key = 'theme';

  /// Al arrancar, antes de pintar nada.
  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      C.palette = Palette.byId(p.getString(_key));
    } on Object {
      // Sin preferencias (pruebas, web sin almacenamiento): el de siempre.
    }
  }

  /// Cambia de tema: la app entera se vuelve a pintar con los colores nuevos,
  /// sin perder lo abierto.
  static Future<void> set(Palette p) async {
    C.palette = p;
    void rebuild(Element e) {
      e.markNeedsBuild();
      e.visitChildren(rebuild);
    }

    WidgetsBinding.instance.rootElement?.visitChildren(rebuild);
    try {
      await (await SharedPreferences.getInstance()).setString(_key, p.id);
    } on Object {
      // Se queda para esta sesión.
    }
  }
}

/// Impostazioni › Aspetto: los temas, cada uno con una muestra de sus colores.
class ThemeSection extends StatelessWidget {
  const ThemeSection({super.key});

  @override
  Widget build(BuildContext context) {
    final current = C.palette.id;
    return LayoutBuilder(
      builder: (context, c) {
        final cols = c.maxWidth > 520 ? 3 : 2;
        final w = (c.maxWidth - 10 * (cols - 1)) / cols;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final p in Palette.all)
              SizedBox(
                width: w,
                child: _Swatch(
                  palette: p,
                  selected: p.id == current,
                  onTap: () => AppTheme.set(p),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Una muestra: el fondo del tema con una tarjeta, el texto, un gris y el
/// acento, y el nombre debajo.
class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.palette,
    required this.selected,
    required this.onTap,
  });
  final Palette palette;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Semantics(
      button: true,
      selected: selected,
      label: 'Tema ${p.name}',
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: p.bg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? p.accent : p.borderStrong,
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: 58,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _bar(p.text, 0.7),
                    const SizedBox(height: 6),
                    _bar(p.muted, 0.9),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        _dot(p.accent),
                        const SizedBox(width: 4),
                        _dot(p.danger),
                        const SizedBox(width: 4),
                        _dot(p.text3),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      p.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: p.text,
                        fontWeight: selected ? FontWeight.w600 : null,
                      ),
                    ),
                  ),
                  if (selected) Ico(Ic.check, size: 16, color: p.accent),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bar(Color c, double w) => FractionallySizedBox(
    widthFactor: w,
    child: Container(
      height: 5,
      decoration: BoxDecoration(
        color: c,
        borderRadius: BorderRadius.circular(3),
      ),
    ),
  );

  Widget _dot(Color c) => Container(
    width: 8,
    height: 8,
    decoration: BoxDecoration(color: c, shape: BoxShape.circle),
  );
}
