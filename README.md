# H3C Magic NX30 Pro — ImmortalWrt 25.12.2 大分区 (122.5 MiB) 编译与刷机完整指南

[简体中文](README.md) | [English](README.en.md)

本仓库提供完整的图文教程、自动化辅助脚本、已修改的 ImmortalWrt Fork 子模块（git submodule）以及实测可用的预编译固件，帮助任何人一步步将 **H3C Magic NX30 Pro**（MT7981B，128 MiB SPI-NAND）的可用 `/overlay` 空间从默认的 **~4.5 MiB** 扩容至 **~81.8 MiB**（`ubi` 分区 **122.5 MiB**，`0x7a80000`）。

---

## 扩容前后实测对比（真机实测）

| 指标 | 官方默认 ImmortalWrt 25.12.2 | 大分区 Big-MTD (122.5 MiB `ubi`) |
| --- | --- | --- |
| `mtd4` (`ubi`) 大小 | `0x04000000` (64.0 MiB) | **`0x07a80000` (122.5 MiB)** |
| `/overlay` 总空间 | 4.5 MiB | **81.76 MiB（提升约 18 倍）** |
| `/overlay` 可用空间 | 4.0 MiB | **76.71–80.93 MiB** *（已内置 PassWall + Xray-core + TUN）* |
| 闲置原厂分区 | 50.5 MiB (`pdt_data`, `pdt_data_1`, `exp`, `plugin`) + 20.5 MiB 原厂残留 UBI 卷 | 全部合并回收至 `ubi` |

### LuCI 真机运行截图（ImmortalWrt 25.12.2 大分区）

| 系统总览 | 软件包管理（`81.76 MiB` 磁盘空间） |
| :---: | :---: |
| ![LuCI Overview](screenshots/luci-overview.png) | ![LuCI Software](screenshots/luci-software.png) |

| 挂载点（`/dev/ubi0_1` → `/overlay`） | PassWall + Xray-core 正常运行 |
| :---: | :---: |
| ![LuCI Mount Points](screenshots/luci-mounts.png) | ![LuCI PassWall](screenshots/luci-passwall.png) |

---

## 为什么官方默认固件只有 ~4.5 MiB `/overlay`？

1. H3C Magic NX30 Pro 配备 **128 MiB SPI-NAND** 闪存，但上游 OpenWrt/ImmortalWrt 默认沿用原厂 **64 MiB** 的 `ubi` 分区（`0x0580000–0x4580000`），导致后续 **50.5 MiB** 的原厂分区（`pdt_data`、`pdt_data_1`、`exp`、`plugin`）以及末尾 8 MiB 全部闲置。
2. 从原厂刷入 OpenWrt/ImmortalWrt 后，`ubi0` 中往往残留原厂 UBI 卷（`kernel`、`kernel2`、`rootfs2`、`u-boot-env`，共约 20.5 MiB），进一步把 `rootfs_data` 挤压到仅剩 **~4.5 MiB**。
3. **关键避坑点（MAC 地址）：** 上游 ImmortalWrt 默认从 `pdt_data_1` (`mtd6`) 读取出厂 MAC 地址。在把 `pdt_data`–`plugin` 合并进 `ubi` 之前，必须先将 `ethaddr` 写入 `u-boot-env` (`mtd1`，512 KiB，ImmortalWrt 默认未使用)，并修改 `02_network` 和 `11_fix_wifi_mac` 优先从 `u-boot-env` 读取 MAC（兼容回退到 `pdt_data_1`）。

### 分区布局对比

