# H3C Magic NX30 Pro — ImmortalWrt 25.12.2 Big-MTD (122.5 MiB) Build & Flash Guide

[简体中文](README.md) | [English](README.en.md)

A complete, reproducible step-by-step guide, helper scripts, forked ImmortalWrt submodule, and prebuilt binaries to expand the **H3C Magic NX30 Pro** (MT7981B, 128 MiB SPI-NAND) from **~4.5 MiB `/overlay`** (default 64 MiB `ubi`) to **~81.8 MiB `/overlay`** (**122.5 MiB `ubi`**, `0x7a80000`).

---

## Before vs. After (Verified on Live Hardware)

| Metric | Default ImmortalWrt 25.12.2 | Big-MTD (122.5 MiB `ubi`) |
| --- | --- | --- |
| `mtd4` (`ubi`) size | `0x04000000` (64.0 MiB) | **`0x07a80000` (122.5 MiB)** |
| `/overlay` total space | 4.5 MiB | **81.76 MiB (~18× larger)** |
| `/overlay` free space | 4.0 MiB | **76.71–80.93 MiB** *(with PassWall + Xray-core + TUN preinstalled)* |
| Unused stock partitions | 50.5 MiB (`pdt_data`, `pdt_data_1`, `exp`, `plugin`) + 20.5 MiB leftover stock UBI volumes | Fully reclaimed into `ubi` |

### Live LuCI Screenshots (Running Big-MTD ImmortalWrt 25.12.2)

| System Overview | Package Manager (`81.76 MiB` Disk Space) |
| :---: | :---: |
| ![LuCI Overview](screenshots/luci-overview.png) | ![LuCI Software](screenshots/luci-software.png) |

| Mount Points (`/dev/ubi0_1` → `/overlay`) | PassWall + Xray-core Running |
| :---: | :---: |
| ![LuCI Mount Points](screenshots/luci-mounts.png) | ![LuCI PassWall](screenshots/luci-passwall.png) |

---

## Why Default ImmortalWrt Only Leaves ~4.5 MiB `/overlay`

1. The H3C Magic NX30 Pro has a **128 MiB SPI-NAND** flash, but upstream OpenWrt/ImmortalWrt keeps the stock `ubi` boundary at **64 MiB** (`0x0580000–0x4580000`), leaving **50.5 MiB** tied up in unused stock partitions (`pdt_data`, `pdt_data_1`, `exp`, `plugin`) plus 8 MiB at the end of flash.
2. When migrating from stock H3C firmware, leftover stock UBI volumes (`kernel`, `kernel2`, `rootfs2`, `u-boot-env`, ~20.5 MiB) often remain inside `ubi0`, shrinking `rootfs_data` to only **~4.5 MiB**.
3. **Critical MAC Address Caveat:** Upstream ImmortalWrt reads the factory MAC address from `pdt_data_1` (`mtd6`). Before merging `pdt_data`–`plugin` into `ubi`, we copy `ethaddr` into `u-boot-env` (`mtd1`, 512 KiB, unused by ImmortalWrt) and patch `02_network` & `11_fix_wifi_mac` to read `u-boot-env` first (falling back to `pdt_data_1`).

### Partition Layout Comparison

| Partition | Offset | Default Size | Big-MTD Size | Notes |
| --- | --- | --- | --- | --- |
| `BL2` (`mtd0`) | `0x0000000` | `0x0100000` (1 MiB) | `0x0100000` (1 MiB) | Unchanged |
| `u-boot-env` (`mtd1`) | `0x0100000` | `0x0080000` (512 KiB) | `0x0080000` (512 KiB) | Stores preserved `ethaddr=<MAC>` |
| `Factory` (`mtd2`) | `0x0180000` | `0x0200000` (2 MiB) | `0x0200000` (2 MiB) | Wi-Fi EEPROM calibration — **never overwrite** |
| `FIP` (`mtd3`) | `0x0380000` | `0x0200000` (2 MiB) | `0x0200000` (2 MiB) | Updated to Big-MTD U-Boot FIP |
| `ubi` (`mtd4`) | `0x0580000` | `0x4000000` (64 MiB) | **`0x7a80000` (122.5 MiB)** | Full remaining flash (`0x0580000–0x8000000`) |
| `pdt_data`..`plugin` | `0x4580000` | `0x3280000` (50.5 MiB) | *(merged into `ubi`)* | Reclaimed |

---

## Repository Contents

