#!/bin/bash
# Activa todo lo del tangram en la Raspberry y revisa que responda:
#   red Wi-Fi RED_Tangram (si está configurada), Ethernet al robot, servidor del robot.
#   activar_tangram.sh          (se puede correr por SSH:  ssh ... activar_tangram.sh)
IP_ROBOT="__IP_ROBOT__"
ok() { echo "  [OK] $*"; }
mal() { echo "  [!!] $*"; }

echo "== Red local RED_Tangram"
if nmcli -t -f NAME con show | grep -qx RED_Tangram; then
    nmcli -t -f NAME con show --active | grep -qx RED_Tangram || sudo nmcli con up RED_Tangram >/dev/null 2>&1
    nmcli -t -f NAME con show --active | grep -qx RED_Tangram && ok "RED_Tangram activa (192.168.50.1)" || mal "no se pudo activar RED_Tangram"
else
    mal "RED_Tangram no está configurada (sudo bash configurar_red_RED_Tangram.sh)"
fi

echo "== Ethernet al robot ($IP_ROBOT)"
PERFIL=$(nmcli -t -f NAME,TYPE con show | awk -F: '$2=="802-3-ethernet"{print $1}' | while read -r p; do
    nmcli -g ipv4.addresses con show "$p" | grep -q "192.168.1." && echo "$p"; done | head -1)
[ -n "$PERFIL" ] && { nmcli -t -f NAME con show --active | grep -qx "$PERFIL" || sudo nmcli con up "$PERFIL" >/dev/null 2>&1; }
ip -br addr show eth0 | sed 's/^/  /'
if ping -c 2 -W 2 "$IP_ROBOT" >/dev/null 2>&1; then ok "el robot responde al ping"; else mal "el robot NO responde (¿cable conectado? ¿robot encendido?)"; fi

echo "== Servidor del robot (puerto 8081)"
systemctl is-active --quiet servidor-robot-tangram || sudo systemctl restart servidor-robot-tangram
sleep 1
systemctl is-active --quiet servidor-robot-tangram && ok "servicio activo" || mal "servicio caído: journalctl -u servidor-robot-tangram -n 30"
/opt/tangram/comando_robot.py estado 2>&1 | sed 's/^/  /'
