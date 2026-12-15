#!/bin/bash
# Instala todo en la Raspberry: dependencias, servidor de fotos (arranca solo) y la red
# Wi-Fi RED_Tangram (arranca sola). Córrelo EN la Raspberry, dentro de esta carpeta:
#
#   sudo bash instalar_en_raspberry.sh [CLAVE_WIFI] [IP_ROBOT] [TOKEN]
#   sudo bash instalar_en_raspberry.sh Tangram2026 192.168.1.185 tangram2026
#
# Hazlo mientras la Raspberry todavía tenga internet (cable Ethernet o el Wi-Fi actual):
# la red RED_Tangram se activa al final y desde ese momento el Wi-Fi ya no da internet.
set -euo pipefail
cd "$(dirname "$0")"

if [ "$(id -u)" -ne 0 ]; then
    echo "Córrelo con sudo:  sudo bash $0 [CLAVE_WIFI]"; exit 1
fi
USUARIO="${SUDO_USER:-pi}"
CLAVE_WIFI="${1:-Tangram2026}"
IP_ROBOT="${2:-192.168.1.185}"
TOKEN="${3:-tangram2026}"

echo "== 1/4 Dependencias (python3-opencv, v4l-utils, SDK de xArm)"
if ! python3 -c "import cv2" 2>/dev/null || ! command -v v4l2-ctl >/dev/null; then
    apt-get update
    apt-get install -y python3-opencv v4l-utils
fi
apt-get install -y python3-venv python3-pip >/dev/null
install -d /opt/tangram
if [ ! -x /opt/tangram/venv/bin/python ]; then
    python3 -m venv --system-site-packages /opt/tangram/venv
fi
/opt/tangram/venv/bin/pip install --upgrade xarm-python-sdk
usermod -aG video "$USUARIO"

echo "== 2/4 Servidor de fotos (puerto 8080, arranca al encender)"
install -m 755 servidor_camara.py /opt/tangram/servidor_camara.py
install -m 755 tomar_foto.sh /opt/tangram/tomar_foto.sh
sed "s/__USUARIO__/$USUARIO/" servidor-camara-tangram.service \
    > /etc/systemd/system/servidor-camara-tangram.service
systemctl daemon-reload
systemctl enable servidor-camara-tangram.service
systemctl restart servidor-camara-tangram.service
sleep 6
if curl -s -o /tmp/prueba_tangram.png -w "%{http_code}" http://127.0.0.1:8080/foto.png | grep -q 200; then
    echo "   Servidor OK: foto de prueba en /tmp/prueba_tangram.png"
else
    echo "   AVISO: el servidor no respondió. Revisa:  journalctl -u servidor-camara-tangram -n 50"
fi

echo "== 3/4 Servidor del robot (puerto 8081, robot en $IP_ROBOT, arranca al encender)"
install -m 644 prueba_movimiento.py /opt/tangram/prueba_movimiento.py
install -m 755 servidor_robot.py /opt/tangram/servidor_robot.py
sed -e "s/__USUARIO__/$USUARIO/" -e "s/__IP_ROBOT__/$IP_ROBOT/" -e "s/__TOKEN__/$TOKEN/" -e "s|__PYTHON__|/opt/tangram/venv/bin/python|" \
    servidor-robot-tangram.service > /etc/systemd/system/servidor-robot-tangram.service
systemctl daemon-reload
systemctl enable servidor-robot-tangram.service
systemctl restart servidor-robot-tangram.service
sleep 2
curl -s -H "X-Token: $TOKEN" http://127.0.0.1:8081/estado && echo

echo "== 4/4 Red Wi-Fi RED_Tangram"
bash configurar_red_RED_Tangram.sh "$CLAVE_WIFI"
