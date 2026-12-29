#!/usr/bin/env bash
# Compila la versión web (sin CDN: todo va dentro, sin red) y la empaqueta en la app
# móvil, que la sirve en la red local en http://<ip-del-telefono>:47820.
# Después, compila la app del móvil como siempre (flutter run / flutter build).
set -euo pipefail
cd "$(dirname "$0")/.."
# El paquete anterior no debe acabar dentro de la propia build web.
: > assets/web_bundle.bin
flutter build web --release --no-web-resources-cdn
dart run tool/empaquetar_web.dart
