#!/bin/bash
# Toma una foto EN la Raspberry y la guarda en ~/fotos_tangram/.
#   bash tomar_foto.sh            -> pide la foto al servidor (si está corriendo)
# Si el servidor no está corriendo, abre la cámara directamente.
set -euo pipefail
DIR="$HOME/fotos_tangram"; mkdir -p "$DIR"
ARCHIVO="$DIR/foto_$(date +%Y%m%d_%H%M%S).png"
if curl -sf -o "$ARCHIVO" http://127.0.0.1:8080/foto.png; then
    echo "Foto (servidor): $ARCHIVO"
else
    python3 /opt/tangram/servidor_camara.py --una-foto "$ARCHIVO"
fi
