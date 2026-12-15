#!/bin/bash
# Se corre en la MAC. Habla con la Raspberry por SSH (llave ~/.ssh/tangram_pi).
#
#   bash tangram_mac.sh activar                 -> activa RED_Tangram + Ethernet del robot + servidor, y revisa
#   bash tangram_mac.sh estado
#   bash tangram_mac.sh inicializar
#   bash tangram_mac.sh mover 250 0 150 [ROLL PITCH YAW] [--vel 30]
#   bash tangram_mac.sh pinza abrir|cerrar
#   bash tangram_mac.sh pick AX AY SX SY [--yaw-soltar 45]
#   bash tangram_mac.sh stop
#   bash tangram_mac.sh ssh                     -> abre una terminal en la Raspberry
#
# Busca la Raspberry en: RED_Tangram (192.168.50.1), su nombre en la red local
# (rpi5-A01413199.local) o el cable directo (IPv6 de enlace local).
USUARIO="a01413199"
LLAVE="$HOME/.ssh/tangram_pi"
CANDIDATOS=("192.168.50.1" "rpi5-A01413199.local" "fe80::8f8:1bc5:ebca:279b%en5")

encontrar() {
    for h in "${CANDIDATOS[@]}"; do
        if ssh -i "$LLAVE" -o BatchMode=yes -o ConnectTimeout=3 -o StrictHostKeyChecking=accept-new \
            "$USUARIO@$h" true 2>/dev/null; then echo "$h"; return 0; fi
    done
    return 1
}
HOST=$(encontrar) || { echo "No encuentro la Raspberry (¿Mac conectada a RED_Tangram o al cable?)"; exit 1; }
echo "(Raspberry en $HOST)" >&2
pi() { ssh -i "$LLAVE" -o BatchMode=yes "$USUARIO@$HOST" "$@"; }

case "${1:-estado}" in
    activar) pi activar_tangram.sh ;;
    ssh)     ssh -i "$LLAVE" "$USUARIO@$HOST" ;;
    *)       pi /opt/tangram/comando_robot.py "$@" ;;
esac
