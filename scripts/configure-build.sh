#!/usr/bin/env bash
# Generate a clean ImmortalWrt .config for H3C Magic NX30 Pro (Big-MTD) with optional
# side-router (no PPP/PPPoE), PassWall + Xray-core, TUN support, and extra packages.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: configure-build.sh [options]

Options:
  --tree <dir>            Path to ImmortalWrt source tree (default: ./immortalwrt)
  --side-router           Remove ppp, ppp-mod-pppoe, luci-proto-ppp (for bypass/side router)
  --passwall              Include luci-app-passwall + xray-core + geoview + zh-cn i18n (lean, no Rust/Sing-Box)
  --tun                   Include kmod-tun (TUN interface support)
  --extra-pkgs "<list>"   Space-separated extra package names to enable (=y)
  --no-defconfig          Write .config only without running "make defconfig"
  -h, --help              Show this help

Example (reproduces this repo's release build):
  ./scripts/configure-build.sh --tree ./immortalwrt --side-router --passwall --tun
EOF
}

TREE="./immortalwrt"
SIDE_ROUTER=0
PASSWALL=0
TUN=0
EXTRA_PKGS=""
RUN_DEFCONFIG=1

while [[ $# -gt 0 ]]; do
  case "$1" in
    --tree)         TREE="${2:-}"; shift 2 ;;
    --side-router)  SIDE_ROUTER=1; shift ;;
    --passwall)     PASSWALL=1; shift ;;
    --tun)          TUN=1; shift ;;
    --extra-pkgs)   EXTRA_PKGS="${2:-}"; shift 2 ;;
    --no-defconfig) RUN_DEFCONFIG=0; shift ;;
    -h|--help)      usage; exit 0 ;;
    *)              echo "Unknown argument: $1" >&2; usage; exit 1 ;;
  esac
done

if [[ ! -d "$TREE" ]]; then
  echo "Error: ImmortalWrt tree not found at $TREE" >&2
  exit 1
fi

CFG="$TREE/.config"

cat > "$CFG" <<'EOF'
CONFIG_TARGET_mediatek=y
CONFIG_TARGET_mediatek_filogic=y
CONFIG_TARGET_mediatek_filogic_DEVICE_h3c_magic-nx30-pro=y

# Default ImmortalWrt packages + LuCI + Chinese defaults
CONFIG_PACKAGE_luci=y
CONFIG_PACKAGE_default-settings-chn=y
CONFIG_PACKAGE_dnsmasq-full=y
CONFIG_PACKAGE_uboot-envtools=y
EOF

if [[ "$TUN" -eq 1 ]]; then
  cat >> "$CFG" <<'EOF'

# TUN support
CONFIG_PACKAGE_kmod-tun=y
EOF
fi

if [[ "$PASSWALL" -eq 1 ]]; then
  cat >> "$CFG" <<'EOF'

# PassWall + Xray-core (lean: no Rust/Sing-Box/HAProxy bloat)
CONFIG_PACKAGE_luci-app-passwall=y
CONFIG_PACKAGE_luci-i18n-passwall-zh-cn=y
CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Xray=y
CONFIG_PACKAGE_luci-app-passwall_INCLUDE_V2ray_Geoview=y
# CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Haproxy is not set
# CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Shadowsocks_Rust_Client is not set
# CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Shadowsocks_Rust_Server is not set
# CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Simple_Obfs is not set
# CONFIG_PACKAGE_luci-app-passwall_INCLUDE_SingBox is not set
# CONFIG_PACKAGE_luci-app-passwall_INCLUDE_V2ray_Plugin is not set
CONFIG_PACKAGE_xray-core=y
EOF
fi

if [[ "$SIDE_ROUTER" -eq 1 ]]; then
  cat >> "$CFG" <<'EOF'

# Remove PPP/PPPoE (side router)
# CONFIG_PACKAGE_ppp is not set
# CONFIG_PACKAGE_ppp-mod-pppoe is not set
# CONFIG_PACKAGE_luci-proto-ppp is not set
EOF
fi

if [[ -n "$EXTRA_PKGS" ]]; then
  echo "" >> "$CFG"
  echo "# Extra user packages" >> "$CFG"
  for pkg in $EXTRA_PKGS; do
    echo "CONFIG_PACKAGE_${pkg}=y" >> "$CFG"
  done
fi

echo "Wrote $CFG"
if [[ "$RUN_DEFCONFIG" -eq 1 ]]; then
  echo "Running make defconfig in $TREE..."
  make -C "$TREE" defconfig
fi
