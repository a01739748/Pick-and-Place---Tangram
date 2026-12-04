#!/bin/bash
# Instala dependencias, servicios de cámara/robot y red en la Raspberry
set -euo pipefail
cd "$(dirname "$0")"
[ "$(id -u)" -eq 0 ] || { echo "Córrelo con sudo: sudo bash $0 ..."; exit 1; }

IP_ROBOT="${1:-192.168.1.185}"
TOKEN="${2:-tangram2026}"
CLAVE_WIFI="${3:-Tangram2026}"
shift 3 2>/dev/null || true

ACTIVAR_AP=1
IP_ETH=""
while [ "$#" -gt 0 ]; do
    case "$1" in
        --sin-ap) ACTIVAR_AP=0; shift ;;
        --ip-eth) IP_ETH="${2:-}"; shift 2 ;;
        *) shift ;;
    esac
done

USUARIO="${SUDO_USER:-$(logname 2>/dev/null || echo pi)}"

echo "== 1/4 Dependencias del sistema y Python"
if ! python3 -c "import cv2" 2>/dev/null || ! command -v v4l2-ctl >/dev/null; then
    apt-get update
    apt-get install -y python3-opencv v4l-utils
fi
apt-get install -y python3-venv python3-pip >/dev/null
install -d /opt/tangram
echo "$TOKEN" > /opt/tangram/token && chmod 644 /opt/tangram/token

CASA=$(getent passwd "$USUARIO" | cut -d: -f6)
PY=""
for cand in "$CASA/mi_venv/bin/python" "$CASA/venv/xArm-Python-SDK/venv/bin/python" /opt/tangram/venv/bin/python; do
    if [ -x "$cand" ] && "$cand" -c "import xarm" 2>/dev/null; then PY="$cand"; break; fi
done
if [ -z "$PY" ]; then
    python3 -m venv --system-site-packages /opt/tangram/venv
    /opt/tangram/venv/bin/pip install --quiet --upgrade pip xarm-python-sdk
    PY=/opt/tangram/venv/bin/python
fi
usermod -aG video "$USUARIO" || true
echo "   Python xArm: $PY"

echo "== 2/4 Scripts y servicios systemd"
install -m 755 servidor_camara.py /opt/tangram/servidor_camara.py
install -m 755 servidor_robot.py /opt/tangram/servidor_robot.py
sed -e "s/__IP_ROBOT__/$IP_ROBOT/" red_tangram.sh > /usr/local/bin/activar_tangram.sh
chmod 755 /usr/local/bin/activar_tangram.sh

sed "s/__USUARIO__/$USUARIO/" servidor-camara-tangram.service > /etc/systemd/system/servidor-camara-tangram.service
sed -e "s/__USUARIO__/$USUARIO/" -e "s/__IP_ROBOT__/$IP_ROBOT/" -e "s/__TOKEN__/$TOKEN/" -e "s|__PYTHON__|$PY|" \
    servidor-robot-tangram.service > /etc/systemd/system/servidor-robot-tangram.service

systemctl daemon-reload
systemctl enable servidor-camara-tangram.service servidor-robot-tangram.service
systemctl restart servidor-camara-tangram.service servidor-robot-tangram.service

echo "== 3/4 Ethernet al robot (si se indicó --ip-eth)"
if [ -n "$IP_ETH" ]; then
    bash red_tangram.sh eth "$IP_ETH"
fi

echo "== 4/4 Red Wi-Fi RED_Tangram"
if [ "$ACTIVAR_AP" -eq 1 ]; then
    bash red_tangram.sh ap "$CLAVE_WIFI"
else
    echo "   Omitida (--sin-ap)."
fi
