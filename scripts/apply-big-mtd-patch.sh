#!/usr/bin/env bash
# Apply or customize the Big-MTD UBI partition size for H3C Magic NX30 Pro in an ImmortalWrt tree.
# Updates kernel DTS, U-Boot DTS patch, filogic.mk IMAGE_SIZE, and MAC lookup scripts consistently.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: apply-big-mtd-patch.sh [options]

Options:
  --tree <dir>     Path to ImmortalWrt source tree (default: ./immortalwrt)
  --size <preset>  UBI partition size:
                     122.5m | 0x7a80000  (default, full 128 MiB SPI-NAND after 5.5 MiB boot)
                     114.5m | 0x7280000  (reserves 8 MiB at end of flash)
                     112m   | 0x7000000  (matches common 112M community layouts)
                     0x<hex>             (custom hex size, 128 KiB aligned, <= 0x7a80000)
  -h, --help       Show this help
EOF
}

TREE="./immortalwrt"
SIZE_ARG="122.5m"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --tree)
      TREE="${2:-}"
      shift 2
      ;;
    --size)
      SIZE_ARG="${2:-}"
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

case "${SIZE_ARG,,}" in
  122.5m|122.5mib|0x7a80000) UBI_HEX="0x7a80000" ;;
  114.5m|114.5mib|0x7280000) UBI_HEX="0x7280000" ;;
  112m|112mib|0x7000000)     UBI_HEX="0x7000000" ;;
  0x*)                       UBI_HEX="${SIZE_ARG,,}" ;;
  *)
    echo "Error: unsupported --size value '${SIZE_ARG}'." >&2
    exit 1
    ;;
esac

UBI_DEC=$((UBI_HEX))
MAX_DEC=$((0x7a80000))
MIN_DEC=$((0x4000000))
ERASE_DEC=$((0x20000)) # 128 KiB

if (( UBI_DEC < MIN_DEC || UBI_DEC > MAX_DEC )); then
  echo "Error: UBI size ${UBI_HEX} out of safe range (0x4000000 .. 0x7a80000)." >&2
  exit 1
fi
if (( UBI_DEC % ERASE_DEC != 0 )); then
  echo "Error: UBI size ${UBI_HEX} must be aligned to 128 KiB (0x20000)." >&2
  exit 1
fi

IMAGE_SIZE_K="$((UBI_DEC / 1024))k"

DTS="$TREE/target/linux/mediatek/dts/mt7981b-h3c-magic-nx30-pro.dts"
UBOOT_PATCH="$TREE/package/boot/uboot-mediatek/patches/435-add-h3c_magic-nx30-pro.patch"
FILOGIC_MK="$TREE/target/linux/mediatek/image/filogic.mk"
NET_SCRIPT="$TREE/target/linux/mediatek/filogic/base-files/etc/board.d/02_network"
WIFI_SCRIPT="$TREE/target/linux/mediatek/filogic/base-files/etc/hotplug.d/ieee80211/11_fix_wifi_mac"

for f in "$DTS" "$UBOOT_PATCH" "$FILOGIC_MK" "$NET_SCRIPT" "$WIFI_SCRIPT"; do
  if [[ ! -f "$f" ]]; then
    echo "Error: expected file not found: $f" >&2
    exit 1
  fi
done

echo "Configuring H3C Magic NX30 Pro Big-MTD in: $TREE"
echo "  UBI reg size : ${UBI_HEX} ($((UBI_DEC / 1048576)).$((((UBI_DEC % 1048576) * 10) / 1048576)) MiB)"
echo "  IMAGE_SIZE   : ${IMAGE_SIZE_K}"

python3 - "$DTS" "$UBOOT_PATCH" "$FILOGIC_MK" "$NET_SCRIPT" "$WIFI_SCRIPT" "$UBI_HEX" "$IMAGE_SIZE_K" <<'PYEOF'
import re, sys

dts_path, uboot_path, mk_path, net_path, wifi_path, ubi_hex, img_size_k = sys.argv[1:]

# 1. Kernel DTS: update ubi reg size and remove stock partitions after ubi if present
with open(dts_path, "r") as f:
    dts = f.read()

dts_new, n = re.subn(
    r'(partition@580000\s*\{\s*label\s*=\s*"ubi";\s*reg\s*=\s*<0x0?580000\s+)0x[0-9a-fA-F]+(>;)',
    rf'\g<1>{ubi_hex}\g<2>',
    dts,
    count=1,
)
assert n == 1, "Failed to update ubi reg in kernel DTS"

