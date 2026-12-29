import 'package:flutter/material.dart';

/// Una paleta de colores oscura. Las superficies, bordes y grises intermedios
/// se sacan del fondo y del texto si no se dan.
class Palette {
  const Palette({
    required this.id,
    required this.name,
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.surface3,
    required this.border,
    required this.borderStrong,
    required this.borderAccent,
    required this.divider,
    required this.text,
    required this.text2,
    required this.text3,
    required this.muted,
    required this.faint,
    required this.check,
    required this.accent,
    required this.danger,
  });

  /// A partir de pocos colores: fondo, texto, gris, acento y rojo.
  factory Palette.from({
    required String id,
    required String name,
    required Color bg,
    required Color text,
    required Color muted,
    required Color accent,
    required Color danger,
    Color? surface,
  }) {
    Color mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;
    final s = surface ?? mix(bg, text, 0.035);
    return Palette(
      id: id,
      name: name,
      bg: bg,
      surface: s,
      surface2: mix(s, text, 0.025),
      surface3: mix(s, text, 0.06),
      border: mix(bg, text, 0.11),
      borderStrong: mix(bg, text, 0.15),
      borderAccent: mix(bg, text, 0.2),
      divider: mix(bg, text, 0.08),
      text: text,
      text2: mix(text, muted, 0.25),
      text3: mix(text, muted, 0.45),
      muted: muted,
      faint: mix(muted, bg, 0.25),
      check: mix(muted, bg, 0.45),
      accent: accent,
      danger: danger,
    );
  }

  final String id;
  final String name;
  final Color bg;
  final Color surface;
  final Color surface2;
  final Color surface3;
  final Color border;
  final Color borderStrong;
  final Color borderAccent;
  final Color divider;
  final Color text;
  final Color text2;
  final Color text3;
  final Color muted;
  final Color faint;
  final Color check;
  final Color accent;
  final Color danger;

  /// La de siempre: oscuro azulado (no negro puro) con acento azul.
  static const pirecord = Palette(
    id: 'pirecord',
    name: 'Pirecord',
    bg: Color(0xFF0F1013),
    surface: Color(0xFF17181C),
    surface2: Color(0xFF1C1E23),
    surface3: Color(0xFF23252B),
    border: Color(0xFF2A2C33),
    borderStrong: Color(0xFF33363E),
    borderAccent: Color(0xFF3E414A),
    divider: Color(0xFF24262C),
    text: Color(0xFFF2F3F5),
    text2: Color(0xFFD3D5DA),
    text3: Color(0xFFB7BAC1),
    muted: Color(0xFF8E919A),
    faint: Color(0xFF70737C),
    check: Color(0xFF5A5D66),
    accent: Color(0xFF9DB8FF),
    danger: Color(0xFFFF8A80),
  );

  /// Los temas oscuros que se pueden elegir (Impostazioni › Aspetto). Los
  /// colores salen de paletas abiertas conocidas (las de Omarchy, entre otras).
  static final all = <Palette>[
    pirecord,
    Palette.from(
      id: 'grafite',
      name: 'Grafite',
      bg: const Color(0xFF141413),
      surface: const Color(0xFF1F1E1D),
      text: const Color(0xFFECEAE4),
      muted: const Color(0xFF9A978F),
      accent: const Color(0xFFD9A07A),
      danger: const Color(0xFFE5826E),
    ),
    Palette.from(
      id: 'nero-opaco',
      name: 'Nero opaco',
      bg: const Color(0xFF0C0C0C),
      surface: const Color(0xFF161616),
      text: const Color(0xFFE6E6E6),
      muted: const Color(0xFF8A8A8D),
      accent: const Color(0xFFF59E0B),
      danger: const Color(0xFFEF6B5F),
    ),
    Palette.from(
      id: 'tokyo-night',
      name: 'Tokyo Night',
      bg: const Color(0xFF1A1B26),
      surface: const Color(0xFF1F2335),
      text: const Color(0xFFC0CAF5),
      muted: const Color(0xFF7A82AE),
      accent: const Color(0xFF7AA2F7),
      danger: const Color(0xFFF7768E),
    ),
    Palette.from(
      id: 'catppuccin',
      name: 'Catppuccin',
      bg: const Color(0xFF1E1E2E),
      surface: const Color(0xFF24273A),
      text: const Color(0xFFCDD6F4),
      muted: const Color(0xFF9399B2),
      accent: const Color(0xFFCBA6F7),
      danger: const Color(0xFFF38BA8),
    ),
    Palette.from(
      id: 'gruvbox',
      name: 'Gruvbox',
      bg: const Color(0xFF1D2021),
      surface: const Color(0xFF282828),
      text: const Color(0xFFEBDBB2),
      muted: const Color(0xFFA89984),
      accent: const Color(0xFFFABD2F),
      danger: const Color(0xFFFB4934),
    ),
    Palette.from(
      id: 'nord',
      name: 'Nord',
      bg: const Color(0xFF2E3440),
      surface: const Color(0xFF353C4A),
      text: const Color(0xFFECEFF4),
      muted: const Color(0xFF9AA5B8),
      accent: const Color(0xFF88C0D0),
      danger: const Color(0xFFBF616A),
    ),
    Palette.from(
      id: 'everforest',
      name: 'Everforest',
      bg: const Color(0xFF272E33),
      surface: const Color(0xFF2E383C),
      text: const Color(0xFFD3C6AA),
      muted: const Color(0xFF9DA9A0),
      accent: const Color(0xFFA7C080),
      danger: const Color(0xFFE67E80),
    ),
    Palette.from(
      id: 'rose-pine',
      name: 'Rosé Pine',
      bg: const Color(0xFF191724),
      surface: const Color(0xFF1F1D2E),
      text: const Color(0xFFE0DEF4),
      muted: const Color(0xFF908CAA),
      accent: const Color(0xFFC4A7E7),
      danger: const Color(0xFFEB6F92),
    ),
    Palette.from(
      id: 'kanagawa',
      name: 'Kanagawa',
      bg: const Color(0xFF1F1F28),
      surface: const Color(0xFF2A2A37),
      text: const Color(0xFFDCD7BA),
      muted: const Color(0xFF938AA9),
      accent: const Color(0xFF7E9CD8),
      danger: const Color(0xFFFF5D62),
    ),
  ];

