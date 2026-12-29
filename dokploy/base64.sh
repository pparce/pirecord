#!/usr/bin/env bash
# Configuración en base64 de la plantilla, para importarla a mano en Dokploy:
# Compose nuevo › Advanced › Import › pegar › Import.
#   ./dokploy/base64.sh            (pirecord)
set -euo pipefail
dir="$(cd "$(dirname "$0")" && pwd)/${1:-pirecord}"
python3 - "$dir" <<'PY'
import base64, json, sys
d = sys.argv[1]
cfg = {
    "compose": open(f"{d}/docker-compose.yml").read(),
    "config": open(f"{d}/template.toml").read(),
}
print(base64.b64encode(json.dumps(cfg).encode()).decode())
PY
