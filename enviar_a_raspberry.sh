#!/bin/bash
# Se corre en la LAPTOP (Mac/Linux, o Git Bash en Windows). Copia esta carpeta a la
# Raspberry y corre el instalador. Te pedirá la contraseña de la Raspberry (la tecleas tú).
#
#   bash enviar_a_raspberry.sh [IP] [USUARIO] [CLAVE_WIFI] [IP_ROBOT] [TOKEN]
#   bash enviar_a_raspberry.sh 192.168.1.157 a01413199 Tangram2026 192.168.1.185 tangram2026
#
# Después de instalar, la Raspberry estará en RED_Tangram como 192.168.50.1.
set -euo pipefail
IP="${1:-192.168.1.157}"
USUARIO="${2:-a01413199}"
CLAVE_WIFI="${3:-Tangram2026}"
IP_ROBOT="${4:-192.168.1.185}"
TOKEN="${5:-tangram2026}"
cd "$(dirname "$0")"

echo "Copiando scripts a $USUARIO@$IP:~/tangram_raspberry ..."
ssh "$USUARIO@$IP" "mkdir -p ~/tangram_raspberry"
scp configurar_red_RED_Tangram.sh instalar_en_raspberry.sh servidor_camara.py \
    servidor-camara-tangram.service tomar_foto.sh servidor_robot.py prueba_movimiento.py \
    servidor-robot-tangram.service configurar_ethernet_robot.sh "$USUARIO@$IP:~/tangram_raspberry/"

echo "Instalando (pedirá la contraseña para sudo)..."
ssh -t "$USUARIO@$IP" "cd ~/tangram_raspberry && sudo bash instalar_en_raspberry.sh '$CLAVE_WIFI' '$IP_ROBOT' '$TOKEN'"