- `immortalwrt/` — Git submodule pointing to our forked & patched ImmortalWrt `v25.12.2` branch (`copperlib/immortalwrt`, branch `h3c-nx30-pro-big-mtd`).
- `releases/v25.12.2-big-mtd/` — Prebuilt Big-MTD images (`bl31-uboot.fip`, `initramfs-recovery.itb`, `squashfs-sysupgrade.itb`, `preloader.bin`, manifest, `SHA256SUMS`, and offline `kmod-mtd-rw` APK).
  - Preinstalled extras: `luci-app-passwall` (+ Chinese i18n), `xray-core`, `geoview`, `kmod-tun`, `dnsmasq-full`, `uboot-envtools`.
  - Removed (side-router build): `ppp`, `ppp-mod-pppoe`, `luci-proto-ppp`.
- `patches/0001-h3c-nx30-pro-big-mtd-122.5m.patch` — Clean 5-file reference patch.
- `scripts/` — Automation scripts for backup, MAC migration, custom MTD size, and build configuration:
  - `scripts/backup-mtd.sh`
  - `scripts/migrate-mac.sh`
  - `scripts/apply-big-mtd-patch.sh`
  - `scripts/configure-build.sh`
- `screenshots/` — Live LuCI verification screenshots.

---

## Quick Start: Clone This Repo

```bash
git clone --recursive https://github.com/copperlib/immortalwrt-h3c-nx30-pro-big-mtd-guide.git
cd immortalwrt-h3c-nx30-pro-big-mtd-guide
```

> If you already cloned without `--recursive`, run:
> ```bash
> git submodule update --init --recursive
> ```

---

## Step 1: Back Up Critical MTD Partitions (Mandatory!)

Before touching anything on your router, back up `BL2`, `u-boot-env`, `Factory`, `FIP`, and `pdt_data_1` and verify every SHA256 checksum:

