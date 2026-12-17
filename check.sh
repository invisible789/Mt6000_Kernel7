#!/usr/bin/env bash
# Automated checks for the GL-MT6000 OpenWrt main + Linux 7.4-rc (experimental) + L2 bridge offload build.
#   check.sh pre  <openwrt-dir>   after "make defconfig": source tree, extra packages, .config
#   check.sh src  <openwrt-dir>   after "make target/linux/prepare": the prepared kernel source
#   check.sh post <openwrt-dir>   after the full build: image, package manifest, rootfs
# Exit code 0 only if every check passed. "skip" lines are not failures.
set -u
STAGE="${1:?usage: check.sh pre|post <openwrt-dir>}"
DIR="${2:?usage: check.sh pre|post <openwrt-dir>}"
cd "$DIR" || { echo "no such dir: $DIR"; exit 2; }

KSERIES=7.4
KRC=-rc7     # must match target/linux/generic/kernel-7.4 from patches/
KVER=7.4$KRC

fail=0
ok()   { echo "  ok    $*"; }
bad()  { echo "  FAIL  $*"; fail=1; }
skip() { echo "  skip  $*"; }
chk()  { local d="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$d"; else bad "$d"; fi; }
has_glob() { compgen -G "$1" >/dev/null; }

# Checks against the PREPARED kernel source (after "make target/linux/prepare", or after a full build). This is what
# actually proves a fix is in the kernel, whether it comes from our patch set or from a stable release.
kernel_src_checks() {
  local ksrc
  ksrc=$(ls -d build_dir/target-*/linux-mediatek_filogic/linux-$KSERIES* 2>/dev/null | head -1)
  if [ -z "$ksrc" ]; then bad "prepared kernel source not found (run target/linux/prepare first)"; return; fi
  echo "[src] prepared kernel source ($ksrc)"
  chk "mtk_wed: WED v2 WDMA RESV_BUFF is 0x80" grep -q 'MTK_WDMA_GLO_CFG_RESV_BUFF, 0x80' "$ksrc/drivers/net/ethernet/mediatek/mtk_wed.c"
  chk "mt7986: arch timer clock-frequency is 12986200" grep -q 'clock-frequency = <12986200>' "$ksrc/arch/arm64/boot/dts/mediatek/mt7986a.dtsi"
  chk "bridge offload patch applied (dev_fill_bridge_path in net/core/dev.c)" grep -q 'dev_fill_bridge_path' "$ksrc/net/core/dev.c"
  chk "kernel source is $KVER" bash -c '[ "$(sed -n "s/^VERSION = //p;s/^PATCHLEVEL = //p" "$1/Makefile" | head -2 | paste -sd.)$(sed -n "s/^EXTRAVERSION = //p" "$1/Makefile" | head -1)" = "$2" ]' _ "$ksrc" "$KVER"
  chk "mtk_wed: rings are freed during detach (upstream since 7.3)" bash -c 'sed -n "/^__mtk_wed_detach/,/^}/p" "$1" | grep -q mtk_wed_free_tx_rings' _ "$ksrc/drivers/net/ethernet/mediatek/mtk_wed.c"
  chk "port: dev_fill_bridge_path counts the bridge path entry (675-15)" bash -c 'sed -n "/^int dev_fill_bridge_path/,/^}/p;/^static int dev_fill_bridge_path/,/^}/p" "$1" | grep -q "stack->num_paths++"' _ "$ksrc/net/core/dev.c"
  chk "port: bridge flow offload uses the 7.3+ forward-path API (no indev/outdev/hw_ifidx in nft_flow_offload.c, nf_flow_table_path.c, nf_flow_table_offload.c)" bash -c '! grep -qE "info->(indev|outdev)|hw_outdev|hw_ifidx" "$1"/nft_flow_offload.c "$1"/nf_flow_table_path.c "$1"/nf_flow_table_offload.c' _ "$ksrc/net/netfilter"
  chk "port: WDMA path type ends the forward path walk" grep -q 'DEV_PATH_MTK_WDMA' "$ksrc/net/netfilter/nf_flow_table_path.c"
  chk "port: xt_FLOWOFFLOAD handles DEV_PATH_BR_VLAN_KEEP_HW" grep -q 'case DEV_PATH_BR_VLAN_KEEP_HW' "$ksrc/net/netfilter/xt_FLOWOFFLOAD.c"
  chk "port: mt7988 cpufreq calibration efuse cell is defined where patch 842 uses it" grep -q 'cpufreq_calibration: calib@278' "$ksrc/arch/arm64/boot/dts/mediatek/mt7988a.dtsi"
  chk "port: kernel not carrying the AN8855 drivers that were left out" bash -c '! test -e "$1/drivers/net/dsa/an8855.c"' _ "$ksrc"
  chk "fix 9916: WED busy poll interval is 1 ms" grep -q 'int sleep = 1000;' "$ksrc/drivers/net/ethernet/mediatek/mtk_wed.c"
  chk "fix 9918: WDMA port disabled during WED reset" grep -q 'mtk_pse_wdma_enable(dev->hw->eth, dev->wdma_idx, false)' "$ksrc/drivers/net/ethernet/mediatek/mtk_wed.c"
  chk "fix 9920: per-MAC SGMII syscfg0 mask" grep -q 'mtk_syscfg0_sgmii_mask' "$ksrc/drivers/net/ethernet/mediatek/mtk_eth_soc.c"
  chk "fix 9921: MDIO busy wait uses read_poll_timeout" bash -c 'sed -n "/^static int mtk_mdio_busy_wait/,/^}/p" "$1" | grep -q read_poll_timeout' _ "$ksrc/drivers/net/ethernet/mediatek/mtk_eth_soc.c"
  chk "main fix: tag_mtk drops a frame whose padding failed (705)" grep -q '__skb_put_padto(skb, ETH_ZLEN, false)' "$ksrc/net/dsa/tag_mtk.c"
  chk "upstream 7.4: bridge conntrack resets a template on invalid IP frames (kept in 675-02)" bash -c 'sed -n "/^static unsigned int nf_ct_bridge_pre/,/^}/p" "$1" | grep -q "goto invalid"' _ "$ksrc/net/bridge/netfilter/nf_conntrack_bridge.c"
  chk "port: 737 PCS series (phylink PCS list) applied" grep -q 'pcs_list' "$ksrc/drivers/net/phy/phylink.c"
  chk "port: MxL862xx 8021q tag protocol defined for 795-09" grep -q 'DSA_TAG_PROTO_MXL862_8021Q_VALUE' "$ksrc/include/net/dsa.h"
}

