#!/usr/bin/env bash
# Instala o actualiza Pirecord en Linux para el usuario actual (pensado para
# Omarchy / Arch; en otras distros instala tú las dependencias).
#
#   tool/instalar-linux.sh                         # descarga la última versión
#   tool/instalar-linux.sh ~/Downloads/pirecord-linux-x64.tar.gz
#
# La app va a ~/.local/share/pirecord y aparece en el lanzador (Super+Espacio en
# Omarchy). Las notas viven aparte, en ~/.local/share/app.pnote.pnote: actualizar
# o reinstalar con este script no las toca.
set -euo pipefail

REPO=pparce/pirecord-releases
FILE=pirecord-linux-x64.tar.gz
DEST="$HOME/.local/share/pirecord"
APP_ID=app.pnote.pnote

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# 1. El paquete: el que se pase, o el de la última release.
if [ -n "${1:-}" ]; then
  cp "$1" "$tmp/$FILE"
else
  echo "Descargando la última versión…"
  curl -fL --progress-bar -o "$tmp/$FILE" \
    "https://github.com/$REPO/releases/latest/download/$FILE"
fi

# 2. Lo que necesita del sistema (en Omarchy casi todo ya está).
if command -v pacman >/dev/null; then
  deps=(gtk3 json-glib libsecret gnome-keyring gstreamer gst-plugins-base
        gst-plugins-good gcc-libs zlib vulkan-icd-loader ffmpeg xdg-utils)
  missing=$(pacman -T "${deps[@]}" || true)
  if [ -n "$missing" ]; then
    echo "Instalando dependencias: $missing"
    # shellcheck disable=SC2086
    sudo pacman -S --needed --noconfirm $missing
  fi
fi

# 3. La app, sustituyendo la anterior (cerrada antes).
pkill -x pirecord 2>/dev/null || true
for _ in 1 2 3 4 5 6 7 8 9 10; do
  pgrep -x pirecord >/dev/null 2>&1 || break
  sleep 1
done
if pgrep -x pirecord >/dev/null 2>&1; then
  echo "Pirecord sigue abierta: ciérrala y repite." >&2
  exit 1
fi
rm -rf "$DEST.new"
mkdir -p "$DEST.new"
tar -xzf "$tmp/$FILE" -C "$DEST.new" --strip-components=1
# Los datos, fuera de la carpeta de la app: hasta la 4204 se guardaban dentro, y al
# sustituirla se perdían. Con $DATA creada, la app usa siempre esa.
DATA="${XDG_DATA_HOME:-$HOME/.local/share}/$APP_ID"
mkdir -p "$DATA"
if [ -d "$DEST" ]; then
  while IFS= read -r -d '' item; do
    name=$(basename "$item")
    target="$DATA/$name"
    if [ -e "$target" ]; then
      mkdir -p "$DATA/anterior"
      target="$DATA/anterior/$name.$(date +%s)"
    fi
    mv "$item" "$target"
    echo "Datos conservados: $target"
  done < <(find "$DEST" -mindepth 1 -maxdepth 1 \
    ! -name pirecord ! -name lib ! -name data -print0)
fi
rm -rf "$DEST"
mv "$DEST.new" "$DEST"

# 4. Lanzador, icono y comando «pirecord».
# El icono, en el tema «hicolor» y por su nombre: ahí lo buscan los lanzadores y las
# barras (por el app_id de la ventana). Es precord.svg con esquinas redondas y, de reserva, el PNG.
ICONS="${XDG_DATA_HOME:-$HOME/.local/share}/icons"
mkdir -p "$HOME/.local/bin" "$HOME/.local/share/applications" \
  "$ICONS/hicolor/scalable/apps" "$ICONS/hicolor/512x512/apps"
ln -sf "$DEST/pirecord" "$HOME/.local/bin/pirecord"
cp "$DEST/data/flutter_assets/assets/icon/splash.png" "$ICONS/hicolor/512x512/apps/$APP_ID.png"
cat > "$ICONS/hicolor/scalable/apps/$APP_ID.svg" <<'SVG'
<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
  <rect width="1024" height="1024" rx="228" fill="#0F1013"/>
  <g transform="translate(512 512) scale(5.4) translate(-50 -25)">
    <g fill="none" stroke="#F2F3F5" stroke-width="10.24" stroke-linecap="round" stroke-linejoin="round">
      <path d="M0 0 H97 L72 29 L100 50"/>
      <path d="M17 0 V50"/>
      <path d="M38 0 V28 Q38 38 47 43 L59 50"/>
    </g>
  </g>
</svg>
SVG
rm -f "$HOME/.local/share/icons/$APP_ID.png" # donde lo dejaba este script antes
# Que lo vean sin reiniciar: una caché vieja taparía el icono nuevo.
touch "$ICONS/hicolor"
if [ -f "$ICONS/hicolor/icon-theme.cache" ]; then
  gtk-update-icon-cache -qtf "$ICONS/hicolor" 2>/dev/null || rm -f "$ICONS/hicolor/icon-theme.cache"
fi
cat > "$HOME/.local/share/applications/$APP_ID.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Pirecord
Comment=Note, liste e promemoria
Exec=$DEST/pirecord
Icon=$APP_ID
Terminal=false
Categories=Office;Utility;
StartupWMClass=$APP_ID
EOF
update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true

echo "Listo: búscalo como «Pirecord» en el lanzador, o ejecuta «pirecord»."
if command -v ufw >/dev/null && systemctl is-active --quiet ufw 2>/dev/null; then
  echo
  echo "Tienes el cortafuegos ufw activo. Si el teléfono no encuentra este equipo, abre"
  echo "los puertos de Pirecord solo para tu red local (cambia la red si no es 192.168.x.x):"
  echo "  sudo ufw allow from 192.168.0.0/16 to any port 47820:47825 proto tcp"
fi