```bash
./scripts/backup-mtd.sh 192.168.1.1 ./my-nx30pro-backup
```
*(Replace `192.168.1.1` with your router's current IP. Store `my-nx30pro-backup/` somewhere safe — especially `Factory`!)*

---

## Step 2: Preserve (or Customize) Your Factory MAC Address

Copy your router's factory `ethaddr` from `pdt_data_1` into `u-boot-env` (`mtd1`) before `pdt_data_1` is merged into `ubi`:

```bash
# Auto-read factory MAC from pdt_data_1 and save to u-boot-env (mtd1):
./scripts/migrate-mac.sh 192.168.1.1

# Or set a custom MAC address:
./scripts/migrate-mac.sh 192.168.1.1 --mac AA:BB:CC:DD:EE:FF
```

---

## Step 3: Build Your Own Custom Big-MTD ROM *(Optional — or use `releases/v25.12.2-big-mtd/`)*

If you want to use our prebuilt side-router firmware (`PassWall + Xray-core + TUN`, no `ppp`), verify checksums and skip directly to **Step 4**:

```bash
(cd releases/v25.12.2-big-mtd && sha256sum -c SHA256SUMS)
```

To build your own custom image (custom MTD size, custom packages, or main-router build with PPPoE):

### 3.1 Install Ubuntu/Debian Host Build Dependencies
```bash
sudo apt update && sudo apt install -y \
  build-essential clang flex bison g++ gawk gcc-multilib g++-multilib \
  gettext git libncurses-dev libssl-dev python3-setuptools rsync \
  swig unzip zlib1g-dev file wget time
```

### 3.2 Update & Install Feeds
```bash
cd immortalwrt
./scripts/feeds update -a && ./scripts/feeds install -a
cd ..
```

### 3.3 *(Optional)* Customize MTD Partition Size
The submodule defaults to **`122.5m` (`0x7a80000`)**. If you prefer `114.5m` (`0x7280000`, reserves 8 MiB at end of flash), `112m` (`0x7000000`), or any 128 KiB-aligned hex size:

```bash
./scripts/apply-big-mtd-patch.sh --tree ./immortalwrt --size 122.5m
# Other examples: --size 114.5m | --size 112m | --size 0x7000000
```

### 3.4 Generate `.config`
```bash
# Reproduce our side-router build (PassWall + Xray-core + TUN, no PPP/PPPoE):
./scripts/configure-build.sh --tree ./immortalwrt --side-router --passwall --tun

# Or main-router build (keeps PPP/PPPoE) with custom extra packages:
./scripts/configure-build.sh --tree ./immortalwrt --passwall --tun --extra-pkgs "luci-app-ttyd htop"
```

### 3.5 Download Sources & Compile
```bash
cd immortalwrt
make download -j8
make -j$(nproc)
```
Build outputs will be in `immortalwrt/bin/targets/mediatek/filogic/`:
- `immortalwrt-mediatek-filogic-h3c_magic-nx30-pro-bl31-uboot.fip`
- `immortalwrt-mediatek-filogic-h3c_magic-nx30-pro-initramfs-recovery.itb`
- `immortalwrt-mediatek-filogic-h3c_magic-nx30-pro-squashfs-sysupgrade.itb`

---

## Step 4: Flash Big-MTD U-Boot (`FIP`) + Recovery + Sysupgrade

> **CRITICAL:** Always flash the matching Big-MTD **`bl31-uboot.fip`** **first**. Never flash a Big-MTD `sysupgrade.itb` on top of a 64 MiB U-Boot (or vice versa).

Set `ART_DIR` to either `./releases/v25.12.2-big-mtd` or `./immortalwrt/bin/targets/mediatek/filogic`.

### Method A: Without Serial Cable (SSH + TFTP Recovery)

#### 4A.1 Flash Big-MTD `FIP` via SSH
Use `scp -O` (legacy SCP protocol for OpenWrt's Dropbear):
```bash
ART_DIR=./releases/v25.12.2-big-mtd
ROUTER_IP=192.168.1.1

scp -O "$ART_DIR/immortalwrt-mediatek-filogic-h3c_magic-nx30-pro-bl31-uboot.fip" root@${ROUTER_IP}:/tmp/
# Optional (if router has no internet/apk mirror access, copy matching offline kmod-mtd-rw):
scp -O "$ART_DIR/kmod-mtd-rw-6.12.103.2021.02.28~e8776739-r1.apk" root@${ROUTER_IP}:/tmp/
```

SSH into the router and write `FIP`:
```sh
# 1. Verify FIP checksum matches SHA256SUMS!
sha256sum /tmp/immortalwrt-mediatek-filogic-h3c_magic-nx30-pro-bl31-uboot.fip

# 2. Install kmod-mtd-rw (online OR offline):
apk update && apk add kmod-mtd-rw
# Offline alternative (for ImmortalWrt 25.12.2 kernel 6.12.103):
# apk add --no-network --allow-untrusted /tmp/kmod-mtd-rw-6.12.103.2021.02.28~e8776739-r1.apk

# 3. Unlock read-only FIP partition and write new Big-MTD U-Boot FIP:
insmod mtd-rw i_want_a_brick=1
mtd write /tmp/immortalwrt-mediatek-filogic-h3c_magic-nx30-pro-bl31-uboot.fip FIP

# 4. Optional read-back verification before rebooting:
SZ=$(wc -c < /tmp/immortalwrt-mediatek-filogic-h3c_magic-nx30-pro-bl31-uboot.fip)
head -c "$SZ" /dev/mtd3 | sha256sum
```

#### 4A.2 Boot Big-MTD `initramfs-recovery.itb` via TFTP
1. Connect your PC directly to a LAN port on the NX30 Pro and set your PC Ethernet IP to **`192.168.1.254/24`**.
2. Start a TFTP server serving `$ART_DIR` (**keep the exact original filenames** — U-Boot requests `immortalwrt-mediatek-filogic-h3c_magic-nx30-pro-initramfs-recovery.itb`):
   ```bash
   sudo dnsmasq --no-daemon --port=0 --enable-tftp --tftp-root="$(realpath "$ART_DIR")"
   ```
3. Power off the router. Hold the **Reset** button while powering on until the **red LED** stays on (~5–8s), then release.
4. U-Boot fetches `initramfs-recovery.itb` over TFTP and boots into RAM at **`192.168.1.1`**.

#### 4A.3 Format `ubi` to 122.5 MiB & Flash `sysupgrade.itb`
Copy both `.itb` images to `/tmp` on the recovery system (`192.168.1.1`, no password):
```bash
scp -O "$ART_DIR/immortalwrt-mediatek-filogic-h3c_magic-nx30-pro-initramfs-recovery.itb" \
       "$ART_DIR/immortalwrt-mediatek-filogic-h3c_magic-nx30-pro-squashfs-sysupgrade.itb" \
       root@192.168.1.1:/tmp/
```

SSH into `root@192.168.1.1`:
```sh
# 1. Confirm mtd4 is now 122.5 MiB (07a80000):
cat /proc/mtd

# 2. Cleanly format mtd4 (removes old 64 MiB + leftover stock H3C volumes):
ubidetach -p /dev/mtd4 2>/dev/null || true
ubiformat /dev/mtd4 -y
ubiattach -p /dev/mtd4

# 3. Recreate ubootenv, ubootenv2, and recovery volumes:
ubimkvol /dev/ubi0 -n 0 -N ubootenv -s 1MiB
ubimkvol /dev/ubi0 -n 1 -N ubootenv2 -s 1MiB
ubimkvol /dev/ubi0 -n 2 -N recovery -s 22MiB
ubiupdatevol /dev/ubi0_2 /tmp/immortalwrt-mediatek-filogic-h3c_magic-nx30-pro-initramfs-recovery.itb

# 4. Flash production Big-MTD sysupgrade:
sysupgrade -n /tmp/immortalwrt-mediatek-filogic-h3c_magic-nx30-pro-squashfs-sysupgrade.itb
```

### Method B: With TTL Serial Cable (U-Boot Bootmenu)
1. Start the TFTP server at `192.168.1.254` serving `$ART_DIR`.
2. In U-Boot bootmenu:
   - Select **Option 6** (*Load BL31+U-Boot FIP via TFTP then write to NAND*) → reboot into new U-Boot.
   - Enter U-Boot shell and erase old `ubi`:
     ```text
     ubi detach
     mtd erase ubi
     reset
     ```
   - Select **Option 5** (*Load recovery system via TFTP then write to NAND*).
   - Select **Option 4** (*Load production system via TFTP then write to NAND*), then **Option 2** to boot.

---

## Step 5: Post-Flash Verification & Side-Router Tips

### 5.1 Verify Big-MTD Storage, MAC, and TUN
```sh
cat /proc/mtd          # mtd4: 07a80000 00020000 "ubi" (122.5 MiB)
df -h / /overlay /rom  # /overlay: ~81.8 MiB total, ~76.7+ MiB available
ubinfo -a              # clean volumes: fit, rootfs_data, recovery, ubootenv, ubootenv2
ip link show br-lan    # verify factory MAC preserved
ls -l /dev/net/tun     # confirms kmod-tun is active
```

### 5.2 Side-Router Network, NTP & APK Mirror Tips
- **LAN Gateway & DNS:** On a side router (no WAN), set `lan` gateway and DNS to your main router so `/tmp/resolv.conf.d/resolv.conf.auto` is populated:
  ```sh
  uci set network.lan.gateway='192.168.1.1'
  uci del network.lan.dns 2>/dev/null
  uci add_list network.lan.dns='192.168.1.1'
  uci add_list network.lan.dns='223.5.5.5'
  uci commit network && /etc/init.d/network reload
  ```
- **SSL `certificate is not yet valid` on `apk update`:** Sync the router clock first:
  ```sh
  ntpd -n -q -p ntp.aliyun.com
  ```
- **Fast China APK Mirror:** If `downloads.immortalwrt.org` or `mirrors.vsean.net` has packet loss, switch to USTC or CERNET:
  ```sh
  sed -i 's,https://[^/]*/[^/]*,https://mirrors.ustc.edu.cn/immortalwrt,g' /etc/apk/repositories.d/distfeeds.list
  uci set system.@imm_init[0].apk_mirror='https://mirrors.ustc.edu.cn/immortalwrt'
  uci commit system && apk update
  ```
- **PassWall DNS & IPv6 DNS Leak Tips:**
  - In **PassWall → DNS**, set **DNS Shunt = `ChinaDNS-NG`**, **Filter Mode = `Requery DNS By TCP`**, and **Default DNS = `Remote DNS`** (prevents unmatched foreign domains like `raw.githubusercontent.com` from resolving to `0.0.0.0`).
  - On Linux/Ubuntu clients behind a side router, disable IPv6 (or IPv6 Automatic DNS) on the PC NIC if your main router advertises `fe80::1` via IPv6 RA and causes `systemd-resolved` to bypass your side router.

---

## Future Firmware Upgrades
- **Normal upgrades:** Use LuCI (*System → Backup / Flash Firmware*) or `sysupgrade` with any future `squashfs-sysupgrade.itb` built from this **Big-MTD** layout. No need to reflash `FIP` or reformat `ubi`.
- **Warning:** Never flash an official upstream 64 MiB `h3c_magic-nx30-pro` image onto a Big-MTD U-Boot without also reverting `FIP` and reformatting `ubi`, or the router will fail to mount `ubi` and bootloop.