case "$STAGE" in
pre)
  echo "[pre] patch set is present in the source tree"
  chk "mediatek has the 7.4 testing kernel" grep -q 'KERNEL_TESTING_PATCHVER:=7.4' target/linux/mediatek/Makefile
  chk "kernel-7.4 is $KVER" grep -q "^LINUX_VERSION-7.4 = $KRC$" target/linux/generic/kernel-7.4
  chk "kernel-7.4 has a real tarball hash (computed in CI)" bash -c 'grep -qE "^LINUX_KERNEL_HASH-$1 = [0-9a-f]{64}$" target/linux/generic/kernel-7.4 && ! grep -q "= 0000000000000000" target/linux/generic/kernel-7.4' _ "$KVER"
  chk "kernel build does not abort on unconfigured symbols (FAIL_ON_UNCONFIGURED removed)" bash -c '! grep -q FAIL_ON_UNCONFIGURED include/kernel-build.mk'
  chk "filogic has a 7.4 kernel config" test -f target/linux/mediatek/filogic/config-7.4
  chk "mediatek has patches-7.4 and files-7.4" bash -c 'test -d target/linux/mediatek/patches-7.4 && test -d target/linux/mediatek/files-7.4'
  chk "mediatek 901 cmdline override dropped (generic bootargs-override as on main)" bash -c '! ls target/linux/mediatek/patches-7.4/901-* >/dev/null 2>&1 && test -f target/linux/generic/hack-7.4/922-of-fdt-add-bootargs-override.patch'
  chk "testing kernel selected in .config" bash -c '[ ! -f .config ] || grep -q "^CONFIG_TESTING_KERNEL=y" .config'
  chk "kmod-nft-bridge is defined" grep -q 'KernelPackage/nft-bridge' package/kernel/linux/modules/netfilter.mk
  chk "kmod-nft-bridge packages nf_conntrack_bridge" grep -q 'NFT_BRIDGE,CONFIG_NF_CONNTRACK_BRIDGE' include/netfilter.mk
  chk "filogic installs kmod-nft-bridge by default" grep -q 'kmod-nft-bridge' target/linux/mediatek/filogic/target.mk
  chk "firewall4 bridge flowtable patch" test -f package/network/config/firewall4/patches/001-add-bridge-flowtable-support.patch
  chk "firewall4 patch 002 (bridge offload lifecycle hardening)" test -f package/network/config/firewall4/patches/002-harden-bridge-offload-lifecycle.patch
  chk "firewall4 patch ships the queued bridge-reload hotplug script" grep -q 'hotplug.d/net/50-fw4-bridge-reload' package/network/config/firewall4/patches/002-harden-bridge-offload-lifecycle.patch
  chk "firewall4 patch probes bridge hw offload (software fallback)" grep -q 'bridge_hw_offload' package/network/config/firewall4/patches/002-harden-bridge-offload-lifecycle.patch
  chk "no per-target copy of the hotplug script (would collide with the fw4 one)" bash -c '! test -e target/linux/mediatek/filogic/base-files/etc/hotplug.d/net/50-fw4-bridge-reload'
  chk "kernel patch: nft_flow_offload bridgeflow" has_glob 'target/linux/generic/pending-7.4/*Add-bridgeflow-to-nft_flo*'
  chk "kernel patch: dev_fill_bridge_path" has_glob 'target/linux/generic/pending-7.4/*net-core-dev-Add-dev_fill_bridge_path*'
  chk "kernel patch: dev_fill_bridge_path counts the bridge entry (675-15)" has_glob 'target/linux/generic/pending-7.4/675-15-*'
  chk "kernel patch: bridge conntrack double-vlan/pppoe" has_glob 'target/linux/generic/pending-7.4/*bridge-Add-conntrack-double-vlan-and-pppoe*'
  chk "xt_FLOWOFFLOAD handles DEV_PATH_BR_VLAN_KEEP_HW" grep -q 'case DEV_PATH_BR_VLAN_KEEP_HW' target/linux/generic/hack-7.4/651-netfilter-xt_FLOWOFFLOAD-handle-DEV_PATH_BR_VLAN_KEEP_HW.patch
  chk "generic MediaTek-side patches restored: 737-01..13, 738-01, 760-10..15, 795-08" bash -c '[ "$(ls target/linux/generic/pending-7.4/737-*.patch target/linux/generic/pending-7.4/738-01-*.patch target/linux/generic/pending-7.4/760-1[0-5]-*.patch target/linux/generic/pending-7.4/795-08-*.patch 2>/dev/null | wc -l)" = 21 ]'
  echo "[pre] OpenWrt main state carried to 7.4"
  chk "mtk_wed double free fix backported (738-v7.5), replaced pending 798 and 799-01 (as on main)" bash -c 'test -f target/linux/generic/backport-7.4/738-v7.5-net-ethernet-mtk_wed-fix-double-free-with-mtk_wed_fr.patch && ! ls target/linux/generic/pending-7.4/798-* target/linux/generic/pending-7.4/799-01-* >/dev/null 2>&1'
  chk "mtk_wed: failed rx reset handling (799-02, 799-03)" bash -c '[ "$(ls target/linux/generic/pending-7.4/799-0[23]-*mtk_wed* 2>/dev/null | wc -l)" = 2 ]'
  chk "mtk_eth_soc: PPE reports the last use of offloaded flows (797-02, main's version)" has_glob 'target/linux/generic/pending-7.4/797-02-*report-the-last-use*'
  chk "GL-MT6000 device tree present" test -f target/linux/mediatek/dts/mt7986a-glinet-gl-mt6000.dts
  chk "mt76 is the version OpenWrt main ships (pending 2026-12-17, 8ff5a5a)" grep -q 'PKG_SOURCE_VERSION:=8ff5a5a13ace9dc7156bd53644243b30d9ef7df9' package/kernel/mt76/Makefile
  chk "mt76 local patches: only 001 hex.h (no reverts needed with main's mac80211)" bash -c '[ "$(cd package/kernel/mt76/patches && ls *.patch | tr "\n" " ")" = "001-mt7615-include-linux-hex.h-for-mac_pton.patch " ]'
  chk "mac80211 key/restart fixes from main (548, 552, 553)" bash -c '[ "$(ls package/kernel/mac80211/patches/subsys/54[8]-*.patch package/kernel/mac80211/patches/subsys/55[23]-*.patch 2>/dev/null | wc -l)" = 3 ]'
  chk "mac80211 backports build on 7.4: netdev_hw_addr_list_count() (build/240)" test -f package/kernel/mac80211/patches/build/240-netdev_hw_addr_list_count_backport.patch
  chk "filogic 7.4: new options for other SoCs switched off" bash -c 'grep -q "^# CONFIG_PINCTRL_MT6735 is not set" target/linux/mediatek/filogic/config-7.4 && grep -q "^# CONFIG_ARM_RMM_RSI is not set" target/linux/mediatek/filogic/config-7.4'
  chk "mac80211: repeated ADDBA request accepted when the driver reorders (subsys/900)" test -f package/kernel/mac80211/patches/subsys/900-wifi-mac80211-accept-a-repeated-ADDBA-request-when-the-driver-reorders.patch
  chk "dropbear 2026.95 (CVE-2026-146431)" grep -q '^PKG_VERSION:=2026.95' package/network/services/dropbear/Makefile
  chk "dnsmasq upstream security patches 016-036" bash -c '[ "$(ls package/network/services/dnsmasq/patches/0{1[6-9],2[0-9],3[0-6]}-*.patch 2>/dev/null | wc -l)" = 21 ]'
  chk "procd 2026-12-14 (hotplug: kernel uevents only, GHSA-mj72-jhc6-x82j, GHSA-prm4-4v9v-r56r)" grep -q '^PKG_SOURCE_DATE:=2026-12-14' package/system/procd/Makefile
  chk "libiwinfo 2026-12-16 (nl80211 scan/IE bounds)" grep -q '^PKG_SOURCE_DATE:=2026-12-16' package/network/utils/iwinfo/Makefile
  chk "ustream-ssl 2026-12-16" grep -q '^PKG_SOURCE_DATE:=2026-12-16' package/libs/ustream-ssl/Makefile
  chk "busybox udhcpc/tar/awk security backports (010-017, 101)" bash -c '[ "$(ls package/utils/busybox/patches/01[0-7]-*.patch package/utils/busybox/patches/101-*.patch 2>/dev/null | wc -l)" = 9 ]'
  chk "MediaTek eth/WED fixes 9916 9918 9920 9921 9923 9925 present" bash -c '[ "$(ls target/linux/mediatek/patches-7.4/999-99{16,18,20,21,23,25}-*.patch 2>/dev/null | wc -l)" = 6 ]'
  chk "device profile glinet_gl-mt6000 exists" grep -q 'Device/glinet_gl-mt6000' target/linux/mediatek/image/filogic.mk
  chk "mt7986 WED offload firmware is a device package" grep -q 'mt7986-wo-firmware' target/linux/mediatek/image/filogic.mk
  if [ -d feeds ]; then
    echo "[pre] feeds installed"
    chk "feed package luci" test -e package/feeds/luci/luci
    chk "feed package chrony" test -e package/feeds/packages/chrony
    chk "feed package iperf3" test -e package/feeds/packages/iperf3
    chk "feed package vsftpd" test -e package/feeds/packages/vsftpd
    chk "extra package luci-app-temp-status is in package/" test -f package/luci-app-temp-status/Makefile
  else
    skip "feeds not fetched yet"
  fi
  if [ -f .config ]; then
    echo "[pre] .config selects what we expect"
    chk "device glinet_gl-mt6000 selected" grep -q '^CONFIG_TARGET_mediatek_filogic_DEVICE_glinet_gl-mt6000=y' .config
    for p in luci chrony iperf3 ethtool kmod-nft-bridge kmod-nft-offload nftables-json firewall4 vsftpd luci-app-temp-status; do
      chk "package $p selected" grep -q "^CONFIG_PACKAGE_${p}=y" .config
    done
    chk "bridger is NOT selected" bash -c '! grep -q "^CONFIG_PACKAGE_bridger=y" .config'
  else
    skip ".config not generated yet (run make defconfig first)"
  fi
  ;;
