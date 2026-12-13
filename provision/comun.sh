#!/usr/bin/env bash
# =====================================================================
# comun.sh - Variables y funciones comunes. Lo cargan todos los scripts:
#   . /vagrant/provision/comun.sh
# =====================================================================
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

# apt: solo IPv4 (la NAT de VirtualBox no tiene IPv6 y apt perdía tiempo
# intentándolo) y reintentos por si la conexión falla un momento
cat > /etc/apt/apt.conf.d/99-practica <<'APT'
Acquire::ForceIPv4 "true";
Acquire::Retries "5";
APT

ENV_FILE=/vagrant/.env
if [ ! -f "$ENV_FILE" ]; then
  echo "AVISO: no existe .env, se usan los valores de .env.example"
  ENV_FILE=/vagrant/.env.example
fi
set -a
# shellcheck disable=SC1090
. "$ENV_FILE"
set +a

# --- Direcciones de la infraestructura ---
IP_BAL=192.168.56.10
IP_WEB1=192.168.56.11
IP_WEB2=192.168.56.12
IP_NFS=192.168.56.20        # red frontal (NFS y PHP-FPM para los web)
IP_NFS_DATOS=192.168.57.20  # red de datos (acceso a la base de datos)
IP_PROXYBD=192.168.57.30
IP_DB1=192.168.57.41
IP_DB2=192.168.57.42
IP_DB3=192.168.57.43
RED_FRONTAL=192.168.56.0/24
RED_DATOS_SQL='192.168.57.%'

# URL pública de WordPress (puerto 8443 del anfitrión -> 443 del balanceador)
WP_URL="https://localhost:8443"
export WP_URL

log() { echo ">> [$(hostname)] $*"; }

# Espera hasta que un comando funcione (máx. N intentos de 5 s)
esperar() {   # intentos descripcion comando...
  local intentos=$1 desc=$2; shift 2
  local i
  for ((i = 1; i <= intentos; i++)); do
    if "$@" >/dev/null 2>&1; then return 0; fi
    log "Esperando a $desc ($i/$intentos)"
    sleep 5
  done
  log "ERROR: $desc no responde"; return 1
}
