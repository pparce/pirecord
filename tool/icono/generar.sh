#!/bin/sh
# Regenera los PNG del icono de precord a partir de los SVG de assets/icon y los
# instala en todas las plataformas. En macOS pinta el SVG con AppKit
# (svg2png.swift); en otro sistema, con Chromium (svg2png.js, necesita Playwright).
set -e
cd "$(dirname "$0")"
A=../../assets/icon
# El splash de Android 12+ es el logo de macOS reducido para caber en el círculo
# central (768 de 1152): se rehace siempre a partir de precord_macos.svg.
{
  echo '<svg xmlns="http://www.w3.org/2000/svg" width="1152" height="1152" viewBox="0 0 1152 1152">'
  echo '  <g transform="translate(576 576) scale(0.72) translate(-512 -512)">'
  sed -e '1d' -e '$d' "$A/precord_macos.svg"
  echo '  </g>'
  echo '</svg>'
} > "$A/precord_splash12.svg"
if command -v swift >/dev/null 2>&1; then
  p() { swift svg2png.swift "$A/$1.svg" "$A/$2.png" "$3" >/dev/null; }
else
  p() { node svg2png.js "$A/$1.svg" "$A/$2.png" "$3"; }
fi
p precord icon 1024                       # iOS, web, Windows: la placa a sangre
p precord_macos icon_macos 1024           # macOS: rejilla de Apple, esquinas redondeadas
p precord_macos splash 768                # pantalla de inicio (y la de carga de la app)
p precord_splash12 splash_android12 1152  # Android 12+: cabe en el círculo central
p precord_android_fondo icon_background 1024   # Android adaptativo: el fondo negro
p precord_android_frente icon_foreground 1024  #   … y el símbolo «pr» delante
p precord_android_mono icon_monochrome 1024    #   … icono temático (Android 13+)
cd ../..
dart run flutter_launcher_icons
dart run flutter_native_splash:create
