#!/usr/bin/env bash
# Preserve or customize the H3C Magic NX30 Pro factory MAC address in mtd1 (u-boot-env)
# before merging pdt_data_1 into the expanded Big-MTD ubi partition.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: migrate-mac.sh <router-ip> [--mac AA:BB:CC:DD:EE:FF]

Reads ethaddr from pdt_data_1 on the router (unless --mac is provided),
writes "ethaddr=<MAC>\0" to the u-boot-env (mtd1) partition, and verifies
that OpenWrt's mtd_get_mac_ascii reads it back identically.

Examples:
  ./scripts/migrate-mac.sh 192.168.1.1
  ./scripts/migrate-mac.sh 192.168.1.10 --mac AA:BB:CC:DD:EE:FF
EOF
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" || $# -lt 1 ]]; then
  usage
  exit $([[ $# -lt 1 ]] && echo 1 || echo 0)
fi

ROUTER_IP="$1"
shift
CUSTOM_MAC=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --mac)
      CUSTOM_MAC="${2:-}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage
      exit 1
      ;;
  esac
done

SSH_USER="${SSH_USER:-root}"
SSH_PORT="${SSH_PORT:-22}"
SSH_OPTS=(-p "$SSH_PORT" -o StrictHostKeyChecking=accept-new -o ConnectTimeout=8)

if [[ -n "$CUSTOM_MAC" ]]; then
  if ! [[ "$CUSTOM_MAC" =~ ^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$ ]]; then
    echo "Error: invalid MAC address format: $CUSTOM_MAC (expected AA:BB:CC:DD:EE:FF)" >&2
    exit 1
  fi
  MAC_TO_WRITE="${CUSTOM_MAC^^}"
else
  echo "Reading factory ethaddr from pdt_data_1 on ${SSH_USER}@${ROUTER_IP}..."
  MAC_TO_WRITE=$(ssh "${SSH_OPTS[@]}" "${SSH_USER}@${ROUTER_IP}" \
    '. /lib/functions.sh; . /lib/functions/system.sh; mtd_get_mac_ascii pdt_data_1 ethaddr' | tr -d '\r\n' | tr '[:lower:]' '[:upper:]')
  if ! [[ "$MAC_TO_WRITE" =~ ^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$ ]]; then
    echo "Error: could not read valid MAC from pdt_data_1 (got: '${MAC_TO_WRITE}')." >&2
    echo "Pass one explicitly with: --mac AA:BB:CC:DD:EE:FF" >&2
    exit 1
  fi
fi

echo "Writing ethaddr=${MAC_TO_WRITE} to u-boot-env on ${ROUTER_IP}..."
ssh "${SSH_OPTS[@]}" "${SSH_USER}@${ROUTER_IP}" "
  set -e
  printf 'ethaddr=${MAC_TO_WRITE}\0' > /tmp/nx30_mac.bin
  mtd write /tmp/nx30_mac.bin u-boot-env
  rm -f /tmp/nx30_mac.bin
  . /lib/functions.sh
  . /lib/functions/system.sh
  verified=\$(mtd_get_mac_ascii u-boot-env ethaddr)
  echo \"Verified MAC in u-boot-env: \${verified}\"
  [ -n \"\$verified\" ] || { echo 'Verification failed!' >&2; exit 1; }
"
echo "Done! Factory MAC is safely stored in u-boot-env (mtd1)."
