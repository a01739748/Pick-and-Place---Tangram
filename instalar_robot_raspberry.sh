#!/bin/bash
# Instala en la Raspberry SOLO lo necesario para mover el robot (la laptop hace la visión):
#   - SDK de xArm: usa el entorno que ya lo tenga (~/mi_venv); si no hay, crea /opt/tangram/venv
#   - servidor_robot.py como servicio (puerto 8081, arranca al encender)
#   - Ethernet hacia el robot: agrega IP_ETH (misma subred que el robot) al perfil de eth0
#   - activar_tangram.sh en /usr/local/bin
#
#   sudo bash instalar_robot_raspberry.sh [IP_ROBOT] [IP_ETH/24] [TOKEN]
#   sudo bash instalar_robot_raspberry.sh 192.168.1.177 192.168.1.100/24 tangram2026
# Necesita internet (pip). La red RED_Tangram se activa aparte: configurar_red_RED_Tangram.sh
set -euo pipefail
cd "$(dirname "$0")"
[ "$(id -u)" -eq 0 ] || { echo "Córrelo con sudo"; exit 1; }
IP_ROBOT="${1:-192.168.1.177}"
IP_ETH="${2:-192.168.1.100/24}"
TOKEN="${3:-tangram2026}"
USUARIO="${SUDO_USER:-$(logname 2>/dev/null || echo pi)}"

echo "== 1/4 SDK de xArm"
install -d /opt/tangram
CASA=$(getent passwd "$USUARIO" | cut -d: -f6)
PY=""
for cand in "$CASA/mi_venv/bin/python" "$CASA/venv/xArm-Python-SDK/venv/bin/python" /opt/tangram/venv/bin/python; do
    if [ -x "$cand" ] && "$cand" -c "import xarm" 2>/dev/null; then PY="$cand"; break; fi
done
if [ -z "$PY" ]; then                      # no está: se instala (necesita internet)
    apt-get install -y python3-venv >/dev/null
    python3 -m venv /opt/tangram/venv
    /opt/tangram/venv/bin/pip install --quiet --upgrade pip xarm-python-sdk
    PY=/opt/tangram/venv/bin/python
fi
echo "   usando $PY ($("$PY" -c 'import xarm; print("xarm", xarm.__version__)' 2>/dev/null | tail -1))"

echo "== 2/4 Servidor del robot (puerto 8081, robot $IP_ROBOT)"
install -m 644 prueba_movimiento.py /opt/tangram/prueba_movimiento.py
install -m 755 servidor_robot.py /opt/tangram/servidor_robot.py
install -m 755 comando_robot.py /opt/tangram/comando_robot.py
echo "$TOKEN" > /opt/tangram/token && chmod 644 /opt/tangram/token
sed -e "s/__USUARIO__/$USUARIO/" -e "s/__IP_ROBOT__/$IP_ROBOT/" -e "s/__TOKEN__/$TOKEN/" -e "s|__PYTHON__|$PY|" \
    servidor-robot-tangram.service > /etc/systemd/system/servidor-robot-tangram.service
systemctl daemon-reload
systemctl enable servidor-robot-tangram.service
systemctl restart servidor-robot-tangram.service

echo "== 3/4 Ethernet hacia el robot (eth0 + $IP_ETH)"
PERFIL=$(nmcli -t -f NAME,DEVICE con show --active | awk -F: '$2=="eth0"{print $1; exit}')
if [ -z "$PERFIL" ]; then
    PERFIL=robot-lite6
    nmcli con add type ethernet ifname eth0 con-name "$PERFIL" ipv4.method manual \
        ipv4.addresses "$IP_ETH" ipv4.never-default yes ipv6.method link-local autoconnect yes
else
    # se AGREGA la IP (no se borran las que ya tenga) y se conserva IPv6 de enlace local
    if ! nmcli -g ipv4.addresses con show "$PERFIL" | tr ',' '\n' | grep -q "${IP_ETH%/*}/"; then
        nmcli con mod "$PERFIL" +ipv4.addresses "$IP_ETH"
    fi
    [ "$(nmcli -g ipv4.method con show "$PERFIL")" = "auto" ] && nmcli con mod "$PERFIL" ipv4.method manual
    nmcli con mod "$PERFIL" ipv4.never-default yes connection.autoconnect yes
fi
nmcli device reapply eth0 >/dev/null 2>&1 || nmcli con up "$PERFIL" >/dev/null
echo "   perfil $PERFIL: $(nmcli -g ipv4.addresses con show "$PERFIL")"

echo "== 4/4 activar_tangram.sh"
sed -e "s/__IP_ROBOT__/$IP_ROBOT/" activar_tangram.sh > /usr/local/bin/activar_tangram.sh
chmod 755 /usr/local/bin/activar_tangram.sh
sleep 1
/opt/tangram/comando_robot.py estado || true
echo "Listo. Revisión rápida:  activar_tangram.sh"