| 分区 | 起始偏移 | 默认大小 | 大分区大小 | 说明 |
| --- | --- | --- | --- | --- |
| `BL2` (`mtd0`) | `0x0000000` | `0x0100000` (1 MiB) | `0x0100000` (1 MiB) | 保持不变 |
| `u-boot-env` (`mtd1`) | `0x0100000` | `0x0080000` (512 KiB) | `0x0080000` (512 KiB) | 用于保存迁移后的 `ethaddr=<MAC>` |
| `Factory` (`mtd2`) | `0x0180000` | `0x0200000` (2 MiB) | `0x0200000` (2 MiB) | 无线 EEPROM 校准数据 — **切勿覆盖** |
| `FIP` (`mtd3`) | `0x0380000` | `0x0200000` (2 MiB) | `0x0200000` (2 MiB) | 刷入配套的大分区 U-Boot FIP |
| `ubi` (`mtd4`) | `0x0580000` | `0x4000000` (64 MiB) | **`0x7a80000` (122.5 MiB)** | 占用剩余全部 128 MiB 闪存（`0x0580000–0x8000000`） |
| `pdt_data`..`plugin` | `0x4580000` | `0x3280000` (50.5 MiB) | *（已合并进 `ubi`）* | 空间已回收 |

---

## 仓库目录说明

- `immortalwrt/` — Git 子模块，指向已修改的 ImmortalWrt `v25.12.2` 分支（`copperlib/immortalwrt`，分支 `h3c-nx30-pro-big-mtd`）。
- `releases/v25.12.2-big-mtd/` — 预编译好的大分区完整产物（`bl31-uboot.fip`、`initramfs-recovery.itb`、`squashfs-sysupgrade.itb`、`preloader.bin`、`manifest`、`SHA256SUMS` 以及离线 `kmod-mtd-rw` 安装包）。
  - 预装组件：`luci-app-passwall`（含中文语言包）、`xray-core`、`geoview`、`kmod-tun`、`dnsmasq-full`、`uboot-envtools`。
  - 已精简（旁路由固件）：移除 `ppp`、`ppp-mod-pppoe`、`luci-proto-ppp`。
- `patches/0001-h3c-nx30-pro-big-mtd-122.5m.patch` — 干净的 5 文件参考补丁。
- `scripts/` — 自动化辅助脚本（支持自定义分区大小、自定义 MAC、自定义软件包）：
  - `scripts/backup-mtd.sh`：自动 SSH 备份关键分区并校验 SHA256
  - `scripts/migrate-mac.sh`：自动迁移出厂 MAC 到 `u-boot-env`（或指定自定义 MAC）
  - `scripts/apply-big-mtd-patch.sh`：自定义 `ubi` 大小（`122.5m` / `114.5m` / `112m` / 自定义十六进制）
  - `scripts/configure-build.sh`：一键生成 `.config`（支持 `--side-router`、`--passwall`、`--tun`、`--extra-pkgs`）
- `screenshots/` — LuCI 真机运行截图。

---

## 快速开始：克隆本仓库

```bash
git clone --recursive https://github.com/copperlib/immortalwrt-h3c-nx30-pro-big-mtd-guide.git
cd immortalwrt-h3c-nx30-pro-big-mtd-guide
```

> 如果克隆时忘记加 `--recursive`，请补运行：
> ```bash
> git submodule update --init --recursive
> ```

---

## 第一步：备份原机关键分区（强烈建议，必做！）

在修改任何分区之前，先备份 `BL2`、`u-boot-env`、`Factory`、`FIP` 和 `pdt_data_1` 并自动校验 SHA256：

```bash
./scripts/backup-mtd.sh 192.168.1.1 ./my-nx30pro-backup
```
*（将 `192.168.1.1` 替换为你的路由器当前 IP，请妥善保存 `my-nx30pro-backup/`，尤其是 `Factory` 分区！）*

---

## 第二步：保存（或自定义）出厂 MAC 地址

在 `pdt_data_1` 被合并到 `ubi` 之前，将出厂 `ethaddr` 写入 `u-boot-env` (`mtd1`)：

```bash
# 自动从 pdt_data_1 读取出厂 MAC 并写入 u-boot-env (mtd1)：
./scripts/migrate-mac.sh 192.168.1.1

# 或者手动指定自定义 MAC 地址：
./scripts/migrate-mac.sh 192.168.1.1 --mac AA:BB:CC:DD:EE:FF
```

