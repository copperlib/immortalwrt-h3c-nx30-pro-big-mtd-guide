#!/usr/bin/env bash
# Backup critical MTD partitions from H3C Magic NX30 Pro over SSH and verify SHA256 checksums.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: backup-mtd.sh <router-ip> [output-dir]

Examples:
  ./scripts/backup-mtd.sh 192.168.1.1
  ./scripts/backup-mtd.sh 192.168.1.10 ./my-nx30pro-backup

Environment variables:
  SSH_USER   SSH username (default: root)
  SSH_PORT   SSH port (default: 22)
EOF
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" || $# -lt 1 ]]; then
  usage
  exit $([[ $# -lt 1 ]] && echo 1 || echo 0)
fi

ROUTER_IP="$1"
BACKUP_DIR="${2:-./nx30pro-backup-$(date +%Y%m%d-%H%M%S)}"
SSH_USER="${SSH_USER:-root}"
SSH_PORT="${SSH_PORT:-22}"
SSH_OPTS=(-p "$SSH_PORT" -o StrictHostKeyChecking=accept-new -o ConnectTimeout=8)

mkdir -p "$BACKUP_DIR"

echo "Backing up critical MTD partitions from ${SSH_USER}@${ROUTER_IP} -> ${BACKUP_DIR}"
echo "You may be prompted for your router SSH password."

# Query /proc/mtd once so we match partitions by name rather than assuming numbers
MTD_TABLE=$(ssh "${SSH_OPTS[@]}" "${SSH_USER}@${ROUTER_IP}" "cat /proc/mtd")
echo "$MTD_TABLE" > "${BACKUP_DIR}/proc_mtd.txt"

PART_NAMES=(BL2 u-boot-env Factory FIP pdt_data_1)

for name in "${PART_NAMES[@]}"; do
  dev=$(awk -F: -v n="\"${name}\"" '$0 ~ n {print $1; exit}' "${BACKUP_DIR}/proc_mtd.txt")
  if [[ -z "$dev" ]]; then
    echo "SKIP ${name}: not found in /proc/mtd (already migrated to Big-MTD?)"
    continue
  fi
  out="${BACKUP_DIR}/${dev}_${name}.bin"
  echo -n "Dumping /dev/${dev} (${name})... "
  ssh "${SSH_OPTS[@]}" "${SSH_USER}@${ROUTER_IP}" "cat /dev/${dev}" > "$out"
  rsha=$(ssh "${SSH_OPTS[@]}" "${SSH_USER}@${ROUTER_IP}" "sha256sum /dev/${dev}" | awk '{print $1}')
  lsha=$(sha256sum "$out" | awk '{print $1}')
  sz=$(stat -c%s "$out")
  if [[ "$rsha" == "$lsha" && "$sz" -gt 0 ]]; then
    echo "OK (${sz} bytes, sha256=${lsha:0:16}...)"
  else
    echo "FAILED (size=${sz}, local=${lsha}, remote=${rsha})" >&2
    exit 1
  fi
done

(cd "$BACKUP_DIR" && sha256sum *.bin > SHA256SUMS)
echo "All backups verified and saved in: ${BACKUP_DIR}"
