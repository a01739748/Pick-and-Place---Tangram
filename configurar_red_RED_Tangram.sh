#!/bin/bash
# Crea la red Wi-Fi "RED_Tangram" en la Raspberry Pi 5 (la Raspberry es el punto de acceso)
# y la deja configurada para que se levante SIEMPRE al encender.
#
#   sudo bash configurar_red_RED_Tangram.sh [CLAVE_WIFI]
#
# - SSID: RED_Tangram   IP de la Raspberry en esa red: 192.168.50.1
# - La laptop se conecta a RED_Tangram y recibe IP por DHCP (192.168.50.x).
# - Usa NetworkManager (Raspberry Pi OS Bookworm o más nuevo).
# - OJO: el Wi-Fi de la Raspberry deja de conectarse a otras redes (una sola antena).
#   Si estás conectado por SSH a través del Wi-Fi, se cortará la sesión: vuelve a
#   entrar conectándote a RED_Tangram:  ssh USUARIO@192.168.50.1
#   El puerto Ethernet no se toca (sirve para internet o para el robot).
set -euo pipefail

SSID="RED_Tangram"
CLAVE="${1:-Tangram2026}"      # WPA2: mínimo 8 caracteres. Cámbiala si quieres.
IP_PI="192.168.50.1/24"
PAIS="MX"
IFACE="wlan0"
CANAL=6

if [ "$(id -u)" -ne 0 ]; then
    echo "Córrelo con sudo:  sudo bash $0 [CLAVE_WIFI]"; exit 1
fi
if [ "${#CLAVE}" -lt 8 ]; then
    echo "La clave Wi-Fi debe tener al menos 8 caracteres."; exit 1
fi
if ! command -v nmcli >/dev/null; then
    echo "No está NetworkManager (nmcli). Se necesita Raspberry Pi OS Bookworm o más nuevo."; exit 1
fi

echo "== Activando NetworkManager y el Wi-Fi"
systemctl enable --now NetworkManager
rfkill unblock wifi || true
if command -v raspi-config >/dev/null; then
    raspi-config nonint do_wifi_country "$PAIS" || true
else
    iw reg set "$PAIS" || true
fi
nmcli radio wifi on

echo "== Creando la red $SSID"
nmcli connection delete "$SSID" >/dev/null 2>&1 || true
nmcli connection add type wifi ifname "$IFACE" con-name "$SSID" ssid "$SSID" \
    autoconnect yes connection.autoconnect-priority 100 connection.autoconnect-retries 0 \
    802-11-wireless.mode ap 802-11-wireless.band bg 802-11-wireless.channel "$CANAL" \
    802-11-wireless.powersave 2 \
    ipv4.method shared ipv4.addresses "$IP_PI" ipv6.method disabled \
    wifi-sec.key-mgmt wpa-psk wifi-sec.psk "$CLAVE" \
    wifi-sec.proto rsn wifi-sec.pairwise ccmp wifi-sec.group ccmp

echo "== Quitando el arranque automático de otras redes Wi-Fi (para que RED_Tangram siempre gane)"
nmcli -g NAME,TYPE connection show | while IFS= read -r linea; do
    tipo="${linea##*:}"
    nombre="${linea%:*}"
    nombre="${nombre//\\:/:}"
    if [ "$tipo" = "802-11-wireless" ] && [ "$nombre" != "$SSID" ]; then
        nmcli connection modify "$nombre" connection.autoconnect no && \
            echo "   - '$nombre' ya no se conecta sola (no se borró)"
    fi
done

echo "== Vigilante: si la red se cae, la vuelve a levantar"
cat > /usr/local/bin/red-tangram-vigilante.sh <<EOF
#!/bin/bash
while true; do
    if ! nmcli -t -f NAME connection show --active | grep -qx "$SSID"; then
        nmcli connection up "$SSID" >/dev/null 2>&1 || true
    fi
    sleep 30
done
EOF
chmod +x /usr/local/bin/red-tangram-vigilante.sh
cat > /etc/systemd/system/red-tangram-vigilante.service <<EOF
[Unit]
Description=Mantiene activa la red Wi-Fi $SSID
After=NetworkManager.service
Wants=NetworkManager.service

[Service]
ExecStart=/usr/local/bin/red-tangram-vigilante.sh
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable red-tangram-vigilante.service

echo
echo "Listo. Red: $SSID   Clave: $CLAVE   IP de la Raspberry: ${IP_PI%/*}"
echo "La red se activa en 5 s (si estás por SSH sobre Wi-Fi, se cortará la sesión)."
echo "Después: conecta la laptop a $SSID y prueba  http://${IP_PI%/*}:8080"
nohup bash -c "sleep 5; nmcli connection up '$SSID'; systemctl restart red-tangram-vigilante.service" \
    >/var/log/red-tangram.log 2>&1 &