---

## 第三步：自行编译定制大分区固件 *（可选 — 如直接使用预编译固件可跳到第四步）*

如果直接使用我们预编译好的旁路由大分区固件（内置 `PassWall + Xray-core + TUN`，无 `ppp`），校验文件完整性后直接跳到 **第四步**：

```bash
(cd releases/v25.12.2-big-mtd && sha256sum -c SHA256SUMS)
```

如果需要自定义分区大小或增减软件包，按以下步骤编译：

### 3.1 安装 Ubuntu/Debian 编译依赖
```bash
sudo apt update && sudo apt install -y \
  build-essential clang flex bison g++ gawk gcc-multilib g++-multilib \
  gettext git libncurses-dev libssl-dev python3-setuptools rsync \
  swig unzip zlib1g-dev file wget time
```

### 3.2 更新并安装 Feeds
```bash
cd immortalwrt
./scripts/feeds update -a && ./scripts/feeds install -a
cd ..
```

### 3.3 *（可选）* 自定义 `ubi` 分区大小
子模块默认配置为 **`122.5m` (`0x7a80000`)**。如需改为 `114.5m` (`0x7280000`，末尾保留 8 MiB)、`112m` (`0x7000000`) 或任意 128 KiB 对齐的十六进制大小：

```bash
./scripts/apply-big-mtd-patch.sh --tree ./immortalwrt --size 122.5m
# 其他示例：--size 114.5m | --size 112m | --size 0x7000000
```

### 3.4 生成 `.config`
```bash
# 复现本仓库预编译旁路由配置（PassWall + Xray-core + TUN，移除 PPP/PPPoE）：
./scripts/configure-build.sh --tree ./immortalwrt --side-router --passwall --tun

# 或者主路由配置（保留 PPP/PPPoE）并添加自定义软件包：
./scripts/configure-build.sh --tree ./immortalwrt --passwall --tun --extra-pkgs "luci-app-ttyd htop"
```

### 3.5 下载源码并编译
```bash
cd immortalwrt
make download -j8
make -j$(nproc)
```
编译产物位于 `immortalwrt/bin/targets/mediatek/filogic/`：
- `immortalwrt-mediatek-filogic-h3c_magic-nx30-pro-bl31-uboot.fip`
- `immortalwrt-mediatek-filogic-h3c_magic-nx30-pro-initramfs-recovery.itb`
- `immortalwrt-mediatek-filogic-h3c_magic-nx30-pro-squashfs-sysupgrade.itb`

---

## 第四步：刷入大分区 U-Boot (`FIP`) + 恢复镜像 + 正式固件

> **重要警告：** 必须**先刷入**配套的大分区 **`bl31-uboot.fip`**！绝对不要在旧 64 MiB U-Boot 上直接刷大分区 `sysupgrade.itb`（反之亦然）。

将 `ART_DIR` 设为 `./releases/v25.12.2-big-mtd` 或你刚编译的 `./immortalwrt/bin/targets/mediatek/filogic`。

### 方法 A：免拆机 / 无 TTL 串口刷机（SSH + TFTP 恢复）

#### 4A.1 通过 SSH 刷入大分区 `FIP`
OpenWrt 使用 Dropbear（无 `sftp-server`），请使用 `scp -O`：
```bash
ART_DIR=./releases/v25.12.2-big-mtd
ROUTER_IP=192.168.1.1

scp -O "$ART_DIR/immortalwrt-mediatek-filogic-h3c_magic-nx30-pro-bl31-uboot.fip" root@${ROUTER_IP}:/tmp/
# 可选（如果路由器暂时无法联网安装 kmod-mtd-rw，可同时上传离线包）：
scp -O "$ART_DIR/kmod-mtd-rw-6.12.103.2021.02.28~e8776739-r1.apk" root@${ROUTER_IP}:/tmp/
```