post)
  echo "[post] build output"
  img=$(ls bin/targets/mediatek/filogic/*gl-mt6000*sysupgrade.bin 2>/dev/null | head -1)
  if [ -n "$img" ]; then
    ok "sysupgrade image: $img"
    chk "image is larger than 8 MB" test "$(stat -c %s "$img")" -gt 8000000
    (cd "$(dirname "$img")" && sha256sum "$(basename "$img")" > SHA256SUMS.mt6000 && echo "  info  $(cat SHA256SUMS.mt6000)")
  else
    bad "no *gl-mt6000*sysupgrade.bin in bin/targets/mediatek/filogic/"
  fi
  man=$(ls bin/targets/mediatek/filogic/*gl-mt6000*.manifest 2>/dev/null | head -1)
  if [ -n "$man" ]; then
    echo "[post] package manifest ($man)"
    for p in firewall4 kmod-nft-bridge kmod-nft-offload nftables-json kmod-mt7915e kmod-mt7986-firmware mt7986-wo-firmware chrony luci vsftpd luci-app-temp-status; do
      chk "manifest has $p" grep -q "^${p} - " "$man"
    done
    chk "manifest has no bridger" bash -c '! grep -q "^bridger - " "'"$man"'"'
    chk "kernel in manifest is 7.4" grep -q '^kernel - 7\.4' "$man"
    chk "kmod-mt7915e built from mt76 2026-12-17" grep -qE '^kmod-mt7915e - .*2026\.12\.17' "$man"
    chk "procd 2026.12.14 in the image" grep -qE '^procd - 2026\.12\.14' "$man"
    chk "dropbear 2026.95 in the image" grep -qE '^dropbear - 2026\.95' "$man"
  else
    bad "no manifest file found"
  fi
  kernel_src_checks
  root=$(ls -d build_dir/target-*/root-mediatek 2>/dev/null | head -1)
  if [ -n "$root" ]; then
    echo "[post] rootfs contents ($root)"
    chk "hotplug script installed (from firewall4)" test -f "$root/etc/hotplug.d/net/50-fw4-bridge-reload"
    chk "installed hotplug script is the queued version" grep -q 'flock -x 9' "$root/etc/hotplug.d/net/50-fw4-bridge-reload"
    chk "fw4 has bridge flowtable support" grep -q 'check_bridge_flowtable' "$root/usr/share/ucode/fw4.uc"
    chk "fw4 has the lifecycle hardening (hw probe + fallback)" grep -q 'bridge_hw_offload' "$root/usr/share/ucode/fw4.uc"
    chk "vsftpd binary installed" test -x "$root/usr/sbin/vsftpd"
    chk "temp-status rpcd script installed" test -f "$root/usr/share/rpcd/ucode/luci.temp-status"
    chk "nf_conntrack_bridge.ko present" has_glob "$root/lib/modules/*/nf_conntrack_bridge.ko"
    chk "kernel modules are 7.4" has_glob "$root/lib/modules/7.4*"
  else
    skip "rootfs dir not found (not fatal; manifest checks above still apply)"
  fi
  ;;
src)
  kernel_src_checks
  ;;
*)
  echo "usage: check.sh pre|post|src <openwrt-dir>"; exit 2 ;;
esac

echo
if [ "$fail" -eq 0 ]; then echo "ALL CHECKS PASSED ($STAGE)"; else echo "CHECKS FAILED ($STAGE) - do not flash"; fi
exit "$fail"
