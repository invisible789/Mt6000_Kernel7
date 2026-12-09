#!/usr/bin/env bash
# Automated checks for the GL-MT6000 OpenWrt + Linux 7.3 (experimental) + L2 bridge offload build.
#   check.sh pre  <openwrt-dir>   after "make defconfig": source tree, extra packages, .config
#   check.sh src  <openwrt-dir>   after "make target/linux/prepare": the prepared kernel source
#   check.sh post <openwrt-dir>   after the full build: image, package manifest, rootfs
# Exit code 0 only if every check passed. "skip" lines are not failures.
set -u
STAGE="${1:?usage: check.sh pre|post <openwrt-dir>}"
DIR="${2:?usage: check.sh pre|post <openwrt-dir>}"
cd "$DIR" || { echo "no such dir: $DIR"; exit 2; }

KSERIES=7.3
KVER=7.3.8   # must match target/linux/generic/kernel-7.3 from patches/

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
  ksrc=$(ls -d build_dir/target-*/linux-mediatek_filogic/linux-$KSERIES.* 2>/dev/null | head -1)
  if [ -z "$ksrc" ]; then bad "prepared kernel source not found (run target/linux/prepare first)"; return; fi
  echo "[src] prepared kernel source ($ksrc)"
  chk "mtk_wed: WED v2 WDMA RESV_BUFF is 0x80" grep -q 'MTK_WDMA_GLO_CFG_RESV_BUFF, 0x80' "$ksrc/drivers/net/ethernet/mediatek/mtk_wed.c"
  chk "mt7986: arch timer clock-frequency is 12986200" grep -q 'clock-frequency = <12986200>' "$ksrc/arch/arm64/boot/dts/mediatek/mt7986a.dtsi"
  chk "bridge offload patch applied (dev_fill_bridge_path in net/core/dev.c)" grep -q 'dev_fill_bridge_path' "$ksrc/net/core/dev.c"
  chk "kernel source is $KVER" bash -c '[ "$(sed -n "s/^VERSION = //p;s/^PATCHLEVEL = //p;s/^SUBLEVEL = //p" "$1/Makefile" | head -3 | paste -sd.)" = "$2" ]' _ "$ksrc" "$KVER"
  chk "mtk_wed: rings are freed during detach (upstream in 7.3)" bash -c 'sed -n "/^__mtk_wed_detach/,/^}/p" "$1" | grep -q mtk_wed_free_tx_rings' _ "$ksrc/drivers/net/ethernet/mediatek/mtk_wed.c"
  chk "port: dev_fill_bridge_path counts the bridge path entry (675-15)" bash -c 'sed -n "/^int dev_fill_bridge_path/,/^}/p;/^static int dev_fill_bridge_path/,/^}/p" "$1" | grep -q "stack->num_paths++"' _ "$ksrc/net/core/dev.c"
  chk "port: bridge flow offload uses the 7.3 forward-path API (no indev/outdev/hw_ifidx in nft_flow_offload.c, nf_flow_table_path.c, nf_flow_table_offload.c)" bash -c '! grep -qE "info->(indev|outdev)|hw_outdev|hw_ifidx" "$1"/nft_flow_offload.c "$1"/nf_flow_table_path.c "$1"/nf_flow_table_offload.c' _ "$ksrc/net/netfilter"
  chk "port: WDMA path type ends the forward path walk" grep -q 'DEV_PATH_MTK_WDMA' "$ksrc/net/netfilter/nf_flow_table_path.c"
  chk "port: xt_FLOWOFFLOAD handles DEV_PATH_BR_VLAN_KEEP_HW" grep -q 'case DEV_PATH_BR_VLAN_KEEP_HW' "$ksrc/net/netfilter/xt_FLOWOFFLOAD.c"
  chk "port: mt7988 cpufreq calibration efuse cell is defined where patch 842 uses it" grep -q 'cpufreq_calibration: calib@278' "$ksrc/arch/arm64/boot/dts/mediatek/mt7988a.dtsi"
  chk "port: kernel not carrying the AN8855 drivers that were left out" bash -c '! test -e "$1/drivers/net/dsa/an8855.c"' _ "$ksrc"
  chk "fix 9916: WED busy poll interval is 1 ms" grep -q 'int sleep = 1000;' "$ksrc/drivers/net/ethernet/mediatek/mtk_wed.c"
  chk "fix 9918: WDMA port disabled during WED reset" grep -q 'mtk_pse_wdma_enable(dev->hw->eth, dev->wdma_idx, false)' "$ksrc/drivers/net/ethernet/mediatek/mtk_wed.c"
  chk "fix 9920: per-MAC SGMII syscfg0 mask" grep -q 'mtk_syscfg0_sgmii_mask' "$ksrc/drivers/net/ethernet/mediatek/mtk_eth_soc.c"
  chk "fix 9921: MDIO busy wait uses read_poll_timeout" bash -c 'sed -n "/^static int mtk_mdio_busy_wait/,/^}/p" "$1" | grep -q read_poll_timeout' _ "$ksrc/drivers/net/ethernet/mediatek/mtk_eth_soc.c"
}

