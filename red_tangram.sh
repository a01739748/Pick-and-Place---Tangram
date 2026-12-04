#!/bin/bash
# Configura o activa la red y servicios de Tangram (ap = Wi-Fi AP, eth = IP robot, activar = revisar todo)
set -euo pipefail

SUBCMD="${1:-activar}"

activar_todo() {
    local ip_robot="${1:-__IP_ROBOT__}"
    ok() { echo "  [OK] $*"; }
    mal() { echo "  [!!] $*"; }

    echo "== Red local RED_Tangram"
    if nmcli -t -f NAME con show | grep -qx RED_Tangram; then
        nmcli -t -f NAME con show --active | grep -qx RED_Tangram || sudo nmcli con up RED_Tangram >/dev/null 2>&1
        nmcli -t -f NAME con show --active | grep -qx RED_Tangram && ok "RED_Tangram activa (192.168.50.1)" || mal "no se pudo activar RED_Tangram"
    else
        mal "RED_Tangram no está configurada (sudo bash red_tangram.sh ap)"
    fi

    echo "== Ethernet al robot ($ip_robot)"
    PERFIL=$(nmcli -t -f NAME,TYPE con show | awk -F: '$2=="802-3-ethernet"{print $1}' | while read -r p; do
        nmcli -g ipv4.addresses con show "$p" | grep -q "192.168.1." && echo "$p"; done | head -1)
    [ -n "$PERFIL" ] && { nmcli -t -f NAME con show --active | grep -qx "$PERFIL" || sudo nmcli con up "$PERFIL" >/dev/null 2>&1; }
    ip -br addr show eth0 2>/dev/null | sed 's/^/  /' || true
    if ping -c 2 -W 2 "$ip_robot" >/dev/null 2>&1; then
        ok "el robot responde al ping"
    else
        mal "el robot NO responde (¿cable conectado? ¿robot encendido?)"
    fi

    echo "== Servicios Tangram (8080 cámara / 8081 robot)"
    for svc in servidor-camara-tangram servidor-robot-tangram; do
        systemctl is-active --quiet "$svc" || sudo systemctl restart "$svc" 2>/dev/null || true
        if systemctl is-active --quiet "$svc"; then ok "$svc activo"; else mal "$svc inactivo"; fi
    done
    python3 /opt/tangram/servidor_robot.py estado 2>&1 | sed 's/^/  /' || true
}

case "$SUBCMD" in
    ap)
        [ "$(id -u)" -eq 0 ] || { echo "Córrelo con sudo: sudo bash $0 ap [CLAVE_WIFI]"; exit 1; }
        SSID="RED_Tangram"
        CLAVE="${2:-Tangram2026}"
        [ "${#CLAVE}" -ge 8 ] || { echo "La clave debe tener al menos 8 caracteres."; exit 1; }
        systemctl enable --now NetworkManager
        rfkill unblock wifi || true
        raspi-config nonint do_wifi_country MX 2>/dev/null || iw reg set MX 2>/dev/null || true
        nmcli radio wifi on
        nmcli connection delete "$SSID" >/dev/null 2>&1 || true
        nmcli connection add type wifi ifname wlan0 con-name "$SSID" ssid "$SSID" \
            autoconnect yes connection.autoconnect-priority 100 connection.autoconnect-retries 0 \
            802-11-wireless.mode ap 802-11-wireless.band bg 802-11-wireless.channel 6 \
            802-11-wireless.powersave 2 \
            ipv4.method shared ipv4.addresses 192.168.50.1/24 ipv6.method disabled \
            wifi-sec.key-mgmt wpa-psk wifi-sec.psk "$CLAVE" \
            wifi-sec.proto rsn wifi-sec.pairwise ccmp wifi-sec.group ccmp
        nmcli -g NAME,TYPE connection show | while IFS= read -r linea; do
            tipo="${linea##*:}"; nombre="${linea%:*}"; nombre="${nombre//\\:/:}"
            [ "$tipo" = "802-11-wireless" ] && [ "$nombre" != "$SSID" ] && nmcli connection modify "$nombre" connection.autoconnect no || true
        done
        cat > /usr/local/bin/red-tangram-vigilante.sh <<EOF
#!/bin/bash
while true; do
    nmcli -t -f NAME connection show --active | grep -qx "$SSID" || nmcli connection up "$SSID" >/dev/null 2>&1 || true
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
        echo "RED_Tangram configurada (192.168.50.1). Se activa en 5 s..."
        nohup bash -c "sleep 5; nmcli connection up '$SSID'; systemctl restart red-tangram-vigilante.service" >/var/log/red-tangram.log 2>&1 &
        ;;
    eth)
        [ "$(id -u)" -eq 0 ] || { echo "Córrelo con sudo: sudo bash $0 eth IP_RASPBERRY/24"; exit 1; }
        IP_ETH="${2:?Uso: sudo bash $0 eth IP_RASPBERRY/24}"
        PERFIL=$(nmcli -t -f NAME,DEVICE con show --active | awk -F: '$2=="eth0"{print $1; exit}')
        if [ -z "$PERFIL" ]; then
            PERFIL=robot-lite6
            nmcli con add type ethernet ifname eth0 con-name "$PERFIL" ipv4.method manual \
                ipv4.addresses "$IP_ETH" ipv4.never-default yes ipv6.method link-local autoconnect yes
        else
            nmcli -g ipv4.addresses con show "$PERFIL" | tr ',' '\n' | grep -q "${IP_ETH%/*}/" || nmcli con mod "$PERFIL" +ipv4.addresses "$IP_ETH"
            [ "$(nmcli -g ipv4.method con show "$PERFIL")" = "auto" ] && nmcli con mod "$PERFIL" ipv4.method manual
            nmcli con mod "$PERFIL" ipv4.never-default yes connection.autoconnect yes
        fi
        nmcli device reapply eth0 >/dev/null 2>&1 || nmcli con up "$PERFIL" >/dev/null
        echo "eth0 configurado con $IP_ETH"
        ;;
    activar)
        activar_todo "${2:-__IP_ROBOT__}"
        ;;
    *)
        echo "Uso: $0 {ap [CLAVE] | eth IP/24 | activar [IP_ROBOT]}"
        exit 1
        ;;
esac