  static Palette byId(String? id) =>
      all.firstWhere((p) => p.id == id, orElse: () => pirecord);
}

/// Los colores del tema elegido. Se leen al pintar: al cambiar de tema, la app
/// se vuelve a pintar entera (ver lib/ui/themes.dart).
abstract final class C {
  static Palette palette = Palette.pirecord;

  static Color get bg => palette.bg;
  static Color get surface => palette.surface;
  static Color get surface2 => palette.surface2;
  static Color get surface3 => palette.surface3;
  static Color get border => palette.border;
  static Color get borderStrong => palette.borderStrong;
  static Color get borderAccent => palette.borderAccent;
  static Color get divider => palette.divider;
  static Color get text => palette.text;
  static Color get text2 => palette.text2;
  static Color get text3 => palette.text3;
  static Color get muted => palette.muted;
  static Color get faint => palette.faint;
  static Color get check => palette.check;
  static Color get accent => palette.accent;
  static Color get danger => palette.danger;
}

ThemeData buildTheme() {
  const font = 'Inter';
  final base = ThemeData(
    brightness: Brightness.dark,
    useMaterial3: true,
    fontFamily: font,
    scaffoldBackgroundColor: C.bg,
    colorScheme: ColorScheme.dark(
      surface: C.bg,
      primary: C.text,
      onPrimary: C.bg,
      secondary: C.accent,
      error: C.danger,
    ),
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.white10,
  );
  return base.copyWith(
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: C.accent,
      selectionColor: C.accent.withValues(alpha: 0.33),
      selectionHandleColor: C.accent,
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: InputBorder.none,
      hintStyle: TextStyle(color: C.muted),
      isDense: true,
      contentPadding: EdgeInsets.zero,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: C.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
        side: BorderSide(color: C.borderStrong),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: C.surface,
      // En escritorio, una hoja a todo el ancho estira menús y casillas: como
      // mucho el ancho de una tableta, centrada.
      constraints: BoxConstraints(maxWidth: 640),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: C.borderStrong),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: C.surface3,
      contentTextStyle: TextStyle(color: C.text, fontFamily: font),
      // El botón («Annulla») con el acento: con el de serie no se lee sobre el fondo.
      actionTextColor: C.accent,
      behavior: SnackBarBehavior.floating,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: C.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
        side: BorderSide(color: C.borderStrong),
      ),
      textStyle: TextStyle(color: C.text, fontFamily: font, fontSize: 14),
    ),
    datePickerTheme: DatePickerThemeData(backgroundColor: C.surface),
  );
}

/// Etiqueta en versalitas pequeñas ("NOTA", "AZIONE CAPITA").
class Eyebrow extends StatelessWidget {
  const Eyebrow(this.text, {super.key, this.color});
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => Text(
    text.toUpperCase(),
    style: TextStyle(fontSize: 11, color: color ?? C.muted, letterSpacing: 0.4),
  );
}