case "$STAGE" in
pre)
  echo "[pre] patch set is present in the source tree"
  chk "mediatek has the 7.3 testing kernel" grep -q 'KERNEL_TESTING_PATCHVER:=7.3' target/linux/mediatek/Makefile
  chk "kernel-7.3 is $KVER" grep -q "LINUX_VERSION-7.3 = .${KVER##*.}$" target/linux/generic/kernel-7.3
  chk "kernel-7.3 has a real tarball hash (placeholder resolved)" bash -c 'grep -qE "^LINUX_KERNEL_HASH-$1 = [0-9a-f]{64}$" target/linux/generic/kernel-7.3' _ "$KVER"
  chk "tg3 backport 791 dropped (upstream in 7.3.8)" bash -c '! ls target/linux/generic/backport-7.3/791-*tg3* >/dev/null 2>&1'
  chk "netifd 2026-11-23" grep -q 'PKG_SOURCE_DATE:=2026-11-23' package/network/config/netifd/Makefile
  chk "busybox udhcpc/tar security backports (010-017, 101)" bash -c '[ "$(ls package/utils/busybox/patches/01[0-7]-*.patch package/utils/busybox/patches/101-*.patch 2>/dev/null | wc -l)" = 9 ]'
  chk "filogic has a 7.3 kernel config" test -f target/linux/mediatek/filogic/config-7.3
  chk "mediatek has patches-7.3 and files-7.3" bash -c 'test -d target/linux/mediatek/patches-7.3 && test -d target/linux/mediatek/files-7.3'
  chk "testing kernel selected in .config" bash -c '[ ! -f .config ] || grep -q "^CONFIG_TESTING_KERNEL=y" .config'
  chk "kmod-nft-bridge is defined" grep -q 'KernelPackage/nft-bridge' package/kernel/linux/modules/netfilter.mk
  chk "kmod-nft-bridge packages nf_conntrack_bridge" grep -q 'NFT_BRIDGE,CONFIG_NF_CONNTRACK_BRIDGE' include/netfilter.mk
  chk "filogic installs kmod-nft-bridge by default" grep -q 'kmod-nft-bridge' target/linux/mediatek/filogic/target.mk
  chk "firewall4 bridge flowtable patch" test -f package/network/config/firewall4/patches/001-add-bridge-flowtable-support.patch
  chk "firewall4 patch 002 (bridge offload lifecycle hardening)" test -f package/network/config/firewall4/patches/002-harden-bridge-offload-lifecycle.patch
  chk "firewall4 patch ships the queued bridge-reload hotplug script" grep -q 'hotplug.d/net/50-fw4-bridge-reload' package/network/config/firewall4/patches/002-harden-bridge-offload-lifecycle.patch
  chk "firewall4 patch probes bridge hw offload (software fallback)" grep -q 'bridge_hw_offload' package/network/config/firewall4/patches/002-harden-bridge-offload-lifecycle.patch
  chk "no per-target copy of the hotplug script (would collide with the fw4 one)" bash -c '! test -e target/linux/mediatek/filogic/base-files/etc/hotplug.d/net/50-fw4-bridge-reload'
  chk "kernel patch: nft_flow_offload bridgeflow" has_glob 'target/linux/generic/pending-7.3/*Add-bridgeflow-to-nft_flo*'
  chk "kernel patch: dev_fill_bridge_path" has_glob 'target/linux/generic/pending-7.3/*net-core-dev-Add-dev_fill_bridge_path*'
  chk "kernel patch: bridge conntrack double-vlan/pppoe" has_glob 'target/linux/generic/pending-7.3/*bridge-Add-conntrack-double-vlan-and-pppoe*'
  chk "xt_FLOWOFFLOAD handles DEV_PATH_BR_VLAN_KEEP_HW" grep -q 'case DEV_PATH_BR_VLAN_KEEP_HW' target/linux/generic/hack-7.3/651-netfilter-xt_FLOWOFFLOAD-handle-DEV_PATH_BR_VLAN_KEEP_HW.patch
  echo "[pre] current-main fixes are in the tree"
  # 7.3 already contains the 6.18-era mtk_wed fixes (793-0x, RESV_BUFF); the "src" stage verifies the kernel source itself.
  chk "mtk_wed: failed rx reset frees buffers once (799-01..03)" bash -c '[ "$(ls target/linux/generic/pending-7.3/799-0[123]-*mtk_wed* 2>/dev/null | wc -l)" = 3 ]'
  chk "mtk_wed: dma_unmap_single size fix" has_glob 'target/linux/generic/backport-7.3/*mtk_wed-Fix-dma_unmap_single-size*'
  chk "mtk_eth_soc: PPE queries wireless driver for flow TID" has_glob 'target/linux/generic/pending-7.3/797-01-*query-the-wireless-driver*'
  chk "GL-MT6000 device tree present (built in the image stage from target/linux/mediatek/dts)" test -f target/linux/mediatek/dts/mt7986a-glinet-gl-mt6000.dts
  chk "mt76 is openwrt/mt76 pending 2026-12-08 (e64dbfa)" grep -q 'PKG_SOURCE_VERSION:=e64dbfa64ab35b700e0ebe27f94bcf8392fa0d97' package/kernel/mt76/Makefile
  chk "mt76 mirror hash pinned (same as OpenWrt main a09ffc456d)" grep -q 'PKG_MIRROR_HASH:=3d5fc3419776b31be6b85db83ad4114d7607d49806617e709b6ad55464e2b60a' package/kernel/mt76/Makefile
  chk "mt76 per-station debugfs define (main 789ea1cbe4)" grep -q 'NOSTDINC_FLAGS += -DCONFIG_MAC80211_DEBUGFS' package/kernel/mt76/Makefile
  chk "mac80211 key/restart fixes from OpenWrt main (subsys/520-525)" bash -c '[ "$(ls package/kernel/mac80211/patches/subsys/52[0-5]-*.patch 2>/dev/null | wc -l)" = 6 ]'
  chk "mt76 local patches: 001 hex.h + reverts 010 011 012" bash -c '[ "$(cd package/kernel/mt76/patches && ls *.patch | tr "\n" " ")" = "001-mt7615-include-linux-hex.h-for-mac_pton.patch 010-revert-mt7915-drop-32MiB-txq-memory-limit.patch 011-revert-mt7915-csa-beacon-update.patch 012-revert-mt7996-mscs-no-flow-learn.patch " ]'
  chk "mac80211: repeated ADDBA request accepted when the driver reorders (subsys/515)" test -f package/kernel/mac80211/patches/subsys/515-wifi-mac80211-accept-a-repeated-ADDBA-request-when-the-driver-reorders.patch
  chk "MediaTek eth/WED fixes 9916 9918 9920 9921 9923 9925 present" bash -c '[ "$(ls target/linux/mediatek/patches-7.3/999-99{16,18,20,21,23,25}-*.patch 2>/dev/null | wc -l)" = 6 ]'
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
    chk "kernel in manifest is 7.3" grep -q '^kernel - 7\.3' "$man"
    chk "kmod-mt7915e built from mt76 2026-12-08" grep -qE '^kmod-mt7915e - .*2026\.12\.08' "$man"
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
    chk "kernel modules are $KVER" has_glob "$root/lib/modules/$KVER"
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
