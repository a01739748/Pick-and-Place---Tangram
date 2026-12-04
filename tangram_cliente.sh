#!/bin/bash
# Cliente por SSH desde la laptop para pasar llave, activar o mandar comandos al robot
set -euo pipefail

USUARIO="${TANGRAM_USER:-a01413199}"
LLAVE="$HOME/.ssh/tangram_pi"

if [ "${1:-}" = "llave" ]; then
    HOST="${2:-192.168.50.1}"
    mkdir -p "$HOME/.ssh"
    [ -f "$LLAVE" ] || ssh-keygen -t ed25519 -f "$LLAVE" -N "" -C "tangram-client"
    ssh -o StrictHostKeyChecking=accept-new "$USUARIO@$HOST" \
        "mkdir -p ~/.ssh && chmod 700 ~/.ssh && cat >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys" < "$LLAVE.pub"
    ssh -i "$LLAVE" -o BatchMode=yes "$USUARIO@$HOST" "hostname && activar_tangram.sh"
    exit 0
fi

CANDIDATOS=("192.168.50.1" "rpi5-A01413199.local" "fe80::8f8:1bc5:ebca:279b%en5")
HOST=""
for h in "${CANDIDATOS[@]}"; do
    if ssh -i "$LLAVE" -o BatchMode=yes -o ConnectTimeout=3 -o StrictHostKeyChecking=accept-new \
        "$USUARIO@$h" true 2>/dev/null; then
        HOST="$h"
        break
    fi
done
[ -n "$HOST" ] || { echo "No encuentro la Raspberry en RED_Tangram ni por red local."; exit 1; }
echo "(Raspberry en $HOST)" >&2

case "${1:-estado}" in
    activar) ssh -i "$LLAVE" -o BatchMode=yes "$USUARIO@$HOST" "activar_tangram.sh" ;;
    ssh)     ssh -i "$LLAVE" "$USUARIO@$HOST" ;;
    *)       ssh -i "$LLAVE" -o BatchMode=yes "$USUARIO@$HOST" "python3 /opt/tangram/servidor_robot.py $*" ;;
esac