SSH 登录路由器并写入 `FIP`：
```sh
# 1. 核对 FIP 的 SHA256 是否与 SHA256SUMS 一致！
sha256sum /tmp/immortalwrt-mediatek-filogic-h3c_magic-nx30-pro-bl31-uboot.fip

# 2. 安装 kmod-mtd-rw（在线或离线二选一）：
apk update && apk add kmod-mtd-rw
# 离线安装（适用于 ImmortalWrt 25.12.2 内核 6.12.103）：
# apk add --no-network --allow-untrusted /tmp/kmod-mtd-rw-6.12.103.2021.02.28~e8776739-r1.apk

# 3. 解锁只读 FIP 分区并刷入新的大分区 U-Boot FIP：
insmod mtd-rw i_want_a_brick=1
mtd write /tmp/immortalwrt-mediatek-filogic-h3c_magic-nx30-pro-bl31-uboot.fip FIP

# 4. 可选：重启前回读校验写入是否完整：
SZ=$(wc -c < /tmp/immortalwrt-mediatek-filogic-h3c_magic-nx30-pro-bl31-uboot.fip)
head -c "$SZ" /dev/mtd3 | sha256sum
```

#### 4A.2 通过 TFTP 启动大分区 `initramfs-recovery.itb`
1. 用网线将电脑直连 NX30 Pro 的任意 LAN 口，并将电脑以太网静态 IP 设为 **`192.168.1.254/24`**。
2. 在电脑上启动 TFTP 服务指向 `$ART_DIR`（**请勿重命名文件** — U-Boot 写死请求 `immortalwrt-mediatek-filogic-h3c_magic-nx30-pro-initramfs-recovery.itb`）：
   ```bash
   sudo dnsmasq --no-daemon --port=0 --enable-tftp --tftp-root="$(realpath "$ART_DIR")"
   ```
3. 路由器断电。**按住 Reset 键不放再上电**，直到**红灯常亮**（约 5–8 秒）后松手。
4. U-Boot 会自动通过 TFTP 拉取 `initramfs-recovery.itb` 并在内存中启动，管理 IP 为 **`192.168.1.1`**。

#### 4A.3 格式化 `ubi` 为 122.5 MiB 并刷入正式固件
将两个 `.itb` 文件上传到恢复系统的 `/tmp`（`192.168.1.1`，默认无密码）：
```bash
scp -O "$ART_DIR/immortalwrt-mediatek-filogic-h3c_magic-nx30-pro-initramfs-recovery.itb" \
       "$ART_DIR/immortalwrt-mediatek-filogic-h3c_magic-nx30-pro-squashfs-sysupgrade.itb" \
       root@192.168.1.1:/tmp/
```

SSH 登录 `root@192.168.1.1` 执行格式化与刷机：
```sh
# 1. 确认 mtd4 已经变为 122.5 MiB (07a80000)：
cat /proc/mtd

# 2. 彻底格式化 mtd4（清除旧 64 MiB 布局与原厂残留 UBI 卷）：
ubidetach -p /dev/mtd4 2>/dev/null || true
ubiformat /dev/mtd4 -y
ubiattach -p /dev/mtd4

# 3. 重建 ubootenv、ubootenv2 和 recovery 卷：
ubimkvol /dev/ubi0 -n 0 -N ubootenv -s 1MiB
ubimkvol /dev/ubi0 -n 1 -N ubootenv2 -s 1MiB
ubimkvol /dev/ubi0 -n 2 -N recovery -s 22MiB
ubiupdatevol /dev/ubi0_2 /tmp/immortalwrt-mediatek-filogic-h3c_magic-nx30-pro-initramfs-recovery.itb

# 4. 刷入大分区正式固件：
sysupgrade -n /tmp/immortalwrt-mediatek-filogic-h3c_magic-nx30-pro-squashfs-sysupgrade.itb
```

