#!/bin/bash
# (Opcional) Cable Ethernet directo Raspberry <-> caja de control del Lite 6.
# Le pone a la Raspberry una IP fija en la misma subred que el robot.
#
#   sudo bash configurar_ethernet_robot.sh IP_RASPBERRY/24
#   sudo bash configurar_ethernet_robot.sh 192.168.1.100/24     (robot en 192.168.1.x)
#
# Si la Raspberry y el robot ya están en el mismo switch/router del laboratorio, NO hace
# falta. OJO: con esto el puerto Ethernet deja de dar internet (never-default).
set -euo pipefail
IP="${1:?Uso: sudo bash $0 IP_RASPBERRY/24}"
[ "$(id -u)" -eq 0 ] || { echo "Córrelo con sudo"; exit 1; }
nmcli connection delete robot-eth >/dev/null 2>&1 || true
nmcli connection add type ethernet ifname eth0 con-name robot-eth autoconnect yes \
    connection.autoconnect-priority 50 ipv4.method manual ipv4.addresses "$IP" \
    ipv4.never-default yes ipv6.method disabled
nmcli connection up robot-eth
echo "eth0 = $IP  (prueba:  ping <IP del robot>)"
