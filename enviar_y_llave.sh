#!/bin/bash
# Copia los archivos a la Raspberry y corre su instalador desde la laptop
set -euo pipefail
cd "$(dirname "$0")"

IP_PI="${1:-192.168.1.157}"
USUARIO="${2:-a01413199}"
IP_ROBOT="${3:-192.168.1.185}"
TOKEN="${4:-tangram2026}"
CLAVE_WIFI="${5:-Tangram2026}"
INSTALAR_LLAVE=0
[ "${6:-}" = "--llave" ] && INSTALAR_LLAVE=1

LLAVE="$HOME/.ssh/tangram_pi"
if [ "$INSTALAR_LLAVE" -eq 1 ]; then
    mkdir -p "$HOME/.ssh"
    [ -f "$LLAVE" ] || ssh-keygen -t ed25519 -f "$LLAVE" -N "" -C "tangram-client"
    ssh -o StrictHostKeyChecking=accept-new "$USUARIO@$IP_PI" \
        "mkdir -p ~/.ssh && chmod 700 ~/.ssh && cat >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys" < "$LLAVE.pub"
fi

ssh "$USUARIO@$IP_PI" "mkdir -p ~/tangram_pkg"
scp servidor_camara.py servidor_robot.py red_tangram.sh instalar.sh \
    servidor-camara-tangram.service servidor-robot-tangram.service \
    "$USUARIO@$IP_PI:~/tangram_pkg/"

ssh -t "$USUARIO@$IP_PI" "cd ~/tangram_pkg && sudo bash instalar.sh '$IP_ROBOT' '$TOKEN' '$CLAVE_WIFI' --sin-ap"
echo "Listo. Para activar RED_Tangram cuando ya no necesites internet en la Pi:"
echo "  ssh $USUARIO@$IP_PI 'cd ~/tangram_pkg && sudo bash red_tangram.sh ap $CLAVE_WIFI'"
