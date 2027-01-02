#!/usr/bin/env bash
# Releases y parches de Shorebird para Android y macOS, compilados en este Mac.
#
#   tool/publicar.sh parche [android|macos]
#                                      parche (código Dart) a los dos, o solo a uno
#   tool/publicar.sh release <build>   release completa nueva (código nativo, plugins…)
#   tool/publicar.sh linux <build>     paquete de Linux (en un Linux x64)
#   tool/publicar.sh windows <build>   instalador de Windows (en Windows, desde Git Bash)
#   tool/publicar.sh descargas <build> [carpeta]
#                                      publica los instaladores de build/publicar (o de la
#                                      carpeta) en el repo público: las apps avisan solas
#
# Un parche solo vale para una release compilada en la misma máquina, por eso las
# dos cosas se hacen aquí. Linux y Windows, cada uno en su equipo: ver PENDIENTES.md.
# Compila sobre una copia limpia del último commit (los cambios sin commit no van)
# con la clave de firma de android/key.properties.
set -euo pipefail
cd "$(dirname "$0")/.."
FLUTTER_VERSION=3.47.9
what=${1:-}
if [ "$what" = parche ]; then
  case "${2:-}" in
    '' | android | macos) ;;
    *) echo "Parche: android, macos o nada (los dos)." >&2; exit 2 ;;
  esac
fi
if [ "$what" = descargas ]; then
  exec dart run tool/descargas.dart publicar "${2:?Falta el número de build}" "${3:-build/publicar}"
fi

# Linux y Windows: se compila en el propio repo, que tiene que estar sin cambios.
if [ "$what" = linux ] || [ "$what" = windows ]; then
  build=${2:?Falta el número de build (por encima del último publicado)}
  if [ -n "$(git status --porcelain)" ]; then
    echo "Hay cambios sin commit: lo publicado tiene que salir de un commit." >&2
    exit 1
  fi
  out="$PWD/build/publicar"
  if [ "$what" = linux ]; then
    flutter build linux --release --build-number="$build"
    # Vacía: lo que quede de otra vez se publicaría como nuevo.
    rm -rf "$out"
    mkdir -p "$out"
    tar -czf "$out/pirecord-linux-x64.tar.gz" -C build/linux/x64/release \
      --transform 's,^bundle,pirecord,' bundle
  else
    version=$(grep -m1 '^version:' pubspec.yaml | sed 's/version: *//; s/+.*//')
    iscc=${ISCC:-"/c/Program Files (x86)/Inno Setup 6/ISCC.exe"}
    [ -x "$iscc" ] || { echo "Falta Inno Setup 6 ($iscc); otra ruta: ISCC=…" >&2; exit 1; }
    shorebird release windows --flutter-version=$FLUTTER_VERSION \
      --build-number="$build" --no-confirm
    rm -rf "$out"
    mkdir -p "$out"
    "$iscc" "-DAppVersion=${version}.${build}" \
      "-DSourceDir=$(cygpath -w "$PWD/build/windows/x64/runner/Release")" \
      "-O$(cygpath -w "$out")" windows/installer/pirecord.iss
  fi
  ls -l "$out"
  echo "Pruébalo y publícalo: tool/publicar.sh descargas $build"
  exit 0
fi

wt=$(mktemp -d)/pnote
git worktree add -q "$wt" HEAD
trap 'git worktree remove --force "$wt"' EXIT
cp android/key.properties "$wt/android/"
cp android/app/release.jks "$wt/android/app/"
cd "$wt"
flutter pub get >/dev/null

case "$what" in
  parche)
    only=${2:-}
    if [ "$only" != macos ]; then
      shorebird patch android --release-version latest --track stable \
        --allow-asset-diffs --no-confirm -- --target-platform=android-arm64
    fi
    if [ "$only" != android ]; then
      shorebird patch macos --release-version latest --track stable \
        --allow-asset-diffs --no-confirm
    fi
    ;;
  release)
    build=${2:?Falta el número de build (por encima del último)}
    ./tool/web_al_telefono.sh
    shorebird release android --artifact apk --flutter-version=$FLUTTER_VERSION \
      --target-platform=android-arm64 --build-number="$build" --no-confirm
    shorebird release macos --flutter-version=$FLUTTER_VERSION \
      --build-number="$build" --no-confirm
    out="$OLDPWD/build/publicar"
    # Vacía: lo que quede de otra vez se publicaría como nuevo.
    rm -rf "$out"
    mkdir -p "$out" dmg
    cp build/app/outputs/flutter-apk/app-release.apk "$out/pirecord.apk"
    cp -R build/macos/Build/Products/Release/Pirecord.app dmg/
    ln -s /Applications dmg/Applications
    hdiutil create -volname Pirecord -srcfolder dmg -ov -format UDZO "$out/pirecord-macos.dmg"
    echo "APK y DMG en $out. Pruébalos y publícalos: tool/publicar.sh descargas $build"
    ;;
  *)
    echo "Uso: tool/publicar.sh parche [android|macos] | release|linux|windows <build> | descargas <build> [carpeta]" >&2
    exit 2
    ;;
esac