### 方法 B：使用 TTL 串口线（U-Boot 菜单刷机）
1. 在电脑 `192.168.1.254` 启动 TFTP 服务指向 `$ART_DIR`。
2. 在 U-Boot 菜单中依次操作：
   - 选择 **选项 6**（*Load BL31+U-Boot FIP via TFTP then write to NAND*）→ 重启进入新 U-Boot。
   - 进入 U-Boot 命令行擦除旧 `ubi` 分区：
     ```text
     ubi detach
     mtd erase ubi
     reset
     ```
   - 选择 **选项 5**（*Load recovery system via TFTP then write to NAND*）。
   - 选择 **选项 4**（*Load production system via TFTP then write to NAND*），完成后选 **选项 2** 启动系统。

---

## 第五步：刷机后验证与旁路由常见排查

### 5.1 验证大分区、MAC 与 TUN
```sh
cat /proc/mtd          # mtd4: 07a80000 00020000 "ubi" (122.5 MiB)
df -h / /overlay /rom  # /overlay 总计约 81.8 MiB，可用约 76.7+ MiB
ubinfo -a              # 仅包含干净的 fit、rootfs_data、recovery、ubootenv、ubootenv2
ip link show br-lan    # 确认出厂 MAC 已正确恢复
ls -l /dev/net/tun     # 确认 kmod-tun 已启用
```

### 5.2 旁路由网络、时间同步与软件源排查
- **旁路由 LAN 网关与 DNS：** 旁路由无 WAN 口 DHCP，需手动设置 LAN 网关和 DNS 以生成 `/tmp/resolv.conf.d/resolv.conf.auto`：
  ```sh
  uci set network.lan.gateway='192.168.1.1'
  uci del network.lan.dns 2>/dev/null
  uci add_list network.lan.dns='192.168.1.1'
  uci add_list network.lan.dns='223.5.5.5'
  uci commit network && /etc/init.d/network reload
  ```
- **`apk update` 报 `certificate is not yet valid`：** 路由器无 RTC 电池，先同步一次 NTP 时间：
  ```sh
  ntpd -n -q -p ntp.aliyun.com
  ```
- **切换国内快速 APK 软件源（如中科大 USTC 或 CERNET）：**
  ```sh
  sed -i 's,https://[^/]*/[^/]*,https://mirrors.ustc.edu.cn/immortalwrt,g' /etc/apk/repositories.d/distfeeds.list
  uci set system.@imm_init[0].apk_mirror='https://mirrors.ustc.edu.cn/immortalwrt'
  uci commit system && apk update
  ```
- **PassWall DNS 与 IPv6 DNS 泄露排查：**
  - 在 **PassWall → DNS** 中推荐配置：**DNS 分流 = `ChinaDNS-NG`**、**过滤模式 = `通过 TCP 请求 DNS`**、**默认 DNS = `远程 DNS`**（可避免 `raw.githubusercontent.com` 等未命中列表的域名回落国内 DNS 被污染为 `0.0.0.0`）。
  - 如果 Ubuntu/Linux 客户端接入旁路由后仍解析出 `0.0.0.0`，请检查 `resolvectl status` 是否被主路由的 IPv6 RA DNS（如 `fe80::1`）抢占；在客户端网卡关闭 IPv6 或关闭 IPv6 自动 DNS 即可解决。

---

## 日后固件升级说明
- **常规升级：** 直接在 LuCI（*系统 → 备份与升级*）或命令行用 `sysupgrade` 刷入基于本**大分区**布局编译的新版 `squashfs-sysupgrade.itb` 即可，无需再次刷写 `FIP` 或格式化 `ubi`。
- **防变砖提醒：** 切勿在已刷大分区 `FIP` 的机器上直接刷入官方 64 MiB `h3c_magic-nx30-pro` 固件（除非同时回刷原版 `FIP` 并重新格式化 `ubi`），否则会因 `ubi` 分区大小不匹配导致无法挂载并循环重启。

## 一些有用的链接
- https://chariri.moe/archives/2383/h3c-nx30-pro-openwrt-new-stock-firmware-no-ttl/
- https://blog.fernvenue.com/archives/try-openwrt-on-nx30-pro/