# Remove stock partitions (pdt_data, pdt_data_1, exp, plugin) if still present
dts_new = re.sub(
    r'\n\s*/\* yaffs partition \*/\s*partition@4580000\s*\{.*?partition@5280000\s*\{[^}]*\};\s*',
    '\n\t\t',
    dts_new,
    flags=re.S,
)
with open(dts_path, "w") as f:
    f.write(dts_new)

# 2. U-Boot DTS patch: update ubi reg size, remove stock partitions if present, fix hunk header
with open(uboot_path, "r") as f:
    ub = f.read()

ub_new, n = re.subn(
    r'(\+\s*partition@580000\s*\{\n\+\s*label\s*=\s*"ubi";\n\+\s*reg\s*=\s*<0x0?580000\s+)0x[0-9a-fA-F]+(>;)',
    rf'\g<1>{ubi_hex}\g<2>',
    ub,
    count=1,
)
assert n == 1, "Failed to update ubi reg in U-Boot patch"

ub_new = re.sub(
    r'\n\+\n\+\s*partition@4580000\s*\{.*?\+\s*partition@5280000\s*\{.*?\+\s*\};',
    '',
    ub_new,
    flags=re.S,
)

# Recalculate exact hunk line count for arch/arm/dts/mt7981_h3c_magic-nx30-pro.dts
lines = ub_new.splitlines(keepends=True)
dts_hdr_idx = None
for i, line in enumerate(lines):
    if line.startswith("+++ b/arch/arm/dts/mt7981_h3c_magic-nx30-pro.dts"):
        dts_hdr_idx = i + 1
        break
assert dts_hdr_idx is not None and lines[dts_hdr_idx].startswith("@@ -0,0 +1,"), "U-Boot DTS hunk header not found"

count = 0
for j in range(dts_hdr_idx + 1, len(lines)):
    if lines[j].startswith("--- "):
        break
    if lines[j].startswith("+"):
        count += 1
lines[dts_hdr_idx] = f"@@ -0,0 +1,{count} @@\n"

with open(uboot_path, "w") as f:
    f.writelines(lines)

# 3. filogic.mk IMAGE_SIZE inside Device/h3c_magic-nx30-pro
with open(mk_path, "r") as f:
    mk = f.read()

mk_new, n = re.subn(
    r'(define Device/h3c_magic-nx30-pro.*?IMAGE_SIZE\s*:=\s*)[0-9]+k',
    rf'\g<1>{img_size_k}',
    mk,
    count=1,
    flags=re.S,
)
assert n == 1, "Failed to update IMAGE_SIZE in filogic.mk"
with open(mk_path, "w") as f:
    f.write(mk_new)

# 4. 02_network MAC lookup (u-boot-env first, fallback to pdt_data_1)
with open(net_path, "r") as f:
    net = f.read()
if "mtd_get_mac_ascii u-boot-env ethaddr" not in net:
    net, n = re.subn(
        r'(\th3c,magic-nx30-pro\)\n)\t\twan_mac=\$\(mtd_get_mac_ascii pdt_data_1 ethaddr\)',
        r'\g<1>\t\twan_mac=$(mtd_get_mac_ascii u-boot-env ethaddr)\n\t\t[ -z "$wan_mac" ] && wan_mac=$(mtd_get_mac_ascii pdt_data_1 ethaddr 2>/dev/null)',
        net,
        count=1,
    )
    assert n == 1, "Failed to update 02_network"
    with open(net_path, "w") as f:
        f.write(net)

# 5. 11_fix_wifi_mac MAC lookup (u-boot-env first, fallback to pdt_data_1)
with open(wifi_path, "r") as f:
    wifi = f.read()
if "mtd_get_mac_ascii u-boot-env ethaddr" not in wifi:
    wifi, n = re.subn(
        r'(\th3c,magic-nx30-pro\)\n)\t\taddr=\$\(mtd_get_mac_ascii pdt_data_1 ethaddr\)',
        r'\g<1>\t\taddr=$(mtd_get_mac_ascii u-boot-env ethaddr)\n\t\t[ -z "$addr" ] && addr=$(mtd_get_mac_ascii pdt_data_1 ethaddr 2>/dev/null)',
        wifi,
        count=1,
    )
    assert n == 1, "Failed to update 11_fix_wifi_mac"
    with open(wifi_path, "w") as f:
        f.write(wifi)
PYEOF

# Verify U-Boot patch applies cleanly
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
mkdir -p "$TMPD/configs" "$TMPD/arch/arm/dts" "$TMPD/defenvs"
patch -d "$TMPD" -p1 --dry-run < "$UBOOT_PATCH" >/dev/null
echo "Verified: U-Boot patch applies cleanly with patch --dry-run."
echo "Done! Ready to build."
